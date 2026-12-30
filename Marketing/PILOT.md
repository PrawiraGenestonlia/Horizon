# Horizon private pilot · 1.0 (113)

A useful check-in ends with a decision. Can I leave the Mac alone, or do I need to open its desktop? Test that decision on an account with disposable files. Let Monitor work on its own. A working status check never proves that video, keyboard input or unlocking works.

## Record the results privately

Run these commands from the project folder. Each new pilot gets an empty directory outside the repository. Keep the files locally and restrict access to the facilitator. Use one set per build. The tool does not collect analytics or upload anything.

```sh
python3 Tools/pilot.py init ../output/Horizon-1.0-113/Pilot
python3 Tools/pilot.py report ../output/Horizon-1.0-113/Pilot --store
```

Use `init` once. Keep the header, IDs and all rows. A fully blank set of results means untested. Record every attempt, including mistakes, timeouts and failed connections. Use seconds with a decimal point and up to three decimal places, or `miss` if no result arrived. Use `yes` or `no` for yes/no questions. Leave out names, addresses, job text, screen content, secrets and device identifiers.

| Worksheet | What to record |
| --- | --- |
| first-use.csv | Use P001 through P010 for ten people. Record whether they needed help, seconds to Monitor, seconds to recognize the waiting task and both privacy mistakes. A person who needed help gets `unaided=no`. |
| cellular.csv | Use A001 through A100 in test order. Use stable codes such as C1 and C2 for carriers and H1 and H2 for home networks. Record a network handoff, whole hours of uninterrupted Mac readings, lock and display state, then `direct`, `fallback` or `unknown` and seconds to Monitor. Use `unknown` only with a miss. For unlock, video and input separately use `pass`, `fail`, `unknown` or `skip`. Skip unlock if already unlocked. Only count input after verifying video. |
| return.csv | Use the original P codes after one week. Count distinct unprompted days from 0 to 7. Mark a specific avoided interruption, then `monthly`, `annual` or `neither`. Count missed and duplicate events separately. |

Pass `--require-targets` to fail on missing or below-target phases. Keep each edition in a separate folder. Only fresh Monitor readings within 30 seconds count toward carrier and home network coverage. Include a successful handoff, both routes, and a fresh reading after the display has been off with the Mac awake and locked for the overnight check. Record actual elapsed awake time.

For `report --store`, confirm in each locked attempt that the phone has a fresh reading, that unlock is unavailable and that video and input are blocked. Record `blocked` separately for these three observations. A network failure, a skipped check or a missing approval is insufficient. Never enter a password to test the Store edition. On an unlocked test console with the display off after 24 hours, require a fresh reading, video and verified input in the same attempt. Exercise direct and fallback routes separately. Any incomplete overnight desktop attempt keeps this check open.

The report without `--store` still requires the separate unattended unlock, video and input journey together in every overnight locked attempt. Store results cannot establish that capability. Investigate missed and duplicate alerts in either edition. A pilot report cannot authorize a launch.

## Phase 1 · First use

