package mobile

import (
	"context"
	"io"
	"net"
	"testing"
	"time"
)

func startRouter(t *testing.T, d flowDialer) (string, func()) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	r := &router{ln: ln, d: d}
	go r.serve()
	return ln.Addr().String(), func() { ln.Close() }
}

func TestRouterTCP(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	echoAddr, stopEcho := startTCPEcho(t)
	defer stopEcho()

	raddr, stop := startRouter(t, socks5Dialer{addr: socksAddr})
	defer stop()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	c, err := socks5Dialer{addr: raddr}.DialContext(ctx, "tcp", echoAddr)
	if err != nil {
		t.Fatalf("dial through router: %v", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 4)
	if _, err := io.ReadFull(c, buf); err != nil || string(buf) != "ping" {
		t.Fatalf("echo = %q, %v", buf, err)
	}
}

func TestRouterUDP(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	echoAddr, stopEcho := startUDPEcho(t)
	defer stopEcho()

	raddr, stop := startRouter(t, socks5Dialer{addr: socksAddr})
	defer stop()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	c, err := socks5Dialer{addr: raddr}.DialContext(ctx, "udp", echoAddr)
	if err != nil {
		t.Fatalf("dial udp through router: %v", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	_ = c.SetReadDeadline(time.Now().Add(5 * time.Second))
	buf := make([]byte, 64)
	n, err := c.Read(buf)
	if err != nil || string(buf[:n]) != "ping" {
		t.Fatalf("echo = %q, %v", buf[:n], err)
	}
}

func TestRouterRuleDirect(t *testing.T) {
	echoAddr, stopEcho := startTCPEcho(t)
	defer stopEcho()

	// 127.0.0.0/8 is in the set and the "core" is dead: the flow must have
	// gone direct, not through the socks proxy.
	d := &splitDialer{
		socks: socks5Dialer{addr: "127.0.0.1:1"},
		china: newIPSet([]string{"127.0.0.0/8"}),
	}
	raddr, stop := startRouter(t, d)
	defer stop()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	c, err := socks5Dialer{addr: raddr}.DialContext(ctx, "tcp", echoAddr)
	if err != nil {
		t.Fatalf("dial through router (rule direct): %v", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte("hi")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 2)
	if _, err := io.ReadFull(c, buf); err != nil || string(buf) != "hi" {
		t.Fatalf("echo = %q, %v", buf, err)
	}
}
