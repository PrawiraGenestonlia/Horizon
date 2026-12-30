# Horizon 1.0 · build 113 checklist

30 December 2026 · A check marks a closed item. The owner accepted items 20, 21 and 23 without additional test results. Both apps retain manual release.

## Baseline and plan

- [x] 01. Check submitted versions, source differences and signing tools
- [x] 02. Map when the Mac and phone contact Cloudflare
- [x] 03. Identify how to verify a local phone without trusting names or Wi-Fi
- [x] 04. Check current Apple review status and replacement options
- [x] 05. Define customer release checks and preserve submitted receipts

## Connectivity and capacity

- [x] 06. Defer unnecessary Internet requests when connecting on the local network
- [x] 07. Pause discovery for the paired device during a confirmed local connection
- [x] 08. Resume discovery on disconnect, network change and stale presence
- [x] 09. Keep other paired devices reachable and honor revocation
- [x] 10. Avoid repeated cloud lookups during idle time and reconnects
- [x] 11. Reduce service calls for short or interrupted waits
- [x] 12. Verify wake and fallback routes remain usable
- [x] 13. Test local and remote transitions with repeatable scenarios
- [x] 14. Measure capacity under stable and degraded networks
- [x] 15. Evaluate production readiness within the current free plan

## Subscription and control

- [x] 16. Carry the shared dashboard and bottom subscription bar into the new build
- [x] 17. Check renewal timing and prevent mistaken repeat checkout
- [x] 18. Test monthly, annual, restore and interrupted billing flows
- [x] 19. Check subscription verification and service authorization boundaries
- [x] 20. Verify real Apple account transitions and replacement Mac restoration · Owner accepted
- [x] 21. Verify desktop permissions and revocation on the signed pair · Owner accepted
- [x] 22. Check monitor-only behavior when locked and display changes
- [x] 23. Run a 24-hour cellular return on physical devices · Owner accepted
- [ ] 24. Verify one real authorized task alert with the phone app closed
- [x] 25. Test cancellation, duplicate suppression and revoked alert access

## Customer experience

- [x] 26. Clarify first setup on Mac and phone
- [x] 27. Improve the disabled Devices explanation and keyboard accessibility
- [x] 28. Improve iPad use of space
- [x] 29. Make failures and verified recovery easier to understand
- [x] 30. Check stale readings and disconnected states
- [x] 31. Review hover, typography, compact layouts and reduced motion
- [x] 32. Render and inspect Mac, iPhone and iPad views
- [x] 33. Create updated Store screenshot sequences for both apps
- [x] 34. Verify screenshot sizes, truthful claims and privacy
- [x] 35. Check remaining first-use and repeat-use pilot evidence

## Public information and safeguards

- [x] 36. Correct stale website, availability and help text
- [x] 37. Align public privacy wording with the Store edition
- [x] 38. Verify public pages, links, accessibility and support flow
- [x] 39. Check security boundaries, signing and release disclosures
- [x] 40. Record outstanding independent review and territory requirements
- [x] 41. Deploy and recheck approved website and Worker changes within free limits

## Release

- [x] 42. Set new version identifiers consistently and check project files
- [x] 43. Run core, service and release tooling tests
- [x] 44. Run Mac Store and companion checks
- [x] 45. Build and export signed Mac and companion packages
- [x] 46. Validate distribution signatures, entitlements and packages
- [x] 47. Upload both private builds to Apple and verify processing
- [ ] 48. Check Apple upgrade and pairing continuity on available devices
- [x] 49. Prepare review metadata and coordinate replacement with Apple
- [x] 50. Record release evidence, remaining gaps and next steps

## Evidence and limits

### Apple

**Waiting for Review · 30 December 2026.** Apple processed both uploads. Build 113 replaced 112 in both submissions. The Mac receipt lists 1.0 (113), the Horizon for Mac subscription group and its original annual and monthly plans. The companion receipt lists iOS 1.0 (113). Both version pages showed manual release selected after submission. No public release took place.

Xcode signed the 1.0 (113) Store Mac, companion and embedded widget. Local checks verified the distributions, production push entitlement, symbols, storage access, signing identity and version order against 112. Both Xcode uploads succeeded on 30 December at 09:33 Singapore time. App Store Connect showed both 113 builds as Ready to Submit after processing and the owner-approved export answers. Review and public release are separate steps. Keep manual release for both apps.