Open the [help centre](https://horizon.x-dream.tech/help) and [availability page](https://horizon.x-dream.tech/downloads). The beta has no checkout. The intended offer is one Mac subscription, US$4.99 monthly or US$49.99 annually, with one 14-day introductory trial for eligible customers. The iPhone companion is free. Use StoreHostTests on Mac and MacPlanTests in the simulator. Neither test uses real money. The [Store guide](STORE.md) separates the test offer from the personal beta.

Use the [first-use script](LAUNCH.md#run-the-trial) with ten new people. Give no hints before the first reading. Record elapsed seconds, whether anyone opened a desktop accidentally and whether anyone took a saved reading for a live one. A nearby label alone never counts as live. In **More → Advanced**, review screen sharing and alerts in place. Keep the detailed connection tests inside **Run diagnostics**.

For general questions use [GitHub issues](https://github.com/PrawiraGenestonlia/Horizon/issues). Route security concerns to [private reporting](https://github.com/PrawiraGenestonlia/Horizon/security/advisories/new). Review the optional support summary in **Help & About** before sharing. Keep addresses, codes, credentials, device identifiers, project names, terminal output and screenshots out of tickets. Nothing opens a ticket automatically.

## Phase 2 · A real trip away

Record a sleeping display and a locked session separately. Leave the Mac’s normal security settings intact. If the console is already unlocked after 24 hours with the display off, record an awake, unlocked attempt with `unlock=skip`. The report shows the proportion with a fresh reading, video and working input in the same attempt. It cannot satisfy the separate lock-screen test. When the Mac has no usable display, verify Monitor independently. Never count a health reading as desktop access.

1. Install matching builds, pair on the same trusted network and verify the correct Mac. For desktop trials, explicitly approve a display and control. Confirm a scratch document accepts input. Confirm each Mac in a multiple-Mac test is separately paired. Keep a person available at the host.
2. Leave the Mac signed in, plugged in and awake with Horizon running. Allow automatic screen locking. On iPhone choose **… → Advanced → Run diagnostics → Test Monitor and Desktop** or **Test Monitor**. Choose **Remind me in 24 hours** if useful. The reminder contains no result.
3. After 24 hours, move out of Wi-Fi range and turn Wi-Fi off on the phone. Start a fresh Monitor connection. Require a fresh reading and measure time to that reading. Reopen Diagnostics and look for **Monitor after 24 hours**. This records the first reading of a new mobile session after 24 hours of uninterrupted Mac sampling. A Mac restart or a gap longer than 15 seconds starts a new window. The indicator cannot verify 24 hours of network availability, independent carrier routing or the phone's exact route through a fallback. Phone results are in memory for at most a day.
   **First reading** measures the interval from starting a saved Monitor request to its first fresh reading, including verification. Match the time and route to this attempt. Background returns and subsequent refreshes do not replace it. Use a separate timer if necessary. A previous success on this screen never counts for a later failure. These results stay in memory for at most 24 hours.
4. Repeat with the display asleep and with the Mac locked. Verify that monitoring and desktop access follow their separate permissions. A missing acknowledgement stays unknown. Do not retry automatically. Record the first usable desktop frame and successful input separately. On the MacBook, save an external display. Confirm an absent primary blocks desktop access without an approved backup. Approve the built-in panel under **Devices → Backup Display**, remove the external display and repeat. Reconnect the primary and check that the next new session chooses it. Withdrawing the backup must block any new fallback. Test Phone Workspace only on builds that include it. Keep those results separate from Store coverage. Keep a local recovery path after power loss, restart or a blocked login. See the [hardware matrix](../TESTER-GUIDE.md).
   On the sharing Mac open **Connection → Advanced → Test Control**. From the paired phone click the test target and type H within one minute. A local click, an unrelated session or a permission check cannot pass this test. Confirm the on-screen result. Check delivery in an ordinary empty document too, then revoke control and confirm input stops. Repeat with the signed Store edition after an update. Never record typed text, screenshots, passwords or names in the worksheet.
5. Use two carriers, two home networks, path changes, a router restart on an isolated lab network, a quiet 48-hour interval and a 72-hour interval. Count failures and timeouts. For each attempt record anonymous carrier and home codes, interval, direct or fallback, seconds to Monitor, and separate unlock, video and input results. Keep the record outside Git. Require at least 95 of 100 fresh readings within 30 seconds. Exclude synthetic results.
6. Revoke the test pairing during Monitor and during Desktop. Check that the active channel ends and that a new connection is refused. Clear reminders, history and any downloaded test files on the test phone. A Mac can revoke access without contacting a lost phone. It cannot remotely erase that phone.

### Edge cases for the same test

- Give two paired Macs the same display name. Enable the optional widget, check each one and forget the first test pairing. The second reading should stay visible with its original timestamp. Removing its own pairing or turning saved readings off should remove it.
- Stop a shared app and wait for a failed check. A cached pass or a reconnect must not report recovery. Restart the app and wait for a new successful check on the same connection. Verify a single recovery. Withdraw access and confirm its name disappears.
- Unplug the external monitor after approving a backup for just one test phone. Check another phone cannot use it. Repeat with a locked Mac, no backup and a sleeping but attached monitor. Record health, unlock, video and typing separately.
- Interrupt mobile data and return to Monitor. The stale reading must lose its live label. Keep a record of each outcome before starting another diagnostic because a retest clears the old result for that test.

- On an approved test network that already blocks WebSocket upgrades, verify an HTTPS wait begins and a check reaches the correct paired Mac. Verify that disabling fallback stops the signed wait path. Simulate a buffering gateway. Verify a quiet 55-second response renews the wait without waking the Mac and an actual request prompts a fresh lookup. Simulate a gateway that cuts a long response at 30 seconds. Check a quiet 25-second response and a real wake over that path. Check six-second polling against a responding test service missing all four listeners, then verify repeated service failures slow down and a successful lookup restores normal timing. Do not change a customer’s router or firewall. An HTTPS hint cannot carry a desktop. The devices still need a usable direct or fallback connection.

### Local discovery and service limits

Test a Mac paired to two phones on the candidate build. With one phone open on the same LAN, confirm only that phone’s idle Internet listener pauses. Open Monitor on the second phone over cellular. Move the first phone to cellular, allow the rotating reply to expire and verify it can reach Monitor again. Repeat with Local Network permission denied, the app suspended and the phone removed from Devices. After removal the last phone must stay disconnected. Do not record addresses, codes or room names. A frozen app or a cached Bonjour record cannot demonstrate presence.

Compare daily Worker requests, Durable Object requests, duration, storage and busy responses before and after the change. Include the first minute after each handoff. Do not treat background time on home Wi-Fi as a confirmed local session. See the [capacity examples](../Services/Discovery/Store/README.md#model-local-presence).

The [discovery service](../Services/Discovery/README.md) uses rotating rooms. A registered host can wait for a one-word wake signal, then request and authenticate the current offer. A silent path loss or an older service returns the host to polling. With an uninterrupted socket or stream, each pairing opens 290 waiting connections on the first day and 288 a day thereafter. With buffered HTTPS, allow up to seven 55-second requests per room or fourteen 25-second requests. Check the [daily budget](../Tools/store_capacity.py) before increasing the number of pairs. Other requests and provider costs are additional. Measure requests, Durable Object time, disconnects, errors, bytes and fallback completion from aggregate counters before expanding. The live binding authorizes one host key. A separate [local configuration](../Services/Discovery/README.md#private-pilot-with-several-macs) can approve up to four public keys for controlled testing. This is a limit on registered signing keys, not a capacity estimate. Public multi-tenant admission, capacity and recovery after quota exhaustion remain unproven.

Stay on Workers Free. Stop expansion on any quota error, unknown billing status or missing access control. Do not turn on a paid plan or add a second service. The encrypted fallback has three independent caps of 30 minutes, 512 MiB and 240,000 frames. A forwarded session can reach a cap much sooner than a direct session. Do not advertise unlimited service.

## Phase 3 · A week of useful check-ins

Have each participant choose one real task. Use [Track a Command](../README.md#check-a-task-without-opening-the-desktop) or a single supported app or service check. For a trusted project, merge the generated entries into [Codex hooks](https://developers.openai.com/codex/hooks/) or [Claude Code hooks](https://code.claude.com/docs/en/hooks). Never replace existing project hooks automatically. Use a supervised, harmless permission prompt first. Check the waiting signal, return to work, exit, a stale signal and the result of withdrawing sharing. This feature does not parse conversation contents, infer a blocked process or answer prompts.

Measure missed and duplicate events, unsolicited returns on three distinct days and one specific interruption avoided. Apply the [decision rules](LAUNCH.md) before expanding. Local Mac notifications require the host app to be running. Scheduled iPhone reminders can appear without an open viewer. Report a closed-app remote alert as **unavailable** until an entitled build receives an event over [APNs](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns). Before enabling that path require per-phone consent, a provider credential off the device, authenticated revocable registration and neutral lock-screen text. Test expired tokens, offline catch-up and revocation with no prompt, path or task name sent to the service.

## Release engineering and recovery

- Use **Horizon Development** for local Mac tests. Keep Xcode test bundles in build folders and archive **Horizon** for Apple. A release upgrade test requires the Apple-distributed copy.
- Use the [Mac App Store runbook](STORE.md). The first release needs a real sandbox purchase, App Store update testing, local device removal after expiry and clean installs. Signed updates go through Apple.
- Before widening the pilot, test recovery from an interrupted update. Check pairing continuity and monitoring after relaunch and revoked devices after an upgrade. If an update breaks access, pause rollout and verify a corrected build before resuming. Ensure local sign-in and removal still work.
- Use the [Store service](../Services/Discovery/Store/README.md) for the account-based candidate. For the separate supervised pilot, register each test host separately. The [indexed registry and one-time alert](../Services/Discovery/README.md#registered-host-and-alert-pilot) are for local verification. Never enter simulated results in a field worksheet.

## Before public launch

A reviewer independent of the implementation must review the [security boundaries](../SECURITY.md) and sign off on pairing, biometric and password handling, server authorization, active-session revocation, lock and sleep transitions, files, helper privileges, agent hooks, discovery, encrypted forwarding and update recovery. Use isolated test accounts, lab machines and synthetic content. Record revision, platform, configuration, result, risk, owner and retest for each finding. Escalate privately. Block release on unresolved access, data exposure or unsafe update findings.

Verify the seller, jurisdiction, price disclosures, cancellation, refunds, device limits, support commitments and licensed rights to distribute the app, helper, symbols and artwork. Review the pinned Sparkle license and bundled notices. Review [export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for each intended territory and channel. Reconcile the [privacy notice](../PRIVACY.md), manifests, service configuration and any future data collection. No independent audit, legal approval, export determination or public distribution approval is implied by passing the automated suite.
