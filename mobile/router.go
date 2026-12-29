// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The SOCKS5 endpoint the VPN's tun2socks (hev-socks5-tunnel, the same engine
// TsuXray uses) hands every flow to. In global mode a flow is passed straight
// to the core's SOCKS5 proxy (the tunnel). In rule mode a flow bound for a
// mainland-China address is dialled out of the phone directly instead — the
// application is kept out of the VPN, so "direct" is the phone's own network.
// CONNECT and UDP ASSOCIATE are both served.

package mobile

import (
	"bufio"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"sync"
	"time"
)

// flowDialer is what a flow is handed to: the core's socks5Dialer, or a
// splitDialer that also dials some destinations out of the phone directly.
type flowDialer interface {
	DialContext(ctx context.Context, network, target string) (net.Conn, error)
}

type router struct {
	ln net.Listener
	d  flowDialer
}

var routerState struct {
	sync.Mutex
	ln      net.Listener
	done    chan struct{}
	lastErr string
}

// StartRouter runs the SOCKS5 router on listen and returns when StopRouter is
// called. coreSocks is the core's SOCKS5 proxy (socks-listen); rule selects
// the split: China destinations direct, everything else through the core
// (false: everything through the core). One router runs at a time.
func StartRouter(listen, coreSocks string, rule bool) error {
	routerState.Lock()
	if routerState.ln != nil {
		routerState.Unlock()
		return errors.New("a router is running already: stop it first")
	}
	ln, err := net.Listen("tcp", listen)
	if err != nil {
		routerState.Unlock()
		return err
	}
	done := make(chan struct{})
	routerState.ln, routerState.done, routerState.lastErr = ln, done, ""
	routerState.Unlock()

	var d flowDialer = socks5Dialer{addr: coreSocks}
	if rule {
		d = &splitDialer{socks: socks5Dialer{addr: coreSocks}, china: chinaIPs()}
	}
	err = (&router{ln: ln, d: d}).serve()

	routerState.Lock()
	routerState.ln = nil
	if err != nil && !errors.Is(err, net.ErrClosed) {
		routerState.lastErr = err.Error()
	}
	routerState.Unlock()
	close(done)
	return err
}

// StopRouter ends the router started by StartRouter and returns when it has
// ended. It does nothing when no router is running.
func StopRouter() {
	routerState.Lock()
	ln, done := routerState.ln, routerState.done
	routerState.Unlock()
	if ln == nil {
		return
	}
	ln.Close()
	<-done
}

// RouterLastError says why the router last ended by itself, or nothing.
func RouterLastError() string {
	routerState.Lock()
	defer routerState.Unlock()
	return routerState.lastErr
}

func (r *router) serve() error {
	for {
		c, err := r.ln.Accept()
		if err != nil {
			return err
		}
		go r.handle(c)
	}
}

func (r *router) handle(c net.Conn) {
	defer c.Close()
	br := bufio.NewReader(c)

	// Greeting: VER NMETHODS METHODS... → no authentication.
	var hdr [2]byte
	if _, err := io.ReadFull(br, hdr[:]); err != nil || hdr[0] != 5 {
		return
	}
	if hdr[1] > 0 {
		m := make([]byte, hdr[1])
		if _, err := io.ReadFull(br, m); err != nil {
			return
		}
	}
	if _, err := c.Write([]byte{5, 0}); err != nil {
		return
	}

	// Request: VER CMD RSV ATYP ADDR PORT.
	var rh [4]byte
	if _, err := io.ReadFull(br, rh[:]); err != nil || rh[0] != 5 || rh[2] != 0 {
		return
	}
	host, port, err := readSocks5HostPort(br, rh[3])
	if err != nil {
		writeSocks5Reply(c, 1)
		return
	}
	switch rh[1] {
	case 1:
		r.connect(c, br, host, port)
	case 3:
		r.associate(c, br)
	default:
		writeSocks5Reply(c, 7) // command not supported
	}
}

func (r *router) connect(c net.Conn, br *bufio.Reader, host string, port int) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	rc, err := r.d.DialContext(ctx, "tcp", net.JoinHostPort(host, strconv.Itoa(port)))
	cancel()
	if err != nil {
		writeSocks5Reply(c, 5)
		return
	}
	defer rc.Close()
	if err := writeSocks5Reply(c, 0); err != nil {
		return
	}
	var wg sync.WaitGroup
	wg.Add(2)
	go func() { defer wg.Done(); io.Copy(rc, br); closeWrite(rc) }()
	go func() { defer wg.Done(); io.Copy(c, rc); closeWrite(c) }()
	wg.Wait()
}

func closeWrite(c net.Conn) {
	if cw, ok := c.(interface{ CloseWrite() error }); ok {
		cw.CloseWrite()
		return
	}
	c.Close()
}

