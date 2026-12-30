// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package traffic

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"testing"
	"time"
)

func TestMeterAttributesFlowsToApps(t *testing.T) {
	m := New()
	now := at(21)
	m.SetNow(func() time.Time { return now })
	const local, remote = "10.9.0.2:40000", "91.108.56.117:443"

	m.AddFlow("tcp", local, remote, RouteProxy, 10, 20)
	p := m.Pending(10)
	if len(p) != 1 || p[0].Proto != "tcp" || p[0].Local != local || p[0].Remote != remote {
		t.Fatalf("pending = %+v", p)
	}
	// The same flow is not asked about again at once.
	if got := m.Pending(10); len(got) != 0 {
		t.Fatalf("pending again too soon: %+v", got)
	}
	now = now.Add(flowAskFor + time.Second)
	if got := m.Pending(10); len(got) != 1 {
		t.Fatalf("pending after the ask window = %+v", got)
	}

	m.Resolve("tcp", local, remote, "Telegram")
	m.AddFlow("tcp", local, remote, RouteProxy, 5, 0)
	m.Add("91.108.56.117", RouteProxy, 15, 20)

	s := m.Snapshot()
	if len(s.Apps) != 1 || s.Apps[0].App != "Telegram" {
		t.Fatalf("apps = %+v", s.Apps)
	}
	if s.Apps[0].Up != 15 || s.Apps[0].Down != 20 {
		t.Fatalf("app bytes = %+v", s.Apps[0])
	}
	if got := m.Pending(10); len(got) != 0 {
		t.Fatalf("answered flow asked again: %+v", got)
	}
	// The host ledger still holds the same bytes under the address.
	if len(s.Hosts) != 1 || s.Hosts[0].Up != 15 || s.Hosts[0].Down != 20 {
		t.Fatalf("hosts = %+v", s.Hosts)
	}
}

func TestMeterFlowsListLiveOnes(t *testing.T) {
	now := at(21)
	m := New()
	m.SetNow(func() time.Time { return now })
	m.AddFlow("tcp", "10.9.0.2:40000", "91.108.56.117:443", RouteProxy, 10, 20)
	m.Resolve("tcp", "10.9.0.2:40000", "91.108.56.117:443", "Telegram")
	m.Learn("telegram.org", []netip.Addr{netip.MustParseAddr("91.108.56.117")})

	fl := m.Flows()
	if len(fl) != 1 {
		t.Fatalf("flows = %+v", fl)
	}
	f := fl[0]
	if f.Proto != "tcp" || f.Local != "10.9.0.2:40000" || f.Remote != "91.108.56.117:443" {
		t.Fatalf("flow = %+v", f)
	}
	if f.App != "Telegram" || f.Host != "telegram.org" || f.Route != RouteProxy || f.Up != 10 || f.Down != 20 {
		t.Fatalf("flow = %+v", f)
	}
	// A flow that carried nothing for flowLive is no longer a live connection.
	now = now.Add(flowLive + time.Second)
	if got := m.Flows(); len(got) != 0 {
		t.Fatalf("stale flow listed: %+v", got)
	}
}

func TestMeterResolveUnknownStopsAsking(t *testing.T) {
	m := New()
	m.SetNow(func() time.Time { return at(21) })
	m.AddFlow("udp", "10.9.0.2:5555", "1.1.1.1:443", RouteDirect, 1, 1)
	m.Resolve("udp", "10.9.0.2:5555", "1.1.1.1:443", "")
	if got := m.Pending(10); len(got) != 0 {
		t.Fatalf("pending after unknown = %+v", got)
	}
	if s := m.Snapshot(); len(s.Apps) != 0 {
		t.Fatalf("apps = %+v", s.Apps)
	}
}

func TestMeterAppBytesResetAtTheNewDay(t *testing.T) {
	now := at(23)
	m := New()
	m.SetNow(func() time.Time { return now })
	m.AddFlow("tcp", "10.9.0.2:1", "9.9.9.9:443", RouteProxy, 1, 1)
	m.Resolve("tcp", "10.9.0.2:1", "9.9.9.9:443", "Demo")
	now = now.AddDate(0, 0, 1)
	if s := m.Snapshot(); len(s.Apps) != 0 {
		t.Fatalf("apps of the new day = %+v", s.Apps)
	}
}

