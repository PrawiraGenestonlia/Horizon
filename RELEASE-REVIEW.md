# Horizon 1.0 · build 114

**30 December 2026 · Waiting for Review. Hold public sales.** Mac and companion replaced 113. Apple confirmed all four Mac items and the free companion are waiting for review. Manual release remains selected for both. See [submission records](Marketing/APP-REVIEW.md) for the TestFlight groups and product details.

- **Mac.** The sidebar clears the window controls. Hosting notices occupy the bottom of the content column. The device row keeps a single action during editing. Desktop and Health & power share a scrolling settings sheet with a fixed footer. History uses a minute pointer. Home server is the only mode. Desktop, Monitor and input permissions remain separate.
- **Audio.** Audio capture runs on its own queue. The sender and player bound pending audio by duration. Playback primes to absorb variation in packet timing, including larger fallback packets. Tests exercised jitter, actual offline rendering, rebuffering and clearing queued audio on pause.
- **Verification.** 357 Swift tests, 18 Mac Store tests, 10 iOS simulator tests, 130 release tooling tests, 38 service tests and 32 WebKit checks passed. The 113 to 114 simulator upgrade retained the test data marker and updated the widget. The signed packages passed the identity and storage access checks for all three targets.
- **Before release.** Test the signed upgrade on physical devices, including Keychain continuity, a restored subscription, pairing and a closed-app alert. Listen to a live remote session through the phone speaker and Bluetooth using both direct and fallback connections. Check speech through a short network stall, mute, resume and disconnect. The hosted service and public site remain at 113. Production verification, field checks and independent review remain open.

# Horizon 1.0 · build 113 · superseded by 114

**30 December 2026 · Withdrawn for replacement.** Both 113 uploads cleared processing and replaced 112 in App Review. The Mac receipt lists the app, subscription group and both plans. The companion receipt lists the app for iPhone and iPad. At submission both version pages confirmed manual release. See the [checklist](RELEASE-113.md) for the remaining device tests.

The phone now answers a paired Mac on the local network. The Mac can pause that viewer’s Internet search, and the hosted service can return a direct reply in the original request. The separate Store control grants, billing eligibility, recovery limits and locked display rules still apply.

The 113 service and four public pages are live. Production verification is intentionally off. The sandbox endpoint responds. Complete the physical tests, independent review and paid service verification before making the apps available.

# Horizon 1.0 · build 112

**30 December 2026 · Superseded.** The developer withdrew both 112 submissions to replace them with 113. The notes below describe the original submissions. See the [submission record](Marketing/APP-REVIEW.md) and [encryption inventory](Marketing/EXPORT-REVIEW.md).

## Submitted candidate

- **App Store Connect.** Apple confirmed four Mac items and one companion item. The two statuses were Waiting for Review. No public release was requested from the review queue.
- **Hosted services.** The 30 December read-only check returned 204 for test subscription verification and 404 for production. The four public pages matched the staged files. Subscription validation for customer fallback and alerts remains closed. Direct connections use a separate path.

- **Local cleanup after upload.** Only Horizon Development is installed for Xcode and subscription tests. The earlier standalone app, its login item and closed-lid service were retired. Both original app checks passed after re-adding them in Development. The paired phone and keyboard permission remained available. No new grant or purchase was made. Apple’s test history later verified monthly expiry, so paid hosting paused. The registered test build and Store release use the same app identifier.
- **Naming checks.** Xcode’s local builds use Horizon Development. A new unsigned archive confirmed the release name Horizon. It does not replace the signed packages already uploaded. Future customer distribution and updates go through the Mac App Store.

