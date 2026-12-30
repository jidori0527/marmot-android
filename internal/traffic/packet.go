// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package traffic

import "net/netip"

// PacketFlow reads an IPv4 TCP or UDP packet's two endpoints in the direction
// the application opened the connection: local is the application's own
// socket, remote the address it dialled. With inbound the packet is one
// coming back to the application, so its destination is the application's
// side. ok is false for anything but TCP and UDP over IPv4.
func PacketFlow(pkt []byte, inbound bool) (proto, local, remote string, ok bool) {
	if len(pkt) < 20 || pkt[0]>>4 != 4 {
		return "", "", "", false
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+4 {
		return "", "", "", false
	}
	switch pkt[9] {
	case 6:
		proto = "tcp"
	case 17:
		proto = "udp"
	default:
		return "", "", "", false
	}
	src := netip.AddrFrom4([4]byte{pkt[12], pkt[13], pkt[14], pkt[15]})
	dst := netip.AddrFrom4([4]byte{pkt[16], pkt[17], pkt[18], pkt[19]})
	sport := uint16(pkt[ihl])<<8 | uint16(pkt[ihl+1])
	dport := uint16(pkt[ihl+2])<<8 | uint16(pkt[ihl+3])
	a := netip.AddrPortFrom(src, sport).String()
	b := netip.AddrPortFrom(dst, dport).String()
	if inbound {
		return proto, b, a, true
	}
	return proto, a, b, true
}
