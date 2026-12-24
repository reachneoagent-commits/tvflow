package main

import (
	"bufio"
	"context"
	"crypto/subtle"
	"encoding/base64"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

type Proxy struct {
	t    *Tunnel
	auth string
	l    net.Listener
}

// Serve offers the tunnel on 127.0.0.1 to callers that know the token.
func Serve(t *Tunnel, port int, token string) (*Proxy, error) {
	if token == "" {
		return nil, fmt.Errorf("The VPN could not start: no token.")
	}
	l, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", port))
	if err != nil && port != 0 {
		l, err = net.Listen("tcp4", "127.0.0.1:0")
	}
	if err != nil {
		return nil, fmt.Errorf("The VPN could not start: %v", err)
	}
	p := &Proxy{t, "Basic " + base64.StdEncoding.EncodeToString([]byte("tvflow:"+token)), l}
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go p.handle(c)
		}
	}()
	return p, nil
}

func (p *Proxy) Port() int { return p.l.Addr().(*net.TCPAddr).Port }

func reply(c net.Conn, status, extra string) {
	fmt.Fprintf(c, "HTTP/1.1 %s\r\n%sContent-Length: 0\r\nConnection: close\r\n\r\n", status, extra)
}

// handle serves one request per connection. Answers are passed on byte for byte: IPTV servers
// often send replies that a strict HTTP library would refuse.
func (p *Proxy) handle(c net.Conn) {
	defer c.Close()
	br := bufio.NewReader(c)
	_ = c.SetReadDeadline(time.Now().Add(30 * time.Second))
	req, err := http.ReadRequest(br)
	if err != nil {
		return
	}
	_ = c.SetReadDeadline(time.Time{})
	if subtle.ConstantTimeCompare([]byte(req.Header.Get("Proxy-Authorization")), []byte(p.auth)) != 1 {
		reply(c, "407 Proxy Authentication Required", "Proxy-Authenticate: Basic realm=\"tvflow\"\r\n")
		return
	}
	addr := req.Host
	if req.Method != http.MethodConnect {
		if req.URL.Scheme != "http" || req.URL.Host == "" {
			reply(c, "400 Bad Request", "")
			return
		}
		addr = req.URL.Host
	}
	if _, _, err := net.SplitHostPort(addr); err != nil {
		addr = net.JoinHostPort(strings.Trim(addr, "[]"), "80")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	up, err := p.t.Dial(ctx, addr)
	cancel()
	if err != nil {
		reply(c, "502 Bad Gateway", "")
		return
	}
	defer up.Close()
	if req.Method == http.MethodConnect {
		if _, err := io.WriteString(c, "HTTP/1.1 200 Connection established\r\n\r\n"); err != nil {
			return
		}
	} else {
		req.Header.Del("Proxy-Authorization")
		req.Header.Del("Proxy-Connection")
		if req.Header.Get("User-Agent") == "" {
			req.Header.Set("User-Agent", "") // do not add Go's own
		}
		req.Close = true
		if err := req.Write(up); err != nil {
			reply(c, "502 Bad Gateway", "")
			return
		}
	}
	// Whichever side ends first ends both, so a closed player frees its place at the provider.
	go func() {
		if req.Method != http.MethodConnect {
			_, _ = io.Copy(io.Discard, br)
			up.Close()
			return
		}
		_, _ = io.Copy(up, br)
		if h, ok := up.(interface{ CloseWrite() error }); ok && h.CloseWrite() == nil {
			_ = up.SetReadDeadline(time.Now().Add(10 * time.Second))
		} else {
			up.Close()
		}
	}()
	_, _ = io.Copy(c, up)
}
