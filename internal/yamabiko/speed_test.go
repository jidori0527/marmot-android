// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"testing"
)

// A file server that answers ?bytes=N with N bytes, as Cloudflare's speed
// endpoint does.
func speedTestServer(t *testing.T) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		n, _ := strconv.Atoi(r.URL.Query().Get("bytes"))
		if n <= 0 {
			n = 1024
		}
		w.Header().Set("Content-Type", "application/octet-stream")
		_, _ = w.Write([]byte(strings.Repeat("x", n)))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func runSpeed(t *testing.T, h http.HandlerFunc, target string) (int, map[string]any) {
	t.Helper()
	rec := httptest.NewRecorder()
	h(rec, httptest.NewRequest(http.MethodGet, target, nil))
	var out map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	return rec.Code, out
}

func TestSpeedHandlerDownloadsThroughDial(t *testing.T) {
	srv := speedTestServer(t)
	var mu sync.Mutex
	var dialled []string
	dial := func(ctx context.Context, network, addr string) (net.Conn, error) {
		mu.Lock()
		dialled = append(dialled, addr)
		mu.Unlock()
		return (&net.Dialer{}).DialContext(ctx, network, addr)
	}
	h := speedHandler(dial)
	code, out := runSpeed(t, h, "/speed?bytes=200000&url="+url.QueryEscape(srv.URL))
	if code != http.StatusOK {
		t.Fatalf("status %d: %v", code, out)
	}
	if out["ok"] != true {
		t.Fatalf("not ok: %v", out)
	}
	if int(out["bytes"].(float64)) != 200000 {
		t.Fatalf("bytes = %v", out["bytes"])
	}
	if out["mbps"].(float64) <= 0 {
		t.Fatalf("mbps = %v", out["mbps"])
	}
	if _, ok := out["ttfb_ms"]; !ok {
		t.Fatalf("no ttfb_ms: %v", out)
	}
	mu.Lock()
	defer mu.Unlock()
	if len(dialled) == 0 {
		t.Fatal("the dialer was never used: the test did not go through the tunnel")
	}
	host := strings.TrimSuffix(strings.TrimPrefix(srv.URL, "http://"), "/")
	if dialled[0] != host {
		t.Fatalf("dialled %v, want %s", dialled, host)
	}
}

func TestSpeedHandlerOneAtATime(t *testing.T) {
	srv := speedTestServer(t)
	gate := make(chan struct{})
	started := make(chan struct{})
	dial := func(ctx context.Context, network, addr string) (net.Conn, error) {
		close(started)
		<-gate
		return (&net.Dialer{}).DialContext(ctx, network, addr)
	}
	h := speedHandler(dial)
	done := make(chan int)
	go func() {
		rec := httptest.NewRecorder()
		h(rec, httptest.NewRequest(http.MethodGet, "/speed?bytes=1000&url="+url.QueryEscape(srv.URL), nil))
		done <- rec.Code
	}()
	<-started
	code, out := runSpeed(t, h, "/speed?bytes=1000&url="+url.QueryEscape(srv.URL))
	close(gate)
	if code != http.StatusConflict || out["ok"] != false {
		t.Fatalf("second test: status %d, %v", code, out)
	}
	if first := <-done; first != http.StatusOK {
		t.Fatalf("first test: status %d", first)
	}
}

func TestSpeedHandlerNeedsATunnel(t *testing.T) {
	code, out := runSpeed(t, speedHandler(nil), "/speed")
	if code != http.StatusServiceUnavailable || out["ok"] != false {
		t.Fatalf("status %d, %v", code, out)
	}
	code, _ = runSpeed(t, speedHandler(nil), "/speed")
	if code != http.StatusServiceUnavailable {
		t.Fatalf("status %d", code)
	}
}

func TestSpeedHandlerRejectsBadURL(t *testing.T) {
	h := speedHandler(func(ctx context.Context, network, addr string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, network, addr)
	})
	code, out := runSpeed(t, h, "/speed?url=file:///etc/passwd")
	if code != http.StatusBadRequest || out["ok"] != false {
		t.Fatalf("status %d, %v", code, out)
	}
}
