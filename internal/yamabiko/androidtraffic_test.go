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

// The adapter of the system's (RunTunnel) must still feed the control
// plane's /traffic and /speed: the phone's traffic page reads the ledger
// there, and its speed test asks the core to download.
func TestRunTunnelServesTrafficLedger(t *testing.T) {
	const password = "a ledger test key, not used anywhere else"
	t.Setenv("TSUBASA_PASSWORD", "")
	page := strings.Repeat("the page behind the exit. ", 200)
	siteLn, siteAt := listenSite(t)
	site := &httptest.Server{Listener: siteLn, Config: &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, page)
	})}}
	site.Start()
	defer site.Close()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	srvConn, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer srvConn.Close()
	sink, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer sink.Close()
	srv := relay.NewServer(srvConn, sink.LocalAddr().(*net.UDPAddr), relay.Config{
		PSK: pskFor(password), Win: sizing.Window{}, MaxWire: 1452, Policy: sizing.Auto, Streams: true,
		Dial: toSite,
	})
	go srv.Run(ctx)
	exit := srvConn.LocalAddr().String()

	r := startTunnel(t, password, exit, `
[streams]
tcp = true

[route]
china-direct = false

[traffic]
lookup = false
`)
	// Start the page as the phone would.
	mustFetch := func() {
		dctx, dcancel := context.WithTimeout(ctx, 10*time.Second)
		defer dcancel()
		c, err := r.phone.apps.DialContext(dctx, "tcp", siteAt)
		if err != nil {
			t.Fatalf("a connection from the phone to %s: %v", siteAt, err)
		}
		defer c.Close()
		if _, err := fmt.Fprintf(c, "GET / HTTP/1.0\r\nHost: %s\r\n\r\n", siteAt); err != nil {
			t.Fatal(err)
		}
		buf := make([]byte, 1024)
		if _, err := c.Read(buf); err != nil {
			t.Fatalf("the page from %s: %v", siteAt, err)
		}
	}
	mustFetch()

	code, body := r.tunnel.Control("GET", "/traffic?days=1", nil)
	if code != 200 {
		t.Fatalf("GET /traffic: %d %s", code, body)
	}
	var snap struct {
		Day   string `json:"day"`
		Down  uint64 `json:"down"`
		Hosts []struct {
			Host string `json:"host"`
			Down uint64 `json:"down"`
		} `json:"hosts"`
	}
	if err := json.Unmarshal(body, &snap); err != nil {
		t.Fatalf("GET /traffic: %v: %s", err, body)
	}
	if snap.Down == 0 {
		t.Fatalf("GET /traffic: no down bytes: %s", body)
	}
	found := false
	for _, h := range snap.Hosts {
		if h.Host == "192.0.2.80" && h.Down > 0 {
			found = true
		}
	}
	if !found {
		t.Fatalf("GET /traffic: the exit's host is not in the ledger: %s", body)
	}

	// The phone's speed test asks the core to download through the tunnel.
	code, body = r.tunnel.Control("GET", "/speed?url=http://"+siteAt+"/&bytes=1024", nil)
	if code != 200 {
		t.Fatalf("GET /speed: %d %s", code, body)
	}
	var sp struct {
		OK    bool    `json:"ok"`
		Mbps  float64 `json:"mbps"`
		Bytes int     `json:"bytes"`
	}
	if err := json.Unmarshal(body, &sp); err != nil || !sp.OK || sp.Bytes <= 0 {
		t.Fatalf("GET /speed: %v: %s", err, body)
	}
}
