package main

import (
	"bytes"
	"encoding/binary"
	"net/netip"
	"testing"
	"time"

	"tailscale.com/net/stun"
)

var (
	a = netip.AddrPortFrom(local, 43000)
	b = netip.AddrPortFrom(local, 43001)
	c = netip.AddrPortFrom(local, 43002)
)

func meet(src netip.AddrPort, role, id byte) []byte {
	msg := append([]byte("HZM1"), role)
	msg = append(msg, bytes.Repeat([]byte{id}, 32)...)
	msg = binary.BigEndian.AppendUint16(msg, src.Port())
	return append(msg, bytes.Repeat([]byte{role + 1}, 12)...)
}

func TestBinding(t *testing.T) {
	id := stun.NewTxID()
	msg := append([]byte{0, 1, 0, 0, 0x21, 0x12, 0xa4, 0x42}, id[:]...)
	reply, done := newRegistry().reply(a, msg, time.Now())
	got, addr, err := stun.ParseResponse(reply)
	if done || err != nil || got != id || addr != a {
		t.Fatal("incorrect binding")
	}
}

func TestDiscovery(t *testing.T) {
	rooms := newRegistry()
	now := time.Now()
	silent := func(src netip.AddrPort, req []byte) {
		t.Helper()
		if reply, done := rooms.reply(src, req, now); reply != nil || done {
			t.Fatal("unexpected offer")
		}
	}
	silent(a, meet(a, 0, 7))
	silent(c, meet(c, 0, 7)) // occupied slot
	silent(a, meet(a, 1, 7)) // same socket
	silent(b, meet(b, 1, 8)) // unrelated ticket
	silent(c, meet(b, 1, 7)) // claimed port
	silent(b, meet(b, 2, 7))
	silent(b, append(meet(b, 1, 7), 1))
	silent(b, bytes.Repeat([]byte{1}, 1100))
	silent(netip.MustParseAddrPort("192.0.2.1:43001"), meet(b, 1, 7))
	check := func(src, peer netip.AddrPort, role byte, expected bool) {
		t.Helper()
		msg := meet(src, role, 7)
		reply, done := rooms.reply(src, msg, now)
		if done != expected || len(reply) != 22 || string(reply[:4]) != "HZR1" ||
			!bytes.Equal(reply[4:16], msg[39:]) || !bytes.Equal(reply[16:20], peer.Addr().AsSlice()) ||
			binary.BigEndian.Uint16(reply[20:]) != peer.Port() {
			t.Fatal("incorrect discovery reply")
		}
	}
	check(b, a, 1, false)
	check(b, a, 1, false)
	check(a, b, 0, true)
}

func TestExpiryAndBound(t *testing.T) {
	rooms := newRegistry()
	now := time.Now()
	for i := 0; i < maxRooms+3; i++ {
		rooms.reply(a, meet(a, 0, byte(i)), now)
	}
	if len(rooms.rooms) != maxRooms {
		t.Fatal("registry overflow")
	}
	rooms.reply(a, meet(a, 0, 0), now.Add(ttl-time.Second))
	out, _ := rooms.reply(b, meet(b, 1, 0), now.Add(ttl))
	if out != nil || len(rooms.rooms) != 1 {
		t.Fatal("registration persisted after expiry")
	}
}

func TestContext(t *testing.T) {
	run := newRegistry()
	request := append([]byte("HZQ1"), make([]byte, 12)...)
	first, _ := run.reply(a, request, time.Now())
	second, _ := run.reply(b, request, time.Now())
	fresh, _ := newRegistry().reply(a, request, time.Now())
	if len(first) != 32 || string(first[:4]) != "HZS1" || !bytes.Equal(first, second) ||
		bytes.Equal(first, fresh) || len(run.rooms) != 0 {
		t.Fatal("invalid setup context")
	}
}
