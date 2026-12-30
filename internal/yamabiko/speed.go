// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

// speed.go — GET /speed: how fast a download goes through the tunnel now.
//
// The phone's own sockets do not use the tunnel (its VPN service leaves this
// app out), so a speed test run from the application would measure the bare
// network. This handler measures from inside: the download is dialled with
// the tunnel's own stream dialer, so the bytes cross the tunnel like a
// proxied connection's would.

const (
	speedDefaultBytes = 10 << 20 // 10 MiB
	speedMaxBytes     = 100 << 20
	speedTimeout      = 30 * time.Second
	speedURL          = "https://speed.cloudflare.com/__down"
)

// speedHandler answers GET /speed?bytes=N[&url=U]: it downloads N bytes (10
// MiB by default) from Cloudflare's speed endpoint through dial and answers
// with the rate and the time to the first byte. One test at a time; a second
// GET while one runs gets 409.
func speedHandler(dial func(context.Context, string, string) (net.Conn, error)) http.HandlerFunc {
	var busy sync.Mutex
	return func(w http.ResponseWriter, r *http.Request) {
		if !requireGET(w, r) {
			return
		}
		fail := func(code int, msg string) {
			w.Header().Set("Content-Type", "application/json; charset=utf-8")
			w.WriteHeader(code)
			_ = json.NewEncoder(w).Encode(map[string]any{"ok": false, "error": msg})
		}
		if dial == nil {
			fail(http.StatusServiceUnavailable, "no tunnel to test")
			return
		}
		if !busy.TryLock() {
			fail(http.StatusConflict, "a speed test is already running")
			return
		}
		defer busy.Unlock()

		n := speedDefaultBytes
		if v := strings.TrimSpace(r.URL.Query().Get("bytes")); v != "" {
			if p, err := strconv.Atoi(v); err == nil && p > 0 {
				n = p
			}
		}
		if n > speedMaxBytes {
			n = speedMaxBytes
		}
		base := speedURL
		if v := strings.TrimSpace(r.URL.Query().Get("url")); v != "" {
			if !strings.HasPrefix(v, "https://") && !strings.HasPrefix(v, "http://") {
				fail(http.StatusBadRequest, "url must be http(s)")
				return
			}
			base = v
		}
		target := fmt.Sprintf("%s?bytes=%d", base, n)

		ctx, cancel := context.WithTimeout(r.Context(), speedTimeout)
		defer cancel()
		tr := &http.Transport{
			DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
				return dial(ctx, network, addr)
			},
			TLSHandshakeTimeout:   12 * time.Second,
			ResponseHeaderTimeout: 15 * time.Second,
			DisableKeepAlives:     true,
		}
		defer tr.CloseIdleConnections()

		start := time.Now()
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
		if err != nil {
			fail(http.StatusBadRequest, err.Error())
			return
		}
		req.Header.Set("User-Agent", "yamabiko-speed")
		resp, err := (&http.Client{Transport: tr}).Do(req)
		if err != nil {
			fail(http.StatusBadGateway, err.Error())
			return
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			fail(http.StatusBadGateway, "the test file answered "+resp.Status)
			return
		}
		ttfb := time.Since(start)
		read, err := io.Copy(io.Discard, resp.Body)
		secs := time.Since(start).Seconds()
		if secs <= 0 || read == 0 {
			msg := "no data came through"
			if err != nil {
				msg = err.Error()
			}
			fail(http.StatusBadGateway, msg)
			return
		}
		mbps := float64(read) * 8 / 1e6 / secs
		out := map[string]any{
			"ok":      true,
			"bytes":   read,
			"seconds": secs,
			"mbps":    mbps,
			"ttfb_ms": ttfb.Milliseconds(),
			"url":     target,
		}
		if err != nil {
			// Some of the file came through before the time ran out: the rate
			// is still a rate, just a partial one.
			out["partial"] = true
			out["error"] = err.Error()
		}
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		_ = json.NewEncoder(w).Encode(out)
	}
}