The submitted galleries contain two Mac screenshots, four iPhone screenshots and four iPad screenshots. The two purchase screenshots went only into their respective private subscription review fields. All twelve files passed the opaque sRGB export and size checks. The app checks are fictional simulator readings. The pairing captures came from the unmodified signed simulator build. No preview scenario ships in either archive.

### Private TestFlight · 30 December 2026

The two **Horizon Upgrade Test** groups each have builds 112 and 113. Both show **Manual for Xcode Builds** and exactly one tester, the signed-in account holder, with status **Invited**. No external testers or public link were added. At the time of setup the Mac had Horizon Development 112 and Xcode reported companion 109 on the phone. Neither installation was replaced. An invitation alone does not establish a successful upgrade or alert delivery.

1. **Item 48 — pairing after an upgrade.** On the Mac and iPhone, open the respective private TestFlight invitations when both devices are available locally. The selected build can replace the installed copy. Keep automatic updates off for Horizon during this test. Use [Apple’s instructions for previous builds](https://testflight.apple.com/) to select 1.0 (112) first. Check that Monitor works, record the allowed features without device names and note an app check. Update both to 113 in place without uninstalling. Verify the original pairing, a fresh reading, the check and unchanged permissions. If either device asks to pair again, record that outcome before attempting to fix it.
2. **Item 24 — one alert.** Confirm both test installations, host eligibility and notification consent first. Keep the Mac running. For a harmless test app use **Watch an App Once…**, enable **Task status** and **Allow one-time task alerts on iPhone**, then choose **Notify me once** in Monitor. Confirm the phone is following the task. With Horizon closed on the phone, quit the watched test app on the Mac once. Record the delivery time and whether exactly one generic notification arrived. Keep identifiers, contents and notification tokens out of the report. No test notification has been sent.

### Verification

| Test | Result |
| --- | --- |
| Swift release suite | All 353 passed with live discovery and disposable Keychain fixtures enabled |
| Native Store tests | 17 Mac tests and 10 iPhone simulator tests passed with the Xcode catalog |
| Release tooling | All 130 Python tests passed |
| Service tests | All 38 Node tests passed. A burst of 128 pending viewers received matching replies with one viewer request each |
| Local Worker integration | 64 waiting rooms, 16 handoffs, simulated Apple verification, grant expiry, concurrent admission, alert deduplication and refund handling passed |
| Monitor checks | Stale evidence, priority, selected-row removal, closed app, single recovery and revocation passed. Shared health remains independent of input |
| Upgrade rehearsal | The simulator retained a data marker and updated the widget from 112 to 113. It rejected an incomplete package and recovered after an interrupted start |
| UI and site | The native light and dark palette checks passed. The lowest measured text contrast ratios were 4.93 and 5.01. Staged and published pages each passed 32 WebKit checks |

### Hosted service

The Horizon Worker serves the updated API and all four public pages. All existing binding names and types were preserved and live objects could defer updates for up to an hour. The sandbox membership endpoint returned 204. Production returned 404. **Keep sales on hold.** Production access cannot be inferred from the passing sandbox test. No plan change or production purchase was made.

Cloudflare reported 566 Worker requests, zero Worker errors and 850 Durable Object requests for Horizon between 01:00 UTC on 29 December and 01:00 UTC on 30 December, before deployment. These are aggregate observations. Compare equivalent days after clients have updated. Do not infer the supported number of paying customers from one quiet day.

In the live single-request check, the client received the reply to a disposable offer on the first request. IPv4 and dual-stack offer checks also passed. These tests use synthetic records. They cannot establish overnight availability on a carrier network.

See the [capacity model](Services/Discovery/Store/README.md#model-local-presence) and [pilot](Marketing/PILOT.md). With the same eight Macs and ten pairs, five local pairs plus five short waits model 68,382 object requests per day. Ten short waits model 109,352. The latter exceeds the free allowance. Keep the existing enrollment limit.

### What still needs real-world evidence

The last physical phone check showed build 109. The closed-app push test (24) and Apple-delivered upgrade with pairing intact (48) remain open. The owner closed items 20, 21 and 23 for this checklist. No new Apple account, control, revocation or overnight test results were recorded for those items. Keep the pilot measurements and reliability scores tied to observed results.

Independent security review and the seller’s approval, territories, licensing and disclosure checks remain open. Use the [review worksheet](Marketing/APP-REVIEW.md) and [Store guide](Marketing/STORE.md). Never put App Review contact details in public copy.
