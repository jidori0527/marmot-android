// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package traffic

import (
	"net/netip"
	"path/filepath"
	"testing"
	"time"
)

func at(hour int) time.Time {
	return time.Date(2026, 12, 19, hour, 5, 0, 0, time.UTC)
}

func TestMeterCountsByHourRouteAndHost(t *testing.T) {
	m := New()
	m.SetNow(func() time.Time { return at(21) })
	m.Learn("chatgpt.com", []netip.Addr{netip.MustParseAddr("104.18.1.1")})
	m.Learn("chatgpt.com", []netip.Addr{netip.MustParseAddr("104.18.1.2")})
	m.Add("104.18.1.1", RouteProxy, 100, 900)
	m.Add("104.18.1.1", RouteProxy, 50, 0)
	m.Add("104.18.1.2", RouteProxy, 0, 100)
	m.Add("1.2.3.4", RouteDirect, 10, 20)

	s := m.Snapshot()
	if s.Day != "2026-12-19" {
		t.Fatalf("day = %q", s.Day)
	}
	if s.Up != 160 || s.Down != 1020 {
		t.Fatalf("totals up=%d down=%d", s.Up, s.Down)
	}
	if s.DirectUp != 10 || s.DirectDown != 20 {
		t.Fatalf("direct up=%d down=%d", s.DirectUp, s.DirectDown)
	}
	if len(s.Hours) != 24 || s.Hours[21].Up != 160 || s.Hours[21].Down != 1020 {
		t.Fatalf("hour 21 = %+v", s.Hours[21])
	}
	if s.Hours[20].Up+s.Hours[20].Down != 0 {
		t.Fatalf("hour 20 should be empty: %+v", s.Hours[20])
	}
	if len(s.Hosts) != 2 || s.Hosts[0].Host != "chatgpt.com" {
		t.Fatalf("hosts = %+v", s.Hosts)
	}
	if s.Hosts[0].Up != 150 || s.Hosts[0].Down != 1000 {
		t.Fatalf("chatgpt host = %+v", s.Hosts[0])
	}
	if s.Hosts[0].CN {
		t.Fatalf("chatgpt should not be CN: %+v", s.Hosts[0])
	}
	if len(s.Days) != 1 || s.Days[0].Day != "2026-12-19" {
		t.Fatalf("days = %+v", s.Days)
	}
}

func TestMeterChinaMark(t *testing.T) {
	m := New()
	m.SetNow(func() time.Time { return at(10) })
	cn := netip.MustParsePrefix("223.5.5.0/24")
	m.SetChina(func(a netip.Addr) bool { return cn.Contains(a) })
	m.Learn("dns.alidns.com", []netip.Addr{netip.MustParseAddr("223.5.5.5")})
	m.Add("223.5.5.5", RouteDirect, 1, 2)
	s := m.Snapshot()
	if len(s.Hosts) != 1 || !s.Hosts[0].CN {
		t.Fatalf("hosts = %+v", s.Hosts)
	}
}

func TestMeterRollsOverAndKeepsThirtyDays(t *testing.T) {
	now := at(23)
	m := New()
	m.SetNow(func() time.Time { return now })
	for i := 0; i < 35; i++ {
		m.Add("9.9.9.9", RouteProxy, 1, 1)
		now = now.AddDate(0, 0, 1)
	}
	m.Add("9.9.9.9", RouteProxy, 1, 1) // and once for the day now on
	s := m.Snapshot()
	if s.Day != now.Format(dayLayout) {
		t.Fatalf("day = %q", s.Day)
	}
	if len(s.Days) != 31 { // thirty kept + today
		t.Fatalf("days = %d: %+v", len(s.Days), s.Days)
	}
	first := time.Date(2026, 12, 19, 0, 0, 0, 0, time.UTC).AddDate(0, 0, 5).Format(dayLayout)
	if s.Days[0].Day != first || s.Days[30].Day != now.Format(dayLayout) {
		t.Fatalf("days range = %q .. %q", s.Days[0].Day, s.Days[30].Day)
	}
	if s.Up != 1 || s.Down != 1 {
		t.Fatalf("today should start fresh: up=%d down=%d", s.Up, s.Down)
	}
	var hist uint64
	for _, d := range s.Days[:30] {
		hist += d.Up
	}
	if hist != 30 {
		t.Fatalf("history up = %d", hist)
	}
	// The addresses of a new day start empty: yesterday's host is not today's.
	if got := s.Hosts[0].Up; got != 1 {
		t.Fatalf("today's host = %+v", s.Hosts[0])
	}
}

func TestMeterRangeAggregatesTheSpan(t *testing.T) {
	now := at(20)
	m := New()
	m.SetNow(func() time.Time { return now })
	m.Learn("chatgpt.com", []netip.Addr{netip.MustParseAddr("104.18.1.1")})
	m.Add("104.18.1.1", RouteProxy, 10, 100)
	m.Add("1.2.3.4", RouteDirect, 5, 50)
	now = now.AddDate(0, 0, 1)
	m.Add("104.18.1.1", RouteProxy, 20, 200)
	m.Add("1.2.3.4", RouteDirect, 1, 2)

	day := m.Range(1)
	if day.Up != 21 || day.Down != 202 {
		t.Fatalf("today = %d/%d", day.Up, day.Down)
	}
	if len(day.Hosts) != 2 {
		t.Fatalf("today's hosts = %+v", day.Hosts)
	}
	week := m.Range(7)
	if week.Up != 36 || week.Down != 352 {
		t.Fatalf("week = %d/%d", week.Up, week.Down)
	}
	if week.DirectUp != 6 || week.DirectDown != 52 {
		t.Fatalf("week direct = %d/%d", week.DirectUp, week.DirectDown)
	}
	if len(week.Hosts) != 2 || week.Hosts[0].Host != "chatgpt.com" || week.Hosts[0].Up != 30 || week.Hosts[0].Down != 300 {
		t.Fatalf("week hosts = %+v", week.Hosts)
	}
	if len(week.Days) != 2 || week.Days[0].Day != "2026-12-19" {
		t.Fatalf("week days = %+v", week.Days)
	}
	if week.Hours[20].Up != 36 || week.Hours[20].Down != 352 {
		t.Fatalf("week hours[20] = %+v", week.Hours[20])
	}
}

func TestMeterSaveLoad(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "traffic.json")
	m := New()
	m.SetNow(func() time.Time { return at(8) })
	m.Learn("example.com", []netip.Addr{netip.MustParseAddr("93.184.216.34")})
	m.Add("93.184.216.34", RouteProxy, 5, 7)
	if err := m.Save(p); err != nil {
		t.Fatal(err)
	}
	n := New()
	n.SetNow(func() time.Time { return at(9) })
	if err := n.Load(p); err != nil {
		t.Fatal(err)
	}
	s := n.Snapshot()
	if s.Up != 5 || s.Down != 7 {
		t.Fatalf("loaded totals up=%d down=%d", s.Up, s.Down)
	}
	if len(s.Hosts) != 1 || s.Hosts[0].Host != "example.com" {
		t.Fatalf("loaded hosts = %+v", s.Hosts)
	}
	if s.Hours[8].Up != 5 {
		t.Fatalf("loaded hour 8 = %+v", s.Hours[8])
	}
}
