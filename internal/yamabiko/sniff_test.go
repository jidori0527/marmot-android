// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"testing"

	"github.com/AFK-in-RL/yamabiko/internal/traffic"
)

// clientHelloBytes builds a TLS ClientHello record, with a server_name
// extension when sni is not empty.
func clientHelloBytes(sni string) []byte {
	var ext []byte
	if sni != "" {
		name := []byte(sni)
		entry := append([]byte{0x00, byte(len(name) >> 8), byte(len(name))}, name...)
		list := append([]byte{byte(len(entry) >> 8), byte(len(entry))}, entry...)
		ext = append([]byte{0x00, 0x00, byte(len(list) >> 8), byte(len(list))}, list...)
	}
	var body []byte
	body = append(body, 0x03, 0x03)
	body = append(body, make([]byte, 32)...)
	body = append(body, 0x00)                   // session id
	body = append(body, 0x00, 0x02, 0x00, 0x2f) // cipher suites
	body = append(body, 0x01, 0x00)             // compression methods
	body = append(body, byte(len(ext)>>8), byte(len(ext)))
	body = append(body, ext...)
	hs := append([]byte{0x01, byte(len(body) >> 16), byte(len(body) >> 8), byte(len(body))}, body...)
	return append([]byte{0x16, 0x03, 0x01, byte(len(hs) >> 8), byte(len(hs))}, hs...)
}

func TestClientHelloSNI(t *testing.T) {
	full := clientHelloBytes("chatgpt.com")
	if name, ok := clientHelloSNI(full); !ok || name != "chatgpt.com" {
		t.Fatalf("name = %q ok=%v", name, ok)
	}
	// Partial bytes are not a final answer yet.
	if name, ok := clientHelloSNI(full[:20]); ok || name != "" {
		t.Fatalf("partial: name=%q ok=%v", name, ok)
	}
	// Something else entirely is answered at once.
	if name, ok := clientHelloSNI([]byte("GET / HTTP/1.1\r\n")); !ok || name != "" {
		t.Fatalf("plain http: name=%q ok=%v", name, ok)
	}
	// A hello without the extension answers, with no name.
	if name, ok := clientHelloSNI(clientHelloBytes("")); !ok || name != "" {
		t.Fatalf("no sni: name=%q ok=%v", name, ok)
	}
}

func TestMeterConnSniffsTheNameOutOfTheFirstWrite(t *testing.T) {
	m := traffic.New()
	c := &meterConn{m: m, host: "104.18.1.1", route: "proxy", sni: true}
	c.firstBytes(clientHelloBytes("chatgpt.com"))
	m.Add("104.18.1.1", "proxy", 1, 0)
	s := m.Snapshot()
	if len(s.Hosts) != 1 || s.Hosts[0].Host != "chatgpt.com" {
		t.Fatalf("hosts = %+v", s.Hosts)
	}
}