func TestMeterLabelsAddresses(t *testing.T) {
	m := New()
	m.SetNow(func() time.Time { return at(21) })
	m.Add("91.108.56.117", RouteProxy, 1, 1)
	m.SetLabel("91.108.56.117", "Telegram Messenger Network · AS62014")
	s := m.Snapshot()
	if len(s.Hosts) != 1 || s.Hosts[0].Label != "Telegram Messenger Network · AS62014" {
		t.Fatalf("hosts = %+v", s.Hosts)
	}
	// A named host keeps its name and takes no label line.
	m.Learn("chatgpt.com", []netip.Addr{netip.MustParseAddr("104.18.1.1")})
	m.Add("104.18.1.1", RouteProxy, 1, 1)
	m.SetLabel("104.18.1.1", "Cloudflare · AS13335")
	s = m.Snapshot()
	for _, h := range s.Hosts {
		if h.Host == "chatgpt.com" && h.Label != "" {
			t.Fatalf("named host got a label: %+v", h)
		}
	}
}

func TestMeterUnlabeledAddressesOnce(t *testing.T) {
	m := New()
	m.SetNow(func() time.Time { return at(21) })
	m.Add("91.108.56.117", RouteProxy, 1, 1)
	m.Add("104.18.1.1", RouteProxy, 1, 1)
	m.Learn("chatgpt.com", []netip.Addr{netip.MustParseAddr("104.18.1.1")})
	m.Add("192.168.1.5", RouteProxy, 1, 1)

	ips := m.Unlabeled(10)
	if len(ips) != 1 || ips[0] != "91.108.56.117" {
		t.Fatalf("unlabeled = %v", ips)
	}
	if got := m.Unlabeled(10); len(got) != 0 {
		t.Fatalf("asked again: %v", got)
	}
	m.Add("8.8.8.8", RouteProxy, 1, 1)
	if got := m.Unlabeled(10); len(got) != 1 || got[0] != "8.8.8.8" {
		t.Fatalf("new address = %v", got)
	}
}

func TestLookupLabelsFromBatch(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var in []string
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			http.Error(w, "bad", 400)
			return
		}
		var out []map[string]string
		for _, ip := range in {
			switch ip {
			case "91.108.56.117":
				out = append(out, map[string]string{"status": "success", "query": ip, "isp": "Telegram Messenger Network", "as": "AS62014 Telegram Messenger Inc"})
			case "8.8.8.8":
				out = append(out, map[string]string{"status": "success", "query": ip, "org": "Google Public DNS", "as": "AS15169 Google LLC"})
			default:
				out = append(out, map[string]string{"status": "fail", "query": ip})
			}
		}
		_ = json.NewEncoder(w).Encode(out)
	}))
	defer srv.Close()
	old := lookupURL
	lookupURL = srv.URL
	defer func() { lookupURL = old }()

	got := Lookup(context.Background(), srv.Client(), []string{"91.108.56.117", "8.8.8.8", "10.0.0.1"})
	if got["91.108.56.117"] != "Telegram Messenger Network · AS62014" {
		t.Fatalf("telegram label = %q", got["91.108.56.117"])
	}
	if got["8.8.8.8"] != "Google Public DNS · AS15169" {
		t.Fatalf("google label = %q", got["8.8.8.8"])
	}
	if _, ok := got["10.0.0.1"]; ok {
		t.Fatalf("failed address labelled: %v", got)
	}
}

func TestPacketFlowReadsTheAppSide(t *testing.T) {
	pkt := make([]byte, 28)
	pkt[0] = 0x45
	pkt[9] = 17 // UDP
	pkt[12], pkt[13], pkt[14], pkt[15] = 10, 9, 0, 2
	pkt[16], pkt[17], pkt[18], pkt[19] = 1, 1, 1, 1
	pkt[20], pkt[21] = 0x9c, 0x40 // 40000
	pkt[22], pkt[23] = 0x01, 0xbb // 443
	proto, local, remote, ok := PacketFlow(pkt, false)
	if !ok || proto != "udp" || local != "10.9.0.2:40000" || remote != "1.1.1.1:443" {
		t.Fatalf("outbound = %q %q %q %v", proto, local, remote, ok)
	}
	proto, local, remote, ok = PacketFlow(pkt, true)
	if !ok || local != "1.1.1.1:443" || remote != "10.9.0.2:40000" {
		t.Fatalf("inbound = %q %q %q %v", proto, local, remote, ok)
	}
	if _, _, _, ok := PacketFlow(pkt[:16], false); ok {
		t.Fatal("short packet accepted")
	}
	pkt[9] = 1 // ICMP
	if _, _, _, ok := PacketFlow(pkt, false); ok {
		t.Fatal("ICMP accepted")
	}
}
