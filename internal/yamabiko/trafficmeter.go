// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"net"
	"net/netip"

	"github.com/AFK-in-RL/tsubasa/netstack"
	"github.com/AFK-in-RL/yamabiko/internal/traffic"
)

// hostOnly gives the address part of "addr:port".
func hostOnly(addr string) string {
	if h, _, err := net.SplitHostPort(addr); err == nil {
		return h
	}
	return addr
}

// flowOfNet says the protocol name the ledger uses for a dial network name.
func flowOfNet(network, local, remote string) (proto, l, r string) {
	switch network {
	case "tcp", "tcp4", "tcp6":
		proto = "tcp"
	case "udp", "udp4", "udp6":
		proto = "udp"
	default:
		return "", "", ""
	}
	return proto, local, remote
}

// meterConn counts one connection's bytes as they move: what is read came
// down, what is written went up. When it was dialled for a flow (the
// application's own socket is known), the bytes also count towards that flow,
// and the first bytes written are read for a TLS server name.
type meterConn struct {
	net.Conn
	m     *traffic.Meter
	host  string
	route string

	proto  string
	local  string
	remote string

	sni  bool // read the first bytes for a TLS server name
	buf  []byte
	done bool
}

// firstBytes keeps the first bytes the application writes, up to the size a
// ClientHello takes, and reads a server name out of them when they hold one.
func (c *meterConn) firstBytes(p []byte) {
	if c.done || len(c.buf) >= 2048 {
		c.done = true
		return
	}
	if room := 2048 - len(c.buf); len(p) > room {
		c.buf = append(c.buf, p[:room]...)
	} else {
		c.buf = append(c.buf, p...)
	}
	name, ok := clientHelloSNI(c.buf)
	switch {
	case name != "":
		c.m.LearnSNI(c.host, name)
		c.done, c.buf = true, nil
	case ok:
		c.done, c.buf = true, nil
	}
}

func (c *meterConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if n > 0 {
		c.m.Add(c.host, c.route, 0, uint64(n))
		if c.proto != "" {
			c.m.AddFlow(c.proto, c.local, c.remote, c.route, 0, uint64(n))
		}
	}
	return n, err
}

func (c *meterConn) Write(p []byte) (int, error) {
	n, err := c.Conn.Write(p)
	if n > 0 {
		c.m.Add(c.host, c.route, uint64(n), 0)
		if c.proto != "" {
			c.m.AddFlow(c.proto, c.local, c.remote, c.route, uint64(n), 0)
		}
		if c.sni {
			c.firstBytes(p[:n])
		}
	}
	return n, err
}

// meterDialer opens the connections that go outside the tunnel (the direct
// engine's, or the streams) and counts them as they move. The application's
// own socket is read from the context, where the stack that dials puts it
// (netstack.Source): it is the flow's local address in the ledger.
type meterDialer struct {
	dialer netstack.Dialer
	m      *traffic.Meter
	route  string // traffic.RouteDirect or traffic.RouteProxy; empty: direct
}

func (d *meterDialer) DialContext(ctx context.Context, network, addr string) (net.Conn, error) {
	c, err := d.dialer.DialContext(ctx, network, addr)
	if err != nil {
		return nil, err
	}
	local := ""
	if s := netstack.Source(ctx); s.IsValid() {
		local = s.String()
	}
	proto, l, r := flowOfNet(network, local, addr)
	route := d.route
	if route == "" {
		route = traffic.RouteDirect
	}
	return &meterConn{Conn: c, m: d.m, host: hostOnly(addr), route: route, proto: proto, local: l, remote: r, sni: true}, nil
}

// ipv4Ends reads an IPv4 packet's source and destination addresses.
func ipv4Ends(pkt []byte) (src, dst string, ok bool) {
	if len(pkt) < 20 || pkt[0]>>4 != 4 {
		return "", "", false
	}
	src = netip.AddrFrom4([4]byte{pkt[12], pkt[13], pkt[14], pkt[15]}).String()
	dst = netip.AddrFrom4([4]byte{pkt[16], pkt[17], pkt[18], pkt[19]}).String()
	return src, dst, true
}
