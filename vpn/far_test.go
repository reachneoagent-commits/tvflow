package main

import (
	"fmt"
	"io"
	"net"
	"net/http"
	"testing"
	"time"
)

// farAway relays UDP to addr and delays every packet, like a VPN server on another continent.
func farAway(t *testing.T, addr string, delay time.Duration) string {
	t.Helper()
	l, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	up, err := net.Dial("udp4", addr)
	if err != nil {
		t.Fatal(err)
	}
	_ = l.SetReadBuffer(4 << 20)
	_ = up.(*net.UDPConn).SetReadBuffer(4 << 20)
	t.Cleanup(func() { l.Close(); up.Close() })
	type pkt struct {
		b  []byte
		at time.Time
	}
	relay := func(read func([]byte) (int, error), write func([]byte)) {
		q := make(chan pkt, 1<<15)
		go func() {
			for p := range q {
				time.Sleep(time.Until(p.at))
				write(p.b)
			}
		}()
		for {
			b := make([]byte, 1600)
			n, err := read(b)
			if err != nil {
				close(q)
				return
			}
			select {
			case q <- pkt{b[:n], time.Now().Add(delay)}:
			default:
			}
		}
	}
	from := make(chan *net.UDPAddr, 1)
	var client *net.UDPAddr
	go relay(func(b []byte) (int, error) {
		n, a, err := l.ReadFromUDP(b)
		if err == nil && client == nil {
			client = a
			from <- a
		}
		return n, err
	}, func(b []byte) { _, _ = up.Write(b) })
	go func() {
		a := <-from
		relay(up.Read, func(b []byte) { _, _ = l.WriteToUDP(b, a) })
	}()
	return l.LocalAddr().String()
}

func TestSpeedFromFarAway(t *testing.T) {
	if testing.Short() {
		t.Skip("needs exact timers")
	}
	const size = 40 << 20
	s, _, _, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		buf := make([]byte, 1<<16)
		for n := 0; n < size; n += len(buf) {
			if _, err := w.Write(buf); err != nil {
				return
			}
		}
	}))
	// The server ignores a second hello from the same key within 50 ms, and start has just sent one.
	time.Sleep(200 * time.Millisecond)
	tun, err := Open(Config{PrivateKey: s.ClientKey, Addresses: []string{"10.9.0.2"}, DNS: []string{"10.9.0.1"},
		Peers: []Peer{{PublicKey: s.Key, Endpoint: farAway(t, s.Endpoint, 40*time.Millisecond), AllowedIPs: []string{"0.0.0.0/0"}}}})
	if err != nil {
		t.Fatal(err)
	}
	defer tun.Close()
	p, err := Serve(tun, 0, token)
	if err != nil {
		t.Fatal(err)
	}
	from := time.Now()
	res, err := client(p, token).Get("http://provider.test/film")
	if err != nil {
		t.Fatal(err)
	}
	first := time.Since(from)
	n, _ := io.Copy(io.Discard, res.Body)
	mbit := float64(n) * 8 / 1e6 / time.Since(from).Seconds()
	t.Log(fmt.Sprintf("first byte after %v, %.0f Mbit/s", first.Round(time.Millisecond), mbit))
	if n != size || mbit < 25 {
		t.Fatalf("%d bytes at %.0f Mbit/s", n, mbit)
	}
}