- **Mac dashboard.** The sidebar uses native selection. Mac rows keep highlights inside the hit area and line up disclosure details with the title. Network, Trends and Alerts now share the reading surface. The Home shortcut and Health → Checks open the app picker directly. The local Health window can add an app check even when hosting is paused. Other check types remain in the main dashboard.
- **Before consolidation.** Both signed Mac copies launched. The regular copy still showed two passing checks. The separate Store test copy offered Add App Check and Other Checks with no entries. Searching for Finder and selecting it enabled Add Check. Escape canceled without saving. The automated picker test saved and restored a synthetic check in separate preferences and rejected a duplicate. No real check was added or copied between editions. At the compact width, the most common background colour in Network, Trends, Alerts and Checks matched Overview in each appearance.
- **Restore Purchases.** A slow Apple response on build 109 left the test app on Restoring. Build 110 explains the delay after 12 seconds. Check Again rereads entitlements without another sign-in, payment or permission request. Repeated clicks across windows cannot start a second checkout. A reply from a stopped session cannot overwrite the next request.
- **Original test installs.** The signed development packages passed profile checks. The Store test Mac updated from 111 to 112 and retained its pairing. The regular installation updated from 107 to 112 with its own signing identity and optional hardware features. Xcode could not reach the iPhone for this update. Distribution signing, symbols and upgrade checks passed for the Mac, companion and widget. A live TestFlight upgrade still needs testing.
- **Evidence.** The Singapore test storefront returned both plans. Apple’s signed history verified the annual trial, renewal and expiry. After an initially delayed result, a read-only check verified the monthly purchase and a later renewal with active access. No repeat checkout was needed. The test welcome screen on build 111 showed paused hosting after a recent positive entitlement check. Build 112 returned to Ready to connect without another purchase. A fresh check on 112 verified the monthly purchase, matching renewal and current access. Verify the renewal boundary separately before launch.
- **Service.** The test service verified the monthly purchase with Apple and approved one connection-only request from the signed test host. Production enrollment stayed closed. The test permits one host. Neither Apple server notifications nor delivery of a phone alert was tested.
- **Control.** After relaunch on build 110 the Mac recognized input permission. The owner explicitly enabled Keyboard and mouse for one paired phone and confirmed both clicks and typing from that phone. Build 111 added guidance for relaunch and per-device approval. Keep operating system access separate from the individual phone grant. See [Apple’s permission update](https://developer.apple.com/news/?id=oqng0zjk).
- **Tests.** Swift reported 350 tests with seven skips and no failures. Skips cover live network trials and device identity or pairing tests. All 13 Mac Store tests including interface checks and simulated subscriptions, 125 release tool tests, 35 service tests and 32 staged WebKit checks passed. A real Swift client talked to a local Worker using simulated Apple responses. Tests covered delayed approval, duplicate alerts, two simultaneous hosts, withdrawal during lookup and termination of an active fallback connection. The updated help page has not been deployed.

## P0 · Before public release

1. **Payments and service access.** Verify restore, billing grace, cancellation and refund against Apple. Use the [read-only check](Marketing/STORE.md#check-the-sandbox-catalog) for a delayed result. Confirm a replacement Mac can restore without inheriting device permissions. Keep production closed.
2. **Control.** Repeat the phone input test after a TestFlight upgrade on an isolated Mac. Use **Connection → Advanced → Test Control** to confirm a click and keystroke. Withdraw access and verify input stops. A preflight, personal edition or Monitor session cannot demonstrate Store desktop control.
3. **Distribution.** Check both review outcomes and subscription approvals. Confirm seller verification, supported territories, real TestFlight upgrade and production push delivery before opening sales. Complete production service verification for the paid features. Keep both versions on manual release until these checks are resolved.

## P1 · Reliability and release evidence

- Run the [Store pilot](Marketing/PILOT.md). Include a 24-hour return on cellular, locked monitoring, sleep of an approved display, removal of an external display, handoff, lost-device revocation and upgrades. Report desktop, control and Monitor outcomes separately. Keep unsupported headless desktop and lock-screen claims out of the listing.
- Test one approved generic alert on a consenting physical phone with the app closed and a matching production-signed pair. The development companion omits production push. Provider acceptance alone cannot confirm delivery.
- Confirm real daily load, peak and free capacity before increasing the pilot. The current one-host guard precludes a two-Mac live test. Finish independent security, privacy, licensing and legal review. Keep the first subscription offer and customer-facing feature claims aligned with the Store edition.

---

## Historical review · 0.48.8 · build 107

**29 December 2026 · Hold sales.** The personal Mac and iPhone apps are installed. The two App Store packages were signed and checked locally. Build 106 remains the most recent upload. The [submission worksheet](Marketing/APP-REVIEW.md) records what still needs review.

## Evidence for this candidate

- **Control remains a blocker.** On macOS 27.3.1 the registered, sandboxed app reported view only after a permission request, recheck and relaunch. Xcode also reported no event permission and sent no diagnostic events. The two local apps have distinct signing identities. The test app now identifies itself as **Horizon Store Test**. Use its own permission result. Never infer input from a working personal app or from a successful screen stream. No permissions were reset.
- **Purchases.** Repeated simulated refunds exposed a brief reopening during startup. Horizon now checks signed withdrawals in the queue, status updates and recent transactions. A returning subscription needs a second matching entitlement read after two seconds. A timer cannot grant access. The final version passed 20 focused refund runs and 16 runs of the eight Store host tests. Test both durations against Apple before sale. The read-only Singapore test confirmed both products and historical annual trial, renewal and expiry.
- **Host service.** The Store client checks the exact endpoint, environment and response, keeps personal credentials separate and expires access even when a renewal stalls. The native test client reached a local Worker with synthetic billing and push. Duplicate and withdrawn requests were refused. Both public membership endpoints still returned 404. Existing personal connections do not establish subscriber access.
- **Verification.** 343 Swift tests, 97 release-tool tests and 33 service tests passed. The separate native subscription and encrypted fallback tests ran over loopback. Simulated waiting, replacement and bidirectional isolation were exercised with up to 64 rooms. The Mac, companion and widget passed signed upgrade checks against 106. A simulator upgrade preserved its marker, recovered after interruption and rejected incomplete packaging.
- **Support.** Both website copies passed 32 layout checks. Public content and privacy version still differ from the staged files. See the [deployment checks](Marketing/LAUNCH.md#checking-the-public-beta).

## Remaining release checks

1. Demonstrate authorized keyboard and mouse input on the Store build with a paired phone, or revise the release scope. Test consent withdrawal, monitoring-only access and an absent approved screen. Desktop access requires an unlocked console and an approved display.
2. Use an authorized replacement purchase key for isolated sandbox verification. Test monthly purchase, billing grace, cancellation, refund, expiry, second-Mac restore and withdrawal of active service. Verify an opted-in notification with the companion closed.
3. Complete the [physical pilot](Marketing/PILOT.md), including a full day away, and confirm live capacity before admitting paying customers. A 25-hour time simulation cannot confirm an actual overnight connection.
4. Review service privacy, security, licensing, seller status and [export compliance](Marketing/EXPORT-REVIEW.md). Confirm version alignment, signed upgrades through TestFlight, subscription review materials and both App Review decisions.

---

## Historical review · 0.48.7 · build 106

**28 December 2026 · Uploaded to Apple · Sales on hold.** The distribution path is the Mac App Store with a free iPhone companion. The personal development copies launched on the Mac and iPhone. Xcode validated and uploaded both 0.48.7 (106) archives with symbols. Neither app has been submitted for App Review. Check processing, export compliance and the [submission worksheet](Marketing/APP-REVIEW.md) before adding the builds.

## What changed

- **Phone view.** A single, attended Mac window can use the phone’s portrait video format. It stays view-only and silent. With approved desktop control, **Desktop size → Fit Front Window** zooms locally within the authorized display. The full desktop remains shared. **Fit** resets it. No virtual display is created.
- **Power.** The Store edition shows a closed-MacBook setup guide, power and external screen detection, and a separate check of the authorized display. macOS manages lid sleep. The idle-sleep request ends on unplugging, excessive heat or the end of hosting. No privileged helper is registered. A missing display still prevents desktop access.
- **Health.** Public power source readings include battery current, voltage, temperature and adapter rating when provided. On the development Mac the check found current and voltage. It found no public battery temperature or adapter rating. Verify availability again on each supported configuration. Do not advertise CPU die temperatures or fan speeds.
- **Purchases.** The app waits for a verified entitlement when a purchase arrives first, blocks duplicate checkout during confirmation and checks for late renewals without moving the access deadline. Apple’s signed test history confirmed an annual trial, renewal, later expiry and no repeat trial. No real payment was taken.
- **Long waits.** When short, held or buffered requests are working, a fresh socket can be tried at an overlapping room change. Failed probes back off for an hour. The existing listener continues while the new room opens. A simulated 25-hour run passed. Real carrier performance remains open.

## Release evidence

- **Signed products.** Both package checksums and the installed Mac executable matched. The Mac, iPhone and widget passed signature, symbol, profile, version and access checks against 105. The iPhone distribution package passed the production push entitlement check. Development installations do not establish TestFlight behavior.
- **Regression tests.** 336 Swift cases including five isolated pairing checks and two public discovery checks run separately, 92 release-tool tests, 33 service tests and five simulated purchase tests passed. The iPhone simulator preserved an app data marker through an upgrade from 104, rejected incomplete packaging and recovered after an interrupted launch.
- **Service.** Local tests covered two-Mac registration, simulated refund and alert handling, active fallback withdrawal, listener replacement and 64 simultaneous waiting rooms. The candidate bundle was previewed locally. The public beta has no live Store billing verifier.

## P0 · Before charging

| Area | Still required |
| --- | --- |
| Apple | Resolve the [two encryption decisions](Marketing/EXPORT-REVIEW.md) after review. Align app version, regions and seller eligibility. Validate the candidate through Apple before any public release. |
| Billing | Use an authorized replacement In-App Purchase key and the isolated test path with the matching notice. Verify a real monthly test purchase, grace, cancellation, refund, second-Mac restore, hosted approval and withdrawal. An annual test on one Mac cannot verify these. |
| Access | Complete the [overnight test](Marketing/PILOT.md) on real cellular. Verify fresh monitoring and an approved unlocked desktop separately, with a sleeping display, an absent external monitor, an approved backup and the closed-lid setup. Confirm actual pointer and keyboard behavior on the Store build. |
| Review | Complete independent security review of signed products and hosting. Close findings. Review privacy, licensing, terms and export requirements with the responsible owners. |

## P1 · Before expanding

- Check clean installation and in-place updates on actual Store installations, including widget, grants and stored pairings. Verify closed-app notification delivery with one approved phone and host, then exercise token rotation and withdrawal.
- The [modeled workload](Services/Discovery/Store/README.md) with ten short waits uses 108,776 daily object requests. At most six of those ten pairs can remain on that route under the modeled reserve. Keep the pilot small and measure CPU, shared traffic, timeouts and live quotas before any expansion.
- Complete [listing and support checks](Marketing/APP-REVIEW.md), hardware and accessibility testing, and the private first-use and return trials. The rendered Mac plan sheets use simulated US prices and require review before submission.

---

## Historical review · 0.48.6 · build 105

**27 December 2026 · Continue private testing. Hold sales.** The [beta](https://horizon.x-dream.tech/), [support](https://horizon.x-dream.tech/help) and [privacy](https://horizon.x-dream.tech/privacy) pages are live. The deployed service has no subscription endpoints. The Mac offer remains one subscription at US$4.99 monthly or US$49.99 yearly with an eligible two-week trial and a free companion.

## Verified in this candidate

- **Private distribution.** Xcode signed, validated and uploaded the Mac and iPhone apps. Apple completed processing both builds, including the iPhone widget. Both TestFlight entries show **Missing Compliance**. The encryption decisions remain open for review. Nobody has been invited and neither app has been submitted for review or released.
- **Two release fixes.** Apple rejected a Mac installer with owner-only signature files. A fresh archive and export with standard file permissions inside private staging passed validation. The installer check now verifies ordinary user access. The iPhone passed validation but failed processing for two Siri descriptions in build 104. The generated metadata check reproduced ITMS-90626 on 104 and passed on 105. Existing spoken phrases and authorization requirements remain intact.
- **Upgrade and installation.** Verified both local distribution package checksums, matching symbols, effective permissions, production notification entitlement and three signed identities against the prior build. The separate personal Mac and iPhone apps were updated to 105 and launched. Those development installs do not exercise TestFlight updates or production push.
- **Store setup.** Both app downloads are free. Each private Mac plan covers all 175 current storefronts with localized prices, the US prices above and an eligible two-week introductory offer in one subscription group. Future storefronts are excluded. Both plans are in Prepare for Submission. App availability is separate and remains unset. The seller agreements, banking and tax records show active or complete. The Digital Services Act review is still pending.
- **Mac registration.** Kept all four existing devices and registered the development Mac under a shorter label. Both the development app and its separate catalog test host passed signature, device and provisioning checks.
- **Tests.** 424 checks passed. The 330 Swift tests include five temporary pairing tests and two live discovery checks run separately. Another 88 release checks, five simulated Mac StoreKit tests and the signed Apple catalog check passed.
- **Apple pricing.** Running HorizonSandbox with local testing off restored Apple’s sandbox. The signed check verified both products, their shared group, two-week offers and Singapore prices of S$6.98 a month and S$69.98 a year.
- **Annual trial and renewal.** Apple’s no-charge test checkout opened the development app’s dashboard. Read-only checks verified the original annual trial and a later renewal on the same subscription. Access was active during the trial and after renewal. The group no longer offered another introductory trial. The same check rejected missing transaction evidence before checkout. No real charge or service enrollment occurred.

## Evidence retained from build 104

- **452 automated cases.** 328 local Swift cases plus two public discovery checks, 79 release tool cases, 33 service cases, five Mac StoreKit cases and five more in the iOS simulator. Repeat runs and stress exercises are separate.
- **Connections.** Rapid network changes could block a new listener for 30 seconds. The earlier policy reproduced HTTP 409. The revised policy accepted a newer signed request from the same host without expanding the two-slot limit. The local test ran six waits in each of 16 rooms alongside 48 other rooms. A separate benchmark completed 200 local connections. The iOS simulator returned to the original stream and acknowledged new video after 290 seconds away.
- **Live beta.** Verified nine existing bindings after rollout. Two live discovery checks and an encrypted session exercise with disposable peers passed. The latter used a socket and four HTTPS modes. The service exchanged synthetic readings and video. It did not use a real carrier switch or customer screen.
- **Display recovery.** A saved screen missing at startup can offer **Try waking display**. The host rechecks current approval and stable display identity. Monitoring alone cannot wake a screen. The Store version still needs a usable display.
- **Alerts and billing.** A full list of four followers shows a reason. The host rechecks permission for each recipient. Separate simulations checked duplicates, expiry, revocation, throttling, provider errors, refunds and withdrawal during a fallback session. The staged subscription service matched a repeated build and an offline deployment preview.
- **Update and support.** Signed app identities and storage permissions matched build 103. A simulated companion upgrade kept test data and the widget, rejected an incomplete app and recovered from an interrupted start. WebKit passed 32 layouts locally and 32 on the public beta. All seven images matched. Cloudflare appended a browser check to the four HTML responses. Their other content matched. GitHub Issues and private security reporting were enabled.

## Required before taking payments

1. **Distribution.** Resolve both encryption declarations after export review. Align the draft 1.0 listings with the intended release version, confirm distribution regions for the apps and finish subscription review materials. Exercise [Store updates](Marketing/STORE.md) on Mac and iPhone. Check receipts, Keychain, permissions, pairing and recovery.
2. **Subscriptions and alerts.** Test the monthly purchase, billing grace, cancellation, second-Mac restore, expiry and refund. Verify hosted membership separately with the isolated service and its authorized billing credentials. Prove one approved alert can arrive with the companion closed.
3. **Field testing.** Use the [pilot](Marketing/PILOT.md) for setup, verified 24-hour cellular returns and network changes. Check an already unlocked desktop separately, including input, sleeping display, external display loss and approved backup. Leave unattended Mac unlock outside these scores.
4. **Capacity.** Start with one Mac and one pairing. The [planning example](Services/Discovery/Store/README.md) with eight Macs, ten short-wait pairs and 100 alert attempts needs 108,296 daily Durable Object requests. This exceeds the free allowance. Measure shared usage, peak CPU and failure recovery before expansion.
5. **Trust.** Complete independent review of signed apps and [service security](SECURITY.md). Reconcile the [listing and privacy worksheet](Marketing/APP-REVIEW.md) with actual hosting, rights, terms and export decisions. Verify the support response process before charging customers.

---

## Historical review · 0.48.5 · build 103

**27 December 2026 · Keep sales on hold.** Both Mac and iPhone archives passed local checks with development signatures, including the embedded widget. Xcode could not access its saved Apple sign-in for either App Store export. Nothing was submitted. The Mac offers one subscription billed at US$4.99 monthly or US$49.99 yearly with a two-week eligible trial. The companion is free.

## Verified in this candidate

- **439 automated tests passed.** The Swift suite ran 322 local cases. The two opt-in public discovery tests passed separately using disposable offers. The remaining tests covered 74 release tools, 31 service cases, five Mac StoreKit cases and the same five in the iOS simulator. Repeated runs count once per environment.
- **Connectivity.** The live endpoint exchanged test offers, including dual-stack candidates. The isolated service kept 64 waiting rooms separate across WebSocket, streaming HTTPS and completed 55- and 25-second responses. The short wait helps when a gateway drops an idle request after 30 seconds. One hundred local connections opened and closed successfully. The simulator resumed a single stream with fresh video after 290 seconds in the background. These tests leave real cellular handoffs open.
- **Usability and updates.** Checked the Mac first run, subscription sheet and iPhone pairing in light and dark appearances. A simulator update from 102 to 103 retained a test data marker, launched and updated the embedded widget. Verified the production domain, package contents, privacy manifests and matching crash symbols for each architecture in both archives.
- **Service and privacy.** A late Apple verification reply cannot change access after the read deadline. Simulated withdrawal closed both ends of an active fallback session. Tests covered task notification expiry, duplicate suppression, denial and revocation. Local service builds matched the offline deployment preview. The staged site strips screenshot EXIF and free text. WebKit passed 32 combinations of page, width and text size. The combined service test returned all four staged pages with the expected headers and seven images.

## Required before taking payments

1. **Distribution and updates.** Finish the [local Store export](Marketing/STORE.md), verify signed entitlements and install the matched pair on real devices. Check an in-place upgrade with existing permissions and pairings, an interrupted update and recovery. The development push entitlement cannot confirm production delivery.
2. **Purchase and service verification.** Securely provision the separate billing key, then test trial eligibility, renewal, grace, restore on a second Mac, expiry and refund with Apple sandbox transactions. Keep hosted features behind the approved service configuration and review the matching privacy notice before rollout.
3. **Field testing.** Run the [private pilot](Marketing/PILOT.md). Count fresh cellular Monitor samples, handoffs and one full day away separately from desktop video and input on an already unlocked Mac. Check display sleep, loss of an external monitor and recovery on the approved screen. Leave remote unlock outside this assessment. The Store edition still requires an available display for desktop capture. No promise of monitor-free control.
4. **Operations.** Verify a single opted-in alert on a physical iPhone with the app closed. Stay within the [service budget](Services/Discovery/Store/README.md). Start with one approved test Mac and one pairing. Eight Macs with ten pairs exceed the modeled reserve if all ten need short waits. A host count alone cannot bound polling costs.
5. **Trust and support.** Complete independent review of the signed products and [service boundaries](SECURITY.md). Review the [privacy, licensing, export and listing checklist](Marketing/APP-REVIEW.md). Publish the reviewed site together with the approved service, confirm help links and test the response process. The live beta still has the older help and privacy pages.

---

## Historical review · 0.48.4 · build 102

**27 December 2026 · Hold public release.** Private drafts exist for both apps. Both downloads are free. The Mac subscription has two billing periods at the same level, US$4.99 monthly or US$49.99 yearly. Eligible subscribers get one two-week trial across [the group](https://developer.apple.com/help/app-store-connect/manage-subscriptions/set-up-introductory-offers-for-auto-renewable-subscriptions/). The companion includes the widget. The apps and subscriptions have no selected sale territories. No binary was uploaded, released or installed.

## What passed

- **418 automated checks** covering 318 Swift tests, 65 release-tool tests, 30 service tests and 5 simulator purchase tests. The Mac Store app, iOS app and widget built in Release without signing. The [payload check](Tools/store_payload.py) verified both service paths in the Mac binary, the free companion, embedded widget, privacy manifests and matching build numbers. Signing remains separate.
- Synthetic encrypted fallback worked with the native client. A local service simulation isolated 64 rooms across three transports. A quiet 55-second response from the buffered HTTPS path renewed without a spurious wake. Older services retain direct polling.
- The [purchase service](Services/Discovery/Store/README.md) separates test and live Apple environments. With a two-host test limit, two of twelve simultaneous requests succeeded and both hosts renewed. A simulated withdrawal ended both ends of an encrypted fallback connection. Duplicate simulated alerts produced one acceptance. No real transaction, notification or Apple refund was exercised.
- Two service bundles matched byte for byte. The local Cloudflare dry run matched the build and the inventory included 18 runtime packages. No service was deployed.

## P0 · Required before sales

| Area | Remaining test or decision |
| --- | --- |
| Signed Store builds | Sign and export matching archives. Run the [distribution check](Marketing/STORE.md) and verify update, clean installation and rollback. Confirm ordinary pointer and keyboard input in the sandboxed build and confirm it stops after revocation. |
| Unattended use | Run the [overnight protocol](Marketing/PILOT.md) after 24 hours locked on cellular with the display off and again without the saved monitor. Capture a fresh reading, confirmed unlock, usable picture and ordinary input in a single attempt. Measure direct and fallback separately. A health reading alone cannot pass. |
| Payment | Configure the isolated service with approved credentials and its matching notice. Verify a genuine Apple sandbox trial, renewal, grace, account restore on a second Mac, expiry, refund and refusal of stale purchase evidence. Keep device permissions independent. |
| Security | Arrange independent review of the signed apps and service against [the security boundaries](SECURITY.md). Resolve and retest findings, including lost devices, isolation and storage. |

## P1 · Required before expansion

- Confirm one consented generic alert arrives with the companion closed. Test token changes, permission withdrawal and duplicate suppression. Keep delivery distinct from provider acceptance.
- Measure the [capacity scenarios](Tools/store_capacity.py) on the intended deployment. Ten pairings fit the modeled reserve on continuous or buffered HTTPS. Polling all day after all three listeners fail would take 304,096 Worker requests. A limit on registered hosts cannot bound all requests. Start with one test Mac and one pairing on Workers Free.
- Resolve the [submission checklist](Marketing/APP-REVIEW.md), privacy labels, review screenshots, support, licensing, terms, export, territory eligibility and release version. Run accessibility and first-use tests. Keep unsupported hardware features and unverified lock-screen control out of the listing.

---

## Historical review · 0.48.3 · build 101

**27 December 2026 · Hold the listing and checkout.** The Mac App Store app, iPhone app and widget compiled in Release with signing disabled. No build 101 installation, live service change, alert, upload or purchase took place. The release decision depends on the results below. Earlier build results remain historical.

## P0 · Blockers for paying customers

| Area | What changed and passed locally | Evidence still required |
| --- | --- | --- |
| Unattended access | A paired Mac can wait over signed HTTPS when a network blocks WebSocket setup. The signal asks the Mac to check for a request. It carries no desktop data. The client retries a missing or failed service approval on wake and network return. | No field attempts on 101. Run the [overnight trial](Marketing/PILOT.md) over cellular after 24 hours locked with the display off, including a missing external display. Require a current Monitor result, confirmed unlock, usable video and input in the same attempt. Test direct and fallback separately. A responsive Monitor alone cannot pass. |
| Store control and signing | The Store targets compile. The paired-device control test uses a visible target with a one-minute time limit. | Sign and export the matching apps and widget. Verify production entitlements, update, clean installation and rollback. Confirm clicks and typing in the test target and an ordinary app, then revoke control and verify it stops. A personal build cannot establish Store compatibility. |
| Subscription and restore | Local simulations granted two Macs access for the same Apple Account. The new [subscription service](Services/Discovery/Store/README.md) verifies signed notices, checks current status and withdraws an affected period across Macs. A simulated withdrawal ended an active encrypted fallback on both sides. Service approval never grants desktop access. | The notification endpoint is disabled by default. Configure the products, verification credentials and isolated test service. Test a genuine Apple sandbox purchase, restore on a second Mac, billing grace, refund, expiry and provider outage before live activation. Verify that older events leave the next period untouched. |
| Independent security review | Tests cover cancellation, room isolation, expired grants, duplicate alerts and late or revoked approvals. | Review the signed builds and hosted configuration against the [security boundaries](SECURITY.md). Include lost-device revocation, possible reuse of purchase evidence, credentials, diagnostics, locked access and control isolation. Retest every finding. |

## P1 · Blockers for a wider release

| Area | What changed and passed locally | Evidence still required |
| --- | --- | --- |
| Alerts | Two simulated hosts produced one accepted alert for one event. Tests covered invalid tokens and service failures. | Verify one consented generic notification on a signed, paired phone with Horizon closed. Confirm consent withdrawal and token rotation. No live alert was sent. |
| Capacity | In the [daily model](Tools/store_capacity.py), ten pairs on eight Macs used 16,136 Worker requests with continuous waiting. If both waiting methods failed all day, polling required 304,096 requests. | Keep expansion on hold. The degraded case exceeds the free budget. Measure real request rates, CPU, active duration, storage, bytes, peak reconnects and quota recovery. See [Workers limits](https://developers.cloudflare.com/workers/platform/limits/) and [Durable Objects pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/). |
| Privacy and distribution | Local privacy text agrees across the app and site source. The dry run included notices for all 18 runtime dependencies. | Review and publish the revised notice before collecting purchase evidence. Complete labels, retention, licensing, terms, export review and seller checks for each territory. Confirm the [submission worksheet](Marketing/APP-REVIEW.md) against the final package. |
| Headless use and usability | The test guide separates an illuminated screen, a sleeping display, a locked session and an absent monitor. | Verify setup, accessible controls and recovery on supported hardware. Omit unsupported virtual displays, closed-lid operation, sensors, command tracking, virtual microphones and unattended unlock from Store promises. |

## Build 101 verification

- **412 checks passed** across 316 Swift tests, 63 release-tool tests, 28 service tests and 5 simulated StoreKit tests. The purchase simulation ran on an iPhone simulator. The Mac purchase runner still needs a successful run on the signed Mac build.
- A native test client reached the local combined website and service. It checked both waiting methods, cancellation and a synthetic encrypted session. No real unlock, screen capture or phone input was involved.
- Each local service configuration passed 64 concurrent room tests, split evenly between WebSocket and HTTPS. The production simulation used local infrastructure. Apple billing and push responses were simulated.
- The [service setup guide](Services/Discovery/Store/README.md) contains repeatable checks and activation conditions. Verify the signed subscription notice path against [Apple’s notification types](https://developer.apple.com/documentation/appstoreservernotifications/notificationtype) and [verification library](https://github.com/apple/app-store-server-library-node) before enabling it.

---

# Earlier review · Horizon 0.48.2 (100)

**27 December 2026 · Private testing only.** Keep the listing and checkout on hold. This report distinguishes a code change from evidence that it works for a paying customer. The historical scores below belong to build 99.

## P0 · Before selling access

| Area | Build 100 result | Remaining evidence |
| --- | --- | --- |
| One subscription across Macs | The Mac uses the purchasing Apple Account’s app transaction identity. Individual Macs request separate grants for fallback and alerts. Purchasing never authorizes a phone. Tests cover expiry, billing grace, duplicate submissions, refunds and an approval arriving after withdrawal. | The [service](Services/Discovery/Store/README.md) is local. The live endpoint returned 404. Real Apple products, billing credentials, hosted verification and purchase and restore on two Macs are pending. |
| Control in the Store sandbox | Added a one-minute test in the Mac’s sharing window under Connection → Advanced → Test Control. A click and H typed from the paired device must reach that target. No recording, global listener or automatic typing. | A person must verify a real phone click and key in the distribution build, an ordinary app and after an upgrade. Revoke access and confirm input stops. A permission flag alone cannot prove control. |
| Locked overnight return | An unattended trial now fails review if any relevant overnight attempt misses the timing target or skips control. Only successful readings count toward network coverage. | Zero field attempts for this build. Require a fresh Monitor reading, confirmed unlock, usable video and input together after 24 hours locked with the display off. Include the missing external display and a permitted backup. Do not retry a password automatically. |
| Security and access | Service approvals expire independently of pairing. Late responses, absent provider permissions and revoked grants have local negative tests. | Independent review of the signed apps, receipt reuse, service credentials, diagnostics, device revocation and lock behavior remains open. Retest findings. |
| Distribution | All three local archive identities, signed access to saved data, version ordering, signatures, architecture, privacy resources and symbol checks passed against build 99. | Final App Store signing needs Xcode’s saved Apple sign-in. The native Mac purchase test runner timed out before connecting. Check both final packages on clean devices, update and recovery through TestFlight and the relevant Apple agreements and territories. No build was uploaded. |

## P1 · Before widening the pilot

| Area | Build 100 result | Remaining evidence |
| --- | --- | --- |
| Notifications | Local tests accepted one simulated alert across two Macs, suppressed the duplicate and refused both Macs after withdrawal. An expired audience cannot count as a successful send. | No live alert was sent. A matched signed build, approved host and current phone and task consent are required. Confirm one generic alert with the app closed and check revocation and token rotation. |
| Capacity | Both local service variants passed 64 concurrent room isolation checks. The Store worker dry run packages the worker separately from test dependencies. The [load model](Tools/store_capacity.py) accounts for each active Mac. | Ten sample pairs with eight Macs and five minutes of polling fit the modeled request reserve. All-day polling exceeds it. Measure actual Apple verification CPU, peak traffic, object duration, reads, writes and recovery on Workers Free before adding users. |
| Privacy and rights | The Store Mac manifest declares linked purchase history and user and device identifiers. Phone checkout stays absent. The draft notices agree across the app, site source and repository. | The public beta still serves the earlier notice. Approve and publish the revision before accepting receipts. Confirm labels, provider retention, support, license notices, export classification, terms and territories with the appropriate reviewers. |
| Store feature scope | The personal Mac edition retains local hardware modules. | Keep virtual displays, closed-lid operation, extra sensors, command tracking, virtual microphones and unattended unlock out of Store claims unless separately supported and proven. Test VoiceOver, larger text and clean setup. |

## Verification for build 100

- 312 release Swift tests, 61 release-tool tests, 25 service unit tests and 5 simulated StoreKit tests passed. The 24-hour renewal model advances time artificially. It provides no carrier evidence.
- Local Cloudflare tests used synthetic signing keys and intercepted Apple traffic. They exercised SQLite grants, separate scopes, two-host revocation, delivery errors, replay, budget exhaustion and the legacy listener. No Apple-signed customer purchase or live notification was used.
- The matching personal Mac update passed signature and launch checks. Xcode could not reach the paired phone for installation. Both personal archives retain their original identities. See the [field guide](Marketing/PILOT.md), [submission worksheet](Marketing/APP-REVIEW.md) and [security notes](SECURITY.md).

---

## Historical review · 0.48.1 (99)

**27 December 2026 · Private beta** · [Submission worksheet](Marketing/APP-REVIEW.md) · [Field tests](Marketing/PILOT.md) · [Security review](SECURITY.md)

**Keep paid launch on hold.** Monitoring and control have worked with the Mac unlocked. The last locked sign-in reports include an unconfirmed unlock and a missing external display. Neither an incoming health reading nor a signed build proves that a user can return after 24 hours on cellular, unlock the Mac and type.

## Commercial readiness · build 99

**7.9/10 · build 98 scored 7.8.** Internal assessment, equally weighted across 13 areas. The total is 102.2 points. Eleven areas remain below 9. A 9 requires evidence in the intended environment. Do not treat increments as measurements or trade a release blocker for a higher average.

| Area | Build 96 | Now | What changed and what still needs proof |
| --- | ---: | ---: | --- |
| Core local use | 9 | 9 | The owner confirmed unlocked use. Local tests passed with temporary pairings and revoked access. Verify a saved pairing on the next real connection. |
| Website and support | 9 | 9 | The [website](https://horizon.x-dream.tech/), [help centre](https://horizon.x-dream.tech/help) and [privacy notice](https://horizon.x-dream.tech/privacy) are live on the custom domain. Measure support response times during the pilot. |
| UI and usability | 8.5 | 8.6 | Pending checks have a neutral state. A stale Monitor waits for a fresh reading and keeps the session controls reachable. Observe first use, large text, VoiceOver and keyboard navigation. |
| Server monitoring | 8.5 | 8.8 | Activity requires a newer successful check. Revocation clears names. Widget readings use per-reading tags so identical device names stay separate. Repeat with two physical Macs. |
| Security | 8 | 8.2 | The upgrade check rejects mixed or unsigned teams. The profile checker verifies Keychain group coverage. Independent assessment and remediation are still required. |
| Mac subscriptions | 8 | 8.3 | Checkout rechecks price and trial eligibility. Purchase and restore are mutually exclusive. Verify actual products, eligibility and restore on another Mac in Apple’s sandbox. |
| Remote connectivity | 7.5 | 7.7 | Local tests cover delayed callbacks that used to cancel a new connection. A diagnostic retest discards an earlier success. A synthetic session passed on the deployed service. Verify real locked return, video and typing on cellular. |
| Automatic updates | 7.5 | 7.8 | Signed upgrade comparisons passed for all three products from build 96 through build 99. Test a real Store update, interruption recovery and retained data. |
| Headless operation | 6.5 | 6.8 | Eligible MacBook owners can set a backup while the monitor is attached. The sheet tracks display changes and rejects a vanished panel. Prove a physical screenless Mac mini separately. The Store archive excludes Phone Workspace. |
| Background notifications | 6.5 | 7.0 | Production push is signed for the companion. A live reading and matching environments are required for a new follow. Prove delivery and revocation on a real phone with the app closed. |
| Infrastructure scalability | 6 | 6.7 | The beta now separates the personal key from the pilot registry. Both local runtime configurations exercised 64 registered rooms. Measure sustained demand, enrollment, revocation and costs on the intended service. |
| Privacy and legal | 6 | 6.3 | The published notice covers widget data, cleanup and optional alerts. Finish Store labels, retention, licenses, terms and export review. |
| App Store distribution | 6 | 8.0 | Both local distribution exports passed signature, production notification, profile and symbol checks. TestFlight and App Review remain open. |

### Verification for build 99

- The personal apps both installed and launched. The local editions use the branded service and keep their original identifiers. The Mac installer retained a rollback copy. The production installers are separate.
- The final signed Mac installer and iOS archive passed distribution validation with no package holds. The signed companion has production push and the embedded widget has no push entitlement. The Store Mac, phone and widget matched the previous signed build for team, identity, version order and storage rights. The verified packages, checksums and all three sets of crash symbols are retained locally. No submission or billing change was made.
- All 306 Swift release tests, 54 release tooling tests and 18 Worker tests passed. The local provider simulation tested both development and production, including a wrong environment, invalid tokens, revocation, replay, rate limiting and an unavailable provider. Each runtime exercised 64 concurrent rooms. The production simulation also tested the original listener and fallback before and after the pilot.
- The Worker retained its original personal key and website while adding an empty registration list and a per-host alert limit. All four pages matched the reviewed text, including the updated policy. The seven published images matched the local files. The public discovery and dual-stack checks passed after deployment. The original Mac registration also passed a separate 31-second synthetic session over the deployed fallback. The trial exercised a simulated locked host, a read-only status session, synthetic video and deliberate disconnect. It used temporary device identities. It did not unlock macOS, capture a desktop or test overnight cellular use.
- Apple issued a production push key restricted to the iOS companion. The key is stored privately outside the repository. The local provider check matched the release team, app identifier, production profile and host and validated the key format. Cloudflare confirmed all five encrypted settings on the existing Worker. The temporary CLI sign-in closed. The registry was empty and a request without a token or authorization was rejected before delivery. All eleven website files, both discovery checks and the synthetic fallback session passed again after the transfer. No Mac was enrolled and no live notification was sent. A supervised test needs an approved Store host, iPhone consent and an actual distribution install.

### Verification for build 98

- The Mac launched from Applications with the branded address. Xcode verified the installed iPhone build. The phone was locked during the initial launch check.
- The new and original addresses reach the same Cloudflare Worker. Live HTTPS checks covered all four pages, all seven images and the page links. Existing apps can still reach the original address. The service code and public copy stayed unchanged.
- All 305 Swift tests passed. A disposable offer crossed from the custom domain to the original service address and back. The dual-stack exchange passed. Three additional WebSocket offer checks covered both mixed directions and the new address alone. No real desktop, carrier handoff or end-to-end fallback session was tested.
- All 46 release-tool tests passed. The 17 Worker tests passed in 12 consecutive runs after fixing a clock boundary in an admission test. The deployment dry run included 12 site files.
- Xcode exported both Store packages locally. The Mac installer matched the selected team and Apple issuer chain. The Mac app, companion and widget passed the distribution signature, profile, entitlement and crash symbol checks. The package gate is still on hold for production push. Nothing was uploaded for review.

### Verification for build 97

- The Swift release run recorded 302 passed and two skipped public-network trials. It used disposable test pairings. The external fallback probe was not configured. No results from this run count as a field trial.
- All 100 local connection cycles passed. A separate stream test recovered through a stall, packet loss, disconnect and a new session. Neither exercise used a cellular network.
- The dashboard and theme checks passed after four subscription links adopted the shared style. Across 30 label and background pairs in each appearance, the minimum contrast was 4.93∶1 in light mode and 5.01∶1 in dark mode.
- Both Xcode StoreKit runs passed five tests each. The simulator exercises Mac subscription logic in a separate harness. The shipping companion and widget contain no checkout. Signed simulator first launch passed in light and dark appearances.
- The tooling suite passed 44 tests. The service suite passed 17 tests. The local Workers runtime exercised wake signals, two-way traffic and simulated Apple responses. These changes and the 12-file beta site are staged locally. No public service was changed.
- Xcode archived the universal Mac Store app, the iPhone and iPad companion and the embedded widget. The local checker validated symbols, app identities, version order and signed storage permissions against build 96. The development archives have nine distribution findings, including disabled production notifications.
- Both personal apps installed and launched. After the Mac was unlocked, both local distribution exports passed signing and profile checks. Production push remained off.
- The personal Mac build retains the power helper, extra sensors and experimental workspace. The Store package excludes those features. Keep them out of public claims.

See [the release procedure](Marketing/STORE.md) for signing and [the field protocol](Marketing/PILOT.md) for real-device runs.

## Build 96 · Keep the external monitor and approve one backup

- Devices now offers a separate backup for an existing control pairing. The MacBook panel and the experimental Phone Workspace are distinct choices. Approval is off by default. A missing screen cannot grant access.
- Monitor, connection readiness and desktop restoration share the same selection rules. The phone can report the backup type. A reconnect within a session stays on the same surface even after the primary returns.
- Verification covered 57 focused tests, a dashboard check, 30 packaging checks and the complete release run (292 passed, seven opt-in tests skipped). The standard Mac archive and local build compiled. Both installed copies were verified as build 96. The Mac launched. The phone was locked and launch was deferred.
- The read-only display check found one sleeping built-in panel and no external monitor. A simulated missing primary with no grant stayed blocked. With simulated approval, the panel was eligible. That check neither changed an actual pairing nor opened a desktop.
- Display and permission tests use synthetic screen inventories and disposable in-memory records. A physical monitor change, Mac sign-in, remote input and overnight cellular return are still field tests.

## Build 95 · Unlock when the saved display is missing

- Missing displays no longer suppress the sign-in offer for an eligible, verified control device. The phone rechecks the display after preparing the prompt. If the display stays missing, the only sign-in choice is **Unlock Only**. A new connection and biometric check are needed for the desktop.
- Unknown display inventory, ambiguous identity, mirroring, a busy session and unsupported workspaces do not gain an unlock path. Existing saved source and control grants stay unchanged.
- The dashboard check uses a simulated live Monitor with two passing app checks, a locked Mac and a missing display. The physical check counted displays only. It did not identify which display was saved, attempt sign-in or capture a screen.
- Verification covered 54 focused tests, the standalone dashboard check, 30 packaging checks and a complete release run (289 passed, seven opt-in Keychain and public network tests skipped). The local Mac package and Store archive built. Upgrade checks passed for the Mac, iPhone and widget. Both installed copies were verified as build 95. The Mac launched. The iPhone was locked, so the installer deferred launch.
- **Still required.** Verify the real sign-in, original screen returning after sleep and first usable desktop frame. Confirm control separately from the Monitor response.

## Build 94 · Sign-in and desktop handoff

- The host checks the focused form’s own default button, including a sheet whose parent window has no default. It rejects buttons on a different sheet, window or process. It allows a late button up to 1.85 seconds of scheduled waits without extending the request or sending a second action.
- A hidden, empty AppKit form reproduced a layout with a sheet default and no window default. Field confirmation did not invoke the callback. Pressing the simulated button invoked it once even though the return was negative. The actual login prompt on the owner’s Mac may differ.
- When only the field is verified, a current phone warns before submission. An uncertain action permits status updates only. It cannot save a password or continue to the desktop automatically. Earlier phones see the existing refusal.
- A temporary unknown lock state no longer dismisses a submitted request. A fresh unlocked observation from the same live Monitor is still required. A disconnected, held or replaced session cannot open the desktop.
- All 292 Swift release tests passed, including 38 focused checks. The 30 offline release checks passed. The Mac archive, iPhone app and widget passed local upgrade validation. Build 94 was verified on both devices. The Mac launched from Applications. The iPhone was locked, so launch was deferred. The local Mac build omits the previous one-time startup check.
- **Field verification still required.** No real login or password entry was performed. Test one authorized sign-in on a dedicated account, confirm the first fresh frame and verify control separately.

## Build 93 · Lock screen compatibility

- On a locked, signed-in test Mac with a sleeping display, the read-only check detected a supported secure field. It could not resolve a default sign-in button through that field’s window. No screenshot, text, input, button press or login attempt was involved. A button could still appear after entry.
- The in-app compatibility check now reports the password field and sign-in button separately. The owner must explicitly start the check. A lock change ends it. Sign-in permissions, submission and retry rules remain unchanged.
- All 288 release tests and 30 tooling tests passed. Both devices installed and launched build 93. The Store archive excludes the local launch diagnostic. No real unlock or desktop handoff was tested during this check.
- **Still required.** Under the account owner’s supervision, confirm the result of one request on a dedicated test account. Check the newer desktop state and the first controlled frame separately. Never retry on an ambiguous outcome.

## Build 92 · Lock screen

- A private, offscreen AppKit form demonstrated that its declared default button can be separate from the secure field, with no direct link in either direction. The field confirmation did not invoke the form’s action. This reproduces a possible mechanism, not the specific behavior of the owner’s login window.
- Horizon recognizes the window’s default button when it and the focused secure field are the only two children of the same verified login form. Both must still belong to the system sign-in process and the same window. The button must remain stable and be enabled. No extra submission is tried.
- On an unsuccessful sign-in the iPhone can distinguish a confirmed field action from a confirmed button action. Only a new unlocked desktop observation permits the next step. The phone can read replies from earlier builds. The action detail stays within the encrypted session.
- All 284 release tests passed. The focused run passed 32 tests. Signed upgrade checks passed and build 92 was verified on the Mac and paired iPhone. Horizon reopened on the Mac. iOS declined a launch while the phone was locked.
- **Field evidence needed.** Verify the Mac really signs in, shows a fresh desktop frame and accepts control after one explicit approval on a test account. No real password or unlock attempt was used in development.

## Build 91 · After a Mac replies

The paired phone was on build 87 when Xcode became reachable again. Upgrading it to 90 brought the two installations into sync. The reports predate a verified trial on the matched builds.

- When a direct connection opens empty streams, the viewer can discard them before control starts and use encrypted fallback. A late stream cannot claim the new connection. A failed identity check, service refusal or capacity limit does not authorize another route.
- A fallback room can still be in use when a phone switches sessions. The viewer waits three seconds after a conflict and can invite the Mac once more within the same deadline. It never displaces an existing session. Diagnostics separates a direct probe from the actual Monitor test.
- The Mac now watches for a stable, explicitly linked sign-in button after a single field edit. A desktop transition keeps access paused. The phone needs positive lock evidence from the end of the observation period before saying the Mac stayed locked. No automatic password retry or additional time for desktop authorization is granted.
- All 283 Swift release tests, 15 service tests and 30 tooling tests passed. Two test invitations on the deployed service reproduced a room conflict. The first stayed intact and expired. Fresh invitations then carried the simulated locked-host response, Monitor and generated video for the same temporary pair. The live test used this Mac’s network and synthetic identities. The service returned the expected conflict. The retry policy and delayed sign-in form were exercised separately with fixtures.
- **On the paired devices.** Build 91 was installed and launched on the Mac and iPhone. Xcode read back the phone version. The Mac binary matched the signed build. With the console locked and the display asleep, the host restored its Monitor listener, the waiting service acknowledged it, and Horizon held an idle-sleep prevention request. These checks did not submit a password or operate the desktop.
- **Upgrade checks.** The Mac release archive and signed iPhone and widget packages passed local upgrade preflight against build 90. A simulator returned to the original generated stream after 15 seconds in another app. App Store signatures, production push configuration and field verification remain open.
- **Required field result.** Run the [current procedure](TESTER-GUIDE.md#build-94--cellular-return-and-lock-screen) on a real phone. Record a fresh reading after 24 hours, verified login, a new frame and input separately. No claim of field success or score increase follows from this test suite.

## Build 90 · Unattended access

- Fresh cellular connections still try direct first. If the first route fails in a way that allows fallback, the phone can use the approved encrypted connection without a second round of probes. The Mac checks again sooner after a failed return path. The viewer can renew a cleanly expired, unanswered invitation once within the same search deadline. No renewal can replay a login.
- A change between Monitor and Desktop after a verified fallback connection can take the working route immediately after nearby discovery. Each session still requires a new connection and its own proof. A device that disabled fallback keeps that choice.
- A Mac launched during screen lock checks the current signed-in user and display sleep state. The unlock request allows more time for the display and secure field to return. The login screen can expose a separate submit button linked to the secure field. Horizon uses one system action. Only a newer unlocked Monitor reading can confirm success. An uncertain outcome no longer deletes a saved password.
- **Observed on the Mac.** The installed build launched on a locked console with the display asleep. Horizon restored the Monitor listener. The service acknowledged a new listener across a five-minute room rotation while the Mac stayed locked with its display asleep. An active Horizon request to prevent idle sleep was present. These checks establish listener readiness only.
- **Test evidence.** All 279 Swift release tests, 15 service tests and 30 tooling tests passed. An unanswered invitation expired at the live service. The same test pair then established separate encrypted connections for the locked-host response, Monitor and synthetic video. The service was real. The lock, video, identities and multi-day clock were fixtures. No macOS password was submitted. The iPhone simulator resumed the original encrypted test stream after a 15-second app switch. Local Mac, iPhone and widget upgrade checks passed. The first installation attempt could not reach the paired iPhone. Xcode subsequently installed and launched build 90 before the build 91 update. Distribution requirements remain open.

## Commercial readiness · build 87 baseline

These are internal judgments about the paid product. A 9 calls for an implemented workflow and evidence in its intended environment. Field results, independent review and Apple approvals carry separate weight. A successful local fixture cannot establish those results. The scores are neither percentages nor independent certifications.

| Area | Build 96 | Now | Evidence and the next decision |
| --- | ---: | ---: | --- |
| Core local use | 9 | 9 | Both personal apps upgraded in place and launched. Recheck pairing continuity after Apple distribution. |
| UI and usability | 8.5 | 8.5 | Monitor now explains why opening the desktop is blocked. Light and dark launches passed. Observe ten unaided first uses and test VoiceOver, large text and keyboard navigation on hardware. |
| Server monitoring | 8.5 | 8.5 | Real health probe and permission checks passed. The standard test probe lacked temperature and fan readings. Compare a real phone’s fresh and expired readings against the host under load. |
| Website and support | 8 | 9 | All four public pages match the staged copy. Issue-based help, keyboard navigation, two appearances, general help and private reporting checks passed. Measure actual response times during the pilot. |
| Security | 7.5 | 8 | Host credential checks, grant expiry and storage filtering improved. Complete independent review and retest any findings on the signed build. |
| Mac subscriptions | 7.5 | 8 | Local StoreKit renewals, grace recovery, cancellation, restoration and refund checks passed. Verify real App Store Connect products and a second Mac in Apple’s sandbox. |
| Remote connectivity | 7 | 7.5 | Stable waiting connections retry sooner and old listeners can be replaced. Synthetic exchange and fallback passed against the deployed service. Reproduce the reported unlock failure and complete cellular field trials. |
| Automatic updates | 7 | 7.5 | Both personal installations advanced. Signed identity and storage compatibility preflight passed for three targets. Exercise Apple’s update path, interruption, recovery and retained pairing on signed candidates. |
| Headless operation | 6 | 6.5 | Monitor distinguishes missing, mirrored and unsupported displays. Test a real screenless Mac mini. The Store candidate excludes the experimental virtual display. |
| Background notifications | 6 | 6.5 | Local provider simulation handled repeats, invalid tokens, failed delivery, limits and removal. Test real Apple push with the phone app closed, then revoke consent. Production delivery is off. |
| Infrastructure scalability | 5 | 6 | 32 local rooms passed concurrent wake and two-way isolation checks. Enforce verified subscription-backed admission and rotation, then measure sustained demand, failures and cost within an approved capacity plan. |
| Privacy and legal | 5 | 6 | Published the updated notice and restricted disk-derived alerts to the Mac. Complete privacy labels, terms, licenses, vendor retention and export review with an authorized reviewer. |
| App Store distribution | 4.5 | 5 | Universal archive and free companion package checks passed locally. The distribution gate correctly held all three targets. Final identifiers, signed profiles, TestFlight and Apple review remain open. |

## What changed for people

- A paired phone can still read permitted health information when the desktop is busy, missing, mirrored or unsupported. When an approved screen is available again, the desktop path is evaluated again. No replacement display is silently selected.
- A stable listener lost during a network change can try again after ten seconds while direct polling continues. Repeated failures back off. An invalid, mismatched or expired host registration cannot silently enable fallback.
- Free space and low-storage warnings stay on the Mac, including when both devices are on the same Wi-Fi. This avoids carrying disk-derived readings across network changes. See [Apple’s approved API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons).
- A Mac Store subscription that is expected to renew allows an existing session up to two seconds for StoreKit to report the new verified transaction. New admissions stop at expiry. Confirmed cancellations end at the paid-through date. Revocation closes access without that wait.

## Verification record

- Both full release runs passed **273 Swift tests**. After the final policy-only change, the public setup, dual-stack candidate exchange and synthetic encrypted fallback checks passed again. These used test traffic. No physical login or 24-hour trial took place.
- Three local StoreKit scenarios passed on the Mac and in the simulator. The tests use an isolated catalog. No transaction was submitted for payment. The personal Mac has no checkout. The free companion and widget exclude purchase code.
- The personal Mac advanced from build 86 to 87 with a rollback copy. The installed executable matched the signed build. The paired iPhone advanced from build 82 to 87, reported version 0.48.0 and launched. A separate preflight compared archived build 86 with 87 for Mac, iPhone and widget. Actual Store pairing migration remains untested.
- **30 Python tests** passed across releases, pilot scoring, store artifacts, enrollment and support links. **15 service tests** passed. A separate isolated Worker run exercised 32 registered hosts, delivery failures and rate limits. No real alert was sent to Apple.
- The public beta uses the same personal host binding and room storage. No new plan, registry, notification provider or customer enrollment was activated. The [enrollment tool](Tools/enrollment.py) is a planning check. A sample 10-pair workload estimated 27,920 daily request equivalents. A full day of polling failed the reserve check. Neither scenario predicts production capacity.
- The help centre covers connection failures, a missing desktop, lost devices, notifications and purchases. The four pages passed local checks at 320, 390 and 1280 pixels. The published files matched byte for byte. GitHub confirmed public issues and private reporting are enabled. No support messages were sent.
- The Store release gate reported **ten holds**. They cover the placeholder Mac identifier, three missing distribution signatures, two missing Store profiles, two debugging entitlements, team consistency and production push. The Store archive also omits the personal build’s virtual display, lid helper, extra sensors and virtual microphone helper.

## Evidence needed to release

1. **Prove unattended use.** On an authorized test account run the [overnight protocol](Marketing/PILOT.md) with the screen off and the Mac locked. Require a fresh Monitor reading within 30 seconds, observed unlock, usable video and a successful input action on that same attempt. Never automatically retry an unconfirmed unlock. Repeat on two carriers and two home networks. Verify a network handoff and both direct and fallback connections.
2. **Validate the paid product.** Use [the Store runbook](Marketing/STORE.md) to test subscription and update behavior on real signed builds. Keep the free companion and one Mac subscription with US$4.99 monthly or US$49.99 yearly and a single eligible 14-day trial. Confirm what works within the Mac sandbox before promising control or headless use.
3. **Verify the experience.** The new pilot has 0 of 10 first-use observations, 0 of 100 cellular attempts and 0 of 10 return visits recorded. These are missing results. The report now blocks a full pass on missed or duplicated alerts and unconfirmed overnight control, even if Monitor alone passes.
4. **Clear the remaining release risks.** Obtain independent security and legal reviews, resolve findings, and verify service headroom and real notification delivery before opening sales.


# Horizon 0.47.0 · build 86

**26 December 2026 · Private beta only** · [Mac App Store plan](Marketing/STORE.md) · [Field tests](Marketing/PILOT.md) · [Review boundaries](SECURITY.md)

Prepare one Mac App Store subscription with a 14-day trial for eligible customers, US$4.99 monthly or US$49.99 annually. The iPhone companion and widget stay free. Keep checkout, public downloads, new registration and push delivery closed.

## Commercial readiness

These scores reflect an internal engineering assessment. No independent rating or measured success rate is available. A 9 requires a working implementation and evidence in the environment people will use. For distribution, billing, alerts and unattended control that includes external or physical verification. A safety failure blocks launch regardless of the other scores. Only the existing core local workflow reaches 9. That rating describes the personal beta. The Store edition still needs its own field pass.

| Area | /10 | Evidence and what remains for 9 |
| --- | ---: | --- |
| Core local use | 9 | The personal Mac build starts, the signed companion builds, and existing pairing, monitoring and control regressions pass. Requalify on clean Store installs and upgrades. |
| Usability | 8.5 | Reviewed Mac purchase views in light and dark. The free companion launched in both appearances in the simulator. Observe ten first uses and test VoiceOver, largest text and keyboard navigation on hardware. |
| Monitoring | 8.5 | Monitor stays separate from desktop access. Follow requests, cancellation and approval loss have test coverage. Verify readings against the Mac, missed events and cold-start recovery on a real phone. |
| Access away from home | 7 | Synthetic discovery and fallback worked. Verify an actual 24-hour locked, display-off return on cellular. Check Monitor, unlock, video and input separately. The reported Mac still locked result remains open. |
| Monitor-free operation | 6 | The personal build has experimental support. Verify an awake Mac mini without a display on the **Store** build, including display loss and recovery. Exclude unsupported features from listings. |
| Security | 7.5 | Local checks cover permission boundaries, expiry, duplicate alerts and signed packages. Obtain independent review, address findings and verify fixes before launch. |
| Website and support | 8 | Beta pages build locally with help for cancellation, restoration and refunds. Validate public support links and private reporting, publish reviewed changes and rehearse a support case. |
| Updates | 7 | Store archive excludes the separate updater. Verify installation, interrupted updates, recovery and preservation of pairings, subscriptions and preferences through Apple. |
| Background alerts | 6 | Local integration accepted one simulated alert and suppressed both duplicates. Verify signed Apple push on hardware with the app closed, then test opt-out and revocation. |
| Hosted capacity | 5 | Tested time-limited host records locally. Build purchase-backed registration, expiry and rotation. Measure concurrent users, cost limits and recovery before opening signups. |
| Mac subscriptions | 7.5 | Native trial, purchases, refunds, restoration and interrupted delivery work with local StoreKit tests. Verify the real products, cancellation, renewal, grace, expiry and cross-Mac restoration in Apple’s sandbox. |
| Distribution | 4.5 | Local Mac archive succeeded. Register the final identifiers and verify distribution signatures for Mac, phone and widget, production push configuration and clean installs. Complete Apple review. |
| Privacy and legal | 5 | Drafts describe optional delivery and its data. Finalize reviewed terms, disclosures, licensing, export decisions and storefront information. Publish matching approved notices. |

## Evidence for this build

- Swift release suite passed all 269 tests. The run included synthetic traffic on the existing setup and fallback service. This did not exercise a real locked desktop.
- Mac and simulator StoreKit suites passed separately. Tests included an unfinished transaction delivered after reopening the observer. No live payment or App Store Connect setup occurred.
- All 14 service tests and 17 release, pilot and package tool tests passed. The local service integration intercepted outbound requests. No Apple notification was delivered.
- Simulating 24 hours of idle listening produced 290 socket openings including boundary overlap. This checks scheduling only. Actual radio transitions, power, service capacity and network availability still need observation.
- The distribution check correctly held the candidate. The Mac uses a placeholder identifier. All three targets lack distribution signatures. Both mobile binaries have development debugging enabled. Common team and production push checks are outstanding.
- The field report contains **0 of 10 first uses, 0 of 100 cellular attempts and 0 of 10 return visits**. Missing observations carry no credit. Keep the results private.

## Next release decision

First test the sandboxed Mac and its free companion as a pair. Verify the advertised core workflow on an actual Mac with and without a monitor. The Store archive omits the experimental phone virtual display, closed-lid helper, extra hardware sensors, command watcher and virtual microphone helper. A personal build cannot qualify these features for sale.

Before inviting paying customers, complete Apple setup, provisioning and the independent reviews. Repeat the field tests on the exact candidate. A fresh health reading alone cannot qualify remote control. Keep sales closed if a required check fails or evidence is missing.


# Horizon 0.46.2 · build 85

**Unlock reliability · 26 December 2026** · [Device test](TESTER-GUIDE.md#check-mac-unlock-from-iphone)

The previous phone could display “Mac is still locked” for an expired request as well as a submission. The updated phone separates local cancellation, pre-login refusal and lost acknowledgement. Only a timely positive observation after an acknowledged submission may continue the approved desktop flow. The Mac gives the secure field 250 ms to process the edit, rechecks the original field and authority, then requests confirmation once. Repeated lock notifications preserve the active ticket and consumed-attempt limit. The Mac exposes a short-lived result for the matching grant. It records no credential or field contents.

The Swift release run reported 263 tests with no failures. Two public tests skipped in that run passed separately along with synthetic encrypted fallback. Seven new tests cover delivery outcomes, unchanged lock state, ordering, cancellation, permission loss, single submission and diagnostic scope. A separate off-screen AppKit field did not accept confirmation at either interval. It cannot stand in for the real macOS login screen.

**Hardware verification is open.** A real locked-console login with an authorized test account has not been verified. The quarter-second delay is a timing mitigation. It cannot guarantee that a particular macOS version accepts the action. Keep public unlock claims on hold.

# Horizon 0.46.1 · build 84

**26 December 2026 · Private pilot** · [Field protocol and report](Marketing/PILOT.md) · [Tester guide](TESTER-GUIDE.md#build-84--a-return-visit)

Keep sales and public downloads closed. The owner can run this build on the Mac. The physical iPhone was unreachable during the update. Use matching builds for the pilot.

| Area | Verified locally | Still needed |
| --- | --- | --- |
| Return visits | A reminder opens a scoped check-in sheet. The action revalidates the current pairing and enters Monitor only. A general reminder shows a choice. Saved comparisons omit names and separate past observations from current state. | Physical notification taps, cold launch, lock and revocation. A scheduled reminder cannot announce a new event from the Mac. This signed phone build lacks push support. |
| Unattended use | Diagnostics times the first verified Monitor reading of a deliberate connection. Two public discovery tests and a separate synthetic fallback passed against the existing service. A local fallback also completed with the fourth approved test key. | The live service still authorizes one host. Record the real 24-hour locked and display-off attempt, visible video, input, handoffs and the 100-attempt field cohort. |
| Applications | The release app launched in the iOS simulator. Separate fixtures covered multiple Macs, missing pairing, history and large text. A synthetic viewer returned to the original stream after 14 seconds in the background. The signed Mac copy launched from Applications with its existing idle sleep hold and fallback preference. | Install the signed phone build on hardware. Verify protected-data transitions, biometric prompts, real microphone and handoff. Test both Mac architectures on hardware. |
| Build checks | The release suite reported 256 tests and no failures. Two skipped public tests passed separately. Ten service tests, nine pilot-tool tests, five update tests and the isolated local plan test passed. The theme check found minimum ratios of 4.93 in light mode and 5.01 in dark mode across its 30 text and surface pairs. | No independent assessment or full accessibility audit has taken place. |
| Delivery | A universal private Mac package included the power helper, virtual display and extra sensors. Component checks rejected the wrong variant and missing updater. Standard and server downloads use distinct update directories. The test catalog retained the single offer and 14-day trial. | No configured production feeds, Developer ID or Apple Distribution identity on this machine. Verify notarization, clean upgrades, recovery, production billing, capacity and the external security and legal reviews before launch. |

The [offline report](Tools/pilot.py) starts with no participant observations. Manual entries and separate automated fixtures stay outside the app. A missed result stays in the denominator. The report cannot authorize publication or establish demand.

# Horizon 0.46.0 · build 83

**Private pilot · 26 December 2026** · [Pilot and release gates](Marketing/PILOT.md) · [Physical checklist](TESTER-GUIDE.md#build-83--home-server-pilot)

**Decision.** Ready for supervised pilot tests. Keep sales and public app downloads closed. The public beta site, help centre, availability page and privacy notice were served from the existing Workers Free service. Each HTML response matched its staged file. The deployment kept the discovery binding and private-host verification configuration. No new paid service was created. GitHub issues handle public help, and private vulnerability reporting is enabled.

| Area | Observed in this build | Outstanding evidence |
| --- | --- | --- |
| Dashboard | Home, Advanced, Activity and menu previews used fictional data. With macOS legacy and overlay indicators, measured content widths and leading coordinates stayed fixed through a short, tall and short document at 324, 520, 740, 900 and 1120 pt. All 30 theme pairs per appearance exceeded 4.9. | Ten unaided first uses and accessibility testing with actual users |
| Phone | Signed app and widget, simulator app and separate demonstration fixtures. Reviewed multi-Mac selection, quiet Activity, Health and diagnostic screens. | Hardware install, fresh biometrics, real cellular handoff and notification delivery |
| Reliability | Release suite reported 249 tests with no failures. Two public discovery cases skipped in the default run passed separately on the deployed service. A third synthetic connection exercised encrypted forwarding. A local test separately checked an idle listener through a ping, cancellation, locked-monitor and desktop paths. Nine Worker tests passed. | A real phone after 24 hours idle, confirmed unlock and real desktop input. The long interval in unit tests used a simulated clock. No 24-hour success claim |
| Activity and agents | Locally watched command hooks signal a permission wait, activity and exit. Shared history strips names and avoids counting a quiet first reading as an incident. Synthetic hooks and markers were tested. | Actual Codex and Claude Code versions, a week of repeat use and incident delivery while a phone app is closed |
| Packaging | A universal local server pilot contained the power helper, virtual display and extra sensors. The combined updater variant linked pinned Sparkle on Intel and Apple silicon. Three release tool tests passed with isolated signing material, including rejection of changed files. | Real headless hardware, admin approval, notarized production feed and recovery rehearsal. No production public key or feed was provisioned |
| Offer | Local StoreKit test verified monthly and annual prices, a 14-day trial, purchase synchronization, expiry and refund behavior. The companion has no checkout. | Production payments and distribution are deferred |

**Security review.** First-party tests include active Monitor revocation, rejected changes to update artifacts, route admission, private task signals and a support report limited to release and coarse state. Signed listener hints never authorize a session. The live service accepted the registered host’s signature. Session identities and traffic were synthetic, with no user desktop content. The release requires independent review, licensing clearance and an export assessment. The private free service still has single-host provisioning and finite session quotas.

# Horizon 0.45.1 · build 82

**Returning after a phone lock · 26 December 2026** · [Physical test plan](TESTER-GUIDE.md#returning-after-a-lock--build-82)

A live Monitor or Desktop connection to a saved Mac can pause for up to five minutes when the iPhone locks. Anyone who unlocks the phone with biometrics or its passcode can return to that same session. The original deadline still applies if the phone locks after switching apps. End the session before handing over the phone.

Locking hides the viewer, clears the displayed frame, stops Picture in Picture and releases input or cancels the pending unlock. Returning waits for an active app and available protected data. A paused channel requires a matching authenticated reply. A lost connection goes through fresh verification. The app remembers the last Monitor tab during recovery, without carrying an approval or escalating access. Unlocking the Mac and using power controls require fresh authorization.

The stars follow four arcs around the sun and fade at the horizon. The sky shares one timing reference across screens and stops animating when inactive, in Low Power Mode or with Reduce Motion. Mac device rows adapt to their content. On iPhone, Session explains the return window and Health shows the current transfer rates before it has enough readings for a trend.

**Verification.** An isolated simulator app used a temporary saved pairing, generated video and injected protected-data notifications. Early and late notification delivery both returned to one original viewer after 16 seconds. The 290-second simulated lock also resumed on one connection with fresh video. A separate 290-second app switch passed. Tests cover the five-minute boundary, a dropped Monitor connection requiring a new challenge, and access revocation while paused. The contrast checks measured a minimum of 4.93 in light appearance and 5.00 in dark appearance across the 30 text and background pairs in each. Preview screens used fictional devices and readings. The release suite reported 245 tests with no failures. Both discovery trials skipped by the default suite passed separately. The eight setup service checks and a local encrypted fallback test also passed. Both apps were built with their existing signing identities. The revised privacy notice is included in the apps and service source. No hosted service was changed.

**Hardware checks remain.** The simulator tests do not exercise a real iPhone lock, biometric sensor, passcode, suspension policy or cellular handoff. No new background entitlement is used. iOS can end the app or its network connection at any time. Pending hardware checks include actual phone locks with both unlock methods and Picture in Picture on and off.

# Horizon 0.45.0 · build 81

**Switching apps · 26 December 2026** · [Physical test plan](TESTER-GUIDE.md#session-and-motion--build-81)

On iPhone, use the fourth Monitor tab, **Session**, to see connection details or confirm **End monitoring**. Ending a session leaves the pairing intact. Home, Health and Activity keep their own navigation.

Updated devices can pause one established connection for up to five minutes. Without Picture in Picture, the viewer asks the Mac to pause media or Monitor readings. Ordinary heartbeat timeouts stay in effect outside that pause. Returning requires a matching reply and fresh media or an authorized reading. Revocation, a phone lock, expiry and explicit stops still take priority. If the transport dies, a saved device may need fresh verification. A monitor connection cannot become desktop control.

The laptop sky moves on both platforms. The sun rises on launch and its reflection moves in the in-app mark. On Mac the sharing line stops during a viewer pause. Reduce Motion, Low Power Mode and inactive scenes stop the continuous artwork. App icons and the system launch image remain static.

**Evidence.** With Picture in Picture disabled, the release simulator returned to the same synthetic stream after both 14 seconds and 290 seconds. Each run observed a single viewer, a stable paused frame count and fresh video after returning. The Monitor test crossed the old 12-second timeout, checked for a fresh reading and verified that control remained off. Revoking access in the foreground and while paused ended Monitor in both cases. The release suite reported 244 tests. The two discovery checks skipped in the main run passed separately. The eight setup service tests and a local encrypted fallback test passed. Session and Home each preserved the selected tab after two simulator app switches. Layout previews use fictional data. No fixture is bundled in the app.

**Still to verify on hardware.** Switch away from Monitor and Desktop during ordinary iPhone use, including cellular handoff, iOS termination and Picture in Picture. The simulator cannot establish how long iOS will retain a particular network connection.

# Horizon 0.44.0 · build 80

**Home and session continuity · 26 December 2026** · [Physical test plan](TESTER-GUIDE.md#switching-apps-and-returning--build-80)

On Mac, Home shows readiness and the last hour of observed health. Select a row to expand health, network or power in place. Devices holds access grants. Activity holds changes. Both platforms keep connection tests under Advanced → Run diagnostics. The gauges animate between measurements and respect Reduce Motion.

Direct connections still come first. Encrypted Fallback defaults on for supported pairs and respects a saved off choice on either device. Cloudflare can see addresses, timing and volume when carrying end-to-end encrypted sessions. The existing cap is 30 minutes or 512 MiB. The bundled policy and website source describe the change. Publishing the website is a separate step.

**On iPhone.** Leaving a live session releases input and mutes the microphone. The five-minute return window uses elapsed time across suspension. If iOS interrupts the transport, a saved pairing can attempt to rejoin the same mode with fresh verification on return. Locking the phone, revocation, session limits and explicit stops take priority. iOS controls how much time the app actually gets in the background.

Saving a Mac password is optional. It requires a timely, confirmed unlock and stays in the current phone’s Keychain, bound to the biometric enrollment and pairing. From within Monitor, a fresh biometric approval can unlock and open the desktop for the same Mac. The desktop still needs a separate valid challenge. An uncertain submission never triggers an automatic retry or save.

**Verification.** The Swift run reported 244 tests, including five tests with disposable Keychain records. The two public setup tests skipped in the main run passed separately. Eight Worker tests passed. A local encrypted fallback test used synthetic data. In the iPhone simulator, release first launch passed in both appearances. A generated desktop stream continued after leaving and returning with Picture in Picture disabled. The original viewer acknowledged new frames. Deadline tests covered expiration during suspension, phone lock and interrupted sessions.

**Visual and interaction review.** Fictional Monitor data exposed a blank initial tab and a navigation bar crash when leaving the app. After the fix, the Monitor process survived a ten-second switch and two consecutive switches in each of five states, including Health, Activity and a locked Mac. The fixtures stay outside the released apps.

**Installation.** Build 80 was installed and launched on the paired iPhone and Mac. Both signatures and privacy manifests passed verification. The Mac copy matched the build, with encrypted fallback and the existing idle sleep hold active. The dashboard and palette checks passed. The lowest tested contrast among 30 label and surface pairs was 4.93 to 1 in light appearance and 5.00 to 1 in dark appearance.

**Still to verify.** The release checks did not use a real macOS password or test physical Face ID, a five-minute carrier interruption, overnight access or a real cellular fallback session. A secure macOS login prompt and all existing grants are required. Keep the public policy in sync before distribution.

# Horizon 0.43.0 · build 79

**Home, Monitor and device access · 26 December 2026**

The Mac opens with pairing instructions for a new setup. With paired devices, Overview leads with readiness or the most pressing issue. The status rows include available readings, with the last hour of observed health above them. Power & startup is in the sidebar. Device access puts each explanation beside its switch.

On iPhone, a single paired Mac gets its own home screen. Monitor and Open Desktop have distinct roles. The device menu is under the Mac’s name. Multiple Macs use a list. The illustrations use the app mark and never display a captured desktop. The gauges use readings already available to that view. An absent measurement stays absent. The transport, grants and Mac login flow are unchanged.

**Verification.** The release run passed 240 Swift tests. Dashboard checks covered sparse history, competing alerts, lock state and partial network readings. The palette check covered 30 foreground and surface combinations per appearance, with a minimum contrast ratio of 4.93 to 1. The signed Mac app and the iPhone app and widget built. The iPhone simulator release showed the pairing title and scan button in both appearances.

**Visual review.** Isolated previews used fictional devices and measurements. Review covered the Mac dashboard at 740, 900 and 1120 points, device access, power, the menu bar, pairing, long names, a 320-point phone layout, the largest Dynamic Type size, right-to-left layout, health, monitor-only access and locked monitoring. These previews are excluded from both apps.

**Installation.** Verified both app signatures and checked their privacy manifests, updated both installed copies to build 79 and confirmed launch on the Mac and paired iPhone. The Mac’s installed executable matched the build. Its existing encrypted fallback preference and idle sleep hold were active.

**Still to verify.** This was a visual review. A real overnight connection, carrier handoff and interactive remote unlock remain hardware tests. See the [physical test plan](TESTER-GUIDE.md#unattended-access--build-78).

# Horizon 0.42.1 · build 78

**Unattended access · 26 December 2026** · [Physical test plan](TESTER-GUIDE.md#unattended-access--build-78)

**Availability.** A saved biometric approval has no 24-hour expiry. The 24-hour clock applies to the phone’s recent test results. While the host is listening, each remote discovery loop reports progress. The host replaces a stalled search after 45 seconds beyond its expected wait and refreshes discovery on a usable network change. A scheduled service backoff is preserved. This does not extend a grant, restart an active session or prevent system sleep.

**Screen off.** macOS can temporarily omit a sleeping monitor from its inventory. When the display power state supports that explanation, an approved desktop request can try one wake and allow up to 12 seconds for the original screen to reappear. Capture still requires an unlocked console, capture permission and the unique, unmirrored display identity. The app never selects an alternative for the user.

**Locked.** An eligible phone can still use a separately approved Monitor. After an authenticated transition between Monitor and Desktop over fallback, the next connection tries direct once before returning to the opted-in fallback on eligible route failures. Authentication, permission checks and a fresh transport remain mandatory. No change was made to macOS login, password handling, router rules, server quotas or the requirement for consent on both devices.

**Evidence.** Two release runs each passed 240 Swift tests. Eight service tests passed. The tests advanced a simulated clock to 24, 48 and 72 hours, checked withdrawal of grants and covered missing, inactive, mirrored and substituted screens. A synthetic session through the configured fallback used one test pair for a restricted desktop request, read-only monitoring and a fresh desktop with generated video. The restriction was simulated. No Mac login or user desktop was used.

**Builds.** Signed both platforms. The Mac launched from Applications with its executable verified, power hold active and fallback enabled by its owner. Reviewed the phone’s setup sheet in an isolated simulator with synthetic readings, including enlarged text. The first launch text recognizer stalled. Its CPU retry passed on both light and dark screenshots. Once the paired iPhone reconnected, Xcode updated it from build 77 to 0.42.1 (78), verified the installed version and launched Horizon.

**Remaining verification.** An actual carrier path, a display wake, an authorized unlock and usable keyboard and mouse input after overnight idle all require testing on the hardware. A Mac in system sleep, logged out or waiting at first login remains unavailable. An unsupported macOS login prompt requires local assistance. The fallback limit applies to each individual session.

---

### Horizon 0.42.0 · build 77

**Checking in from away · 25 December 2026** · [Product research and development plan](PRODUCT-PLAN.md)

**Reachability.** Listening on the Mac is a local fact. Before you leave on the paired phone records fresh live health and a display-ready video frame independently, with a time and route for each. Keyboard input still needs its own permission and test. A direct diagnostic alone cannot pass either check. On the encrypted fallback, the phone identifies the default network and explains that the exact interface is unknown. Evidence stays in memory for at most 24 hours. A lost unlock reply leads back to fresh lock observations in Monitor without sending another password.

**Working from the phone.** Monitor highlights a task waiting for input and keeps other failed checks visible. The times describe the first observation in Monitor. A 15-minute reminder is local and makes no claim about the task when the app is closed. Open Desktop remains separate. A keyboard shortcut strip uses the current Mac app’s enabled menu items and existing approval checks. Slow two-finger scrolling preserves fractional motion.

**Video.** On the final run, the same 30 generated encoded frames took 298,212 bytes with the older framing and 250,212 bytes with compact framing. All 30 decoded and their compressed video bytes matched. Omitting 1,600 silent padding bytes per frame saves 384 kb/s at 30 fps before transport overhead. The initial fallback video allowance on compatible apps rises from 1.8 to 2.2 Mbps without Mac audio and from 0.7 to 1.1 Mbps with it. The existing cap and fallback consent stay in place. Physical image quality and battery use still need measurement.

**Verification.** All 236 Swift release tests and eight discovery service tests passed, including compatibility, permission state, work updates, public setup trials and a synthetic encrypted fallback. Dashboard checks and strict Swift formatting passed. The iPhone simulator passed first launch in both appearances. A separate simulator build used invented readings for visual review of task conflicts, the checklist, large text and route explanations. These fixtures are absent from the installed apps.

**Installed.** Both signed apps launched on the paired hardware. Xcode verified 0.42.0 (77) on the iPhone. The installed Mac executable matched the tested release and the power helper was running. The privacy manifests and setup configuration matched across the two builds.

**Still to verify.** Physical cellular Monitor, video, typing and a real locked-Mac login remain separate device tests. No password was used. The 24, 48 and 72-hour checks, headless recovery, assistive technology and controlled comparisons with other apps remain open. The public service was unchanged. Publish the updated public privacy copy before distribution.

---

### Horizon 0.41.2 · build 76

**Unlock feedback · 25 December 2026**

**Display timing.** A paired phone's explicit Unlock Mac request asks for a temporary display hold while the secure prompt is open. The request is bounded to one minute. Cancellation on updated clients releases the pending prompt. The Mac rechecks display wakefulness and the same secure field before the single authorized submission.

**Confirmation.** Acknowledgement starts an observation period. The phone uses a fresh, explicit lock state from the same live Monitor. A missing report is distinct from a Mac that still reports locked. A later report can resolve the status without replaying the password. Open Desktop still needs a new authenticated connection.

**Verification.** All 225 release tests and eight service tests passed. Tests included stale readings, absent lock state, delayed success, relocking and reply compatibility. The actual lock screen and an account password were not used for testing. A physical end-to-end login remains unverified. See the [unlock test guide](TESTER-GUIDE.md#check-mac-unlock-from-iphone).

**Devices.** The signed Mac build was installed, launched and verified. The iPhone build passed signing checks and the simulator passed launch checks in light and dark appearance. Installation on the paired iPhone is pending because Xcode could not reach it.

---

## Previous review

### Horizon 0.41.1 · build 75

**Monitoring and connection recovery · 25 December 2026**

**What changed.** An interrupted foreground Monitor can retry on the same Wi-Fi with a fresh identity check. A live Monitor survives an unrelated settings sheet. Multiple approved devices can monitor alongside a single desktop. Removing a device ends its connection. The Mac shows discovery errors on Home, the device row and the menu bar.

**Away from home.** The optional encrypted fallback adjusts video to the remaining traffic allowance, groups short audio packets, and estimates remaining time from traffic in both directions. A session ending near a limit offers an explicit reconnect. Each new attempt checks the saved identity and tries a direct route first. Time, data and message limits on the service are unchanged.

**Verification.** All 223 release tests and eight service tests passed. Two synthetic Monitors and a generated desktop ran together. The second desktop was rejected. Revoking one Monitor left the other receiving fresh readings and the desktop receiving frames. The configured discovery and encrypted fallback tests used disposable identities. Additional checks covered stall recovery, 100 fresh loopback sessions, dashboard state and theme contrast.

**Video and launch.** A 90-second generated run produced 5,350 frames and decoded 5,348. It recorded four stale frames and zero loss events. The iPhone simulator passed fresh launch in both appearances. Its final samples reached 57 fps at 3,840 × 2,160 and 60 fps at 3,024 × 1,964. The background test distinguished a transport interruption from an intentional disconnect.

**Devices.** Both the paired iPhone and the Mac launched build 75. Xcode confirmed the installed iPhone version. The Mac executable matched the tested binary and its power helper was running. Both app signatures and privacy manifests passed verification.

**Limits.** Local video numbers do not measure cellular quality. The budget tests used simulated usage and elapsed time. A full-length fallback session, physical network changes, PiP, Mac sleep and lock transitions and multi-day idle use still need [hardware testing](TESTER-GUIDE.md#reliability-checks-for-build-76).

---

## Previous review

### Horizon 0.41.0 · build 74

**Launch, availability and recovery · 25 December 2026**

**First launch.** Home now has a stable container across pairing and recovery. A new simulator check looks for the actual pairing heading and scan button. It rejected the earlier blank screenshot and passed in light and dark appearances on fresh iPhone 17 and iPad mini simulators.

**Finding a saved Mac.** The app gives discovery, connection setup and identity verification separate time budgets within a bounded attempt. An old address no longer occupies the Mac's listener for most of a minute. The phone can retry an interrupted session when the network changes. A permitted fallback can recover when the direct probe worked but the connection never opened. Failed identity checks do not enable a fallback.

**Wake and lock.** The Mac discards stale readings at sleep and waits briefly for fresh ones on wake. A temporary display or capture failure no longer removes a saved approval. The host and screen picker now share a nine-second deadline for waking a saved display. A lock ends desktop sharing. Monitor remains read-only and requires its own grant. A brief interruption can resume only with a fresh frame on the same approved, usable display. Missing, mirrored or replaced displays fail closed.

**Verification.** All 220 release tests and eight service tests passed. The release run included disposable Keychain identities, setup probes and synthetic Monitor and desktop sessions through the configured encrypted fallback. The local video checks exercised injected stalls, lost frames, disconnect and restart. All 100 fresh loopback sessions passed.

**Video.** Two 90-second local runs used generated video. A frame can be marked stale after decoding, so these counters can overlap.

| Conditions | Frames decoded / generated | Lost | Stale | Skipped scheduling ticks |
| --- | ---: | ---: | ---: | ---: |
| Builds and simulator tests running | 5,332 / 5,336 | 2 | 3 | 84 |
| Separate run after those jobs finished | 5,416 / 5,416 | 0 | 0 | 6 |

The iPhone simulator negotiated 3,840 × 2,160 and 3,024 × 1,964. The final sampling windows recorded 57 and 59 fps respectively. These figures describe local processing. A physical phone's performance over Wi-Fi and cellular remains unmeasured.

**Devices.** The iPhone simulator opened one viewer per request and reported passive interruption when backgrounded with automatic PiP disabled. Dashboard, theme and signature checks passed. Verified that the installed Mac app matched the signed build and relaunched with the power helper. The iPhone app and widget were signed. The paired iPhone was unreachable at installation.

**Before wider release.** Run the [physical reliability checks](TESTER-GUIDE.md#reliability-checks-for-build-76) on matching builds. The 24, 48 and 72 hour approval checks used simulated elapsed time. Real idle duration, cellular handoffs, physical PiP, lock and unlock, display sleep and a monitor-free Mac still need validation on hardware.

---

# Horizon 0.39.0 · build 66

**Pair once and monitor · 25 December 2026**

New Monitor and reusable display pairings include biometric, read-only monitoring while the Mac is awake and signed in. Pairing discloses locked checks and low storage alerts. One-time sharing, window sharing and existing grants keep their previous limits. Lock still prevents display capture, input and power actions. A biometric desktop controller needs the same device’s live approval to read hardware and network summaries. The previous Mac-wide switch no longer authorizes sharing.

To revoke monitoring, open **Devices → Manage → Health & power** on the Mac. Pausing retires the active approval. Resuming issues a fresh ID for the same biometric key, preserving the previous live monitoring scope. Remote power and shared check labels are excluded. On a Mac hidden in an earlier release, **Resume Nearby Discovery** in Devices restores its waiting signal.

Home no longer includes a settings browser or a separate locked monitoring prompt. The menu bar reading is selected from the menu bar. Other actions are with Power, Health, the active desktop or More. Tapping a supported text field in a controlled desktop opens the iOS keyboard by default.

**Verification.** 195 release tests and eight service tests passed. Checked enrollment, pause, resume, revocation, old approvals, fresh samples and controller visibility. Compared the in-app and service policy sources. Checked wide and narrow Mac previews with simulated readings and built the iOS simulator, signed iPhone app and widget. Test a fresh phone pairing and a real lock transition on hardware before distribution. Publish the revised policy alongside a public release.

# Horizon 0.38.1 · build 65

**Menu bar health · 25 December 2026**

In Home Server mode the menu opens to the local Mac health and network summary. The Battery reading retains its shortcut to energy details. Power controls live behind the Power button, with the closed-lid warning visible on the summary. In Simple mode, an idle Mac still shows power controls directly. Active sessions keep the stop button above the scrollable area.

The summary reuses the existing three-second sampler. The network chart shows up to 60 recent samples, resetting after a monitoring gap. Selecting **CPU, GPU & Memory** under **Advanced Settings → General** displays supported percentages in the menu bar. The default and existing preferences are unchanged. Session indicators and alerts retain priority. This release adds no permissions, transmitted fields or data collection.

**Verification.** All 193 release tests passed, including zero and missing sensor cases. The simulator build and signature checks passed. Reviewed offscreen menus in light and dark appearance with sample data. Exercised Battery, Power, back navigation and a temperature disclosure across a reading change. The previews used simulated power controls. Test the installed menu during a real session before distribution.

# Horizon 0.38.0 · build 64

**Battery and energy · 25 December 2026**

Open **Battery** from the Mac menu bar or expand the Battery row in **Health → Overview**. Macs without an internal battery show Energy. The optional menu bar reading lives in **Advanced Settings → General**. Existing choices and the priority of sharing and warning indicators are unchanged.

The Mac reads charge, charging state and available time estimates from its power sources. Maximum capacity and cycle count use the macOS power report. Horizon keeps up to 60 minutes of charge history in memory. Recent app energy ranks readable process counters, including recognized helpers. This is a relative comparison for up to 30 seconds. It can differ from other utilities. The panel can omit unavailable readings.

Approved health sessions carry charge, charging state, battery health and energy mode. App energy rankings, cycle counts and the hour of charge history stay on the Mac. A phone plots charge from the current check-in. No new privileges or connection services are required.

**Verification.** All 192 release tests and eight service tests passed. A focused Address Sanitizer run checked the process counter reader on a MacBook. The collector matched the maximum capacity and cycle count from its macOS report. Reviewed sample-data layouts in the menu and Health. The iOS simulator build passed. Verified signatures for the Mac and development-signed phone builds. The installed Mac app and power helper ran with both screens asleep. This check did not exercise a live phone connection.

**Remaining checks.** Test unplugging, charging estimates, supported High Power modes, battery-free Macs and a complete check-in from the physical phone. See [the test guide](TESTER-GUIDE.md). This remains a personal test build.

---

# Horizon 0.37.0 · build 63

**Advanced Settings and background monitoring · 25 December 2026**

**Daily use.** Pairing and reconnecting need no visit to Settings. The host shows the source, access and what both devices will save. One-time sharing, audio and display reuse are in Pairing options. Device-specific permissions and immediate stop controls remain close to the device or live session.

**Settings.** Open Advanced Settings from the Mac dashboard or the iPhone gear. Optional desktop preferences, connections, monitoring, data retention and help live here. Mac power controls also open directly from Home and remain available in the menu bar. Existing preference keys and access approvals are retained.

**Host lifetime.** The signed-in Mac app now owns discovery and authenticated monitoring. A health connection stays read-only when the Mac unlocks. Only a separate, approved desktop can open a display. Locking still blocks desktop control. System sleep, signing out, quitting and Stop Hosting interrupt service.

**Checks.** All 188 release tests passed. New tests cover a simulated viewer reconnecting without a dashboard, approval revocation, zero media frames and separation from desktop access. The Mac release, iOS simulator and signed iPhone app and widget built successfully. Reviewed sample-data Mac layouts including compact Home and light and dark settings pages. Build 63 launched on the Mac and paired iPhone. On the installed Mac, verified ⌘, opens General, Home opens Power & Startup directly, and Done returns to Ready to connect. The saved quality and monitoring approvals were preserved.

**Remaining hardware checks.** Repeat the background test with Face ID on a physical phone and a locked host. Verify a physical display sleeping independently of system sleep, in-session controls and remote connections on the intended networks. See [the test guide](TESTER-GUIDE.md). This remains a personal test build.

---

# Horizon 0.36.1 · build 62

**Display sleep and locked monitoring · 25 December 2026.** When a phone requests its saved desktop, an awake, unlocked Mac can now locate the sleeping display and request wake. Horizon validates the saved identity again after the wake request and before capture. Never switch to another display on failure. Phone Workspace remains an explicitly chosen virtual display inside the signed-in account.

**When locked.** A single eligible viewer has a shortcut under **Home → Monitor While Locked…**. Approval is local to an unlocked Mac and tied to the saved device grant. When the Mac offers Monitor instead of a desktop, an initial foreground connection can start a new read-only biometric check. The desktop does not unlock. Live monitoring, audio, keyboard, remote power and storage permissions are never added by the update. Temporary failures while loading trusted devices trigger a new read with increasing delays.

**Verification.** All 186 release tests passed, including the locked Monitor offer, separate authentication, revocation, display selection and interrupted workspace tests. One earlier run encountered an occupied test port. Loopback tests now let the listener reserve its own port atomically. A read-only check on a locked Mac recognized both sleeping displays and rejected an unapproved monitor grant. No display was woken or captured by that check. Reviewed Home with a fictional device at two Mac window sizes. The signed Mac and iPhone apps launched build 62 with the phone widget included. The iOS simulator build also passed.

**Remaining hardware checks.** Verify an authenticated desktop reconnect with an asleep display and an unlocked Mac, plus a fresh Face ID check after opting into monitoring and locking the Mac. Neither flow was exercised end to end with a real desktop. See the [tester guide](TESTER-GUIDE.md). Sleep, logout and a user switch still suspend access.

# Horizon 0.36.0 · build 61

**Private beta · 25 December 2026.** The Mac, iPhone, widget and [local product tour](Marketing/index.html) use graphite and ivory with copper and apricot accents. The folded H now sits on graphite. The [brand guide](Marketing/Brand.md) covers the icon variants, status colors, motion and product voice. A single paired Mac gets more room on iPhone. The device name can wrap at a smaller heading size and the two actions distinguish desktop access from read-only monitoring.

**Verification.** All 181 release tests passed on the final run. The theme check covered 35 foreground and surface combinations per appearance. The lowest ratio was 5.66 to 1. It also matched six tour colors to the native palette in each appearance. Sample previews covered Mac setup, Home, sharing, Power, Health, Apps & Tasks, the menu bar and widget. The iPhone simulator covered first use, a paired Mac, discovery, connection, Monitor, Settings, large text and a long name. Mac Home frames changed with motion on and were identical with Reduce Motion. The local tour was reviewed at desktop width and at 390 and 320 pixels.

**Installation.** The signed Mac app and paired iPhone both launched build 61. The Mac power helper resumed under the existing settings. The iPhone update includes the signed widget. Visual checks used fictional devices and readings. This pass did not start a live remote desktop session or verify a widget on a physical Home Screen.

# Horizon 0.35.0 · build 60

**Private beta · 25 December 2026.** Home, pairing, Monitor, sharing controls, Settings, the menu bar and the Mac Health widget now share one sunset palette. The status colors still distinguish healthy, warning and stop states. The Mac and iPhone icons and the local product tour use the updated artwork. The menu bar template and the tinted iOS icon follow the system appearance.

**Verification.** All 181 release tests passed after the final UI changes. Mac and widget previews used simulated devices and readings. The theme check covered 15 text and background combinations per appearance, with a minimum contrast ratio of 5.99 to 1. The iPhone simulator covered first use, saved devices, large text, connection, Monitor and Settings. App, widget and Mac helper signatures passed verification.

**Installation.** The Mac and paired iPhone both launched build 60. The Mac power helper resumed. No live remote desktop session was started for this visual review.

# Horizon 0.34.3 · build 59

**Private beta · 25 December 2026.** The saved Mac connection screen uses an ivory background in light mode and deep plum in dark mode. A sunset on the Mac display picks up the colors in the moving ring. Increase Contrast strengthens the rings and uses the primary text color for status. The connection flow, saved access and app icon stay the same.

**Verification.** All 181 release tests passed. The status color measured at least 6.5 to 1 against the light background stops and 11.5 to 1 against the dark stops. Simulator checks covered both appearances, Increase Contrast, long names, code comparison, Monitor and larger text. Sample Mac previews verified Cancel, moving frames during search and matching still frames with Reduce Motion. App, helper and widget signatures passed verification.

**Installation.** Both devices reported build 59. The Mac app and existing power helper resumed. The iPhone was locked during launch verification. Visual checks used sample data in the simulator.

# Horizon 0.34.2 · build 58

**Private beta · 25 December 2026.** Connecting to a saved Mac shows a single destination with an animated ring. One status line follows the connection. The question mark opens Help with the remaining search time. Cancel stays within reach. The ring stops when the Mac needs a code comparison or display selection. Desktop, Monitor and biometric verification use the same layout. Monitor identifies itself as read-only. Only the visible name changes when the pairing limit cuts off a parenthetical model suffix. Custom names, stored names, credentials and routing are unchanged.

**Verification.** All 181 release tests passed on the full rerun. In the initial run, a loopback test port was already in use. The mutual TLS test passed in isolation and again in the suite. The simulator covered a long device name, light and dark appearances, larger text, code confirmation, display selection, Help and Monitor. A sample Mac preview verified Cancel, continuous animation and matching still frames under Reduce Motion. The iPhone, widget, Mac app and helper signatures passed verification.

**Installation.** Both devices reported build 58. The Mac launched and its existing power helper resumed. The iPhone was locked during the launch check. A live connection from the physical phone remains unverified on this build.

# Horizon 0.34.1 · build 57

**Private beta · 25 December 2026.** Home has a soft pulse when the server is ready and a glow that travels around the Mac. The phone shows blue during nearby discovery and green when it sees the saved Mac. The illustration gently lifts the phone. Live Monitor and active sharing use the same light. A snapshot keeps the clock icon. These cues follow existing connection states and add no network requests.

**Verification.** All 180 release tests passed. An eight-second offscreen preview with sample devices showed continuous motion after the opening transition. With Reduce Motion enabled in the preview, the first frame and all seven later frames matched. The iPhone simulator covered first launch, saved, searching and nearby states, larger text and dark appearance.

**Installation.** The signed Mac app, iPhone app and widget passed verification. Both devices reported build 57. The Mac app opened and its existing power helper resumed. The iPhone was locked, so automatic launch and a live session on the physical phone remain unverified.

# Horizon 0.34.0 · build 56

**Private beta · 25 December 2026.** Home leads with the next action for this Mac. It distinguishes first pairing, local enrollment, paused access, a missing grant, read-only monitoring and desktop availability. The menu bar uses the same readiness summary. The new server illustration, animated readings and quieter sidebar respect Reduce Motion. Activity links to Health, Trends, Network and Alerts. The paired iPhone puts Open Desktop and Monitor first. Additional connection checks live under the Mac’s menu.

**Pairing.** Show Code starts a request to remember both devices. The host can switch this off. Each side still has to confirm a new saved pair before it is stored. Keyboard control and audio start off and switching the source clears both choices. Phone Workspace is a shortcut on the Mac’s pairing screen and a recovery option for an eligible device with a missing physical display. Changing an existing source still requires confirmation and fresh verification on the local network. Run in Menu Bar hides the dashboard with the existing power choices.

**Verification.** All 180 release tests passed, including all 32 combinations of enrollment, pause state, health-only access and listening modes, and mixed-device readiness. The simulator and signed phone builds passed. App, widget and Mac helper signatures and the shared summary group were checked. Reviewed sample Mac layouts in both appearances and at narrow widths, including first pairing, a Mac viewer, Monitor, Phone Workspace and the code comparison. Clicked through Power and Health with sample readings. Standard animation frames differed and the reduced-motion fixture rendered identical initial and settled frames. The iPhone simulator covered first launch, paired, large text and dark appearance.

**Installation and limits.** Both devices reported build 56. The first wireless install lost its connection, then Xcode verified the new version on the iPhone. The locked phone prevented automatic launch. The Mac app launched and its previous power helper resumed on AC. A full physical pairing, control with the monitor unplugged and overnight connectivity remain unverified on this build. Desktop still requires an awake, signed-in and unlocked Mac. Only explicitly enabled read-only Monitor can operate while locked. This release does not change network routes, sleep policies or the system lock.

# Horizon 0.33.0 · build 55

**Private beta · 25 December 2026.** A trusted device with live Monitor permission can now be approved separately for read-only monitoring while the Mac is locked. This permission starts off. Screen lock ends desktop access. Monitor can continue or start a new authenticated check on the same signed-in, awake Mac. An unavailable Keychain, a user switch or system sleep can still interrupt access. No desktop permission carries into Monitor or back to Desktop.

**Phone Workspace.** On the local build, open **Home → Power & Startup → Use Phone Workspace…** and finish the new binding on the same Wi-Fi. Confirm monitoring permissions after binding. A valid phone display survives unrelated physical monitor changes. Input pauses during a short capture gap. The session ends if the same surface does not resume within two seconds. The virtual display uses the current login and cannot unlock macOS.

**Checks.** All 178 Mac release tests and eight local service tests passed. The iOS simulator and signed device builds succeeded. Checks included a fresh Monitor offer on a separate authenticated channel, interruption timeout and access revocation. A local test on an already locked Mac with the main display asleep used a disposable permission and synthetic readings. It refused an unapproved reading, returned the filtered sample with approval and denied it after revocation.

**Hardware observation.** macOS created an active, unmirrored 1280 × 2768 test display while locked. Horizon correctly refused desktop use. No screen content was captured. macOS still listed that display after the probe released it and exited. Briefly waking the lock screen cleared it. A further check after display sleep verified no phone display remained. Horizon does not try to wake the physical display automatically.

**Installation and remaining checks.** Both devices reported build 55. The Mac app launched and its existing sleep protection and power helper resumed. The iPhone was locked, so Xcode could not open the installed app. A live phone session through the physical display sleep and lock transitions and overnight use remain unverified. The in-app and repository policy copies were updated. The public service was not redeployed.

# Horizon 0.32.0 · build 54

**Private beta · 25 December 2026.** The Mac dashboard now leads with connection readiness. While sharing in Home Server mode, the Health and Apps & Tasks sections stay available below a fixed sharing banner or next to it in the sidebar. Stop Sharing stays in the banner. The controls stay mounted to preserve workspace and transfer state. A shared ribbon, short chart reveals and a moving sidebar selection respond to Reduce Motion. Longer Mac names use a local display limit while the exchanged device name retains its existing limits.

**Verification.** All 174 release tests passed. A simulated Mac session exercised the sidebar, traffic and task shortcuts, changing readings and a return to Sharing with no stop callback. Reviewed light and dark, compact and full layouts. A test fixture with the reduced-motion branches enabled gave identical initial and settled Home images. An isolated iPhone simulator showed paired and large-text layouts, a healthy reading and a task requiring input.

**Installation and limits.** Both devices reported build 54. The Mac app and its power helper resumed. The iPhone was locked when Xcode tried to launch the installed update. The rendered previews used fictional data. A real session with desktop covers and a file transfer during navigation remains to be verified.

# Horizon 0.31.1 · build 53

**Private beta · 25 December 2026.** Mac status stays visible while sharing or hosting a read-only monitoring session. The card and menu bar open Mac Health in a separate window. Selecting the traffic row opens Network. Selecting a watched task or availability check opens a read-only Apps & Tasks view. This change adds no viewer permissions. Details displayed on a shared screen are still visible to the viewer.

**Installation.** Both devices reported build 53 and launched successfully. The Mac’s existing power helper resumed. The phone became unreachable to Xcode during the later process check.

**Checks.** All 173 release tests passed. The iOS simulator build succeeded and the signed iPhone app and widget passed verification. A local SwiftUI fixture used sample readings and simulated window opening to exercise the Overview, Network and Apps & Tasks shortcuts. The timer and readings continued after closing the detail view. Checked the layout at four window sizes, including a compact light appearance. An actual phone session with a shared display still needs an end-to-end check.

# Horizon 0.31.0 · build 52

**Private beta · 25 December 2026.** The Mac and iPhone development builds were installed in place and launched. The Mac’s existing power helper resumed. The phone build contains the Health widget. The StoreKit catalog and test bundle are absent from the signed phone package.

## Can I leave my Mac alone?

**8.2 / 10 for the current experience, up from 7.5.** This is my editorial assessment using the prior review’s weights. The ten-person study, off-site reliability trial and real payments are still pending. The score describes the product experience. It provides no security certification or measured success rate.

| Dimension | Weight | Before | Now | Why |
| --- | --- | --- | --- | --- |
| Product value | 15% | 9.0 | 9.0 | A fast check on work without opening the screen is the strongest reason to install. |
| Interface and language | 15% | 8.6 | 9.0 | A blocked task now gets the headline and opens its own details. Home includes a first check and power options. |
| First use | 15% | 6.5 | 8.1 | Choosing Monitor at pairing skips display setup. A new desktop grant still requires a local pairing. First use still needs observation on real devices. |
| Monitoring and response | 20% | 7.2 | 8.1 | A phone can identify a failing check by its approved label. An interrupted watch has an unknown outcome. A disconnected phone cannot receive a live failure alert. |
| Privacy and user control | 15% | 8.5 | 8.9 | Monitor-only access, individual label consent, optional histories and an explicit choice at window close make the consequences clearer. |
| Confidence away from home | 20% | 6.0 | 6.6 | A fresh reading with a time and route is more useful than discovery alone. Idle overnight, lock, restart, carrier changes and physical headless use remain significant constraints. |

The weighted score is 8.19. A pending task stands out even when every app check passes. The next question for users is whether they can resolve it from the phone. A monitor-only pairing deliberately keeps the desktop unavailable. Users who might need to type should approve a desktop at home and enable monitoring for that device. Check both routes before leaving.

## Evidence

- 173 release tests passed, including a saved Monitor-only grant reloaded from the Keychain, rejection of a desktop request, label isolation, repeat warnings after recovery, history bounds, task interruption and synthetic encrypted fallback. Eight discovery service tests passed, including matching privacy text in the local copies.
- Isolated Mac previews showed the waiting and failed task ahead of three passing checks. Selecting the warning opened the watched task. The first app check opened its picker. Cancelling the close prompt kept the window open. The trial command ran, signalled input and finished. These checks used disposable data.
- Simulator previews covered the device card, large text, a healthy reading, a blocked job, denied permission, cellular setup and the test storefront. The self-contained demo loaded in WebKit at 320, 390, 810 and 1280 pixels with the mode and task switches working. Demo readings and routes are illustrative.
- The simulator StoreKit test loaded both products, checked periods and US prices, verified monthly access and sync, then expiry, annual access and refund. StoreKit ran locally. No real purchases, sandbox accounts or public listing were used.
- Both app signatures and matching discovery settings were checked. The iPhone and its widget share one summary access group. Their current development profiles lack push entitlements. History records observations only while Monitor is open. A reminder to check again cannot detect a failure.

## Decision

**Run a supervised pilot. Keep sales off.** Start with one job and time the first check without coaching. A payment test shows that access can follow entitlement changes. It says nothing about willingness to pay. [Pilot, thresholds and proposed pricing](Marketing/LAUNCH.md) · [Device trial steps](TESTER-GUIDE.md)

The local signing check found zero Apple Distribution or Developer ID Application identities and no matching Ad Hoc profile. The beta uses development signing. Prepare a commercial distribution and update path, validate permissions and fallback off-site, publish the revised privacy notice, finish the paid feature and verify live entitlements before launch. The hosted notice has not been changed by this update. No new service, plan, firewall or router changes were made.

# Horizon 0.30.2 · build 51

**Personal test build · 25 December 2026.** On the Mac, expand **Home → Power & Startup** to manage sleep, timers and login. The status stays visible when you collapse the row. Expand **Without a monitor** for Phone Workspace. The menu bar controls and closed-lid confirmation still work independently of the Home layout.

All 165 release tests passed. In an isolated Mac preview with sample readings and disabled power actions, the row expanded in wide and narrow layouts. Collapsing it restored the initial layout. Both power links in **Before You Leave** and the previous Power window selection opened the same expanded Home view. Both signed apps launched on build 51. The existing Mac power helper resumed. [Testing guide](TESTER-GUIDE.md)

# Horizon 0.30.1 · build 50

**Personal test build · 25 December 2026.** This release simplifies the Mac dashboard. The iPhone includes updated guidance for finding monitoring permissions.

- **Devices** shows the paired device, a short access summary and its readiness. Open **Manage** for desktop permissions or **Health & power**. Changes apply on Save. Cancel leaves the permissions as they were. Video quality, keyboard setup, health sharing during control and menu bar preferences are in Settings.
- **Health** starts with processor, graphics and memory gauges, plus storage, power, temperature and network information where available. Expand **Hardware details** for the sensor list and monitoring history.
- **Apps & Tasks** starts with saved checks. **Add Check** opens in the same window. Search open apps or use **Browse Apps…** for an installed app. Highlight one, then click **Add Check**. The app list marks existing checks as Added. Use **What to check** to select a drive, backup, local service or Docker container. One-time tasks and alert preferences have their own views.

## Verification

The previous Add Check sheet opened in the isolated test window, so the reported failure could not be reproduced exactly. The replacement flow passed a click-through with synthetic apps in a temporary preferences store. Selecting one app saved one item. Attempting to add it again and cancelling a second selection left the list unchanged. A new process restored the first check. A separate test with the running app list filtered to Finder confirmed that the check reported Open, retained its identity and returned to Checking on relaunch until the next sample. The Browse Apps file picker was not manually tested.

All 165 Swift release tests passed, including checks that staged permission changes do not grant access after cancellation, pausing or re-pairing. The Mac and helper signature checks, iOS simulator build, signed phone app and widget checks passed. Dashboard previews used sample data. Both apps launched on build 50. The Mac’s existing power helper resumed. [Testing guide](TESTER-GUIDE.md)

## Previous review

# Horizon 0.30.0 · build 49

**Personal test build · 25 December 2026.** Installed and launched on the Mac and its paired iPhone. The Mac’s existing helper resumed on power. The phone update includes the signed Mac Health widget. Your Home Screen layout is unchanged.

## What changed

- **Monitor without the desktop.** An enrolled, approved phone can request live readings when the saved screen is missing. A host answering in monitor-only mode rejects desktop access. Control still needs its own authorized connection. Lock and sleep pause access.
- **Check before leaving.** The Mac separates monitoring from desktop readiness. The iPhone offers a dated direct cellular test and optional daily foreground checks. On network interruption, Monitor can look for the Mac again and require fresh verification. Manual disconnects stay closed. Encrypted Fallback remains optional, with estimated limits for time, traffic and message count.
- **Health at a glance.** In full mode, turn on **Settings → Mac health → Health Summary** on iPhone, open Monitor and add **Mac Health** from the widget gallery. Saved readings expire from view after 24 hours. The widget displays the last reading and its age. It does not connect to the Mac. Scheduled check-ins are optional local reminders.
- **Mac dashboard.** Home and the menu bar offer power choices. Normal sleep, a timer, watching a task, Home server and Away cover different uses. Away targets at most 6 Mbps and 30 fps for nonlocal video. Closed-lid operation remains separate. Health has opt-in 30-day local trends, energy estimates, menu bar readings and recent sampling gaps.
- **Apps & Tasks.** Check named local services, verify a model API response, see drive space, watch a backup completion file, reopen an app or check Docker Desktop containers. Container restart requires local approval and biometrics. Watched scripts can flag when they need input. See the [setup guide](README.md) for details.

## Evidence

- 164 Swift release tests in two suites, eight service tests, strict Swift formatting and whitespace checks passed. Tests include monitor-only denial, history gaps, fallback limits, task markers and bounded model responses.
- The final release run established synthetic Monitor and video over the existing encrypted fallback. Six additional startup trials passed earlier in this build cycle. These checks used synthetic data and do not establish carrier reliability.
- The iOS simulator and signed device builds passed. The embedded widget and the app have matching provisioning coverage and share only the dedicated health storage group. Their primary Keychain groups are distinct. The installed app version and running iPhone process were checked after launch.
- Mac app and helper signatures, helper configuration, refusal of an unprivileged helper launch and post-update operation on AC power passed. Light and dark Mac previews used fictional readings.
- The in-app, Markdown and service-source privacy notices match. The public service was not redeployed in this update. Publish the revised notice before broader distribution.

## Before a wider release

Follow the [tester guide](TESTER-GUIDE.md). Check real Wi-Fi and cellular changes, sustained fallback sessions, lock and sleep, power timers, physical headless use, widget refresh, selected backup jobs, removable drives and Docker recovery on test hardware. The application has no independent security sign-off. Personal development profiles lack push notification support here. Live iPhone alerts require Monitor in the foreground. No automatic commercial updater or App Store distribution was activated. There is no system unlock, remote bypass of login, or background outage service.

## Previous review

# Horizon 0.29.1 · build 48

**Personal test build · 24 December 2026.** The Mac sidebar now has five sections. **Home** shows device readiness, power and recent health readings. **Devices** brings together pairing and permissions. Open **Health**, **Apps & Tasks** or **Power** for details. In a narrow window, use the menu at the top.

## Check the new flow

1. Open **Home → Before You Leave** and review any warnings. Under **Devices**, confirm that each paired device still has the permissions you chose for it. Choose **Simple mode** if you only need the desktop.
2. On iPhone, use **+** to add another Mac. For an existing Mac, choose **Monitor** for read-only health or **Control** for the desktop. Zooming and panning use the same map as before.
3. If you want to try a network that blocks a direct link, open **Settings → Private Network → Encrypted Fallback** on both devices. This option starts off. Review the [privacy notice](PRIVACY.md) and [test steps](TESTER-GUIDE.md#test-fallback-separately) first.

## Checks and limits

- Installed and launched build 48 on the Mac and the paired iPhone. The existing power helper resumed on AC power.
- All 157 Swift release tests and eight discovery service tests passed. The iOS simulator build, app signatures, privacy files and bundled power helper checks passed. Mac layout previews used sample readings in light and dark mode.
- Two earlier synthetic fallback trials ended before video appeared. Twenty diagnostic reruns passed without reproducing the drops. The client now leaves room for the lane byte by sending chunks up to 60 KiB. It continues to accept older frames.
- The release test and ten further trials each passed both read-only monitoring and synthetic video startup over the deployed fallback service. The cause of the earlier drops remains unconfirmed. An actual off-site cellular connection and prolonged use still need testing.
- This build keeps the distribution and security limits from build 47. The tests used no remote power actions.

## Previous review

# Horizon 0.29.0 · build 47

**Personal test build · 24 December 2026.** The Mac and iPhone both launched the signed development update. The Mac’s existing power helper resumed on AC power. No firewall rules, router settings, billing changes or new accounts were needed.

## What to try first

1. After pairing at home, leave the Mac awake, signed in, unlocked and running Horizon. Check **Before You Leave**. On the Mac, enable **Private Network → Allow live monitoring** for the intended viewer.
2. **Encrypted Fallback** starts off. Enable it under **Private Network** on both devices. On another network, tap **Monitor** first and verify biometrics. Look for **Encrypted fallback**. The cellular diagnostic only tests direct traffic.
3. Choose **Control** from Home or **Connect to Control** inside Monitor. Verify the Mac asks for a new biometric approval on the phone before displaying the desktop. Check the active connection label and end the session. Test local connections again with fallback off.

The deployment authorizes a single host installation. Both devices try direct connections first. If needed, the Worker can forward encrypted traffic and see addresses, timing and volume. The configured limits are 30 minutes, 512 MiB combined or 240,000 messages per connection. A shared [Workers Free allowance](https://developers.cloudflare.com/durable-objects/platform/pricing/) can interrupt service sooner. This deployment is unsuitable for a public rollout. See [privacy](PRIVACY.md), [deployment](Services/Discovery/README.md) and [test steps](TESTER-GUIDE.md#test-fallback-separately).

## Evidence

| Check | Result |
| --- | --- |
| Swift release suite | 156 passed, including the live synthetic fallback trial, direct QUIC, local health probes, permission resets and single-use power approvals |
| Worker tests | 8 passed, including host admission, opt-in polling, expiry, isolation, frame size, pressure and quota handling with test sockets |
| Hosted endpoint | Synthetic Monitor returned health with zero video and control disabled. A separate authenticated synthetic session delivered video. Hosted privacy content matched the checked-in notice. |
| Apps | Simulator and physical iPhone builds passed. Mac and iPhone app signatures and privacy manifests verified. Both installed copies reported build 47. |
| Power | The signed helper matched the Mac app and rejected manual unprivileged launch. The test suite did not lock, sleep or restart a user’s computer. |

## Release gates

- The live transport tests used temporary peers on a development machine. Repeat on real cellular and home Wi-Fi, including address changes, consent disabled on either end, direct recovery and actual long sessions. Do not promise all carrier networks will work.
- Check lock, sleep and restart with an operator at the Mac. These are requests subject to macOS. Phone biometrics approve Horizon, and macOS login remains separate. No automatic remote unlock or wake from an arbitrary network.
- Verify Phone Workspace on a physical headless Mac mini and repeat sleep, wake, login and display changes. Confirm the remaining accessibility, battery and on-device usability tests with new users.
- Alerts on iPhone require an open live Monitor. Check Mac Health is an App Shortcut. Background notifications, dedicated widget and Watch releases, automatic bilingual dictation, updater signing, independent security review and commercial distribution remain outstanding.

## Previous review

# Horizon 0.28.1 · build 46

**Direct connection retries · 24 December 2026.** The [cellular test](TESTER-GUIDE.md#check-a-cellular-connection) and regular connections now share the same retry plan. The test still binds its probes to cellular and cannot open the desktop. A fresh attempt tries alternate address discovery, keeps both IP families available when the Mac has yet to answer, and prefers IPv4 after a failed direct path. A final reply received at the polling deadline goes through the same identity and freshness checks.

Monitor shows discovery progress and can restart a lookup after a network change before biometric approval, keeping the original deadline. A failed route has a different explanation from a missing Mac. No session relay, VPN client, router change or firewall change was introduced. The [Tailscale STUN experiment](Prototypes/DirectOnly/README.md) remains separate from the apps.

All 151 Swift release tests and five discovery service tests passed. Checks included the live setup service with synthetic data, encrypted local transport, retry selection, error reporting, cancellation and the polling deadline. The simulator build and both app signatures passed. The Mac launched from Applications and its existing power service resumed. Xcode could not reach the previously paired iPhone for installation. A physical mobile connection remains unverified. The earlier two-device tests found each peer but received zero direct packets. A setup reply alone cannot confirm an off-site session.

## Previous review

# Horizon 0.28.0 · build 45

**Monitor and Connect to Control · 24 December 2026.** See [phone setup](README.md#monitor-from-your-iphone) and the [device test](TESTER-GUIDE.md#check-without-sharing-the-screen).

- Home Server mode puts Monitor first on each saved iPhone Mac card. Face ID or Touch ID approves a read-only session. Approved readings arrive about every three seconds while Monitor is open. The Mac and the phone can end it. Simple mode keeps the desktop shortcut.
- On the Mac, enable Monitor for the single eligible device in Overview, or choose individual devices in Private Network. Existing single-reading approvals retain their original scope. Live monitoring still requires a saved biometric pairing, a configured host and a reachable, awake, unlocked Mac. It does not add offline alerts or background updates.
- Connect to Control starts a separate desktop connection and requires fresh biometric approval. Monitor cannot activate the media stream or grant keyboard, pointer or file access.
- All 146 Swift release tests and five discovery and privacy tests passed. A test for the local service checker attempted a nonblocking accept before the listener was ready. Added a bounded readiness wait, then ran that test five more times successfully.
- Synthetic transport tests covered multiple readings, permission revocation, single-reading compatibility, setup timeout separation, no media or control while monitoring and a fresh desktop connection after Monitor closed. Inspected the iPhone device list, Monitor and denied states in the simulator, and Mac dashboard layouts with fictional readings.
- Verified both signatures and installed build 45 on the Mac. The existing power service and AC idle-sleep assertion resumed. The previously paired iPhone remained offline during install attempts. Live phone biometrics, lock and background transitions and an off-site cellular session still need hardware testing. The policy source and offline product tour changed locally. No public deployment.

## Previous review

# Horizon 0.27.0 · build 44

**Home server update · 24 December 2026.** See the [home server review](HOME-SERVER-REVIEW.md), [setup guide](README.md#watch-what-you-leave-running), [product tour](Marketing/index.html) and [device checklist](TESTER-GUIDE.md#check-a-home-server).

- Added opt-in availability checks for up to 12 apps, local services and mounted local drives. The dashboard, menu bar and departure checklist surface failures. Confirmed outages and recoveries can notify the Mac. History is local and temporary.
- Check Status can include approved app and service counts. Each refresh requests a new reading. Drive details, names and ports stay local. The phone’s optional cellular test is under Private Network and the device menu.
- All 143 Swift release tests and five discovery and privacy tests passed. The one-shot test checked authorized and denied summaries, including aggregate counts, with no media or control. A separate isolated watchlist test covered a restart, an outage, recovery and removal during a refresh.
- Inspected synthetic light, dark, narrow, failure and empty dashboard layouts, plus iPhone simulator screens. A synthetic Mac-to-simulator session acknowledged 741 frames and exercised test input and audio. Both signed builds passed local checks.
- Installed build 44 on the Mac. Verified the running process, existing power service and AC idle-sleep assertion. Xcode reported the previously paired iPhone offline during installation. Physical phone refresh, notification delivery, removable-drive handling, a long run across sleep and wake and off-site cellular operation still need hardware checks.
- Local app, policy source and product tour updated. No public deployment, distribution submission or external security review in this pass.

## Previous review

# Horizon 0.26.1 · build 43

**Mac menu bar update · 24 December 2026.** Open Horizon in the menu bar to change **Keep awake on power**, **Keep awake with lid closed** on supported MacBooks and **Open at login**. The menu uses the same settings as Power & Startup. Enabling closed-lid operation still needs explicit confirmation. Turning off the main setting clears the lid preference. Closing the main window pauses the request and preserves the choices.

- All 138 Swift release tests and five discovery and policy tests passed. New tests cover existing preferences, clearing closed-lid consent and closing or reopening the dashboard. Changed Swift files passed strict formatting checks.
- An isolated SwiftUI check used simulated power and login services for both panels, including cancellation and changes in either direction. Rendered light and dark examples included battery, paused, approval and active states. No physical lid closure or login item changes were part of the tests.
- Both builds passed signing checks. The paired iPhone was offline. This update changes the Mac interface only. See the [menu bar checks](TESTER-GUIDE.md#check-the-menu-bar-power-controls).

## Previous review

# Horizon 0.26.0 · build 42

**Private beta · 24 December 2026.** See the [competitive review and 28 changes](PRODUCT-REVIEW.md), [product tour](Marketing/index.html) and [device test](TESTER-GUIDE.md#check-without-sharing-the-screen). Start with **Before You Leave** on the Mac. To check a task without a desktop session, enable **Allow status checks** for the saved biometric device in **Private Network**. Sharing task state is a second choice in **Tasks**. Both settings default to off.

## Evidence and remaining limits

- All 136 release tests and five discovery and policy tests passed. Synthetic checks verified no media on allow or deny, scope separation for approvals, temporary task signals, expiry and warning recovery. Both signed app builds had consistent setup and privacy metadata. All changed Swift files passed strict formatting checks. The bundled power helper passed signing and launch checks.
- A separate synthetic desktop session with the iOS simulator opened one viewer and acknowledged 741 frames, six test input events and one voice block. This used no real display or microphone. Checked both phone modes, the snapshot layout with fictional data and Mac dashboard layouts. No comparative latency test was run.
- Installed build 42 on the Mac and verified the existing power helper and awake request resumed on AC. The packaged task tool reported both successful and failed exits and rejected reuse. An app staying open cannot establish task progress. Terminating the monitor leaves the underlying work alone.
- The paired physical phone was offline. Verify the phone install, permission withdrawal, Face ID, task checks and desktop handoff on hardware. Test a real cellular connection, a long-running task and locked or sleeping hosts before relying on this away from home. There is no new relay, port mapping or remote unlock.
- The hosted privacy policy still needs the updated text before distribution. No public deployment, independent security review or App Store sign-off is implied.

## Previous review

# Horizon 0.25.0 · build 41

**Private beta · 24 December 2026.** The full Mac dashboard groups Overview, Status, Power & Startup, Remote Access and Private Network. Simple mode on Mac and iPhone puts the desktop controls first. Each device remembers its own view. Switching modes keeps existing approvals, power settings and alerts. See the [two-mode tour](Marketing/index.html) and [test guide](TESTER-GUIDE.md#check-both-modes).

## Checks and limits

- All 129 Swift release tests and five discovery and policy tests passed. Signatures, privacy manifests and discovery configuration matched. The bundled Mac power helper passed its identity and launch configuration checks and rejected unprivileged manual startup.
- A synthetic simulator connection opened one viewer and acknowledged 741 frames. Six synthetic input events and one test audio block passed through the session. No actual display capture, live microphone or real input was used for this test.
- Checked Mac layouts with sample devices and readings, including light and dark appearances, narrow navigation, pairing, power, status, remote access, private networking and Simple mode. Checked both iPhone first-run screens in the simulator. The offline product tour contains the same layouts with sample readings, no scripts and no external requests.
- The Mac upgrade waited for the old power helper to retire. The installed app and helper launched, and the existing idle and closed-lid power requests resumed on AC power. No physical lid test was performed. The matching iPhone build is signed. The previously paired phone was unavailable to Xcode during the install attempt.
- Private Network displays existing Horizon approvals, nearby presence and optional connection checks. It does not provide a system VPN or route third-party apps. No Tailscale SDK was added. [Tailscale’s usual connection flow](https://tailscale.com/docs/reference/connection-types) begins through a relay. Horizon still requires a direct session, so cellular reachability varies by network.
- Before a broader release, verify both modes with a real paired device and a cellular handoff, run an extended server workload, and finish independent security and distribution reviews. Local health alerts still require the Mac. Viewing live health on a phone still requires an active session with the Mac owner’s permission.

## Previous review

# Horizon 0.24.0 · build 40

**Private beta · 24 December 2026.** The Mac dashboard leads with local health, power and startup. A phone is optional for those features. Pair a device for live check-ins and control. The [product page](Marketing/index.html) uses sample data. See [positioning](Marketing/positioning.md) for proposed features and pricing tests. This build has no purchases, background phone alerts or AI job manager.

## Checks and limits

- 129 Swift release tests and five discovery and policy tests passed. New checks cover the optional health capability, missing permission, bounds on readings and transport of the health request.
- On current builds the **Mac Health** shortcut in a controlled session requests only the numeric summary. A health refresh skips listing applications. Older hosts keep their existing Mac Actions path. The Mac still requires an active desktop control grant and **Share Mac Health**. The shortcut cannot open a connection on its own.
- Reviewed light and dark Mac layouts offscreen with synthetic names, permissions and readings. Reviewed iPhone onboarding in the simulator. The simulated connection acknowledged 703 synthetic frames and exchanged six test input events and one test audio block. Testing did not capture the actual desktop, use a microphone or send real inputs.
- Both signed builds were installed and launched. On the Mac the previous helper remained alive across the update. Signature checks rejected its replies. Once it retired normally, the new helper started and macOS reported closed-lid protection active again. No permission or power preference was changed. The installer now waits before replacing a running helper. Type checking and read-only checks passed. A full subsequent upgrade through this path and a physical lid test remain unverified.
- A real health share, cellular reachability and a long unattended job still need hardware testing. The local policy uses the new Mac Health label. The hosted copy and public pages were left untouched.

## Previous review

# Horizon 0.23.0 · build 39

**Private beta · 24 December 2026.** After scanning, compare the numbers and choose a screen, one window or a phone workspace on the Mac. Review permissions in the same place. To save the pairing, turn on **Remember both devices** and finish on the phone. If you leave it off, the Mac starts a one-time share with your selection. See the [updated pairing guide](TESTER-GUIDE.md#pair-on-the-same-network).

## Checks and limits

- The Mac holds the selection while the phone reviews a saved pairing request. The selected content can open after the phone accepts or chooses **Use Once**. A failed response does not authorize capture. A window allows viewing only. The workspace option requires the local display build.
- 127 Swift release tests and five discovery and policy tests passed. These cover permission combinations, waiting and failed states, and compatibility with older pairing messages.
- The iPhone simulator showed the connection indicator moving while the text stayed still. The test waited 4.5 seconds at code comparison and checked that zero frames had been shared and control was off. After approval, one viewer acknowledged 738 synthetic frames. The session exchanged six simulated input events and one test audio block.
- Reviewed a Mac layout with sample data. Signed build 39 was installed and launched on both devices. The existing Mac keep-awake helper remained active. A new physical pairing through the macOS picker and a live device share remain hardware checks. Testing used no real screen content or microphone.

## Previous review

# Horizon 0.22.0 · build 38

**Private beta · 24 December 2026.** The home screens show this device’s name. iOS may only supply a generic family name. In that case the app displays a known model, falling back to iPhone or iPad. The approval screen has no name field. Compare the digits and choose access together on the Mac. Confirm on the other device to save both sides. The [setup guide](TESTER-GUIDE.md#pair-on-the-same-network) includes the manual path under **Advanced**.

## Checks and limits

- Encrypted session tests cover the name offer, acceptance, refusal and reconnecting twice with a changed name using the same disposable credentials. The saved-pair test checks that refreshing labels grants no input or video access. Label tests cover Unicode, invalid controls, custom labels, model fallback and older status messages.
- During installation, build 37 exited when macOS called the closed-lid helper’s error handler off the main queue. Build 38 moves the handler outside the UI actor. A regression test invalidates an anonymous test service and observes the error without using the real helper. The Mac installer now waits six seconds after launch and rolls back if the app exits during startup.
- 124 Swift release tests and five discovery and policy tests passed. The iPhone simulator showed the automatic model label, one scan button and a separate **Advanced** menu. The final synthetic session opened one viewer, acknowledged 746 frames and exchanged six simulated input events and one test audio block. No real desktop, microphone or control input was needed. Physical first pairing, a live phone reconnect and actually closing the lid are separate hardware checks.
- Signed build 38 was installed and launched on both devices. On the Mac the existing helper resumed its lease and remained active beyond the watchdog interval. The installed Mac dashboard was unavailable to visual inspection.
- The policy in the app and repository describes encrypted name exchange. Updating the hosted copy remains a separate release step.

## Previous review

# Horizon 0.21.1 · build 36

**Private beta · 24 December 2026.** Server Health is available from the Mac menu bar and **Home server**. The Mac sampler runs in memory every three seconds. A separate switch lets a controller see current readings from **Mac Actions → Apps → Server Health**. This is an active-session feature. No background push service has been added.

## What changed

- **Overview** includes CPU, graphics, memory pressure, local disk space, power, temperatures and fan readings when available. Build 36 aligns system readings, uses binary memory units and adds temperature, battery and memory warnings inside the phone’s health view. The optional sensor module performs read-only queries. It never sets fan speed or requires the power helper. Exact core frequencies, component wattages and individual Thunderbolt sensor labels remain unavailable.
- **Network** graphs combined upload and download rates for Wi-Fi and Ethernet over the last six minutes. A separate reveal action shows local addresses, a recent public address from existing discovery when available, and the busiest processes. Rates omit counters that reset or appear after a long sampling gap. Interface totals and process activity measure different things, especially over tunnels and local connections.
- **Alerts** lists active issues and up to 30 recent warnings. Mac notifications require permission. CPU, power, thermal, memory, storage and route checks have separate thresholds. Optional traffic thresholds check the larger of upload and download. A continuously active issue sends one notification. Recurrence is limited to once per issue per 30 minutes. The Mac cannot send alerts from sleep or after quitting.
- **Privacy** keeps notification history, IP addresses, process names and disk space out of the device summary. The summary is off by default. A user watching a shared display can still see details shown on that display. The local app policy and discovery service source were updated together. The public service was not redeployed.

## Evidence and limits

Both signed 0.21.1 apps were verified, installed and launched. The saved iPhone was still listed as ready to connect. All 119 Swift release tests and five discovery service tests passed. The iOS simulator opened one encrypted viewer, acknowledged 725 synthetic frames and delivered six input events and one microphone block. The real phone microphone was not used.

The hardware check detected GPU load, thermal sensors, fans, power, physical network activity, memory pressure and network path state. Aggregate checks exercised two per-process samples without logging app names. Mac UI checks of build 35 confirmed the live gauges, separate traffic directions, hidden private details, inactive sharing and notification defaults. A separately verified standard build omitted the local sensor module, experimental display bridge and power helper.

Build 36 was checked on the Mac for consistent row alignment, 24 GiB total memory, changing temperatures, fan speeds, power and alert controls. The installed Mac showed **Awake with lid open or closed**, and a read-only system check showed sleep disabled while the lid was open. No registration, approval or change to the power switches was made by the reviewer. Closing the lid and unplugging were not tested. Disable lid mode before travel or putting the Mac in a bag.

The [tester guide](TESTER-GUIDE.md#check-server-health) covers actual notification delivery, access revocation during phone monitoring, network changes and unsupported sensors. No alert was induced by heating the Mac, disconnecting power or exhausting storage. Physical push-to-talk, closed-lid operation and the previously failing cellular route still need verification. See the build 34 comparison below for the competitive review.

## Previous review

# Horizon 0.20.0 · build 34

**Private beta · 24 December 2026.** Installed, verified and launched on the Mac and the previously paired iPhone. The previous Mac build is available locally for rollback. The existing pairing data was left in place.

## Push-to-talk crash

The build 33 iPhone crash report identified a Swift isolation failure in the audio tap created by `Talkback.start`. The block expected the main actor when AVAudioEngine delivered audio on its own thread. Build 34 creates a sendable callback outside the main actor. The callback consumes each borrowed buffer synchronously. Each press has its own converter and voice grant. Closing the press blocks late buffers before the final mute, and a newly granted microphone cannot inherit audio from an old press.

- **Passed** · 113 Swift release tests, including synthetic off-main microphone callbacks at 16, 44.1 and 48 kHz, late buffers, a revoked and reissued grant, display mapping, power setup states, file flow control and stale action selection. All five discovery service tests passed.
- **Passed** · An encrypted iOS simulator session opened one viewer, acknowledged 708 generated frames and delivered six synthetic input events. Two audio callbacks were invoked, one before mute and one after. The Mac received exactly one matching block.
- **Still needed** · Check push-to-talk on the physical phone, with and without Mac audio and with a headset. No real microphone, desktop or camera was used for this regression test. See [voice test](TESTER-GUIDE.md#check-push-to-talk-after-updating).

## Home server and signing

The previous setup tried registration only when macOS reported an unregistered service. A missing record could stop setup before the first request. **Closed-lid hosting → Set Up…** now attempts registration after confirmation, handles pending approval and reports macOS errors. Actual activation is a separate switch. The app and helper passed their signature and packaging checks. The helper refused an unprivileged launch. A separately built standard package excluded both experimental components.

The helper was neither registered nor approved in this check. Apple's Service Management SDK specifies notarization for apps bundling launch daemons. This development build is not notarized. Registration could still be refused. Leave the lid open until **Awake with lid open or closed** appears. Read the [setup and recovery guide](TESTER-GUIDE.md#check-closed-lid-hosting) before testing. No sleep policy, firewall or router was changed.

## Competitive review

This compares published features with the build and its checks. No head-to-head performance or reliability trial was conducted. The [Nimvo App Store listing](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) also advertises direct encrypted connections without a vendor account or cloud relay. Its listing describes Tailscale for remote use and its [guides](https://nimvo.cwb.sh/guides/) also cover an existing private VPN. Horizon attempts discovery and direct connection inside the app. The previously reported home-to-cellular path still failed to carry direct packets. Discovery alone cannot establish reachability.

| User task | Build 34 | Main gap or next check |
| --- | --- | --- |
| Use the whole phone or tablet | Phone Workspace chooses among 14 Retina presets at connect time. Its control preference can be saved and revoked. | Reconnect to change orientation. A monitor-free Mac mini and closed-lid MacBook still need physical trials. [Jump Desktop](https://jumpdesktop.com/) offers saved virtual layouts. |
| Get work done from the phone | **Mac Actions** opens supported system apps, finds enabled top-level shortcuts in the foreground app, moves a selected standard window and shows Mac power status. **Keys** supports up to 12 sequences of up to six shortcuts for a saved Mac. | Scope is limited to supported apps and accessible commands. Test menu changes, multiple screens, accessibility and non-English keyboards on devices. |
| Type and speak | Optional keyboard opening after a tap in a supported text field. Manual text exchange and push-to-talk. | [Nimvo](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) offers keyboard layout matching and bilingual on-device dictation. Horizon still uses the system keyboard for dictated text. |
| Move a photo or document | Bidirectional transfer with sender review, recipient approval and explicit save. Files, photos, videos and iPhone camera input supported. One supported file up to 32 MiB at a time. | Test cancellation on devices and file-provider errors. [Screens](https://edovia.com/en/screens/) also supports a rich clipboard and drag-and-drop transfers. |
| Reach a Mac at home | Biometric approval on the viewer, saved source, optional AC idle prevention. No stored Mac login password. Locking the Mac pauses access. | No Mac unlock, remote sleep or wake. Verify 24-hour availability and direct connectivity across real networks before making reliability claims. |
| Use system integrations | Connect to Saved Mac shortcut, PiP, trackpad drag lock and Pencil pointing. | Widgets, Watch, Control Center, automatic Mac updates and App Store distribution remain open. |

The strongest direction is a single install for a trusted, awake Mac with a phone-sized workspace. There is insufficient evidence for a category lead or a 9.5/10 production rating. The highest priority is successful repeat connections from outside the home. Next come physical microphone, headless and closed-lid trials, followed by independent security review and distribution checks. The bundled policy and service source agree. This update did not publish a new policy or deploy a service.

## Previous review

# Horizon 0.19.0 · build 33

**Private beta · 24 December 2026.** Installed, signature-checked and launched on the Mac and the paired iPhone. Previous Mac build retained locally. The Mac was locked during the post-install check.

## Home server

- Both dashboard layouts have **Home server**. It groups idle sleep prevention on mains power, opening at login, a shortcut to set up a saved Phone Workspace and an option to hide the dashboard. Closing the window or quitting stops hosting. The menu bar shows power status.
- The directly installed Mac build adds an optional, separately approved closed-lid helper. It is off by default. The existing idle preference alone cannot register it. The app renews every four seconds. The helper checks the foreground account, thermal state, presence of a lid and AC power independently. Its 15-second lease is checked once a second.
- While active the helper disables sleep for the whole Mac, including manual sleep. A persistent journal records the need to restore normal sleep after an interruption. Revoking or removing the helper during use can prevent cleanup. See [setup and recovery](TESTER-GUIDE.md#check-closed-lid-hosting). The feature does not unlock the Mac. The standard package was checked separately and excludes the helper and the virtual display bridge.

## Test evidence

- 99 Swift release tests and 5 discovery service tests passed. Eight new power tests cover 48 hours of simulated renewals, expiry, unplug, temperature, console changes, termination, existing settings, recovery and signing policies.
- Both installed-product signing requirements matched the packaged binaries. An unprivileged attempt to start the helper exited before any power operation. A separately signed test program exchanged a simulated status over a local anonymous XPC channel. It read the Mac’s power source, lid support and sleep setting without modifying them.
- The final synthetic simulator session opened one viewer and acknowledged 753 generated frames, six input events and one audio block. It did not capture the real desktop.
- The administrator service was not registered or run as root. No system power preference was changed. Approval and removal, real unplug and thermal transitions, login startup, closed-lid operation without an external display, visual verification of the settings sheet and an overnight headless run remain unverified. The Mac already reported a closed lid on external power before installation. That is not evidence of the new helper working.
- Active login, local first pairing, saved display and biometric requirements still apply. Mobile data connectivity on the previously blocked path remains unresolved. No relay or network configuration change was made.

## Previous review

# Horizon 0.18.0 · build 32

**Private beta · 24 December 2026.** Installed and launched on the Mac and paired iPhone with existing signing identities. The installed Mac showed a live direct Wi-Fi session with iPhone, keyboard and mouse control, Mac audio and no viewer microphone. The session was left running. The session panel alone cannot establish which approval path the user took.

## Home server workflow

Pair once on the same trusted network and save the display. The phone’s **Connect** button starts future sessions. The Mac listens for approved devices from the dashboard. The first request to pass validation takes the session. Other devices cannot join it. Each automatic session needs a biometric signature. A previously saved pairing with a display and permission for other networks can register its first biometric key over the verified local network. Paused grants stay paused. An explicitly removed or exhausted key in this build requires owner action.

For an existing eligible iPhone, choose **… → Use Phone Workspace…** on the Mac once before removing its monitor. Confirm on the same Wi-Fi with the phone. The local developer build can recreate the virtual source after authentication. It cannot substitute another physical display. This workspace shares the logged-in user’s desktop and input authority. The physical screen covers are temporary and dismissible.

**Keep Mac awake when plugged in** is off by default. It requests idle system sleep prevention only while the app is open on external power. It leaves system settings alone. Display sleep is handled separately from lock, logout and system sleep. A locked Mac cannot be unlocked from Horizon. After a reboot, sign in and open the app locally.

## Evidence and limits

- All 91 Swift release tests passed, including first-binding signature handling, source and peer binding, failed-attempt persistence, pause and revocation. All five setup service tests passed. These tests use disposable credentials.
- The final simulator session opened one viewer and acknowledged 737 generated frames, six synthetic input events and one audio block. Both app signatures, privacy manifests and setup configurations were checked.
- The earlier display check attached and removed a 1280 × 2768 portrait display with an existing monitor present. Test on an actual monitor-free Mac mini, then exercise disconnect, reconnect, abrupt termination and 24-hour idle recovery. Verify the power checkbox on AC and battery, lock and lid close. Verify biometric cancellation and enrollment changes on physical devices.
- Cellular remains unresolved for the reported network pair. The prior three diagnostics matched both devices and established zero direct paths. This update does not add a relay, router mappings or changes to the Mac firewall. It does not establish reachability from every network.
- The bundled and local web policy text was updated. The hosted copy was not deployed. Independent security review and distribution checks remain outstanding.

## Product checklist

This is a status inventory of this build. Features marked experimental require hardware testing. Apple platform extensions, distribution, and purchases have not been provisioned.

| Requested capability | Current status |
| --- | --- |
| Phone-sized display | Experimental fixed portrait display. It does not yet follow every device’s dimensions. |
| Mac mini without a monitor | Saved workspace can be recreated after local setup. Physical validation still required. |
| Darken other screens | Temporary covers can be requested on iPhone with workspace control. System UI may appear. |
| Move individual windows | Move the front window to the workspace. No arbitrary window chooser on iOS. |
| App-specific shortcuts | Open. The viewer stores three quick keys locally. |
| Menu search | Open. |
| Custom shortcut sequences | Three editable quick keys. Multi-step macros remain open. |
| Launch apps | No dedicated app launcher. |
| Clipboard | Manual short text in both directions. No silent clipboard access. |
| Files, photos and videos | Open. |
| Capture a photo to Mac | Open. |
| Local dictation | System keyboard dictation in text drafts. No dedicated speech engine. |
| Bilingual dictation | Uses the user’s keyboard. No language manager. |
| International keyboard | Text and key controls. Full Mac layout matching remains open. |
| Automatic keyboard on text fields | Open. |
| Apple Pencil | Direct pointing and dragging. |
| Drag lock | Available in trackpad mode. |
| Unlock the Mac | Intentionally blocked. Biometric checks verify the viewer only. |
| Wake, lock and sleep | No remote power commands. Optional idle sleep prevention on AC. |
| Phone microphone | Bundled input with push-to-talk and explicit permission. No automatic live microphone. |
| Apple Watch | Open. |
| Siri and Shortcuts | Connect to Saved Mac shortcut. |
| Control Center | Open. |
| Home Screen widgets | Open. |
| MacBook battery | Host checks the power source locally. No viewer battery readout. |
| Automatic Mac updates | Open. |
| App Store | Personal testing builds only. The experimental display bridge is excluded from standard builds. |

See [setup and testing](TESTER-GUIDE.md#verify-automatic-connections) and [security boundaries](SECURITY.md).

---

# Horizon 0.17.0 · build 31

**Private beta · 24 December 2026. Direct cellular access failed on the tested network pair.**

Build 31 was installed over build 30. Horizon launched from Applications on the Mac and Xcode verified the new version and launched it on the paired iPhone. Both apps use existing development signing. No device registration, router mapping, relay, firewall or power setting changes were made. No service was deployed. The updated policy is bundled and checked locally. The hosted policy needs a separate publication.

| Area | Evidence | Still to verify |
| --- | --- | --- |
| Discovery | Live setup exchanges and Mac address discovery succeeded over UDP ports 3478 and 443. Rejected busy offers now refresh the route. An opt-in check restricts peer probes to a cellular interface and uses a separate authenticated check request. | Run **Check Cellular Connection** before leaving home. Then connect on a real cellular route and confirm authentication and the first video frame. Pair discovery or an address lookup alone is insufficient. No fallback relay. |
| Authentication | Replaced password-based grants with signatures tied to the current grant and session ticket. Tests exercise invalid signatures, a new ticket, Keychain persistence, revocation and migration with pairing retained. | Approve the saved device in a local display session. Test real Face ID or Touch ID, cancellation, biometric changes and lost-device revocation. Software test signatures do not establish hardware behavior. |
| Private window | Uses a single-window picker, no child windows, no cursor, no control or audio grants. The session cannot restore a saved desktop on an interruption in this mode. | Test closing the chosen window, alerts, overlapping content, PiP, minimized windows and disconnect. |
| Phone workspace | The direct Mac development build contains an experimental monitor bridge. The standard Mac and iPhone binaries exclude it. The Mac created a 1280 × 2768 portrait display with no mirroring and returned to one display after teardown. WindowServer returned no mode object, so build 31 also checks the active display’s pixel dimensions. The smoke test did not capture the desktop. | Verify actual capture, window movement, screen covers and teardown during a live session. The virtual display is part of the existing login. There is no isolated account or guaranteed headless operation. |
| Viewer | The simulator session opened one viewer and acknowledged 728 synthetic frames, six input events and one voice block. | Test Pencil, drag lock, custom shortcuts, Siri, clipboard consent, network handoffs and long-duration idle recovery on hardware. |

**Local results.** All 88 Swift release tests and five discovery Worker tests passed. Both regular development signatures and matching setup configuration were verified. A previous run hit an occupied test port. A separate reconnect fixture initially failed to deliver frames. The fixtures now allocate a free loopback port and wait for its listener. Repeat runs passed. These results do not establish an independent security review, production readiness or parity with a competitor.

### Cellular diagnostic on the paired iPhone

The temporary diagnostic used a synthetic pair and bound the phone’s peer traffic to cellular. The Mac lacked a usable public IPv6 route. One UDP trial using alternate discovery and two experimental TCP trials with different timings all completed discovery. **Zero of three established a direct connection.** The observed phone port differed from the local port each time. The Mac’s port was preserved. These observations cannot identify which network or device prevented a working path. The temporary TCP experiment is excluded from the regular apps.

The regular iPhone app was restored after testing. No desktop, input or microphone was involved. The direct-only requirement remains in force. A saved pairing and biometric approval cannot supply a missing path. Nearby connections and other reachable networks remain options. A successful authenticated desktop session over the affected carrier is still a release blocker.

See the [tester guide](TESTER-GUIDE.md) for the next hardware checks.

---

# Horizon 0.16.2 · build 29

**Private beta · 21 December 2026. Cellular access remains unresolved on the tested network pair.**

Two physical-device checks used a disposable identity, the existing setup service and small UDP test packets. The iPhone bound the probe sockets to cellular. The first check used the existing exchange. The second restricted each socket to the peer address and port from the verified offer. Both devices received authenticated setup messages. Neither received any direct probe traffic. The failure occurred before QUIC, unlocking or capture.

| Test | Mac sent | Mac received | Phone sent | Phone received |
| --- | ---: | ---: | ---: | ---: |
| Normal socket | 86 | 0 | 85 | 0 |
| Peer-restricted socket | 86 | 0 | 85 | 0 |

The external port reported by STUN differed from the phone’s local port in both runs. The Mac’s port was preserved. That observation alone cannot identify where packets were dropped or establish that the mapping differed by destination. The Mac had no native public IPv6 path. No router mapping, firewall change, relay or new service was used. The temporary test build was removed.

**Follow-up on the installed build.** The phone again reported that it found the Mac but received no direct reply. The Mac received all three STUN binding replies on one socket, alternating between [Cloudflare’s two documented STUN ports](https://developers.cloudflare.com/realtime/turn/generate-credentials/). The public IPv4 address and port stayed the same and the local port was preserved. Both destinations used the same server IP. This check cannot establish what happens with a different destination IP or locate the packet loss. See the [IETF guidance on NAT behavior testing](https://www.rfc-editor.org/rfc/rfc5780.html#section-4.3).

To isolate the failing route, leave the Mac awake on its current connection. Test the same paired phone on another network away from the Mac, with no nearby link. If a desktop frame arrives there, record the difference between the two paths. If both tests fail, the cause remains open. A nearby session cannot validate remote access.

The updated viewer keeps the Mac marked as found when a direct check fails. Silence, rejected replies from the advertised endpoint and an incomplete round trip have separate results. While a saved connection is pending, a change to a usable network triggers a fresh lookup within the existing deadline. The Mac shows when it receives a verified request. These changes cannot create a route where neither side receives packets.

- All 85 Swift release tests passed, including setup checks, a disposable Keychain test, direct loopback QUIC, failure classification, retry precedence and simulated route changes. All five discovery service tests passed.
- A synthetic Mac-to-simulator session opened one viewer, acknowledged 722 frames and processed six test input events and one voice block. Both regular apps were installed and launched on physical devices. The test harness is absent from both release builds.
- Still required before claiming cellular support on this route is a [real cellular connection](TESTER-GUIDE.md#check-a-cellular-connection), including an unlock and first frame. Physical network handoff is also unverified.

---

# Horizon 0.16.1 · build 28

**Private beta · 21 December 2026.** A viewer on mobile data reported that the Mac answered but a direct connection failed. The matching service returned a verified answer. The viewer did not finish its direct connectivity check. There was no session trace identifying a particular carrier mapping or network filter.

The revised setup keeps mappings active while waiting, allows more time for a reply and checks both directions. A new public address or port observed on a valid packet requires a new round trip to that exact source. The devices then use the verified endpoints for QUIC. A fallback attempt can use the system’s IPv4 translation route. The phone and Mac distinguish missing direct replies from one-way communication. No relay, firewall change or new service was added.

- All 82 release tests passed with Keychain and public matching checks enabled. The five service tests passed. Local path and QUIC tests passed in four consecutive runs.
- Synthetic checks covered a different public address and port, packet loss, an echo from the old endpoint, incompatible sources, legacy peers, a delayed viewer and a changed loopback port. A separate simulator session acknowledged 711 frames, six synthetic input events and one voice block.
- Build 28 was installed and verified on both devices. A real [cellular session away from the Mac](TESTER-GUIDE.md#check-a-cellular-connection) is still unverified. If no direct packets traverse the two networks, the connection must fail without a relay. The new return-path exchange needs independent review alongside the rest of the protocol.

---

# Horizon 0.16.0 · build 27

**Private beta · 21 December 2026.** A saved device has one Connect action. The viewer starts nearby discovery first. After two seconds it can also use the configured matching service. The Mac answers remote requests only for a paired viewer with Remote Access enabled while awake and unlocked. The direct session still needs device verification and an unlock. A failed direct connection ends without a relay.

- First pairing still requires the same local network. Both devices confirm **Remember Both**. Access to the display, input, microphone and Mac audio remains under Mac control. Older pairs restricted to the same network keep that restriction.
- The discovery switch, route checker and manual connection by private IP were removed from the saved-device flow. The privacy page describes the service and how to stop automatic checks. Older versions can still send check-only requests. They cannot start a session.
- All 78 Swift tests passed, including Keychain restore and revocation, discovery eligibility, synthetic QUIC and the two public matching trials. Five service tests passed. The public privacy page matched the checked-in HTML. A simulator session acknowledged 719 synthetic frames with six input events and one voice block.
- Signed build 27 launched on the development Mac and the paired iPhone. The simulator and service checks do not demonstrate a full session on a mobile carrier. Use the [cellular test](TESTER-GUIDE.md#check-a-cellular-connection) before making reliability claims. Independent review and capacity checks are still open.

The findings and scores below describe earlier builds. Instructions for the current version are in the [tester guide](TESTER-GUIDE.md).

---

# Horizon 0.15.0 · build 26

**Private beta · 21 December 2026.** The route check can now tell a user whether their Mac answered and whether the devices exchanged direct probes. It cannot establish that a carrier will carry a full session. The last physical cellular attempt on record ended in a search timeout. There is no verified fix for that specific network yet. Keep another way to reach the Mac when travelling.

## Rescore

**8.5/10**, previously 8.4. Same weights as build 25. This internal score reflects a more usable connection check and clearer access decisions. The test pass rate is separate. A 9.5 recommendation requires reliable use over different networks and unassisted trials.

| Area | Weight | Build 25 | Build 26 | Reason |
| --- | ---: | ---: | ---: | --- |
| Visual craft and native controls | 15% | 9.0 | 9.0 | Checked Mac permissions, first use, saved access and the standard iPhone layout. |
| First connection and onboarding | 15% | 8.6 | 8.8 | Explicit mismatch exit and return to code comparison. |
| Saved access and permissions | 20% | 8.3 | 8.3 | A visible minimize action and safer keyboard behavior. More physical grant and display changes remain to be tested. |
| Desktop viewing and input | 20% | 8.8 | 8.9 | Clearer End state and paused input during confirmation. |
| Reachability and recovery | 15% | 6.6 | 6.9 | Verified more of the connection sequence. Still missing a real carrier session. |
| Clarity of privacy controls | 10% | 9.1 | 9.3 | Published the matching policy. A route check has a separate authenticated purpose. |
| Accessibility and adaptation | 5% | 8.3 | 8.6 | Corrected the largest text layout and checked it with increased contrast in the simulator. |

## Evidence

- **76/76 Swift release tests** passed with no skips in 25.261 seconds. The suite includes a disposable Keychain grant, time-based recovery, a real loopback UDP proof exchange and QUIC on those same ports. That test checks no frames before unlock and generated frames after unlock.
- **5/5 JavaScript tests** passed. Deployed the existing free setup Worker with its original in-memory matching binding. The static policy returned the expected HTML byte for byte. No change to billing, firewall, router or sleep settings.
- The live setup tests published temporary, generated records, verified IPv4 and IPv6 selection, checked answered requests and received an IPv4 STUN mapping. The example IPs were never contacted. This Mac had no globally routed IPv6 address during the check. No physical IPv6-only or NAT64 trial took place.
- Two normal iPhone simulator sessions opened one viewer each and acknowledged 630 and 718 generated frames, six synthetic input events and one voice block per run. With automatic PiP disabled for one background test, the host saw transport loss without a user disconnect after 506 frames. This does not measure sustained PiP.
- Both local product signatures, versions, setup host equality and privacy manifests were verified. The iOS archive was built without distribution signing. Build 26 launched from Applications and matched the local Mac executable.
- The iPhone package is signed for the paired phone. Xcode lost contact before installation could be verified.

## Follow-up on the 22 findings

| # | Outcome in this build | Outstanding verification |
| ---: | --- | --- |
| 1 | Codes Don’t Match stops the attempt. Compare Again preserves the choice screen. | First use with unfamiliar participants. |
| 2 | View-only mode stays available. Accessibility permission is distinct from granting control. | Deny and restore permission on device. |
| 3 | Live and saved access remain separate. Escape no longer turns off a waiting grant. | Switch display during Save and Cancel. |
| 4 | Removal and reset explain what is lost. | Confirm understanding with participants. |
| 5 | Both users review proposed access before saving. | Mixed-version physical pairing. |
| 6 | Check Internet Route tests the saved pair without opening the desktop. | Run the check on mobile data. |
| 7 | The viewer shows discovery separately from verified access. | Compare a nearby signal with remote-only use. |
| 8 | Manual addresses remain under Advanced. | Existing private tunnel. |
| 9 | The overview reports the center position and provides named movement actions. | Touch and VoiceOver on a physical phone. |
| 10 | Fit, Fill and Actual Pixels share a size menu with a bounded toolbar label. | Rotation on different phone widths. |
| 11 | End pauses input. A one-time user sees no false promise about a saved pairing. | Repeat with timed and saved Remote Access. |
| 12 | Pan and Resume control expose selection state to assistive technology. | Count accidental input during pan and zoom. |
| 13 | A missing saved display pauses access and requires explicit replacement. | Unplug a physical monitor and confirm revocation. |
| 14 | Discovery checks adjacent time windows, retries busy rooms and preserves the failure stage. A rate limit slows host polling. | A full home-to-carrier desktop session remains open. |
| 15 | Cancelled biometrics and failed passphrases have separate handling. | Exercise Face ID cancellation and the last attempt. |
| 16 | Speech controls announce their state. Route checks announce their result. | Real VoiceOver and Switch Control trials. |
| 17 | At maximum text size the iPhone removes decorative art and places Scan Code above extra guidance. | Simulator verified. Check additional assistive settings on hardware. |
| 18 | Duplicate names have a short identity suffix and a rename action. | Two physical devices with identical names. |
| 19 | The release archive and both products passed the local manifest checks. | Apple Distribution archive validation. |
| 20 | The public privacy policy is live, matches the app copy and uses no analytics. | Enter the URL and disclosures in App Store Connect. |
| 21 | Native IPv6 negotiation, translated IPv4 and local IPv6 checks are implemented. | Physical IPv6-only network and translated carrier traffic. |
| 22 | Mac development build verified. Developer ID signing and notarization tooling is available. | Developer ID Application, notarization and Apple Distribution credentials. |

## What would justify a higher score

Follow the [mobile data trial](TESTER-GUIDE.md#check-a-cellular-connection). Use two home networks and two carriers beyond nearby range. Record successes and failures, time to a usable desktop, and recovery after a switch, lock, sleep and 24 hours. Confirm **Internet · QUIC** in the session details. Keep the user's screen, credentials, fingerprints and IPs out of reports.

Rerun the unassisted study below, including denial, revocation and device replacement. Seek an independent security assessment. Reassess [setup capacity](Services/Discovery/README.md) before inviting a public audience. A direct-only design cannot supply a relay when an incompatible network blocks a session.

---

# Horizon 0.14.0 · build 25

**Decision — private beta.** The previous build stalled during an actual cellular attempt. The viewer kept searching or reported that it could not find the Mac. No trace identified which step failed. The new build improves the available routes and reports more precise progress. Successful home Wi-Fi to cellular use is still unverified. Keep a backup way to reach the Mac while travelling.

## Editorial rescore · 21 December 2026

**8.4/10**, up from 7.8. The criteria and weights are unchanged. The weighted totals are 7.77 and 8.375. This is an internal assessment of the implemented experience. The 9.5 goal still needs an unassisted user trial and reliable real-world access.

| Area | Weight | Build 24 | Build 25 | Evidence and limits |
| --- | ---: | ---: | ---: | --- |
| Visual craft and native controls | 15% | 8.8 | 9.0 | Checked light and dark Mac layouts and a portrait simulator. Fixed a wrapping permission action and a truncated heading. |
| First connection and onboarding | 15% | 7.8 | 8.6 | Code comparison precedes the access decision. No new first-time participant data. |
| Saved access and permissions | 20% | 6.7 | 8.3 | Both peers see the proposed permissions. Clearing access has a preview. Rerun with multiple same-name devices. |
| Desktop viewing and input | 20% | 8.1 | 8.8 | Size menu, viewport overview and End control. Corner geometry passed. Check real phone gestures and accidental input. |
| Reachability and recovery | 15% | 7.4 | 6.6 | Real cellular discovery failed on build 24. Separate setup and loopback tests passed on build 25. A successful session over cellular remains open. |
| Clarity of privacy controls | 10% | 8.5 | 9.1 | In-app policy, global discovery scope, waiting traffic and removal guidance. |
| Accessibility and adaptation | 5% | 7.2 | 8.3 | Speech activation, a clearer control action and finite motion. Verify with VoiceOver, Switch Control and maximum text sizes. |

## Results and boundaries

- The final release suite passed **69/69** in 24.141 seconds, zero skipped. It included the disposable Keychain relaunch and revocation check. Both [Worker tests](Services/Discovery/worker.test.mjs) passed. Two simulator runs each opened a single viewer and acknowledged 722 and 738 generated frames respectively. Both exercised six synthetic input events and one voice block. This did not use a real desktop.
- A [Swift setup test](Tests/DiscoveryTrial.swift) sent four temporary requests to the configured Worker and received a public STUN mapping. The test never contacted its example peers. The separate [QUIC fixture](Tests/DirectTests.swift) checks unlock, media and input gating on loopback. Neither check reproduces the carrier link.
- [Network and UI regression tests](Tests/ReviewTests.swift) include authenticated source-port handling, endpoint checks, local IPv6 scope, older pairing messages, overview bounds and failure descriptions. One physical IPv6 link-local interface was present for the encrypted Bonjour reply test. No real IPv6-only network or NAT64 carrier trial took place.
- Both app signatures, build numbers, setup host equality and bundled privacy manifests were checked. The unsigned iOS release archive contains the same manifest. The Mac installation in Applications launched and matched the release executable. Xcode read back 0.14.0 (25) on the paired iPhone. It could not open the app while the phone was locked. Launch and a real cellular session remain unverified.
- No relay, firewall changes, router settings, sleep overrides, plan changes or new subscriptions. The [setup service limits](Services/Discovery/README.md) still apply. No external penetration test, independent security audit, new participant trial or App Review took place.

## Follow-up on all 22 findings

| # | Change | Verification still needed |
| ---: | --- | --- |
| 1 | Compare codes first. Then choose Use Once or Remember Both. | Unassisted pairing and mismatched-code refusal. |
| 2 | View only is a valid mode. Enabling input is optional. | Review permission denial and return from System Settings. |
| 3 | Device settings separate live control from next-session defaults. | Repeat Save and Cancel while changing displays. |
| 4 | List removed choices and confirm loss of the saved key or Quick Connect. | Confirm the wording with users. |
| 5 | A pairing offer includes display reuse, control, audio and network scope. Older messages still decode. | Check both versions on a physical pair. |
| 6 | Pairing, ID help and timeout instructions explain internet discovery and private routes. | Test comprehension away from home. |
| 7 | Saved Macs show discovery, scope and nearby signal separately. The prior route is available with optional history. | A signal alone cannot show that a Mac is reachable. |
| 8 | Manual IPv4 entry moved under Advanced. | Test a previously approved private route. |
| 9 | An overview shows the visible desktop and supports jumps in Pan and view-only modes. | Test real touch interaction. |
| 10 | One size menu shows Fit, Fill and Actual Pixels. | Test rotation on different phone sizes. |
| 11 | The viewer has a visible End action and explains whether Remote Access remains available. | Test timed and persistent access. |
| 12 | Pan pauses control, with a labelled Resume control action. | Measure accidental input on device. |
| 13 | A missing saved display can be replaced explicitly. Replacing it invalidates the old access key. | Test unplugging a physical monitor. |
| 14 | Host polling errors surface. The viewer reports progress, retries and distinguishes address lookup, peer response and direct path failure. | **Open** until verified over mobile data. |
| 15 | Explain the last passphrase attempt. Biometric cancellation uses no passphrase attempt. | Check both paths on the phone. |
| 16 | Accessible start and stop speech actions, announcements and interruption handling. | Test VoiceOver and Switch Control. |
| 17 | Entry motion settles. The control action now uses a standard button. | Check Reduce Motion and high contrast on hardware. |
| 18 | Duplicate names expose a short identity suffix and rename action. | Verify with two similarly named devices. |
| 19 | Added a [privacy manifest](Sources/App/PrivacyInfo.xcprivacy) to both packages and an archive check. | Validate a signed distribution archive against [Apple’s API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype). |
| 20 | [Privacy policy](PRIVACY.md) available offline from Privacy & Settings. | Publish an accessible policy URL and enter it in App Store Connect. |
| 21 | First-pair discovery supports local IPv6 scope. Public IPv4 candidates can use system NAT64. | Test [IPv6-only Wi-Fi](https://developer.apple.com/support/ipv6/) and real carrier translation. Native IPv6-only public peer matching is outside this protocol. |
| 22 | Chose direct Mac distribution with hardened Developer ID signing and a [notarization script](Tools/notarize-mac.sh). | Developer ID and Apple Distribution identities are absent. No notarization or public submission. See [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). |

## How to distinguish a cellular attempt

1. Start with a saved pair that allows other networks. On the Mac, enable Remote Access for the correct viewer and Internet discovery. Confirm the Mac says “Discovery reached” with the display present. That confirms the service responded.
2. Use the phone beyond nearby Wi-Fi range. Enable Internet discovery on the phone and tap Connect. Note the last step shown. A timeout before a Mac reply has different causes from a missed probe after a reply.
3. Count success only after authentication, the intended desktop and **Internet · QUIC** in connection details. Include failed attempts, time to first usable frame and recovery over two carriers and two home networks. Never record credentials, screen content, fingerprints or IPs.
4. Repeat after 24 hours, lock, sleep, wake and changes of network. Verify revocation and intentional disconnect separately. Retain the ten-person usability targets below. See the [tester guide](TESTER-GUIDE.md).

---

# Earlier baseline · 0.13.0 · build 24

**Release decision — private beta.** A phone away from home can now try a direct connection to an awake, unlocked Mac without a separate VPN. Continue personal trials. Hold a public launch and any promise of dependable access while travelling until a physical phone completes the flow on mobile data.

**Editorial score — 7.8/10**, up from 7.6 for build 23. This internal assessment covers usability. It does not certify security or predict connection success. Reviewed commit `3643d25` against `e4d2506` on 21 December 2026.

## What changed for a returning user

First pair on the same local network and allow **Other networks** for the saved pair. A local-only pair must approve the wider scope by pairing again locally. Enable **Privacy & Settings → Internet discovery** on both devices. Turn on **Remote Access** for that viewer on the Mac. Keep the Mac awake, unlocked and running. On the phone, tap **Connect**, then authenticate with biometrics or the passphrase. No Tailscale app, account or manual address entry is required for this path.

A nearby connection can succeed even while the phone uses mobile data. Check for **Internet · QUIC** in the Mac connection details and confirm the two devices are beyond nearby Wi-Fi range before counting a cellular success. Existing local, nearby and manual private routes remain available.

## Evidence audit

| Evidence for build 24 | Result | What remains unproven |
| --- | --- | --- |
| Release suite | 62 tests reported in 24.359 seconds. 61 passed, one skipped and zero failed. The opt-in `remoteAccessSurvivesRelaunchAndHonorsRevocation` test did not run. | Recheck the disposable Keychain fixture on the release candidate. Verify real relaunch, revocation and biometric enrollment changes on devices. |
| Direct transport | The first Remote Access fixture stalled before the unlock prompt. After the viewer entered the requesting state on the control stream, the loopback test reached the challenge, observed zero pre-unlock frames and no control, then received at least six synthetic frames and audio after a correct passphrase. | The fixture uses temporary identities and preselected loopback endpoints. It bypasses public discovery, NAT traversal, physical display capture and biometric unlock. |
| Discovery validation | Client tests covered changes of peer, role, time, challenge and address, plus the STUN response and transaction ID. Both Worker tests passed. | Packet loss, address changes, suspended apps, IPv6-only networks and clock differences need field coverage. |
| Live setup endpoint | An initial Python request returned HTTP 403. A curl retry returned 204. A separate four-request exchange with the app user agent and synthetic records returned 204, 200, 204, 200 with both 78-byte records matched. No peer connection followed this exchange. | Check the actual iOS and macOS requests on home and mobile networks. The cause of the first 403 is unresolved. |
| Packages | Both signed apps were installed and launched. Version 0.13.0 and build 24 were read back. Both build products contain the same setup hostname. The installed Mac executable matched the local build. | Distribution signing, App Review and a sustained remote session remain open. |
| Video quality | The release fixture measured mean luma error of 0.439 at native 3024 × 1964 and 6.438 for scaled 4K on a 0–255 scale. Internet sessions use the routed bitrate policy, capped at 40 Mbps. | The 120 Mbps local Max ceiling and earlier simulator frame rates are not internet performance results. Measure readability, input delay, loss, heat and battery over 30 minutes on real devices. |

The earlier [loopback lab](Prototypes/DirectOnly/README.md) used a separate Go helper. The shipped implementation uses [Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/) and a [setup Worker](Services/Discovery/README.md). The lab’s 12-frame shutdown demonstration is historical evidence only.

## What changed for privacy and reliability

- **Discovery defaults off.** Local use still works without a hosted directory. When enabled, the setting applies across eligible pairs on that device. The saved pair’s network permission and the Mac’s Remote Access grant remain separate requirements.
- **Setup has a metadata cost.** While eligible and waiting, the Mac checks about every six seconds. The phone tries nearby discovery first. Cloudflare can observe public addresses, ports, timing, roles and an opaque matching value. The value rotates every five minutes. The Worker keeps a candidate in memory for up to 15 seconds. Provider metadata may persist. Do not promise zero third-party contact.
- **Session content stays direct by design.** The clients check pairing-derived authentication tags, timestamps and fresh challenges before opening a direct QUIC path. The two streams use pinned TLS 1.3 and the existing X-Wing session protection. Remote Access still requires its unlock proof. Failed direct checks have no application relay fallback. A network change requires fresh validation. Independent security assessment is outstanding.
- **Capacity limits personal trials.** At a six-second interval, one continuously waiting Mac would make about 14,400 polls per day, ignoring network delays. Seven at that rate would make 100,800 before phone requests. [Workers Free](https://developers.cloudflare.com/workers/platform/limits/) and [Durable Objects Free](https://developers.cloudflare.com/durable-objects/platform/pricing/) each list 100,000 requests per day. Each valid poll uses both allowances. Quota exhaustion or third-party traffic can stop discovery. Establish an abuse-control and capacity plan before expanding the trial.

## Same editorial rubric

| Area | Weight | Build 23 | Build 24 | Basis |
| --- | ---: | ---: | ---: | --- |
| Visual craft and native controls | 15% | 8.8 | 8.8 | The existing design remains coherent. Inspect the longer settings text at large sizes. |
| First connection and onboarding | 15% | 7.8 | 7.8 | Pairing stays local. The code screen still gives obsolete away-from-home guidance. |
| Saved access and permissions | 20% | 6.7 | 6.7 | Pair consent, app-wide discovery and an active Mac grant remain difficult to distinguish. |
| Desktop viewing and input | 20% | 8.1 | 8.1 | No new physical evidence on zoom, control errors or latency. |
| Reachability and recovery | 15% | 6.2 | 7.4 | Connect can try a direct route without a separate VPN. Authenticated transport and discovery passed separate checks. Carrier coverage and recovery remain unmeasured. |
| Clarity of privacy controls | 10% | 8.5 | 8.5 | The switch explains setup metadata. It should also explain polling while waiting, scope and how to stop it. |
| Accessibility and adaptation | 5% | 7.2 | 7.2 | No new VoiceOver, contrast or large-text evidence. |

Weighted totals are **7.59 → 7.77**. Only reachability changes. Its 1.2-point increase contributes 0.18 overall. The reported zero successes among ten people concerned an older flow. No new user trial was conducted.

## Priorities before wider release

1. **Correct the setup instructions.** The [code comparison](Sources/App/VerifyConnection.swift#L60) and [pairing ID explanation](Sources/App/StartScreen.swift#L405) still say a private route is required away from home. The [saved Mac card](Sources/App/TrustedDevices.swift#L32) omits internet discovery. [One timeout message](Sources/App/Connected.swift#L1071) can repeat the old advice. Show the applicable permission, discovery setting and one next step beside each Mac. Reserve “Connected” for a verified session.
2. **Make failures actionable.** [Mac discovery](Sources/App/Pairing.swift#L612) suppresses lookup errors during polling. Distinguish a quiet inbox from discovery unavailable. [The client](Sources/Core/PrivateSession.swift#L439) can attribute a missed probe to network blocking. Use neutral wording when the cause is uncertain. Offer Retry and Cancel. Keep manual IP entry under advanced options.
3. **Run the physical trial.** Record attempted route, outcome, time to first usable frame, input response and recovery on two carriers and two home networks. Include failed attempts. Verify lock, sleep, wake, lost connectivity, revoked access and an explicit disconnect. Use a harmless display and never record codes, addresses, fingerprints or user content. See the [tester guide](TESTER-GUIDE.md).
4. **Close distribution and assurance gaps.** The inspected iOS build lacks a privacy manifest. Inventory required-reason APIs including UserDefaults, publish an accessible policy explaining discovery, and test IPv6-only pairing and access. Confirm the Mac sandbox or Developer ID distribution path. Review authentication, permissions and service availability independently before public distribution. See [privacy boundaries](SECURITY.md) and [Apple’s review guidance](https://developer.apple.com/app-store/review/guidelines/).

## What would warrant a higher score?

Use the same tasks and rubric for a new ten-person trial. These are proposed targets. Keep a separate record of whether the network allowed a direct route.

| Task | Target |
| --- | --- |
| First connection | At least nine pair and view within two minutes without coaching. All ten reject mismatched digits and can stop sharing. |
| Return access | At least nine reconnect after relaunch without resetting the Mac passphrase. Every revoked viewer loses access. |
| Away from home | At least nine correctly predict when nearby Wi-Fi, a private route or cellular discovery can work and can turn discovery off. |
| Desktop control | At least nine reach a corner, click, type, zoom, switch displays and disconnect without help. No unintended commands. |

Repeat the remote trial after 24 hours of idle time with normal Mac sleep settings. Check Picture in Picture, network handoff and wake separately. Count a failed connection attempt even if the next attempt succeeds.

## Evidence map

[Integrated transport checks](Tests/DirectTests.swift) · [Discovery client](Sources/Core/InternetDiscovery.swift) · [UDP checks](Sources/Core/DirectProbe.swift) · [Connection lifecycle](Sources/Core/PrivateSession.swift) · [Setup service tests](Services/Discovery/worker.test.mjs) · [Worker](Services/Discovery/worker.mjs). Build and device logs remain local. This is a product review and evidence audit, without penetration testing, App Store submission or an independent certification.

---

# Earlier baseline · 0.12.3 · build 23

**Personal testing only.** The changes focus on local video fidelity and clearer guidance when a saved device is on a different network.

## Local video

- With Max selected, a compatible viewer can receive the selected display’s native backing dimensions on an eligible local connection. A 3024 × 1964 display previously had to fit inside a 3840 × 2160 frame. The stream remains H.264 and compressed. Fit, Fill, Actual Pixels and pointer mapping now use the source aspect ratio.
- The local Max encoder can work on two frames concurrently. The combined encode and network window is at most three frames and shrinks as acknowledgements age. The 120 Mbps local target and 40 Mbps routed limit remain in place. Traffic and delivered frames are separate measurements.
- Both devices advertise video capabilities inside the authenticated session. Legacy peers can omit the new fields. Width, height, aspect ratio and codec dimensions are checked. The input coordinate space is unchanged. The top and left edges have explicit regression coverage.

## Private routes

The route chooser shows current private IPv4 addresses and distinguishes a previously used address from a candidate. A tunnel interface alone does not prove the Mac can reach the viewer. Authentication still uses the stored pair. This build adds no external service, router integration, internet-facing listener or automatic port mapping. A distant phone on cellular still needs an independent private route.

## Checks

- The release suite passed 59 tests, including a disposable Keychain record, native and fallback video negotiation, geometry in both orientations, timing, and missing or changed route addresses.
- The stall, loss and disconnect smoke test and 100 fresh loopback sessions passed. The last generated 3024 × 1964 runs on iPhone and iPad simulators each acknowledged 705 frames in about 12 seconds. The iPhone simulator acknowledged 688 at 3840 × 2160. Each final one-second sample was 60 fps. A separate iPad sample while compiling was 50 fps. Simulated control and audio checks passed. The no-PiP background check observed transport loss without an explicit disconnect.
- The scrolling-text fixture compared decoded luma against the same source at original pixel centers. Mean absolute error over the sampled region was 6.438 for the scaled 4K path and 0.439 for native 3024 × 1964 on a 0–255 scale. This is a controlled grayscale fixture. It does not measure phone display output, full-color reproduction or Wi-Fi performance.
- Both signed builds were installed and launched on the Mac and paired iPhone. These installation checks did not capture a real display, microphone or passphrase.

## Remaining checks

Use the [tester guide](TESTER-GUIDE.md) to compare fine text and motion on a physical phone, switch resolutions and displays, verify PiP, rotate and reconnect. Measure sustained frame delivery and battery use on real Wi-Fi. Test reachable and unreachable private networks, including tunnel address changes. Independent security assessment, broader user trials and App Store distribution checks remain open.

# Earlier baseline · 0.12.2 · build 22

**Personal testing only.** The reported onboarding trial had no successful unassisted users among ten testers on the prior flow. The earlier internal design ratings overestimated ease of use. This update needs a new unassisted trial.

## What changed

- A saved viewer can use **Remote Access → Until I turn it off** with one Mac passphrase setup. A separate system display picker covers missing saved displays. Sleeping or locking the Mac pauses discovery and streaming.
- A paired iPhone or iPad can opt into biometric unlock. Cancelling offers passphrase entry. A normal disconnect ends the session and leaves continuous access enabled.
- The Mac uses large labeled permission buttons. **Device Settings** is available while waiting. Turning off access keeps the saved credential. Removing the passphrase, changing the permission scope, forgetting the viewer or exhausting three attempts retires it.

## Evidence and remaining checks

- Three consecutive release runs passed all 53 tests with `HORIZON_TEST_KEYCHAIN=1 swift test -c release`. This includes a disposable random Keychain record. One earlier loopback run failed before approval. The fixture now waits for listener readiness instead of a fixed delay. Its original failure cause was not conclusively established.
- A separate disposable Mac process test created a grant, verified it after exit, rejected a stale proof, confirmed disabled state in a fresh process, re-enabled it and verified the remaining attempt count. The temporary entry was removed and absence was checked.
- Synthetic streaming passed stall, loss, disconnect and 100 fresh loopback connections. iPhone and iPad simulators displayed generated 4K video. Mac previews used fictitious devices and permissions in light and dark mode.
- The signed 0.12.2 (22) build was installed and launched on the Mac and paired iPhone. No real desktop or passphrase was used to test the new access flow.
- Test on real hardware with a non-sensitive display. Cover first setup, automatic unlock, cancellation, biometric enrollment changes, relaunch, screen picker cancellation, overnight availability, permissions, network changes and lock transitions. Confirm that a different viewer cannot reuse this access. Independent security review and distribution checks remain open.

## Next usability trial

Ask each tester to pair, grant only the intended permissions, disconnect, reconnect after a Mac app relaunch, then turn access off. Give no coaching. Record the step where they get stuck and whether they can explain what turning access off does. Keep codes, keys and screen content out of the notes.

# Earlier baseline · 0.12.1 · build 21

**Decision — personal testing only.** The product review rates this build **7.9/10**. This is an internal judgment, separate from test pass rates and security certification. Long-distance routing, device testing and distribution remain the biggest gaps.

| Area | Weight | Score | Findings |
|---|---:|---:|---|
| Mac design | 15% | 9.2 | The full and compact dashboards show privacy state, keyboard permission and the selected device. The menu bar distinguishes idle, remote access and sharing. Verify window resizing with many viewers. |
| iPhone and iPad | 15% | 8.9 | The new mark leaves more room for device names. Large text, practice gestures, pointer settings and Actual Pixels address common usability issues. Test with VoiceOver and a physical iPad. |
| Onboarding | 10% | 8.8 | Clearer pairing roles, access choices and recovery steps. A missing nearby hint is inconclusive. Observe first-time users pairing without coaching. |
| Privacy | 10% | 9.0 | Local pairing, direct streams and optional diagnostic sharing. Network observers may see local discovery. Users should understand visibility and revocation. |
| Security assurance | 10% | 7.0 | Local tests exercise consent and fresh authentication. Independent assessment and device-level biometric lifecycle testing remain open. |
| Reliability and video | 20% | 7.5 | Synthetic streaming, recovery, bounded Max queue and quality switching are covered. Verify overnight availability, sustained performance, gesture latency and real network transitions. |
| Connectivity | 10% | 6.5 | Reconnection can use a previously approved route. Cellular data alone cannot reach an isolated home Mac. There is no relay fallback. |
| Delivery | 10% | 5.5 | Signed personal builds are available. Mac distribution signing, notarization and tester distribution remain open. |

## Review and retest

1. The first pass found ambiguous readiness, no saved-route retry on a fresh Connect, cramped permission controls and insufficient touch guidance. Added a rotating availability hint, private-route retry, clearer access controls and a local practice surface.
2. Layout review exposed a compact header wrap and limited space at large text sizes. Simplified the header, removed repeated app titles and checked full, compact and narrow Mac layouts plus two iPhone text sizes. The new two-pane mark has optical variants for small icons, tinted mode, the menu bar and light backgrounds.
3. A simulator startup race caused a false failure. The test now waits for the current listener. A separate high-quality pass identified the previous 40 Mbps ceiling and serialized frame delivery. Max permits two outstanding frames on eligible local links, reduces bitrate under pressure and keeps the same dimension and packet limits.
4. The final release suite passed 50 tests. On a pre-rendered scrolling pattern the median 4K encode took 18.05 ms with standard BGRA and 13.99 ms with low-latency 420v. These measurements exclude capture, delivery, decoding and display. Reproduce with `swift test -c release --filter maximumVideoRoundTrip`. Results will vary.

5. All 100 loopback connections passed, including ten live Max → 40 Mbps → Max transitions. The synthetic 4K iPhone and iPad runs each opened one viewer, returned six input events and one voice block, and acknowledged 524 and 483 frames respectively. Their last one-second windows measured 41 and 42 fps. Those are samples, not averages. Disabling automatic PiP and backgrounding the simulated phone interrupted the transport without sending a deliberate disconnect.
6. Both signed development builds installed and launched over 0.12.0. The Mac was verified with Max selected. Real display capture in 420v, on-device sustained 4K throughput and hardware PiP on this build still need testing.

## What would justify a higher score

Before commercial deployment, measure input-to-display latency and frame pacing on real hardware, test 24-hour idle recovery across lock, sleep and network changes, verify revoked permissions, run accessibility and onboarding sessions, obtain an independent review and test signed distribution. Retain direct-only routing and set clear expectations about reachability. A 9.5 release rating would require evidence from these checks.

# Earlier baseline · 0.11.0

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

## Checks added for 0.11.0

- The decoder handled 1080p → 4K → 1080p keyframes on a single synthetic stream. Adaptive policy tests cover throttling, sustained recovery and manual selections. Verify live ScreenCaptureKit changes and PiP on real hardware.
- An isolated local Keychain fixture exercised a legacy record, multiple additional host and viewer records, edits and scoped removal. Validate real device upgrades before distribution.
- 1,000 simulated connection state cycles rejected obsolete completions. This count describes state transitions only. It does not measure network success rates.
- Check scanner interruption and resume, optional activity history, shortcuts, iPhone landscape and large text, physical network changes and overnight access with a trusted tester.

## Reproducing the 0.11 baseline

A clean checkout without developer signing settings built the Mac app, the iOS simulator app and the unsigned iOS device target. The release suite passed 41 tests and the synthetic benchmark passed its stall, loss, disconnect and fresh-session checks. The long-idle tests simulate elapsed time. They do not establish overnight reliability on physical hardware.

Run the [contributor checks](CONTRIBUTING.md#run-the-checks) and follow the [tester guide](TESTER-GUIDE.md). Review [privacy boundaries](SECURITY.md) before testing with another person. Local device logs, screenshots and development journals stay outside the public repository.
