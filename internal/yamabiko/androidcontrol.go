// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"strconv"

	"github.com/AFK-in-RL/yamabiko/internal/traffic"
)

// withMeter adds to a control plane the pages the phone's app asks for: GET
// /traffic (the day's ledger), GET and POST /traffic/owners (what the system
// says owns a flow the ledger has no application for yet), and GET /speed (a
// download through the tunnel itself, for the speed test).
func withMeter(h http.Handler, meter *traffic.Meter, dial func(context.Context, string, string) (net.Conn, error)) http.Handler {
	if meter == nil {
		return h
	}
	enc := func(w http.ResponseWriter, v any) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		_ = json.NewEncoder(w).Encode(v)
	}
	speed := speedHandler(dial)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/traffic":
			if !requireGET(w, r) {
				return
			}
			days := 1
			if q := r.URL.Query().Get("days"); q != "" {
				if n, err := strconv.Atoi(q); err == nil && n > 0 {
					days = n
				}
			}
			enc(w, meter.Range(days))
		case "/traffic/owners":
			switch r.Method {
			case http.MethodGet:
				enc(w, meter.Pending(64))
			case http.MethodPost:
				var in []struct {
					Proto  string `json:"proto"`
					Local  string `json:"local"`
					Remote string `json:"remote"`
					App    string `json:"app"`
				}
				if err := json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(&in); err != nil {
					http.Error(w, "bad json: "+err.Error(), http.StatusBadRequest)
					return
				}
				for _, f := range in {
					meter.Resolve(f.Proto, f.Local, f.Remote, f.App)
				}
				w.WriteHeader(http.StatusNoContent)
			default:
				http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			}
		case "/speed":
			speed(w, r)
		default:
			h.ServeHTTP(w, r)
		}
	})
}
