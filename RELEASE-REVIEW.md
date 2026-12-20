# Horizon 0.10.5 release review

**Decision — personal testing only.** This was a local defensive review and regression run. No external penetration test or independent security assessment was completed. The checks below cannot establish absence of vulnerabilities. Use a non-sensitive display and a trusted viewer.

| Area | Observed result | Remaining release gate |
|---|---|---|
| Identity and permissions | Loopback tests covered mutual save, decline, fresh credentials, endpoint verification and input permissions. Legacy records defaulted to manual approval. | Verify saved Keychain records, replacement, revocation and OS account transitions with separate physical devices. |
| Screen privacy | Zero frames in the automated waiting test. Restoring a display requires opt-in, a UUID match and macOS authorization. | Verify the real picker, cancel, screen switch, multiple monitors, sleep, lock, wake and permission changes. |
| Network and messages | Local discovery, private pair addressing, IPv6 link-local restrictions, resolution limits, grant synchronization and retry policy passed local checks. | Review the complete protocol and permission lifecycle independently. Test Apple peer-to-peer Wi-Fi between physical devices, a network handoff, distant private routes, lock, interruption and stale sessions. |
| Remote standby | Simulated idle gaps from one hour to 30 days covered local-only and remote-enabled grants. Synthetic tests covered passive viewer cleanup, prompt expiry, transport loss, reauthentication before media, viewer cancellation, unchanged deadline and attempt budget, passphrase rejection, display and route changes, and expiry. | Verify device lock, sleep, real display restore, revocation during transitions, long waits, private address changes and failure limits on physical devices. Independently review the protocol. |
| Voice | The bundled helper passed a synthetic tone, silence after mute, device removal and default-device checks on 0.6. | Verify current hardware, crashes, route changes, other audio clients, echo and the desired receiving app. Local apps can access the temporary virtual input. |
| Build integrity | Universal local Mac signature, simulator build, unsigned archive and development phone installation verified. | Developer ID and notarization for Mac distribution. Apple Distribution credentials and tester provisioning for iOS Ad Hoc. No external release was attempted. |
| Product quality | A physical iPhone kept one synthetic session across two app switches. Manual PiP also continued through an app switch and restored inline video. | Verify long sessions, real display motion, control restoration, lock, audio and interruptions. Physical iPad, second Mac, assistive technology, continuous real-world sessions and input-to-display latency measurements. |

The app uses classical device certificates and hybrid session key establishment. Do not claim full post-quantum authentication, anonymity, audited security, public internet connectivity or universal compatibility.

## Reproducing the baseline

A clean checkout without developer signing settings built the Mac app, the iOS simulator app and the unsigned iOS device target. The release suite passed 35 tests and the synthetic benchmark passed its stall, loss, disconnect and fresh-session checks. The long-idle tests simulate elapsed time. They do not establish overnight reliability on physical hardware.

Run the [contributor checks](CONTRIBUTING.md#run-the-checks) and follow the [tester guide](TESTER-GUIDE.md). Review [privacy boundaries](SECURITY.md) before testing with another person. Local device logs, screenshots and development journals stay outside the public repository.
