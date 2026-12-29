// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Rule-mode split: destinations in the embedded mainland-China list leave the
// phone on its own network, everything else goes through the core's SOCKS5
// proxy and the tunnel. The application is kept out of the VPN
// (addDisallowedApplication), so a direct dial from here is the phone's
// ordinary network path.

package mobile

import (
	"context"
	"encoding/binary"
	"net"
	"net/netip"
	"sort"
	"sync"
)

// splitDialer is the netstack dialer for rule mode.
type splitDialer struct {
	socks  socks5Dialer
	direct net.Dialer
	china  *ipSet
}

func (d *splitDialer) DialContext(ctx context.Context, network, target string) (net.Conn, error) {
	if ip, ok := targetIPv4(target); ok && d.china.has(ip) {
		return d.direct.DialContext(ctx, network, target)
	}
	return d.socks.DialContext(ctx, network, target)
}

// targetIPv4 is the address part of a host:port target, IPv4 only.
func targetIPv4(target string) (netip.Addr, bool) {
	host, _, err := net.SplitHostPort(target)
	if err != nil {
		return netip.Addr{}, false
	}
	ip, err := netip.ParseAddr(host)
	if err != nil || !ip.Is4() {
		return netip.Addr{}, false
	}
	return ip, true
}

// ipSet is a sorted, merged set of IPv4 ranges (inclusive).
type ipSet struct{ ranges [][2]uint32 }

var (
	chinaMu  sync.RWMutex
	chinaSet *ipSet
)

// chinaIPs is the rule book parsed, built on first use and rebuilt after a
// refresh (resetChina).
func chinaIPs() *ipSet {
	chinaMu.RLock()
	s := chinaSet
	chinaMu.RUnlock()
	if s != nil {
		return s
	}
	chinaMu.Lock()
	defer chinaMu.Unlock()
	if chinaSet == nil {
		book.Lock()
		list := book.cidrs
		book.Unlock()
		chinaSet = newIPSet(list)
	}
	return chinaSet
}

// resetChina drops the parsed set so the next lookup uses the current book.
func resetChina() {
	chinaMu.Lock()
	chinaSet = nil
	chinaMu.Unlock()
}

func newIPSet(cidrs []string) *ipSet {
	rs := make([][2]uint32, 0, len(cidrs))
	for _, c := range cidrs {
		p, err := netip.ParsePrefix(c)
		if err != nil || !p.Addr().Is4() {
			continue
		}
		a := p.Masked().Addr().As4()
		start := binary.BigEndian.Uint32(a[:])
		var host uint32
		if b := p.Bits(); b < 32 {
			host = uint32(1)<<(32-uint(b)) - 1
		}
		rs = append(rs, [2]uint32{start, start | host})
	}
	sort.Slice(rs, func(i, j int) bool { return rs[i][0] < rs[j][0] })
	out := rs[:0]
	for _, r := range rs {
		if n := len(out); n > 0 && r[0] <= out[n-1][1] {
			if r[1] > out[n-1][1] {
				out[n-1][1] = r[1]
			}
			continue
		}
		out = append(out, r)
	}
	return &ipSet{ranges: out}
}

// has reports whether ip is in the set.
func (s *ipSet) has(ip netip.Addr) bool {
	if s == nil || !ip.Is4() {
		return false
	}
	b := ip.As4()
	v := binary.BigEndian.Uint32(b[:])
	i := sort.Search(len(s.ranges), func(i int) bool { return s.ranges[i][0] > v })
	if i == 0 {
		return false
	}
	return s.ranges[i-1][1] >= v
}
