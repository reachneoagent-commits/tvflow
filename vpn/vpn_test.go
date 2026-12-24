package main

import (
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/reachneoagent-commits/tvflow/vpn/testserver"
)

const token = "secret"

func start(t testing.TB, h http.Handler) (*testserver.Server, *Tunnel, *Proxy, *httptest.Server) {
	t.Helper()
	web := httptest.NewServer(h)
	t.Cleanup(web.Close)
	s, err := testserver.Start(0)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	if err := s.Forward(80, web.Listener.Addr().String()); err != nil {
		t.Fatal(err)
	}
	tun, err := Open(Config{PrivateKey: s.ClientKey, Addresses: []string{"10.9.0.2"}, DNS: []string{"10.9.0.1"},
		Peers: []Peer{{PublicKey: s.Key, Endpoint: s.Endpoint, AllowedIPs: []string{"0.0.0.0/0", "::/0"}}}})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(tun.Close)
	p, err := Serve(tun, 0, token)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { p.l.Close() })
	return s, tun, p, web
}

func client(p *Proxy, tok string) *http.Client {
	u, _ := url.Parse(fmt.Sprintf("http://tvflow:%s@127.0.0.1:%d", tok, p.Port()))
	return &http.Client{Timeout: 30 * time.Second, Transport: &http.Transport{Proxy: http.ProxyURL(u)}}
}

func TestLoadsThroughTheTunnelIncludingNames(t *testing.T) {
	s, tun, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Proxy-Authorization") != "" {
			t.Error("the proxy password reached the provider")
		}
		b, _ := io.ReadAll(r.Body)
		fmt.Fprintf(w, "%s %s %s %s", r.Method, r.Host, r.UserAgent(), b)
	}))
	req, _ := http.NewRequest("POST", "http://provider.test/x", strings.NewReader("body"))
	req.Header.Set("User-Agent", "VLC")
	res, err := client(p, token).Do(req)
	if err != nil {
		t.Fatal(err)
	}
	b, _ := io.ReadAll(res.Body)
	if string(b) != "POST provider.test VLC body" {
		t.Fatalf("got %q", b)
	}
	if s.Lookups.Load() == 0 {
		t.Fatal("the name was not looked up inside the tunnel")
	}
	if !tun.Connected() {
		t.Fatal("should report connected")
	}
}

func TestConnect(t *testing.T) {
	_, _, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "hi") }))
	c, err := net.Dial("tcp", p.l.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	fmt.Fprintf(c, "CONNECT provider.test:80 HTTP/1.1\r\nHost: provider.test:80\r\nProxy-Authorization: %s\r\n\r\nGET / HTTP/1.1\r\nHost: provider.test\r\nConnection: close\r\n\r\n", p.auth)
	b, _ := io.ReadAll(c)
	if !strings.HasPrefix(string(b), "HTTP/1.1 200 Connection established\r\n\r\nHTTP/1.1 200 OK") || !strings.HasSuffix(string(b), "hi") {
		t.Fatalf("got %q", b)
	}
}

func TestOtherAppsAreRefused(t *testing.T) {
	s, _, p, _ := start(t, http.NotFoundHandler())
	res, err := client(p, "wrong").Get("http://provider.test/")
	if err != nil {
		t.Fatal(err)
	}
	if res.StatusCode != 407 || s.Streams.Load() != 0 {
		t.Fatalf("status %d, %d connections", res.StatusCode, s.Streams.Load())
	}
}

func TestNeverFallsBackToTheNormalConnection(t *testing.T) {
	_, tun, p, _ := start(t, http.NotFoundHandler())
	tun.Close()
	// A real public name: it must not be reached while the tunnel is closed.
	res, err := client(p, token).Get("http://example.com/")
	if err == nil && res.StatusCode != 502 {
		t.Fatalf("got %d with the VPN down", res.StatusCode)
	}
}

func TestClosingThePlayerFreesTheProviderConnection(t *testing.T) {
	gone := make(chan bool, 1)
	_, _, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(make([]byte, 1000))
		w.(http.Flusher).Flush()
		<-r.Context().Done()
		gone <- true
	}))
	res, err := client(p, token).Get("http://provider.test/live")
	if err != nil {
		t.Fatal(err)
	}
	_, _ = io.ReadFull(res.Body, make([]byte, 1000))
	res.Body.Close()
	select {
	case <-gone:
	case <-time.After(5 * time.Second):
		t.Fatal("the provider still sees a viewer")
	}
}

func TestNoticesADeadServer(t *testing.T) {
	s, tun, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "hi") }))
	if _, err := client(p, token).Get("http://provider.test/"); err != nil || !tun.Connected() {
		t.Fatal("should be connected", err)
	}
	if s := tun.stats; s.Received == 0 || s.Sent == 0 || time.Since(time.Unix(s.Handshake, 0)) > time.Minute {
		t.Fatalf("no totals: %+v", s)
	}
	s.Close()
	go func() {
		for i := 0; i < 3; i++ {
			_, _ = client(p, token).Get("http://203.0.113.10/")
		}
	}()
	for from := time.Now(); tun.Connected(); time.Sleep(200 * time.Millisecond) {
		if time.Since(from) > 25*time.Second {
			t.Fatal("still says connected")
		}
	}
}

// Nothing is playing: silence is normal then.
func TestIdleStaysConnected(t *testing.T) {
	_, tun, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "hi") }))
	if _, err := client(p, token).Get("http://provider.test/"); err != nil {
		t.Fatal(err)
	}
	for from := time.Now(); time.Since(from) < 35*time.Second; time.Sleep(200 * time.Millisecond) {
		if !tun.Connected() {
			t.Fatalf("lost after %v without traffic", time.Since(from))
		}
	}
}

func TestBadFilesGiveAReason(t *testing.T) {
	_, err := Open(Config{PrivateKey: "nope"})
	if err == nil || !strings.Contains(err.Error(), "private key") {
		t.Fatal(err)
	}
}

func TestSpeed(t *testing.T) {
	const size = 60 << 20
	_, _, p, _ := start(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		buf := make([]byte, 1<<16)
		for n := 0; n < size; n += len(buf) {
			if _, err := w.Write(buf); err != nil {
				return
			}
		}
	}))
	from := time.Now()
	res, err := client(p, token).Get("http://provider.test/film")
	if err != nil {
		t.Fatal(err)
	}
	n, _ := io.Copy(io.Discard, res.Body)
	mbit := float64(n) * 8 / 1e6 / time.Since(from).Seconds()
	t.Logf("%.0f Mbit/s", mbit)
	if n != size || mbit < 50 {
		t.Fatalf("%d bytes at %.0f Mbit/s", n, mbit)
	}
}
