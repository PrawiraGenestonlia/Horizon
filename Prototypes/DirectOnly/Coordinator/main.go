// This executable is deliberately local-only. No arbitrary destinations,
// application payload fields, accounts, persistence or relay protocol.
package main

import (
	"crypto/rand"
	"encoding/binary"
	"fmt"
	"net"
	"net/netip"
	"os"
	"time"

	"tailscale.com/net/stun"
)

const (
	ttl      = 5 * time.Second
	maxRooms = 64
)

var local = netip.MustParseAddr("127.0.0.1")

type ticket [32]byte

type room struct {
	expires   time.Time
	endpoints [2]netip.AddrPort
	answered  [2]bool
}

type registry struct {
	rooms map[ticket]*room
	salt  [16]byte
}

func newRegistry() *registry {
	r := &registry{rooms: make(map[ticket]*room)}
	rand.Read(r.salt[:])
	return r
}

// The only possible destination of a reply is the source of the request.
// The other endpoint contributes only its observed IP and port.
func (r *registry) reply(src netip.AddrPort, b []byte, now time.Time) ([]byte, bool) {
	if src.Addr() != local || src.Port() < 1024 {
		return nil, false
	}
	if len(b) == 20 && stun.Is(b) && binary.BigEndian.Uint32(b[:4]) == 0x00010000 {
		return stun.Response(stun.TxID(b[8:20]), src), false
	}
	// Fresh public context per one-shot process. Each paired peer can
	// independently derive the same lookup ticket without a fresh pairing.
	if len(b) == 16 && string(b[:4]) == "HZQ1" {
		answer := append([]byte("HZS1"), b[4:]...)
		return append(answer, r.salt[:]...), false
	}
	if len(b) != 51 || string(b[:4]) != "HZM1" || b[4] > 1 ||
		binary.BigEndian.Uint16(b[37:39]) != src.Port() {
		return nil, false
	}
	for id, entry := range r.rooms {
		if !now.Before(entry.expires) {
			delete(r.rooms, id)
		}
	}
	id := ticket(b[5:37])
	entry := r.rooms[id]
	if entry == nil {
		if len(r.rooms) >= maxRooms {
			return nil, false
		}
		entry = &room{expires: now.Add(ttl)}
		r.rooms[id] = entry
	}
	role := b[4]
	peer := entry.endpoints[1-role]
	if current := entry.endpoints[role]; (current.IsValid() && current != src) || src == peer {
		return nil, false
	}
	entry.endpoints[role] = src
	if !peer.IsValid() {
		return nil, false
	}
	answer := append([]byte("HZR1"), b[39:51]...)
	answer = append(answer, peer.Addr().AsSlice()...)
	entry.answered[role] = true
	return binary.BigEndian.AppendUint16(answer, peer.Port()), entry.answered[0] && entry.answered[1]
}

func run() error {
	conn, err := net.ListenUDP("udp4", net.UDPAddrFromAddrPort(netip.AddrPortFrom(local, 0)))
	if err != nil {
		return err
	}
	defer conn.Close()
	if err = conn.SetDeadline(time.Now().Add(15 * time.Second)); err != nil {
		return err
	}
	fmt.Println(conn.LocalAddr().(*net.UDPAddr).Port)
	rooms := newRegistry()
	var buf [128]byte // truncated datagrams still exceed the largest accepted request
	bindings, offers := 0, 0
	for {
		n, src, err := conn.ReadFromUDPAddrPort(buf[:])
		if err != nil {
			return err
		}
		out, finished := rooms.reply(src, buf[:n], time.Now())
		if out == nil {
			continue
		}
		if _, err = conn.WriteToUDPAddrPort(out, src); err != nil {
			return err
		}
		if n == 20 {
			bindings++
		} else if n == 51 {
			offers++
		}
		if finished {
			fmt.Printf("bindings=%d offers=%d\n", bindings, offers)
			return nil // one pair only. The test driver waits for process exit.
		}
	}
}

func main() {
	if run() != nil {
		fmt.Fprintln(os.Stderr, "Local setup unavailable or expired")
		os.Exit(1)
	}
}
