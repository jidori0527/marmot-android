// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// A SOCKS5 client for the VPN data plane: dials a flow through the local
// proxy the core runs (socks-listen) instead of out of the phone directly.
// TCP uses CONNECT; UDP uses UDP ASSOCIATE (RFC 1928 §7), one association for
// the life of the UDP flow.

package mobile

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"time"
)

// socks5Dialer satisfies internal/netstack.Dialer.
type socks5Dialer struct{ addr string } // host:port of the local SOCKS5 proxy

func (d socks5Dialer) DialContext(ctx context.Context, network, target string) (net.Conn, error) {
	switch network {
	case "tcp", "tcp4", "tcp6":
		return d.dialTCP(ctx, target)
	case "udp", "udp4", "udp6":
		return d.dialUDP(ctx, target)
	default:
		return nil, fmt.Errorf("socks5: network %q is not supported", network)
	}
}

// open connects to the proxy and negotiates the no-authentication method.
func (d socks5Dialer) open(ctx context.Context) (net.Conn, error) {
	var nd net.Dialer
	c, err := nd.DialContext(ctx, "tcp", d.addr)
	if err != nil {
		return nil, err
	}
	if dl, ok := ctx.Deadline(); ok {
		_ = c.SetDeadline(dl)
	}
	if _, err := c.Write([]byte{5, 1, 0}); err != nil {
		c.Close()
		return nil, err
	}
	var greeting [2]byte
	if _, err := io.ReadFull(c, greeting[:]); err != nil {
		c.Close()
		return nil, err
	}
	if greeting[0] != 5 {
		c.Close()
		return nil, errors.New("socks5: the proxy did not speak SOCKS5")
	}
	if greeting[1] != 0 {
		c.Close()
		return nil, fmt.Errorf("socks5: the proxy chose method %d, not no-authentication", greeting[1])
	}
	return c, nil
}

// socks5Addr encodes host:port as a SOCKS5 ATYP+ADDR+PORT field.
func socks5Addr(host string, port int) ([]byte, error) {
	if ip := net.ParseIP(host); ip != nil {
		if ip4 := ip.To4(); ip4 != nil {
			b := append([]byte{1}, ip4...)
			return binary.BigEndian.AppendUint16(b, uint16(port)), nil
		}
		b := append([]byte{4}, ip.To16()...)
		return binary.BigEndian.AppendUint16(b, uint16(port)), nil
	}
	if len(host) > 255 {
		return nil, errors.New("socks5: name too long")
	}
	b := append([]byte{3, byte(len(host))}, host...)
	return binary.BigEndian.AppendUint16(b, uint16(port)), nil
}

func splitTarget(target string) (string, int, error) {
	host, portStr, err := net.SplitHostPort(target)
	if err != nil {
		return "", 0, err
	}
	port, err := strconv.Atoi(portStr)
	if err != nil || port < 0 || port > 0xFFFF {
		return "", 0, fmt.Errorf("socks5: bad port %q", portStr)
	}
	return host, port, nil
}

func (d socks5Dialer) dialTCP(ctx context.Context, target string) (net.Conn, error) {
	host, port, err := splitTarget(target)
	if err != nil {
		return nil, err
	}
	addr, err := socks5Addr(host, port)
	if err != nil {
		return nil, err
	}
	c, err := d.open(ctx)
	if err != nil {
		return nil, err
	}
	req := append([]byte{5, 1, 0}, addr...)
	if _, err := c.Write(req); err != nil {
		c.Close()
		return nil, err
	}
	if _, _, err := readSocks5Reply(c); err != nil {
		c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Time{})
	return c, nil
}

// readSocks5Reply reads one reply (VER REP RSV ATYP ADDR PORT) and checks it
// reports success, returning the bound address the server named.
func readSocks5Reply(r io.Reader) (string, int, error) {
	var h [4]byte
	if _, err := io.ReadFull(r, h[:]); err != nil {
		return "", 0, err
	}
	if h[0] != 5 {
		return "", 0, fmt.Errorf("socks5: reply version %d", h[0])
	}
	if h[1] != 0 {
		return "", 0, fmt.Errorf("socks5: request refused (reply code %d)", h[1])
	}
	var host string
	switch h[3] {
	case 1:
		var a [4]byte
		if _, err := io.ReadFull(r, a[:]); err != nil {
			return "", 0, err
		}
		host = net.IP(a[:]).String()
	case 4:
		var a [16]byte
		if _, err := io.ReadFull(r, a[:]); err != nil {
			return "", 0, err
		}
		host = net.IP(a[:]).String()
	case 3:
		var l [1]byte
		if _, err := io.ReadFull(r, l[:]); err != nil {
			return "", 0, err
		}
		a := make([]byte, int(l[0]))
		if _, err := io.ReadFull(r, a); err != nil {
			return "", 0, err
		}
		host = string(a)
	default:
		return "", 0, fmt.Errorf("socks5: reply address type %d", h[3])
	}
	var p [2]byte
	if _, err := io.ReadFull(r, p[:]); err != nil {
		return "", 0, err
	}
	return host, int(binary.BigEndian.Uint16(p[:])), nil
}

