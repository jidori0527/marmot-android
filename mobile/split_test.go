package mobile

import (
	"context"
	"io"
	"net/netip"
	"testing"
	"time"
)

func TestIPSet(t *testing.T) {
	s := newIPSet([]string{"1.0.1.0/24", "1.0.1.128/25", "100.64.0.0/10", "bad", "2001:db8::/32"})
	cases := map[string]bool{
		"1.0.1.0":         true,
		"1.0.1.255":       true,
		"1.0.2.0":         false,
		"100.64.0.1":      true,
		"100.127.255.255": true,
		"100.128.0.1":     false,
		"8.8.8.8":         false,
	}
	for ip, want := range cases {
		if got := s.has(mustAddr(t, ip)); got != want {
			t.Errorf("has(%s) = %v, want %v", ip, got, want)
		}
	}
}

func TestSplitDialerChinaDirect(t *testing.T) {
	echoAddr, stopEcho := startTCPEcho(t)
	defer stopEcho()

	// 127.0.0.0/8 in the set: the flow leaves directly and the socks proxy (at
	// a dead address) must not be used.
	c := &splitDialer{
		socks: socks5Dialer{addr: "127.0.0.1:1"},
		china: newIPSet([]string{"127.0.0.0/8"}),
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	conn, err := c.DialContext(ctx, "tcp", echoAddr)
	if err != nil {
		t.Fatalf("china-direct dial: %v", err)
	}
	defer conn.Close()
	if _, err := conn.Write([]byte("hi")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 2)
	if _, err := io.ReadFull(conn, buf); err != nil || string(buf) != "hi" {
		t.Fatalf("echo = %q, %v", buf, err)
	}
}

func TestSplitDialerOtherViaSocks(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	echoAddr, stopEcho := startTCPEcho(t)
	defer stopEcho()

	c := &splitDialer{
		socks: socks5Dialer{addr: socksAddr},
		china: newIPSet([]string{"1.0.1.0/24"}), // not 127.0.0.1
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	conn, err := c.DialContext(ctx, "tcp", echoAddr)
	if err != nil {
		t.Fatalf("dial through socks: %v", err)
	}
	defer conn.Close()
	if _, err := conn.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 4)
	if _, err := io.ReadFull(conn, buf); err != nil || string(buf) != "ping" {
		t.Fatalf("echo = %q, %v", buf, err)
	}
}

func TestChinaListSanity(t *testing.T) {
	s := chinaIPs()
	if len(s.ranges) == 0 {
		t.Fatal("empty chnroute set")
	}
	if !s.has(mustAddr(t, "114.114.114.114")) {
		t.Error("114.114.114.114 should be in chnroute")
	}
	if s.has(mustAddr(t, "8.8.8.8")) {
		t.Error("8.8.8.8 should not be in chnroute")
	}
}

func mustAddr(t *testing.T, s string) netip.Addr {
	t.Helper()
	ip, err := netip.ParseAddr(s)
	if err != nil {
		t.Fatalf("bad IP %q", s)
	}
	return ip
}
