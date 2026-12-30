// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"net/http"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/traffic"
)

// trafficLookup names the addresses the ledger has neither a name nor a label
// for: every 20 seconds it asks ip-api.com's batch endpoint who owns the ones
// seen since the last round and keeps the answers on the meter. A batch says
// at most 100 addresses; whole rounds repeat while there are more to ask.
func trafficLookup(ctx context.Context, m *traffic.Meter) {
	c := &http.Client{Timeout: 15 * time.Second}
	t := time.NewTicker(20 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
		for {
			ips := m.Unlabeled(100)
			if len(ips) == 0 {
				break
			}
			for ip, label := range traffic.Lookup(ctx, c, ips) {
				m.SetLabel(ip, label)
			}
		}
	}
}
