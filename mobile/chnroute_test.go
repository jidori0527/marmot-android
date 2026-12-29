// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package mobile

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestChnrouteInfoEmbedded(t *testing.T) {
	parts := strings.Split(ChnrouteInfo(), "|")
	if len(parts) != 2 {
		t.Fatalf("info = %q, want date|count", ChnrouteInfo())
	}
	if parts[0] == "" {
		t.Errorf("embedded rule book carries no date")
	}
	if _, err := time.Parse("2006-01-02", parts[0]); err != nil {
		t.Errorf("date %q: %v", parts[0], err)
	}
	if n := len(book.cidrs); n < 4000 {
		t.Errorf("only %d CIDRs", n)
	}
}

func TestSetDataDirUsesRefreshedBook(t *testing.T) {
	book.Lock()
	oldDate, oldCidrs, oldPath := book.date, book.cidrs, book.path
	book.Unlock()
	t.Cleanup(func() {
		book.Lock()
		book.date, book.cidrs, book.path = oldDate, oldCidrs, oldPath
		book.Unlock()
		resetChina()
	})

	dir := t.TempDir()
	// A book too small to be a real list is ignored.
	small := filepath.Join(dir, bookFile)
	if err := os.WriteFile(small, []byte("# date: 2026-01-01\n1.2.3.0/24\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	SetDataDir(dir)
	if got := len(book.cidrs); got < 4000 {
		t.Fatalf("tiny book was accepted (%d cidrs)", got)
	}

	var b strings.Builder
	b.WriteString("# date: 2026-01-02\n")
	for i := 0; i < 1200; i++ {
		b.WriteString("1.2.3.0/24\n")
	}
	if err := os.WriteFile(small, []byte(b.String()), 0o600); err != nil {
		t.Fatal(err)
	}
	SetDataDir(dir)
	if got, want := ChnrouteInfo(), "2026-01-02|1200"; got != want {
		t.Errorf("info = %q, want %q", got, want)
	}
}
