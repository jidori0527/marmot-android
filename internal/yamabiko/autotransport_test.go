// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/sizing"
)

// A window with datagrams sent and none back counts; one that hears back
// resets the count; a quiet window (nothing sent) leaves it as it was.
func TestAutoStuck(t *testing.T) {
	stuck := 0
	for i := 0; i < autoSwitchAfter; i++ {
		stuck = autoStuck(stuck, uint64(i+1)*autoMinSend, uint64(i)*autoMinSend, 0, 0)
	}
	if stuck != autoSwitchAfter {
		t.Fatalf("after %d silent windows stuck = %d, want %d", autoSwitchAfter, stuck, autoSwitchAfter)
	}
	// A window with too little sent says nothing: the count stays.
	if n := autoStuck(stuck, 100, 99, 0, 0); n != stuck {
		t.Fatalf("a near-quiet window changed the count: %d -> %d", stuck, n)
	}
	// An answer from the path clears it.
	if n := autoStuck(stuck, 1000, 0, 1, 0); n != 0 {
		t.Fatalf("an answered window left the count at %d", n)
	}
	// A window with nothing sent at all leaves the count alone.
	if n := autoStuck(2, 50, 50, 7, 7); n != 2 {
		t.Fatalf("a quiet window changed the count: 2 -> %d", n)
	}
}

// waitUntil waits for ok within d: for the slow turns of transport = auto.
func waitUntil(t *testing.T, what string, d time.Duration, ok func() bool) {
	t.Helper()
	for end := time.Now().Add(d); time.Now().Before(end); time.Sleep(50 * time.Millisecond) {
		if ok() {
			return
		}
	}
	t.Fatalf("%s did not happen in %v", what, d)
}

// transport = auto, end to end: UDP first; an exit that stops answering UDP
// after the handshake is left for the TCP/TLS stream; when UDP answers again
// the probe takes the tunnel back to it — pages pass at each step.
func TestAutoTransportFallsBackAndComesBack(t *testing.T) {
	defer func(tick time.Duration, after int, minSend uint64, probe time.Duration) {
		autoTick, autoSwitchAfter, autoMinSend, autoProbeEvery = tick, after, minSend, probe
	}(autoTick, autoSwitchAfter, autoMinSend, autoProbeEvery)
	autoTick, autoSwitchAfter, autoMinSend, autoProbeEvery = 250*time.Millisecond, 3, 2, 2*time.Second

	const password = "a test password, not used anywhere else"
	t.Setenv("TSUBASA_PASSWORD", "")
	page := strings.Repeat("the page behind the exit. ", 200)
	own := ownAddress(t)
	siteLn, err := net.Listen("tcp", net.JoinHostPort(own, "0"))
	if err != nil {
		t.Fatal(err)
	}
	site := &httptest.Server{Listener: siteLn, Config: &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, page)
	})}}
	site.Start()
	defer site.Close()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	sink, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer sink.Close()
	sinkAddr := sink.LocalAddr().(*net.UDPAddr)
	cfg := relay.Config{PSK: pskFor(password), Win: sizing.Window{}, MaxWire: 1452, Policy: sizing.Auto, Streams: true}

	udpConn, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	port := udpConn.LocalAddr().(*net.UDPAddr).Port
	go relay.NewServer(udpConn, sinkAddr, cfg).Run(ctx)

	ln, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", port))
	if err != nil {
		t.Fatal(err)
	}
	go relay.NewStreamServer(ln, sinkAddr, cfg).Run(ctx)

	r := startTunnel(t, password, udpConn.LocalAddr().String(), "transport = \"auto\"\n\n[route]\nchina-direct = false\ndirect = [\"203.0.113.0/24\"]\n\n[names]\nauto = false\n")
	transportOf := func() string {
		_, body := r.tunnel.Control("GET", "/status", nil)
		var st struct {
			Transport string `json:"transport"`
		}
		_ = json.Unmarshal(body, &st)
		return st.Transport
	}
	if got := r.phone.fetch(t, siteLn.Addr().String()); got != page {
		t.Fatalf("the page through the tunnel over UDP: %d bytes, want %d", len(got), len(page))
	}
	if got := transportOf(); got != "udp" {
		t.Fatalf("a fresh tunnel is on %q, want udp", got)
	}

	// The exit stops answering UDP; the phone keeps trying to use it.
	udpConn.Close()
	stopTraffic := make(chan struct{})
	defer close(stopTraffic)
	go func() {
		for {
			select {
			case <-stopTraffic:
				return
			case <-ctx.Done():
				return
			default:
			}
			c, err := r.phone.apps.DialContext(context.Background(), "udp", siteLn.Addr().String())
			if err == nil {
				_ = c.SetDeadline(time.Now().Add(500 * time.Millisecond))
				_, _ = c.Write([]byte(strings.Repeat("x", 1000)))
				c.Close()
			}
			time.Sleep(100 * time.Millisecond)
		}
	}()
	waitUntil(t, "the tunnel on the TCP/TLS stream", 30*time.Second, func() bool {
		return transportOf() == "tcp"
	})

	// UDP answers again: a probe finds it and the tunnel goes back.
	udpBack, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
	if err != nil {
		t.Skipf("the UDP port could not be taken again: %v", err)
	}
	defer udpBack.Close()
	go relay.NewServer(udpBack, sinkAddr, cfg).Run(ctx)
	waitUntil(t, "the tunnel back on UDP", 40*time.Second, func() bool {
		return transportOf() == "udp"
	})
	if got := r.phone.fetch(t, siteLn.Addr().String()); got != page {
		t.Fatalf("the page through the tunnel, back on UDP: %d bytes, want %d", len(got), len(page))
	}
}
