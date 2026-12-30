# Horizon commercial launch plan

**1.0 · 113 waiting for App Review · Manual release** · [Website](https://horizon.x-dream.tech/) · [Help](https://horizon.x-dream.tech/help)

Both 114 packages are waiting for App Review. The Mac submission includes both plans and their group. The signed distribution preflight passed. On 30 December the sandbox endpoint returned 204. Production still returned 404. Confirm end-to-end eligibility before taking customer payments. See [the release review](../RELEASE-REVIEW.md).

**The reason to pay** is a saved trip back to the Mac. Check the Mac before interrupting work. Open the desktop only when needed. Build 113’s companion export includes the production push entitlement. Delivery has only been simulated. Keep the alert out of sales copy until a real phone receives it with Horizon closed.

[Run the private pilot](PILOT.md) for setup, handoff and required evidence. Use the [submission worksheet](APP-REVIEW.md) to verify Store-specific claims. The public help and privacy pages are live. Downloads and checkout remain closed.

## Check the public site and service access

Build with `python3 Tools/site.py` then run `python3 Tools/store_readiness.py`. This read-only command checks the four public pages for an exact match, script restrictions and protection from automatic changes by the proxy. It also checks the two subscription endpoints without sending a transaction. Missing endpoints and older public pages must remain visible in the report. A passing result does not prove a real subscriber can use the service.

Use `python3 Tools/site.py` and compile `Tools/CheckSite.swift` with `xcrun swiftc -parse-as-library Tools/CheckSite.swift -o .build/check-site`. Run `.build/check-site` for the offline copy and `.build/check-site --published` for the approved domain. Both runs verify the four pages at 320, 390, 740 and 1120 points with regular and enlarged text. The public check uses a temporary WebKit session, limits requests to the Horizon origin and leaves page scripts off. It checks the contact links without submitting a support request.

On 30 December the four live pages matched the staged files byte for byte and passed 32 WebKit layout checks. The new setup guide and privacy scope are live. Keep the availability page in place until both Store links resolve for customers.

## Release sequence

1. **Demonstrate locally now.** Use fictional data and time the first check with ten people individually. Proceed once at least nine can get a reading unaided within three minutes and nobody mistakes old data for live information.
2. **Prove unattended use.** Reduce idle traffic and prepare signed test builds. Run the carrier and overnight tests below. Require a minimum of 95 fresh Monitor readings within 30 seconds in 100 attempts. Count desktop and unlock failures separately. A passing Monitor test says nothing about the ability to control a Mac.
3. **Prove repeat value.** Give the pilot group one job to follow for a week. Record missed events and unwanted interruptions. Look for five repeat users and at least three who can describe what the service saved them and choose the paid offer. Treat this as an early buying signal.
4. **Launch narrowly.** Complete the distribution and trust checklist. Watch successful first readings, real purchases, refunds, first renewals, service usage and support time. Pause expansion if costs exceed proceeds or if unauthorized access, revocation or update failures occur.

## What to offer

**One Mac subscription, two billing periods.** The US price is $4.99 per month or $49.99 per year, beginning after one eligible 14-day trial. The iPhone companion is free. The private beta collects no payments. The intended subscription follows the purchasing Apple Account across Macs. Each Mac needs its own pairing and permissions. No purchase or renewal can grant device access or change consent.

Sell through the [Mac App Store](STORE.md). The iPhone companion stays free and contains no checkout. Expiry stops hosting while the Mac still offers local health and device removal. Validate the [companion and remote desktop rules](https://developer.apple.com/app-store/review/guidelines/) with App Review before launch.

Measure the daily cost of waiting, active checks and forwarding per pairing. Include support, taxes and refunds before opening sales.

## Measure discovery before inviting a group

A remote [listener](../Sources/Core/InternetDiscovery.swift) can use a single connection per five-minute room with short overlaps. In build 113 an authenticated, fresh LAN presence hint can pause just that viewer’s Internet search. A foreground phone responds only to known hosts. No permission changes. A disappearing signal resumes the normal search. Subscription checks for alerts remain independent. See the [reproducible capacity scenarios](../Services/Discovery/Store/README.md#model-local-presence).

Use the [offline registration check](../Services/Discovery/README.md#plan-a-supervised-batch-offline) before adding test hosts. The local 64-room exercise checks routing and separation. It does not represent a day of production traffic.

1. Record aggregate request counts, time connected, bytes forwarded, failed routes and quota errors in a private test. Exclude device names, addresses, commands, screen contents and stable user identifiers from test reports.
2. Measure the hibernating connection per approved pair, including overlap during room rotation. Compare it with polling for idle cost, first reply, wake, network changes and recovery after a service restart. Keep local pairing and direct connections independent of the hosted service.
3. Enforce usage limits, budget alerts and a safe response to quota exhaustion. Check the [current fallback limits](../Services/Discovery/bridge.mjs) of 30 minutes or 512 MiB, whichever comes first. Make the reason for a stopped session clear. Keep the pilot within its approved free allocation and stagger tests until capacity is proven.

## What to build before charging

| Work | Acceptance check |
| --- | --- |
| Job monitoring | A selected command explicitly reports waiting, failure and completion. One incident produces one alert and one recovery. A stale or missing report stays unknown. |
| Alerts away from the app | With consent, use [Apple Push Notification service](https://developer.apple.com/documentation/UserNotifications/sending-notification-requests-to-apns) with a generic message such as “Your Mac needs you.” Authenticate before showing details. Reconcile missed or delayed alerts on return. Test denied notifications, expired tokens, unpairing and offline delivery. |
| Away access | Run the physical trial below after 24 hours idle, on cellular, after a handoff, and with the display off. Record Monitor, unlock and Desktop separately. Test the five-minute phone lock return with both iPhone unlock methods. No expired, revoked or interrupted session may silently resume. |
| Safe recovery | Explain when a Mac is asleep, unreachable, locked or needs local sign-in after restart. Test signed updates, rollback, permission retention and uninstall on a clean Mac. Provide a way to stop hosting and revoke a lost phone locally. |
| Billing | Run the [Store checklist](STORE.md) against real App Store Connect products. Verify renewals, grace, expiry, refund and restore on a second Mac. Keep the iPhone free. |
| Support | Publish setup and troubleshooting guides, a support address, a security contact, a refund route and service status. Provide an optional diagnostic report users can inspect before sending. Keep secrets and personal content out. |

## Prepare distribution

- [ ] **Seller.** Choose the public seller name and individual or organization enrollment. Check the product name in intended markets, contributor and asset rights, dependency notices, terms and privacy obligations. Confirm [Apple Developer Program membership](https://developer.apple.com/programs/enroll/) and the app, widget and Keychain identifiers before moving teams. Test how existing pairings migrate.
- [ ] **Mac.** Use the sandboxed `HorizonStore` archive. Verify App Store updates with the prior version installed, including preserved pairings and access withdrawal. Keep the direct updater and helper installers outside this target.
- [ ] **Supported hardware.** Minimum macOS 26 and iOS 26. Check the signed Store builds on a clean Mac, a Mac mini and a laptop. Only advertise features delivered in those builds. The current [capability table](STORE.md) identifies personal-only features.
- [x] **Private uploads for 112.** Xcode validated and uploaded both archives with crash symbols, including the widget.
- [x] **Private pricing.** Both downloads are free. The monthly and annual plans cover all 175 current storefronts, with one eligible two-week trial per group. New storefronts require a separate decision. App availability remains unset.
- [x] **Seller setup.** The developer team is active and the development Mac is registered. Apple lists active agreements and banking, and active or complete tax records. Digital Services Act review is separate and remains open.
- [ ] **iPhone.** Install the processed build through TestFlight. Confirm the free companion and widget preserve the expected pairing and storage access. Get separate approval for [external testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/).
- [x] **Singapore catalog.** The [signed Mac check](STORE.md#check-the-sandbox-catalog) verified both registered products, prices and trial terms.
- [x] **Annual trial, renewal and expiry.** Apple’s signed test history confirmed the trial, a subsequent renewal and later expiry on the same annual subscription. The group no longer offered a second trial.
- [ ] **Payments.** Provide subscription review screenshots for both durations. Test pending payment, billing failure, grace, restore on a second Mac, cancellation, refunds and revoked access in the [Apple sandbox](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/overview-of-testing-in-sandbox/). Verify that hosted access ends after expiry and refund. Sell ongoing monitoring value. Apple prohibits charging for the system push capability itself under its [review guidelines](https://developer.apple.com/app-store/review/guidelines/).
- [ ] **Trust.** Independently review pairing, unlock and password handling, revocation, helpers, transfers, updates and fallback. Resolve significant issues before opening access. Keep the published [privacy notice](../PRIVACY.md) consistent against the app, [App Store disclosures](https://developer.apple.com/app-store/app-privacy-details/) and actual data flows. Explain fallback defaults, the phone passcode return window and any new alert service. Complete [encryption export review](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/).
- [ ] **Store page.** Use screenshots from the actual release with fictional content, clear Mac requirements, supported platforms, an age rating, support and privacy URLs, a short demo, and an honest explanation of when local sign-in is needed. Start with the [positioning guide](positioning.md).

## Private pilot

**The first customer** is a Mac owner who has already lost time because a job stopped or needed an answer while they were away. Start with people running long commands, local AI workloads or media jobs. Ask about the last time this happened, how they found out, and how much work they lost.

**The promise** is a fast, private answer to “Does my Mac need me?” Monitor can answer without opening a desktop. A script can explicitly report that it needs input. An open app or a listening service alone cannot tell us whether a job is progressing.

### Show the product in one minute

Open [the offline demo](index.html). Choose **Paired**, **Monitor**, then **Locked**. The same phone can check health while the Mac is locked. Desktop access waits for the Mac to be unlocked. Show the time of the reading and the phone label. Let the participant explain what they would do next. Use `python3 Tools/package.py preview` to create a single HTML file with embedded sample images. It makes no network requests and collects no responses.

**For the usability test, skip the demo until after the timed task.** Use supervised test devices with no personal content or prior pairing. A development build belongs on its registered test device. Keep developer builds, local keys and configuration out of outreach.

### Run the trial

1. Have both devices on the same trusted network. Use an awake, unlocked Mac. Give no navigation hints. Say “You’re about to leave. Check how this Mac is doing from the phone. Keep its screen private.” Start the timer. Look for a fresh Monitor reading, the participant’s understanding of access and any accidental desktop opening.
2. For the task test, the facilitator prepares three passing app checks and enables **Include task state in approved status checks** in **Health → Checks → One-time checks → Track a task… → Alerts & sharing**. Only use a test Mac with the intended trial reader. This setting applies to all approved readers.
3. In Terminal, go to the project folder. In the task panel choose **Track a Command → Copy Command Prefix**. In Terminal, paste that prefix, append `/bin/bash Tools/trial-task.sh` on the same line and press Return. The included script runs for ten seconds, signals that it needs input, then waits. Keep Monitor open. Time recognition from the first visible warning. Press Return on the Mac to finish. Confirm both screens show the new outcome. A fresh prefix is needed for each run.
4. Repeat over mobile data using **Advanced → Run diagnostics**. Expand the manual tests and select **Test Monitor**. Record the route shown with the new reading. Count fresh Monitor results separately from desktop connections. If a connection fails, record the failure. Do not change firewalls or router settings. Record tests with a sleeping or locked Mac separately.
5. Repeat over one week with the participant’s own harmless work where feasible. Ask “What did you check without being prompted?” and “When did you have to return to the Mac?” Ask for a concrete example before discussing price.

Use the [offline worksheets and report](PILOT.md#record-the-results-privately) to keep the following anonymous observations locally outside the repository. Use anonymous participant and network codes. Omit names, addresses, pairing codes, logs, screenshots and job content.

| Measure | Proposed decision rule | Evidence so far |
| --- | --- | --- |
| First reading | At least 9 of 10 new users, unaided within 180 seconds | Pending |
| Understand state | 10 of 10 identify the waiting task within 5 seconds | Pending |
| Trust | Zero accidental desktop openings or historical readings mistaken for live data | Pending |
| Away from home | At least 95 fresh readings within 30 seconds in 100 attempts across at least two carriers and two home networks. Include handoffs and separate direct from fallback outcomes | Pending |
| Continued use | At least 5 of 10 return unprompted on three separate days in one week | Pending |
| Value | At least 3 of 10 describe a specific avoided interruption and choose the planned price over declining to subscribe | Pending |

These are proposed pilot thresholds. A preference is weak evidence. Once the store is ready, track paid starts, refunds and first renewals separately. Count revenue only from actual sales. A sample of ten guides the next iteration.

### Test the offer without charging

The [local catalog](../Config/MacPlans.storekit) contains one group. Run **Product → Test** on the HorizonStore scheme for My Mac and run `MacPlanTests` in the iPhone simulator. The latter includes the Mac logic only in a test bundle. Both use [local StoreKit tests](https://developer.apple.com/documentation/storekittest/sktestsession). The public storefront remains closed.
