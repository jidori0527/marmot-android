// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package chnroute

import (
	"net/netip"
	"testing"
)

func TestCIDRsValidAndSane(t *testing.T) {
	cs := CIDRs()
	if len(cs) < 4000 {
		t.Fatalf("only %d CN CIDRs embedded (data missing/stale?)", len(cs))
	}
	nets := make([]netip.Prefix, 0, len(cs))
	for _, c := range cs {
		p, err := netip.ParsePrefix(c)
		if err != nil {
			t.Fatalf("invalid CIDR %q: %v", c, err)
		}
		if !p.Addr().Is4() {
			t.Fatalf("non-IPv4 CIDR %q", c)
		}
		nets = append(nets, p)
	}
	covered := func(s string) bool {
		a := netip.MustParseAddr(s)
		for _, p := range nets {
			if p.Contains(a) {
				return true
			}
		}
		return false
	}
	// The first embedded block (1.1.8.0/24) must be covered.
	if !covered("1.1.8.1") {
		t.Error("expected 1.1.8.1 to be in the China set")
	}
	// A non-China address (Google DNS, ARIN/US) must not be.
	if covered("8.8.8.8") {
		t.Error("8.8.8.8 (US) should not be in the China set")
	}
}
