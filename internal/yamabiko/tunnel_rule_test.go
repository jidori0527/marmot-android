package yamabiko

import (
	"context"
	"encoding/json"
	"net"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/sizing"
)

// directCounts is what the tunnel's own outbound stack has dialled so far:
// tcp connections that were opened, and dials that failed.
func (r *tunnelRun) directCounts(t *testing.T) (int, int) {
	t.Helper()
	code, body := r.tunnel.Control("GET", "/status", nil)
	var st struct {
		Direct struct {
			TCP      int `json:"tcp"`
			DialFail int `json:"dial_fail"`
		} `json:"direct_engine"`
	}
	if err := json.Unmarshal(body, &st); code != 200 || err != nil {
		t.Fatalf("GET /status: %d %s (%v)", code, body, err)
	}
	return st.Direct.TCP, st.Direct.DialFail
}

// A mainland-China address in the tunnel's built-in list: with route.split =
// "client" (what the phone asks for) and china-direct = true, a connection to
// it is sent out from here, not through the exit. With china-direct = false
// (global mode) nothing is sent out from here.
func TestChinaDirectWithClientSplitSendsChinaOut(t *testing.T) {
	const password = "a test password, not used anywhere else"
	t.Setenv("TSUBASA_PASSWORD", "")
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
	})
	go srv.Run(ctx)
	exit := srvConn.LocalAddr().String()

	// Rule mode: a connection to 223.5.5.5 (chnroute) goes direct.
	r := startTunnel(t, password, exit, `
[route]
china-direct = true
split = "client"

[names]
auto = false
`)
	dctx, dcancel := context.WithTimeout(ctx, 20*time.Second)
	defer dcancel()
	go func() {
		if c, err := r.phone.apps.DialContext(dctx, "tcp", "223.5.5.5:443"); err == nil {
			c.Close()
		}
	}()
	deadline := time.Now().Add(20 * time.Second)
	for {
		tcp, fail := r.directCounts(t)
		if tcp+fail > 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("a mainland-China address was not sent out from here in rule mode")
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err := r.stop(); err != nil {
		t.Fatalf("told to stop, the tunnel returned %v", err)
	}

	// Global mode: the same address is not sent out from here.
	r = startTunnel(t, password, exit, `
[route]
china-direct = false
split = "client"

[names]
auto = false
`)
	gctx, gcancel := context.WithTimeout(ctx, 3*time.Second)
	defer gcancel()
	go func() {
		if c, err := r.phone.apps.DialContext(gctx, "tcp", "223.5.5.5:443"); err == nil {
			c.Close()
		}
	}()
	time.Sleep(1500 * time.Millisecond)
	if tcp, fail := r.directCounts(t); tcp+fail != 0 {
		t.Fatalf("in global mode %d direct connections and %d failed dials were opened; want none", tcp, fail)
	}
	if err := r.stop(); err != nil {
		t.Fatalf("told to stop, the tunnel returned %v", err)
	}
}
