// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The rule book: the mainland-China IPv4 CIDR set the split tunnel keeps on
// the phone's own network. It is embedded at build time (internal/chnroute);
// the app refreshes it from Loyalsoldier/geoip's cn.txt (the source the iOS
// client uses) without a new build. A refreshed list is stored in the app's
// files directory and used from then on.

package mobile

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/chnroute"
)

const (
	bookFile = "chnroute.txt"
	// The iOS client tries the CDN first and falls back to GitHub raw.
	jsdelivrCNURL = "https://cdn.jsdelivr.net/gh/Loyalsoldier/geoip@release/text/cn.txt"
	githubCNURL   = "https://raw.githubusercontent.com/Loyalsoldier/geoip/release/text/cn.txt"
	bookUA        = "Yamabiko-Android/1 (cn rule book refresh)"
)

var bookURLs = []string{jsdelivrCNURL, githubCNURL}

var book struct {
	sync.Mutex
	date  string
	cidrs []string
	path  string // refreshed list in the app's files dir ("" = embedded only)
}

func init() {
	book.date, book.cidrs = chnroute.Date(), chnroute.CIDRs()
}

// SetDataDir tells the core where the app's private files are, so a list
// refreshed by UpdateChnroute is reused after a restart.
func SetDataDir(dir string) {
	path := filepath.Join(dir, bookFile)
	book.Lock()
	book.path = path
	book.Unlock()
	if date, cidrs, ok := readBook(path); ok {
		book.Lock()
		book.date, book.cidrs = date, cidrs
		book.Unlock()
		resetChina()
		chnroute.SetCIDRs(cidrs) // the tunnel mode reads the book from here
	}
}

// ChnrouteInfo is the rule book's date and size, e.g. "2026-12-17|4139".
func ChnrouteInfo() string {
	book.Lock()
	defer book.Unlock()
	return book.date + "|" + strconv.Itoa(len(book.cidrs))
}

// UpdateChnroute fetches Loyalsoldier/geoip's cn.txt and replaces the rule
// book with its IPv4 entries. The new list is saved (when SetDataDir was
// called) and takes effect for the next direct dial.
func UpdateChnroute() error {
	cidrs, err := fetchChinaCIDRs()
	if err != nil {
		return err
	}
	date := time.Now().UTC().Format("2006-01-02")
	book.Lock()
	path := book.path
	book.Unlock()
	if path != "" {
		if err := writeBook(path, date, cidrs); err != nil {
			return err
		}
	}
	book.Lock()
	book.date, book.cidrs = date, cidrs
	book.Unlock()
	resetChina()
	chnroute.SetCIDRs(cidrs) // the tunnel mode reads the book from here
	return nil
}

func writeBook(path, date string, cidrs []string) error {
	var b strings.Builder
	b.WriteString("# China IPv4 CIDRs from Loyalsoldier/geoip release/text/cn.txt.\n")
	b.WriteString("# date: " + date + "\n")
	for _, c := range cidrs {
		b.WriteString(c)
		b.WriteByte('\n')
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func readBook(path string) (string, []string, bool) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", nil, false
	}
	var date string
	var cidrs []string
	for _, l := range strings.Split(string(data), "\n") {
		l = strings.TrimSpace(l)
		if l == "" {
			continue
		}
		if strings.HasPrefix(l, "#") {
			if s, ok := strings.CutPrefix(l, "# date: "); ok {
				date = strings.TrimSpace(s)
			}
			continue
		}
		cidrs = append(cidrs, l)
	}
	if len(cidrs) < 1000 {
		return "", nil, false
	}
	return date, cidrs, true
}

// fetchChinaCIDRs tries each cn.txt mirror in turn.
func fetchChinaCIDRs() ([]string, error) {
	client := &http.Client{Timeout: 45 * time.Second}
	var last error
	for _, u := range bookURLs {
		cidrs, err := fetchCNURL(client, u)
		if err != nil {
			last = err
			continue
		}
		return cidrs, nil
	}
	if last == nil {
		last = errors.New("cn.txt listed no China IPv4 ranges")
	}
	return nil, last
}

func fetchCNURL(client *http.Client, url string) ([]string, error) {
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", bookUA)
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("cn.txt: HTTP %s", resp.Status)
	}
	cidrs, err := parseCNTxt(resp.Body)
	if err != nil {
		return nil, err
	}
	if len(cidrs) == 0 {
		return nil, errors.New("cn.txt listed no China IPv4 ranges")
	}
	return cidrs, nil
}

// parseCNTxt keeps the IPv4 entries of a Loyalsoldier cn.txt file: one CIDR
// (or bare address) per line, comments and IPv6 lines skipped, deduplicated
// and sorted by address then prefix length.
func parseCNTxt(r io.Reader) ([]string, error) {
	seen := make(map[string]bool)
	var pref []netip.Prefix
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	for sc.Scan() {
		l := strings.TrimSpace(sc.Text())
		if l == "" || strings.HasPrefix(l, "#") || strings.Contains(l, ":") {
			continue
		}
		p, err := netip.ParsePrefix(l)
		if err != nil {
			a, e := netip.ParseAddr(l)
			if e != nil || !a.Is4() {
				continue
			}
			p = netip.PrefixFrom(a, 32)
		}
		if !p.IsValid() || !p.Addr().Is4() {
			continue
		}
		key := p.String()
		if seen[key] {
			continue
		}
		seen[key] = true
		pref = append(pref, p)
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	sort.Slice(pref, func(i, j int) bool {
		if c := pref[i].Addr().Compare(pref[j].Addr()); c != 0 {
			return c < 0
		}
		return pref[i].Bits() < pref[j].Bits()
	})
	cidrs := make([]string, len(pref))
	for i, p := range pref {
		cidrs[i] = p.String()
	}
	return cidrs, nil
}
