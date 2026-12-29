// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package traffic

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
)

// lookupURL is ip-api.com's batch endpoint: up to 100 addresses per request,
// 45 requests a minute on the free tier. It is a variable so tests can point
// it at a server of their own.
var lookupURL = "http://ip-api.com/batch?fields=status,query,isp,org,as"

type ipAPIResult struct {
	Status string `json:"status"`
	Query  string `json:"query"`
	Isp    string `json:"isp"`
	Org    string `json:"org"`
	As     string `json:"as"`
}

// label is the short line the app shows under an address: who it belongs to
// and its network ("Telegram Messenger Network · AS62014").
func (r ipAPIResult) label() string {
	name := strings.TrimSpace(r.Isp)
	if name == "" {
		name = strings.TrimSpace(r.Org)
	}
	asn := ""
	if f := strings.Fields(r.As); len(f) > 0 && strings.HasPrefix(strings.ToUpper(f[0]), "AS") {
		asn = f[0]
	}
	switch {
	case name != "" && asn != "":
		return name + " · " + asn
	case name != "":
		return name
	default:
		return asn
	}
}

// Lookup asks who owns each address and returns a label for every address
// answered; addresses without one are left out. It never fails: a batch that
// cannot be fetched leaves its addresses unlabeled, for the next run to try.
func Lookup(ctx context.Context, c *http.Client, ips []string) map[string]string {
	if c == nil {
		c = http.DefaultClient
	}
	out := map[string]string{}
	for len(ips) > 0 {
		n := len(ips)
		if n > 100 {
			n = 100
		}
		batch := ips[:n]
		ips = ips[n:]
		for ip, label := range lookupBatch(ctx, c, batch) {
			out[ip] = label
		}
	}
	return out
}

func lookupBatch(ctx context.Context, c *http.Client, ips []string) map[string]string {
	out := map[string]string{}
	body, err := json.Marshal(ips)
	if err != nil {
		return out
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, lookupURL, bytes.NewReader(body))
	if err != nil {
		return out
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.Do(req)
	if err != nil {
		return out
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return out
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return out
	}
	var rs []ipAPIResult
	if err := json.Unmarshal(raw, &rs); err != nil {
		return out
	}
	for _, r := range rs {
		if r.Status != "success" || r.Query == "" {
			continue
		}
		if l := r.label(); l != "" {
			out[r.Query] = l
		}
	}
	return out
}
