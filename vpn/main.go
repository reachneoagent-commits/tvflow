// tvflow-vpn is TVflow's optional VPN. It opens a WireGuard tunnel in user space and offers it to
// TVflow, and only to TVflow, as a password-protected HTTP proxy on this device. Nothing outside
// TVflow is routed, so it needs no administrator rights and does not touch other VPNs.
//
// TVflow writes one line of JSON (see Config) to standard input and keeps it open; when it closes,
// this program ends. Events are written to standard output, one JSON object per line.
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"sync"
	"time"
)

type event struct {
	Event     string `json:"event"` // ready | status | error
	Port      int    `json:"port,omitempty"`
	Connected bool   `json:"connected"`
	Message   string `json:"message,omitempty"`
}

var outLock sync.Mutex

func emit(e event) {
	outLock.Lock()
	defer outLock.Unlock()
	b, _ := json.Marshal(e)
	fmt.Println(string(b))
}

func main() {
	in := bufio.NewReader(os.Stdin)
	line, err := in.ReadBytes('\n')
	if err != nil && len(line) == 0 {
		os.Exit(2)
	}
	var c Config
	if err := json.Unmarshal(line, &c); err != nil {
		emit(event{Event: "error", Message: "The VPN settings could not be read."})
		os.Exit(2)
	}
	t, err := Open(c)
	if err != nil {
		emit(event{Event: "error", Message: err.Error()})
		os.Exit(1)
	}
	p, err := Serve(t, c.Port, c.Token)
	if err != nil {
		emit(event{Event: "error", Message: err.Error()})
		os.Exit(1)
	}
	emit(event{Event: "ready", Port: p.Port()})
	go func() {
		was := false
		for first := true; ; first = false {
			now := t.Connected()
			if first || now != was {
				emit(event{Event: "status", Connected: now})
				was = now
			}
			time.Sleep(500 * time.Millisecond)
		}
	}()
	_, _ = io.Copy(io.Discard, in)
	t.Close()
}
