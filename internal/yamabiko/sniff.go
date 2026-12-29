// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

// clientHelloSNI reads the server name a TLS ClientHello asks for. ok is
// false while the bytes so far could still grow into a ClientHello; ok true
// means they are not one (name "") or are one and name is its answer ("" when
// the hello carries no server_name extension).
func clientHelloSNI(b []byte) (name string, ok bool) {
	if len(b) < 5 {
		return "", false
	}
	if b[0] != 0x16 || b[1] != 0x03 {
		return "", true // not a TLS handshake record
	}
	rec := int(b[3])<<8 | int(b[4])
	if rec < 4 {
		return "", true
	}
	if len(b) < 5+rec {
		return "", false // the record is still arriving
	}
	h := b[5 : 5+rec]
	if h[0] != 0x01 {
		return "", true // not a ClientHello
	}
	n := int(h[1])<<16 | int(h[2])<<8 | int(h[3])
	if len(h) < 4+n {
		return "", true // a hello spanning records: not read here
	}
	p := h[4 : 4+n]
	// version (2) and random (32)
	if len(p) < 34 {
		return "", true
	}
	p = p[34:]
	// session id
	if len(p) < 1 || len(p) < 1+int(p[0]) {
		return "", true
	}
	p = p[1+int(p[0]):]
	// cipher suites
	if len(p) < 2 {
		return "", true
	}
	cs := int(p[0])<<8 | int(p[1])
	if len(p) < 2+cs {
		return "", true
	}
	p = p[2+cs:]
	// compression methods
	if len(p) < 1 || len(p) < 1+int(p[0]) {
		return "", true
	}
	p = p[1+int(p[0]):]
	// extensions
	if len(p) < 2 {
		return "", true
	}
	ext := int(p[0])<<8 | int(p[1])
	if len(p) < 2+ext {
		return "", true
	}
	p = p[2 : 2+ext]
	for len(p) >= 4 {
		t := int(p[0])<<8 | int(p[1])
		l := int(p[2])<<8 | int(p[3])
		p = p[4:]
		if l > len(p) {
			break
		}
		if t != 0x0000 {
			p = p[l:]
			continue
		}
		// server_name: a list of (type, name)
		e := p[:l]
		if len(e) < 2 {
			return "", true
		}
		q := e[2:]
		for len(q) >= 3 {
			nt := q[0]
			nl := int(q[1])<<8 | int(q[2])
			q = q[3:]
			if nl > len(q) {
				break
			}
			if nt == 0 && nl > 0 {
				return string(q[:nl]), true
			}
			q = q[nl:]
		}
		return "", true
	}
	return "", true
}
