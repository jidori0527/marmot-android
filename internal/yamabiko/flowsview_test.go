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

// The adapter of the system's (RunTunnel) must still feed the control
// plane's /flows: the phone's connections page reads its live flows from there.
func TestRunTunnelServesFlows(t *testing.T) {
	const password = "a test password, not used anywhere else"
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
		PSK: pskFor(password), Win: sizing.Window{}, MaxWire: 1452, Policy: sizing.Auto, Streams: true, Dial: toSite,
	})
	go srv.Run(ctx)
	exit := srvConn.LocalAddr().String()

	r := startTunnel(t, password, exit, `
[route]
china-direct = false

[names]
auto = false
`)
	// Keep the connection open: a closed TCP flow is no longer "under way".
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
	code, body := r.tunnel.Control("GET", "/flows", nil)
	if code != 200 {
		t.Fatalf("GET /flows: %d %s", code, body)
	}
	var out struct {
		Flows []struct {
			Proto string `json:"proto"`
			Addr  string `json:"addr"`
			Name  string `json:"name"`
			Exit  string `json:"exit"`
			Up    uint64 `json:"up"`
			Down  uint64 `json:"down"`
		} `json:"flows"`
		AtMS int64 `json:"at_ms"`
	}
	if err := json.Unmarshal(body, &out); err != nil {
		t.Fatalf("GET /flows: %v: %s", err, body)
	}
	if out.AtMS == 0 || len(out.Flows) == 0 {
		t.Fatalf("GET /flows: no live flows: %s", body)
	}
	found := false
	for _, f := range out.Flows {
		if f.Proto == "tcp" && f.Down > 0 && (f.Addr != "" || f.Name != "") {
			found = true
			break
		}
	}
	if !found {
		t.Fatalf("GET /flows: no counted TCP flow with a destination: %s", body)
	}
	if err := r.stop(); err != nil {
		t.Fatalf("told to stop, the tunnel returned %v", err)
	}
}
