// testserver runs the test WireGuard server for trying TVflow by hand:
//
//	go run ./cmd/testserver client.conf 51999 8080:127.0.0.1:8099
//
// It writes client.conf, listens on 51999 and offers http://provider.test:8080 inside the VPN.
package main

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/reachneoagent-commits/tvflow/vpn/testserver"
)

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func main() {
	if len(os.Args) < 4 {
		check(fmt.Errorf("usage: testserver <client.conf> <udp port> <port:host:port>..."))
	}
	port, err := strconv.Atoi(os.Args[2])
	check(err)
	s, err := testserver.Start(port)
	check(err)
	for _, f := range os.Args[3:] {
		p, to, _ := strings.Cut(f, ":")
		n, err := strconv.Atoi(p)
		check(err)
		check(s.Forward(n, to))
	}
	check(os.WriteFile(os.Args[1], []byte(s.ClientConfig()), 0o600))
	for {
		fmt.Printf("lookups=%d connections=%d\n", s.Lookups.Load(), s.Streams.Load())
		time.Sleep(5 * time.Second)
	}
}
