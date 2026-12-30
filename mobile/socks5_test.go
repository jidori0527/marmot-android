package mobile

import (
	"context"
	"io"
	"net"
	"testing"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/socks"
)

type directDialer struct{}

func (directDialer) DialContext(ctx context.Context, network, addr string) (net.Conn, error) {
	var d net.Dialer
	return d.DialContext(ctx, network, addr)
}

func startSocks(t *testing.T) (string, func()) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	go func() { _ = socks.NewServer(ln, directDialer{}).Run(ctx) }()
	return ln.Addr().String(), func() { cancel(); ln.Close() }
}

func startTCPEcho(t *testing.T) (string, func()) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				_, _ = io.Copy(c, c)
			}(c)
		}
	}()
	return ln.Addr().String(), func() { ln.Close() }
}

func startUDPEcho(t *testing.T) (string, func()) {
	t.Helper()
	pc, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		buf := make([]byte, 2048)
		for {
			n, a, err := pc.ReadFromUDP(buf)
			if err != nil {
				return
			}
			_, _ = pc.WriteToUDP(buf[:n], a)
		}
	}()
	return pc.LocalAddr().String(), func() { pc.Close() }
}

func TestSocks5DialerTCP(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	echoAddr, stopEcho := startTCPEcho(t)
	defer stopEcho()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	c, err := socks5Dialer{addr: socksAddr}.DialContext(ctx, "tcp", echoAddr)
	if err != nil {
		t.Fatalf("dial tcp through the socks server: %v", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 4)
	if _, err := io.ReadFull(c, buf); err != nil || string(buf) != "ping" {
		t.Fatalf("echo = %q, err %v", buf, err)
	}
}

func TestSocks5DialerUDP(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	echoAddr, stopEcho := startUDPEcho(t)
	defer stopEcho()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	c, err := socks5Dialer{addr: socksAddr}.DialContext(ctx, "udp", echoAddr)
	if err != nil {
		t.Fatalf("dial udp through the socks server: %v", err)
	}
	defer c.Close()
	if _, err := c.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	_ = c.SetReadDeadline(time.Now().Add(5 * time.Second))
	buf := make([]byte, 64)
	n, err := c.Read(buf)
	if err != nil || string(buf[:n]) != "ping" {
		t.Fatalf("echo = %q, err %v", buf[:n], err)
	}
}

func TestSocks5DialerRefused(t *testing.T) {
	socksAddr, stopSocks := startSocks(t)
	defer stopSocks()
	// A port with nothing listening: the proxy answers with a failure code.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	dead := ln.Addr().String()
	ln.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if _, err := (socks5Dialer{addr: socksAddr}).DialContext(ctx, "tcp", dead); err == nil {
		t.Fatal("dial to a dead target succeeded")
	}
}
