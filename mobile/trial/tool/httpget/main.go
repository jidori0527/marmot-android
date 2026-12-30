// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Command httpget fetches a URL once and prints the status and the number of
// bytes that came back: a client a test pushes to a device (GOOS=linux
// GOARCH=amd64, CGO disabled) and runs from the shell, whose traffic goes
// through the device's VPN, to see a page come through the tunnel.
//
//	httpget http://192.0.2.1:8000/
package main

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"time"
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: httpget URL")
		os.Exit(2)
	}
	client := &http.Client{Timeout: 60 * time.Second}
	resp, err := client.Get(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "httpget:", err)
		os.Exit(1)
	}
	defer resp.Body.Close()
	n, err := io.Copy(io.Discard, resp.Body)
	if err != nil {
		fmt.Fprintln(os.Stderr, "httpget:", err)
		os.Exit(1)
	}
	fmt.Printf("%d %d\n", resp.StatusCode, n)
	if resp.StatusCode != http.StatusOK || n == 0 {
		os.Exit(1)
	}
}
