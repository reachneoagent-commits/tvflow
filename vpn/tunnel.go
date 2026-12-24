package main

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

// Config is what TVflow sends. TVflow has already checked it and looked up server names, because
// Android gives programs like this one no name server of their own.
type Config struct {
	PrivateKey string   `json:"privateKey"`
	Addresses  []string `json:"addresses"`
	DNS        []string `json:"dns"`
	MTU        int      `json:"mtu"`
	Peers      []Peer   `json:"peers"`
	Port       int      `json:"port"` // 0 = any free port
	Token      string   `json:"token"`
}

type Peer struct {
	PublicKey    string   `json:"publicKey"`
	PresharedKey string   `json:"presharedKey"`
	Endpoint     string   `json:"endpoint"`
	AllowedIPs   []string `json:"allowedIps"`
	Keepalive    int      `json:"keepalive"`
}

type Tunnel struct {
	dev *device.Device
	net *netstack.Net

	// For Connected: the traffic when the server was last heard, and when that was.
	rx, tx int64
	heard  time.Time

	stats Stats
}

// Stats are the totals since the tunnel was opened, as of the last call to Connected.
type Stats struct {
	Received, Sent int64
	Handshake      int64 // when the server last confirmed the connection, in Unix seconds
}

func hexKey(name, s string) (string, error) {
	b, err := base64.StdEncoding.DecodeString(s)
	if err != nil || len(b) != 32 {
		return "", fmt.Errorf("The %s in the VPN file is not valid.", name)
	}
	return hex.EncodeToString(b), nil
}

func (c Config) uapi() (string, error) {
	var b strings.Builder
	k, err := hexKey("private key", c.PrivateKey)
	if err != nil {
		return "", err
	}
	fmt.Fprintf(&b, "private_key=%s\n", k)
	for _, p := range c.Peers {
		if k, err = hexKey("public key", p.PublicKey); err != nil {
			return "", err
		}
		fmt.Fprintf(&b, "public_key=%s\n", k)
		if p.PresharedKey != "" {
			if k, err = hexKey("preshared key", p.PresharedKey); err != nil {
				return "", err
			}
			fmt.Fprintf(&b, "preshared_key=%s\n", k)
		}
		if p.Endpoint != "" {
			ep, err := netip.ParseAddrPort(p.Endpoint)
			if err != nil {
				return "", errors.New("The server address in the VPN file is not valid.")
			}
			fmt.Fprintf(&b, "endpoint=%s\n", ep)
		}
		for _, a := range p.AllowedIPs {
			n, err := netip.ParsePrefix(a)
			if err != nil {
				return "", errors.New("AllowedIPs in the VPN file is not valid.")
			}
			fmt.Fprintf(&b, "allowed_ip=%s\n", n)
		}
		// Keepalives connect straight away and notice a lost connection while nothing is playing.
		ka := p.Keepalive
		if ka <= 0 {
			ka = 25
		}
		fmt.Fprintf(&b, "persistent_keepalive_interval=%d\n", ka)
	}
	return b.String(), nil
}

func parseAddrs(list []string) ([]netip.Addr, error) {
	var out []netip.Addr
	for _, s := range list {
		a, err := netip.ParseAddr(s)
		if err != nil {
			return nil, errors.New("An address in the VPN file is not valid.")
		}
		out = append(out, a)
	}
	return out, nil
}

// Open starts the tunnel. It returns before the server has answered; see Connected.
func Open(c Config) (*Tunnel, error) {
	conf, err := c.uapi()
	if err != nil {
		return nil, err
	}
	addrs, err := parseAddrs(c.Addresses)
	if err != nil {
		return nil, err
	}
	dns, err := parseAddrs(c.DNS)
	if err != nil {
		return nil, err
	}
	mtu := c.MTU
	if mtu <= 0 {
		mtu = 1420
	}
	tunDev, tnet, err := netstack.CreateNetTUN(addrs, dns, mtu)
	if err != nil {
		return nil, fmt.Errorf("The VPN could not start: %v", err)
	}
	dev := device.NewDevice(tunDev, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	if err := dev.IpcSet(conf); err != nil {
		dev.Close()
		return nil, errors.New("The VPN file was not accepted.")
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return nil, fmt.Errorf("The VPN could not start: %v", err)
	}
	return &Tunnel{dev: dev, net: tnet}, nil
}

func (t *Tunnel) Close() { t.dev.Close() }

// How long a server may leave us without any answer while we are sending to it.
const silence = 15 * time.Second

// Connected reports whether the server is answering. WireGuard itself only gives a session up after
// three minutes, so this also watches the traffic: data going out for a while with nothing coming
// back means the server is gone. Call it regularly, from one place.
func (t *Tunnel) Connected() bool {
	s, err := t.dev.IpcGet()
	if err != nil {
		return false
	}
	var rx, tx, last int64
	for _, l := range strings.Split(s, "\n") {
		k, v, _ := strings.Cut(l, "=")
		n, _ := strconv.ParseInt(v, 10, 64)
		switch k {
		case "last_handshake_time_sec":
			last = max(last, n)
		case "rx_bytes":
			rx += n
		case "tx_bytes":
			tx += n
		}
	}
	t.stats = Stats{Received: rx, Sent: tx, Handshake: last}
	if rx != t.rx || t.heard.IsZero() {
		t.rx, t.tx, t.heard = rx, tx, time.Now()
	}
	if last == 0 || time.Since(time.Unix(last, 0)) > 180*time.Second {
		return false
	}
	// An idle connection only sends a 32-byte keepalive now and then, which gets no answer.
	return time.Since(t.heard) < silence || tx-t.tx < 400
}

// local is true for addresses on the home network, which are reached directly.
func local(host string) bool {
	a, err := netip.ParseAddr(host)
	if err != nil {
		return host == "localhost" || strings.HasSuffix(strings.ToLower(host), ".local")
	}
	a = a.Unmap()
	return a.IsPrivate() || a.IsLoopback() || a.IsLinkLocalUnicast()
}

// Dial connects through the tunnel. Names are looked up inside it as well. If the tunnel is down
// this fails; it never falls back to the normal connection.
func (t *Tunnel) Dial(ctx context.Context, addr string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, err
	}
	if local(host) {
		var d net.Dialer
		return d.DialContext(ctx, "tcp", addr)
	}
	return t.net.DialContext(ctx, "tcp", addr)
}
