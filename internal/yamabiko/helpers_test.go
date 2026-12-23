// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/netip"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/yamabiko/internal/netstack"
)

// phone stands for a phone's system: what its applications send into the
// adapter comes out of ReadPacket, and what is written to the adapter goes to
// them. The applications are a userspace stack at the adapter's address.
type phone struct {
	out  chan []byte
	apps *netstack.Originator

	mu    sync.Mutex
	given [][]byte // every packet written to the adapter
}

func newPhone(t *testing.T, ctx context.Context) *phone {
	t.Helper()
	p := &phone{out: make(chan []byte, 256)}
	apps, err := netstack.NewOriginator(1380, netip.MustParseAddr("10.9.0.2"), netip.Addr{}, func(pkt []byte) error {
		select {
		case p.out <- append([]byte(nil), pkt...):
		default:
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	p.apps = apps
	go apps.Run(ctx)
	t.Cleanup(apps.Close)
	return p
}

func (p *phone) ReadPacket() ([]byte, error) {
	select {
	case b := <-p.out:
		return b, nil
	case <-time.After(50 * time.Millisecond):
		return nil, relay.ErrNoPacket
	}
}

func (p *phone) WritePacket(pkt []byte) error {
	p.mu.Lock()
	p.given = append(p.given, append([]byte(nil), pkt...))
	p.mu.Unlock()
	p.apps.Inject(pkt)
	return nil
}

func (p *phone) Close() error { return nil }

// got reports whether a packet matching ok was written to the adapter.
func (p *phone) got(ok func(pkt []byte) bool) bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	return slices.ContainsFunc(p.given, ok)
}

// fetch gets a page as an application on the phone would: a TCP connection
// from the adapter's address.
func (p *phone) fetch(t *testing.T, addr string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	c, err := p.apps.DialContext(ctx, "tcp", addr)
	if err != nil {
		t.Fatalf("a connection from the phone to %s: %v", addr, err)
	}
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(20 * time.Second))
	fmt.Fprintf(c, "GET / HTTP/1.0\r\nHost: %s\r\n\r\n", addr)
	b, err := io.ReadAll(c)
	if err != nil {
		t.Fatalf("the page from %s: %v", addr, err)
	}
	_, body, _ := strings.Cut(string(b), "\r\n\r\n")
	return body
}

// tunnelRun is a RunTunnel under way against a test exit.
type tunnelRun struct {
	phone    *phone
	settings TunnelSettings
	tunnel   *Tunnel
	stop     func() error // ends it, and returns what RunTunnel returned
}

// directTCP is how many TCP connections the tunnel has sent out from itself.
func (r *tunnelRun) directTCP(t *testing.T) int {
	t.Helper()
	code, body := r.tunnel.Control("GET", "/status", nil)
	var st struct {
		Active string `json:"active"`
		Direct struct {
			TCP int `json:"tcp"`
		} `json:"direct_engine"`
	}
	if err := json.Unmarshal(body, &st); code != 200 || err != nil || st.Active != "test" {
		t.Fatalf("GET /status: %d %s (%v)", code, body, err)
	}
	return st.Direct.TCP
}

func startTunnel(t *testing.T, password, exit, extra string) *tunnelRun {
	t.Helper()
	return startTunnelWith(t, fmt.Sprintf(`
exits = ["test=%s"]
password = %q
tun-addr = "10.9.0.2/24"
dns = ["198.51.100.53"]
window = "none"
calibrate = false
%s`, exit, password, extra))
}

// startTunnelWith is startTunnel with the whole configuration given.
func startTunnelWith(t *testing.T, config string) *tunnelRun {
	t.Helper()
	return startTunnelIn(t, config, TunnelOptions{})
}

// startTunnelIn is startTunnelWith, with the options a caller gives.
func startTunnelIn(t *testing.T, config string, opt TunnelOptions) *tunnelRun {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	ph := newPhone(t, ctx)
	type up struct {
		s TunnelSettings
		t *Tunnel
	}
	ready := make(chan up, 1)
	done := make(chan error, 1)
	go func() {
		done <- RunTunnel(ctx, []byte(config), ph, opt, func(s TunnelSettings, tn *Tunnel) { ready <- up{s, tn} })
	}()
	select {
	case u := <-ready:
		return &tunnelRun{phone: ph, settings: u.s, tunnel: u.t, stop: func() error {
			cancel()
			select {
			case err := <-done:
				return err
			case <-time.After(10 * time.Second):
				return fmt.Errorf("told to stop, the tunnel had not returned after 10 s")
			}
		}}
	case err := <-done:
		t.Fatalf("the tunnel did not start: %v", err)
	case <-time.After(20 * time.Second):
		t.Fatal("the tunnel was not up after 20 s")
	}
	return nil
}

// behind is where the tests say their site is: an address no host has. The
// site listens on this host's loopback, since a listener on another of this
// host's addresses has Windows ask about every new test binary. An exit opens
// nothing to its own loopback, so the tests' exits dial with toSite, and so
// does what a tunnel sends out from here.
const behind = "192.0.2.80"

// listenSite is the site's listener, and where the tests are to ask for it.
func listenSite(t *testing.T) (ln net.Listener, at string) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	was := outsideDialer
	outsideDialer = dialFunc(toSite)
	t.Cleanup(func() { outsideDialer = was })
	_, port, _ := net.SplitHostPort(ln.Addr().String())
	return ln, net.JoinHostPort(behind, port)
}

// toSite opens what is asked for at behind on this host's loopback, and
// anything else as asked.
func toSite(ctx context.Context, network, addr string) (net.Conn, error) {
	if host, port, _ := net.SplitHostPort(addr); host == behind {
		addr = net.JoinHostPort("127.0.0.1", port)
	}
	return (&net.Dialer{Timeout: 15 * time.Second}).DialContext(ctx, network, addr)
}

// ownAddress is an address of this host that is not its loopback; a host with
// none cannot run the test, and says so.
func ownAddress(t *testing.T) string {
	t.Helper()
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		t.Fatal(err)
	}
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok {
			if ip := n.IP.To4(); ip != nil && !ip.IsLoopback() && !ip.IsLinkLocalUnicast() && !ip.IsUnspecified() {
				return ip.String()
			}
		}
	}
	t.Skip("this host has no IPv4 address besides its loopback, and the exit opens no connection to that")
	return ""
}
