// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"log"
	"time"

	"github.com/AFK-in-RL/tsubasa/link"
	"github.com/AFK-in-RL/tsubasa/relay"
)

// Transport auto where the adapter is the system's: start on UDP, fall back
// to the TCP/TLS stream when UDP does not answer, and while on TCP/TLS probe
// UDP again now and then — a path that only eddied for a while is not one to
// stay off. (The iOS client's 2.2.8 does the same with its own stack: UDP
// blackholed -> TCP/TLS, a UDP probe that crosses the path -> back.)
var (
	autoUDPTimeout   = 8 * time.Second  // UDP gets this long to come up
	autoTick         = 2 * time.Second  // how often the path is judged
	autoSwitchAfter  = 3                // silent windows in a row that make a black hole
	autoMinSend      = uint64(16)       // datagrams sent in a window worth judging
	autoProbeEvery   = 30 * time.Second // how often UDP is probed while on TCP/TLS
	autoStartTimeout = 20 * time.Second // how long a switch's session may take
)

// autoParts is what the watcher needs to build and install transports.
type autoParts struct {
	live *liveClient
	udp  func(port *tunPort) relay.Transport
	tcp  func(port *tunPort) relay.Transport
}

// autoTransport watches the default lane's path and switches its transport
// when the path says to: UDP carries nothing back while we send -> TCP/TLS;
// on TCP/TLS, a UDP session that comes up -> back to UDP.
func autoTransport(ctx context.Context, p autoParts) {
	t := time.NewTicker(autoTick)
	defer t.Stop()
	stuck := 0
	var lastSent, lastRecv uint64
	var last time.Time
	var probeAt time.Time
	for {
		select {
		case <-ctx.Done():
			return
		case now := <-t.C:
			r := p.live.run()
			if r == nil || r.t == nil {
				last = time.Time{}
				continue
			}
			if _, onTCP := r.t.(*relay.StreamClient); onTCP {
				stuck, last = 0, time.Time{}
				if now.After(probeAt) {
					probeAt = now.Add(autoProbeEvery)
					if autoTrySwitch(ctx, p, false) {
						log.Printf("yamabiko: transport=auto: UDP recovery probe succeeded -> switching back from TCP/TLS to UDP")
						probeAt = time.Time{}
					}
				}
				continue
			}
			sent, recv := autoCounts(r.t)
			if !last.IsZero() {
				stuck = autoStuck(stuck, sent, lastSent, recv, lastRecv)
				if stuck >= autoSwitchAfter {
					stuck, last = 0, time.Time{}
					if autoTrySwitch(ctx, p, true) {
						log.Printf("yamabiko: transport=auto: UDP blackholed (no answer after %d datagrams) -> switching to TCP/TLS", sent-lastSent)
						probeAt = time.Now().Add(autoProbeEvery)
						continue
					}
					// TCP/TLS did not come up either: stay on UDP and
					// judge afresh on.
					log.Printf("yamabiko: transport=auto: UDP looks blackholed and TCP/TLS did not come up; staying on UDP")
				}
			}
			lastSent, lastRecv, last = sent, recv, now
		}
	}
}

// autoCounts is what the transport's paths have sent and received: a path
// that carries nothing back while we send is a black hole.
func autoCounts(t relay.Transport) (sent, recv uint64) {
	if ps, ok := t.(interface{ Paths() []link.PathStat }); ok {
		for _, s := range ps.Paths() {
			sent += s.Sent
			recv += s.Recv
		}
	}
	return sent, recv
}

// autoTrySwitch builds the other transport on a port of its own and, once
// its session is up, makes it the default lane's. fromUDP: UDP -> TCP/TLS
// (the old port is retired at once: its connections' next packets are
// placed on the new client); else a UDP probe while on TCP/TLS, the old
// client finishing what it carries. Reports whether the switch happened.
func autoTrySwitch(ctx context.Context, p autoParts, fromUDP bool) bool {
	port := p.live.mux.Port()
	cctx, cancel := context.WithCancel(ctx)
	var t relay.Transport
	if fromUDP {
		t = p.tcp(port)
	} else {
		t = p.udp(port)
	}
	done := make(chan error, 1)
	go func() { done <- t.Start(cctx) }()
	select {
	case err := <-done:
		if err != nil {
			cancel()
			p.live.mux.Retire(port)
			return false
		}
	case <-time.After(autoStartTimeout):
		cancel()
		<-done
		p.live.mux.Retire(port)
		return false
	}
	p.live.swapTransport(t, port, cancel, fromUDP)
	return true
}

// autoStuck advances the count of windows in a row in which datagrams went
// out and nothing came back: the signature of a path that swallowed UDP. A
// window that heard something from the path resets it.
func autoStuck(stuck int, sent, lastSent, recv, lastRecv uint64) int {
	switch {
	case sent-lastSent >= autoMinSend && recv == lastRecv:
		return stuck + 1
	case recv > lastRecv:
		return 0
	}
	return stuck
}