func (d socks5Dialer) dialUDP(ctx context.Context, target string) (net.Conn, error) {
	host, port, err := splitTarget(target)
	if err != nil {
		return nil, err
	}
	addr, err := socks5Addr(host, port)
	if err != nil {
		return nil, err
	}
	c, err := d.open(ctx)
	if err != nil {
		return nil, err
	}
	// UDP ASSOCIATE; the client address is where it will send from, not known
	// yet: 0.0.0.0:0. The proxy binds its UDP socket on the address it
	// reached and answers with the relay address to send datagrams to.
	if _, err := c.Write([]byte{5, 3, 0, 1, 0, 0, 0, 0, 0, 0}); err != nil {
		c.Close()
		return nil, err
	}
	relayHost, relayPort, err := readSocks5Reply(c)
	if err != nil {
		c.Close()
		return nil, err
	}
	if ip := net.ParseIP(relayHost); ip == nil || ip.IsUnspecified() {
		// The proxy answered 0.0.0.0: the address it reached is the relay.
		if h, _, e := net.SplitHostPort(c.RemoteAddr().String()); e == nil {
			relayHost = h
		}
	}
	raddr, err := net.ResolveUDPAddr("udp", net.JoinHostPort(relayHost, strconv.Itoa(relayPort)))
	if err != nil {
		c.Close()
		return nil, err
	}
	pc, err := net.DialUDP("udp", nil, raddr)
	if err != nil {
		c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Time{}) // the association lives as long as this conn
	return &socks5UDPConn{ctrl: c, pc: pc, hdr: append([]byte{0, 0, 0}, addr...)}, nil
}

// socks5UDPConn is one UDP flow through a UDP association: Write adds the
// SOCKS5 datagram header for the destination the flow was dialled to, Read
// strips the header of what the relay sends back.
type socks5UDPConn struct {
	ctrl net.Conn // the TCP association; closing it ends the relay
	pc   *net.UDPConn
	hdr  []byte // RSV RSV FRAG ATYP ADDR PORT
}

func (u *socks5UDPConn) Read(p []byte) (int, error) {
	buf := make([]byte, 65535)
	for {
		n, err := u.pc.Read(buf)
		if err != nil {
			return 0, err
		}
		off, ok := socks5UDPPayload(buf[:n])
		if !ok {
			continue // not a datagram we understand: skip it
		}
		payload := buf[off:n]
		if len(payload) > len(p) {
			payload = payload[:len(p)] // truncate like a UDP socket would
		}
		return copy(p, payload), nil
	}
}

func (u *socks5UDPConn) Write(p []byte) (int, error) {
	out := make([]byte, len(u.hdr)+len(p))
	copy(out, u.hdr)
	copy(out[len(u.hdr):], p)
	if _, err := u.pc.Write(out); err != nil {
		return 0, err
	}
	return len(p), nil
}

func (u *socks5UDPConn) Close() error {
	err := u.pc.Close()
	if cerr := u.ctrl.Close(); err == nil {
		err = cerr
	}
	return err
}

func (u *socks5UDPConn) LocalAddr() net.Addr  { return u.pc.LocalAddr() }
func (u *socks5UDPConn) RemoteAddr() net.Addr { return u.pc.RemoteAddr() }

func (u *socks5UDPConn) SetDeadline(t time.Time) error {
	return u.pc.SetDeadline(t)
}

func (u *socks5UDPConn) SetReadDeadline(t time.Time) error {
	return u.pc.SetReadDeadline(t)
}

func (u *socks5UDPConn) SetWriteDeadline(t time.Time) error {
	return u.pc.SetWriteDeadline(t)
}

// socks5UDPPayload returns where the payload starts in a SOCKS5 UDP datagram
// (RSV(2) FRAG(1) ATYP ADDR PORT), or ok=false when it is malformed or
// fragmented.
func socks5UDPPayload(b []byte) (int, bool) {
	if len(b) < 4 || b[2] != 0 {
		return 0, false
	}
	off := 4
	switch b[3] {
	case 1:
		off += 4
	case 4:
		off += 16
	case 3:
		if len(b) < 5 {
			return 0, false
		}
		off += 1 + int(b[4])
	default:
		return 0, false
	}
	off += 2 // port
	if off > len(b) {
		return 0, false
	}
	return off, true
}