// associate serves a UDP ASSOCIATE: datagrams from the client carry a SOCKS5
// header naming their destination; each destination gets its own outbound
// datagram conn from the dialer (direct or through the core), and what comes
// back is wrapped in the same header and sent to the client. The association
// lives as long as its TCP control connection.
func (r *router) associate(c net.Conn, br *bufio.Reader) {
	uc, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		writeSocks5Reply(c, 1)
		return
	}
	defer uc.Close()
	lport := uc.LocalAddr().(*net.UDPAddr).Port
	rep := []byte{5, 0, 0, 1, 127, 0, 0, 1, byte(lport >> 8), byte(lport)}
	if _, err := c.Write(rep); err != nil {
		return
	}

	a := &udpAssoc{uc: uc, d: r.d, conns: map[string]*udpFlow{}}
	defer a.close()
	go func() { io.Copy(io.Discard, br); uc.Close() }() // control conn closed → end

	buf := make([]byte, 65535)
	for {
		n, from, err := uc.ReadFromUDP(buf)
		if err != nil {
			return
		}
		a.forward(buf[:n], from)
	}
}

type udpAssoc struct {
	uc     *net.UDPConn
	d      flowDialer
	mu     sync.Mutex
	client *net.UDPAddr
	conns  map[string]*udpFlow
}

type udpFlow struct {
	conn net.Conn
	hdr  []byte // RSV RSV FRAG ATYP ADDR PORT of the destination
}

func (a *udpAssoc) forward(pkt []byte, from *net.UDPAddr) {
	host, port, payload, ok := parseSocks5UDPDatagram(pkt)
	if !ok {
		return
	}
	key := net.JoinHostPort(host, strconv.Itoa(port))
	a.mu.Lock()
	a.client = from
	f := a.conns[key]
	a.mu.Unlock()
	if f == nil {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		conn, err := a.d.DialContext(ctx, "udp", key)
		cancel()
		if err != nil {
			return
		}
		hdr, err := socks5UDPHeader(host, port)
		if err != nil {
			conn.Close()
			return
		}
		f = &udpFlow{conn: conn, hdr: hdr}
		a.mu.Lock()
		if a.conns == nil {
			a.mu.Unlock()
			conn.Close()
			return
		}
		if ex := a.conns[key]; ex != nil {
			a.mu.Unlock()
			conn.Close()
			f = ex
		} else {
			a.conns[key] = f
			a.mu.Unlock()
			go a.reader(f)
		}
	}
	if _, err := f.conn.Write(payload); err != nil {
		f.conn.Close()
	}
}

func (a *udpAssoc) reader(f *udpFlow) {
	buf := make([]byte, 65535)
	for {
		n, err := f.conn.Read(buf)
		if err != nil {
			return
		}
		out := make([]byte, 0, len(f.hdr)+n)
		out = append(out, f.hdr...)
		out = append(out, buf[:n]...)
		a.mu.Lock()
		client := a.client
		a.mu.Unlock()
		if client != nil {
			a.uc.WriteToUDP(out, client)
		}
	}
}

func (a *udpAssoc) close() {
	a.mu.Lock()
	if a.conns != nil {
		for _, f := range a.conns {
			f.conn.Close()
		}
		a.conns = nil
	}
	a.mu.Unlock()
	a.uc.Close()
}

func writeSocks5Reply(c net.Conn, rep byte) error {
	_, err := c.Write([]byte{5, rep, 0, 1, 0, 0, 0, 0, 0, 0})
	return err
}

func readSocks5HostPort(r io.Reader, atyp byte) (string, int, error) {
	var host string
	switch atyp {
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
		b := make([]byte, int(l[0]))
		if _, err := io.ReadFull(r, b); err != nil {
			return "", 0, err
		}
		host = string(b)
	default:
		return "", 0, fmt.Errorf("socks5: address type %d", atyp)
	}
	var p [2]byte
	if _, err := io.ReadFull(r, p[:]); err != nil {
		return "", 0, err
	}
	return host, int(binary.BigEndian.Uint16(p[:])), nil
}

// parseSocks5UDPDatagram splits RSV RSV FRAG ATYP ADDR PORT from the payload.
func parseSocks5UDPDatagram(pkt []byte) (host string, port int, payload []byte, ok bool) {
	if len(pkt) < 4 || pkt[2] != 0 {
		return "", 0, nil, false
	}
	off := 4
	switch pkt[3] {
	case 1:
		if len(pkt) < off+4+2 {
			return "", 0, nil, false
		}
		host = net.IP(pkt[off : off+4]).String()
		off += 4
	case 4:
		if len(pkt) < off+16+2 {
			return "", 0, nil, false
		}
		host = net.IP(pkt[off : off+16]).String()
		off += 16
	case 3:
		if len(pkt) < off+1 {
			return "", 0, nil, false
		}
		l := int(pkt[off])
		off++
		if len(pkt) < off+l+2 {
			return "", 0, nil, false
		}
		host = string(pkt[off : off+l])
		off += l
	default:
		return "", 0, nil, false
	}
	port = int(binary.BigEndian.Uint16(pkt[off : off+2]))
	off += 2
	return host, port, pkt[off:], true
}

func socks5UDPHeader(host string, port int) ([]byte, error) {
	addr, err := socks5Addr(host, port)
	if err != nil {
		return nil, err
	}
	return append([]byte{0, 0, 0}, addr...), nil
}
