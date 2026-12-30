# Direct connection experiment

Can a saved phone and a Mac find each other with a setup service and then keep working after it shuts down? This lab checks that design locally. It lives outside both app targets. No external service is deployed.

The helper uses [Tailscale’s open-source STUN package](https://pkg.go.dev/tailscale.com/net/stun) for address discovery. [Standard Tailscale connections](https://tailscale.com/docs/reference/connection-types) can carry traffic through a relay, including when direct UDP fails. This experiment uses no tailnet, hosted Tailscale endpoint, auth key, background VPN or user account. Go is a developer dependency for the helper only.

## Run

Use a Mac with macOS 26+, Xcode with Swift 6.2+ and iOS 26+ SDKs, Python 3.10+ and Go 1.27.4+ on PATH. The first build downloads the pinned Go dependency if missing. The test itself uses only IPv4 loopback. From the repository root run

```sh
Prototypes/DirectOnly/build.sh
python3 Prototypes/DirectOnly/test.py
```

To add an iOS viewer, boot a simulator in Xcode. Substitute its name or UDID below.

```sh
Prototypes/DirectOnly/build.sh --simulator
python3 Prototypes/DirectOnly/test.py --simulator "iPhone 17e"
```

The runner installs a separate test bundle on the specified simulator, saves its result screen in `.build/direct-lab/preview.png` and removes the bundle. Keep that simulator dedicated to the test while it runs. No physical device or signing account is needed. All generated files stay outside version control.

## What happens

1. The runner creates one random 32-byte credential for a fictional pair. Both peers get the same credential in private temporary files that they read and remove. No production Keychain, display, clipboard, microphone or input permissions are used.
2. Each Swift peer opens a UDP socket on 127.0.0.1. A STUN binding exchange returns the address and port seen by the Go helper. Each peer independently derives an opaque lookup ticket from the saved credential and a fresh public value from the helper. A new attempt needs no new shared secret.
3. The helper matches opposite roles with the same ticket. It replies only to each requesting socket with the other observed endpoint. Clients reject the setup port, their own socket, non-loopback addresses and privileged ports. The helper stores up to 64 registrations in memory. A registration expires after five seconds and failed setup ends after 15 seconds.
4. The runner waits for the helper process to exit and both peers to confirm discovery. It then releases a local test barrier. Only then do the peers exchange fresh authenticated challenges directly. Each socket now has one peer destination. There is no relay or alternate send path.
5. Horizon’s own encoder, wire format and decoder carry 12 generated 1080p H.264 frames with test audio. The viewer checks each audio block and returns a synthetic pointer acknowledgement. The Mac validates the replies. No system input is generated.

## Checks and limits

| Test | Required outcome |
| --- | --- |
| Helper already offline | 12 frames decoded, 12 audio blocks verified, 12 replies received |
| Matching lookup ticket without the right credential | Neither peer approves the connection, zero frames |
| Silent peer | Proof times out, zero frames |
| Viewer disappears after the first frame | Transfer stops and no fallback is attempted |
| Fresh attempt using the same saved credential | New discovery and proof succeed |
| Offer points at the helper, this socket or a non-loopback address | Refused before peer contact |

The helper tests also check binding responses, invalid messages, room limits, expiry and fresh lookup context. Run `go test -race ./...` from `Prototypes/DirectOnly/Coordinator` for the Go race detector.

**Loopback cannot predict mobile network reachability.** There is no real NAT, cellular carrier or network handoff in these tests. The lab checks that the reflected port equals the bound port. A public network may remap ports or block direct UDP entirely. Reconnecting here starts a fresh attempt. It does not preserve an in-flight session.

## Before any internet trial

- Keep first pairing local and remote access opt-in on both devices. Preserve the awake and unlocked Mac requirement, saved permissions, revocation, biometric or passphrase verification, device identity checks and X-Wing session protection. The lab’s CryptoKit fixture is solely for synthetic probes and media.
- A public setup service would observe IP addresses, ports, matching requests and timing. Define explicit consent, metadata retention, authenticated setup, return-address checks, rate limits and abuse protections. Treat offered routes as untrusted. A compromised directory could redirect traffic or misrepresent an endpoint. Do not expose this loopback helper.
- Validate simultaneous UDP connectivity checks, NAT port changes, IPv6, packet loss, congestion and reauthentication after a path change. The current app uses TLS over TCP. A discovered UDP route cannot directly carry those sockets. Integrate a reviewed direct transport with the existing session authentication before sending real content.
- When no direct path works, stop with an actionable message. Never silently switch to a relay, change firewall or router rules, or keep the Mac awake.
