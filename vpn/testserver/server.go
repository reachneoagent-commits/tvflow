// Package testserver is a small WireGuard server for tests. It needs no administrator rights. Inside
// the tunnel every name, such as "provider.test", is 203.0.113.10, an address that exists nowhere else.
// Its ports are passed on to addresses you choose, so anything that loads from there went through the VPN.
package testserver

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"io"
	"net"
	"net/netip"
	"sync/atomic"

	"golang.org/x/net/dns/dnsmessage"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

const Host, IP = "provider.test", "203.0.113.10"

type Server struct {
	dev              *device.Device
	Net              *netstack.Net
	Endpoint         string
	ClientKey, Key   string // base64: the client's private key, the server's public key
	Lookups, Streams atomic.Int64
}

func key() (*ecdh.PrivateKey, error) { return ecdh.X25519().GenerateKey(rand.Reader) }

func Start(port int) (*Server, error) {
	sk, err := key()
	if err != nil {
		return nil, err
	}
	ck, err := key()
	if err != nil {
		return nil, err
	}
	t, n, err := netstack.CreateNetTUN([]netip.Addr{netip.MustParseAddr("10.9.0.1"), netip.MustParseAddr(IP)}, nil, 1420)
	if err != nil {
		return nil, err
	}
	if port == 0 {
		u, err := net.ListenPacket("udp4", "127.0.0.1:0")
		if err != nil {
			return nil, err
		}
		port = u.LocalAddr().(*net.UDPAddr).Port
		u.Close()
	}
	d := device.NewDevice(t, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	if err := d.IpcSet(fmt.Sprintf("private_key=%s\nlisten_port=%d\npublic_key=%s\nallowed_ip=10.9.0.2/32\n",
		hex.EncodeToString(sk.Bytes()), port, hex.EncodeToString(ck.PublicKey().Bytes()))); err != nil {
		return nil, err
	}
	if err := d.Up(); err != nil {
		return nil, err
	}
	s := &Server{dev: d, Net: n, Endpoint: fmt.Sprintf("127.0.0.1:%d", port),
		ClientKey: base64.StdEncoding.EncodeToString(ck.Bytes()), Key: base64.StdEncoding.EncodeToString(sk.PublicKey().Bytes())}
	u, err := n.ListenUDPAddrPort(netip.MustParseAddrPort("10.9.0.1:53"))
	if err != nil {
		return nil, err
	}
	go s.dns(u)
	return s, nil
}

func (s *Server) Close() { s.dev.Close() }

func (s *Server) dns(u net.PacketConn) {
	buf := make([]byte, 1500)
	for {
		n, from, err := u.ReadFrom(buf)
		if err != nil {
			return
		}
		var m dnsmessage.Message
		if m.Unpack(buf[:n]) != nil || len(m.Questions) == 0 {
			continue
		}
		s.Lookups.Add(1)
		q := m.Questions[0]
		m.Response, m.RecursionAvailable, m.Additionals = true, true, nil
		if q.Type == dnsmessage.TypeA {
			m.Answers = []dnsmessage.Resource{{Header: dnsmessage.ResourceHeader{Name: q.Name, Type: q.Type, Class: q.Class, TTL: 60},
				Body: &dnsmessage.AResource{A: netip.MustParseAddr(IP).As4()}}}
		}
		if b, err := m.Pack(); err == nil {
			_, _ = u.WriteTo(b, from)
		}
	}
}

// Forward passes a port of 203.0.113.10 on to an address outside the tunnel.
func (s *Server) Forward(port int, to string) error {
	l, err := s.Net.ListenTCPAddrPort(netip.MustParseAddrPort(fmt.Sprintf("%s:%d", IP, port)))
	if err != nil {
		return err
	}
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			s.Streams.Add(1)
			go func() {
				defer c.Close()
				d, err := net.Dial("tcp", to)
				if err != nil {
					return
				}
				defer d.Close()
				go func() { _, _ = io.Copy(d, c); d.Close() }()
				_, _ = io.Copy(c, d)
			}()
		}
	}()
	return nil
}

// ClientConfig is the file a user would be given.
func (s *Server) ClientConfig() string {
	return fmt.Sprintf("[Interface]\nPrivateKey = %s\nAddress = 10.9.0.2/32\nDNS = 10.9.0.1\n\n[Peer]\nPublicKey = %s\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = %s\n",
		s.ClientKey, s.Key, s.Endpoint)
}
