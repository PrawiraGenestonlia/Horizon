# Product review follow-up · 1.0 (113)

The [release checklist](RELEASE-113.md) tracks what changed since this review. The new Mac dashboard explains how to enable devices without hiding local checks. Pairing instructions now start on the Mac, and the companion shows the difference between a closed app and a fresh recovery. Wide iPads can inspect a check without losing the other readings. The new screenshot sequence starts at the moment an app closes.

Both [replacement submissions](Marketing/APP-REVIEW.md) reached Waiting for Review. The hosted update passed the public page and synthetic discovery checks. The original build 112 scores below remain historical. Closing checklist items by owner acceptance does not add measurements to the pilot.

# Horizon product review · 1.0 (112)

**30 December 2026 · Singapore · 7.6/10 for commercial readiness.** Keep both submissions in review. Hold manual release until a paying customer can reliably reach the Mac and retain access through a renewal. The strongest reason to buy Horizon is a private answer to “Do I need to go back to my Mac?”

**Who would buy it first?** Start with someone who leaves a Mac running an important app at home and checks on it from an iPhone. A stopped app is actionable, and knowing it is still open can save a trip. Wait to target buyers who require a guaranteed desktop on a monitor-free Mac mini or confirmation that a particular AI job completed.

Apple showed **Waiting for Review** on Horizon for Mac, the subscription group and both plans and Horizon Mac Companion. Both have manual release selected. The [submission worksheet](Marketing/APP-REVIEW.md) describes the submitted media and declarations.

## The customer experience

**The best screen is Monitor on iPhone.** A timestamp, the Mac's state and the checks tell me whether to act. I can check on the Mac without opening its screen. The separate Open Desktop action makes that promise tangible. Keep this distinction through onboarding, permission prompts and the first screenshot.

**The weakest moment comes before pairing.** The iPhone asks for Show Code while the Mac's opening screen offers View Plans. Someone following the phone's instructions can reasonably think they have the wrong Mac app. On the Mac, show the ordinary dashboard with a short explanation beside locked Devices and one bottom bar for Subscribe and Restore. On the phone, explain where Show Code appears after setup on the Mac. Keep checkout on the Mac.

**What is actually in review matters.** The submitted Mac image shows the original welcome screen. The unified dashboard and extra checks for delayed renewals in Horizon Development came after packaging. The archived source hashes for the dashboard and subscription code confirm the distinction even though both copies say 112. Verify those changes in a new signed candidate before relying on them. Keep release evidence tied to the package and source hashes.

**The listing misses the reason to pay.** There is one customer screenshot on Mac and three each on iPhone and iPad. Monitor and Health show a healthy Mac. Pairing shows setup. None shows a problem resolved. For the next submission, show a real app check failing, the phone's last live reading, a deliberate switch to an approved desktop and a fresh successful check. Give the iPad a selected check and its recent history alongside the list. The current centered phone layout leaves much of the display unused.

## Scorecard

Scores are product judgments in half points. A 9 means the main promise has been demonstrated in its intended environment. At 8 the feature works with material verification left. At 6–7 the customer faces a dependency or scope limitation. Below 6 the central use case is only partly served. The twelve areas carry equal weight. A release blocker stands on its own regardless of the mean.

| Area | /10 | Evidence and what would raise the score |
| --- | ---: | --- |
| Server monitoring | 9.0 | Live Mac readings, app checks and separate read-only Monitor are useful today. Keep a regression test for a shared check failing, reconnecting, recovering once and disappearing on revocation. An app being open says nothing about its job finishing. |
| App Store distribution | 8.5 | Both signed packages and plans reached review. Confirm approval, seller and territory eligibility, both downloads and a clean installation before coordinating release. |
| Security | 8.5 | The phone's input grant is separate from system permission. Verify revocation during an active session and after an upgrade, then close findings from an independent review. |
| UI and usability | 8.0 | Monitor is clear. Pairing instructions and the submitted Mac opening screen disagree. Validate the unified dashboard with first-time users, keyboard navigation, VoiceOver and large text. |
| Subscriptions | 8.0 | Apple test history confirms monthly and annual transactions including renewals. Verify no false paywall during delayed renewal, restore on a replacement Mac, grace, cancellation, expiry and refund. |
| Automatic updates | 8.0 | Apple handles updates. A development upgrade preserved pairing. Prove an Apple-delivered upgrade preserves the receipt, keys, device grants and revoked state. Rehearse interrupted installation and recovery. |
| Remote connectivity | 7.5 | Clicks and typing were confirmed from a phone on signed development build 110. Repeat on the submitted pair, including a cellular return after 24 hours and both direct and fallback routes. |
| Website and support | 7.5 | All four public pages responded. The site still describes private beta. Coordinate Store links, update the setup guide and time a real support response. |
| Privacy and legal | 7.5 | Privacy labels and export answers were submitted. The live notice describes password-based Mac unlock without the Store limitation. Reconcile it with the app and finish territory, retention and licensing review. |
| Background notifications | 6.5 | The signed companion supports push. Verify exactly one delivery to a physical iPhone with Horizon closed, plus no delivery after cancellation or revocation. |
| Infrastructure scalability | 6.5 | A test host was verified. Customer enrollment remains closed and a short-wait traffic scenario exceeds the free request allowance. Measure a bounded pilot and test recovery at the limit. |
| Headless operation | 5.5 | An approved Monitor can remain useful while locked. A usable approved display and an unlocked session are required for desktop control. A phone-sized view of a window cannot create a monitor-free desktop. |

**Interpretation.** The mean is 91 ÷ 12, rounded to 7.6. The 8.5 baseline for build 105 gave more credit for implementation and staged checks. This review gives credit for what is available to Store customers and separates the live service from local software. The change in score does not measure a regression in reliability. Unattended Mac unlock stays outside the score. Headless operation measures the separate ability to use an awake Mac without a connected display.

## Can Horizon earn US$49.99 per year?

Keep the planned US$4.99 monthly and US$49.99 annual offer with a single eligible 14-day trial and free iPhone companion for the pilot. The annual price saves US$9.89 over twelve monthly payments. Customers need to experience a useful check away from home early in the trial. Today the premium is a hypothesis.

| Comparison | What a buyer can already get | What that means for Horizon |
| --- | --- | --- |
| [Nimvo](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) | Its US listing shows $24.99 annually and $49.99 for Full Unlock. It advertises a phone-shaped desktop and Tailscale away from home. | A year of Horizon costs as much as Nimvo's Full Unlock. Demonstrate a check that saved a trip and a reliable connection without separate VPN setup. |
| [Remzo](https://remzo.app/) | A phone terminal, desktop and a free viewing option, with [Pro at $9.99 annually](https://remzo.app/pricing/). | Show the benefit of spotting a stopped Mac app before opening a terminal. |
| [Peering](https://apps.apple.com/us/app/peering-mac-control-agents/id6812658408) | Agent conversations and approval requests on the phone. | Describe Horizon's app checks accurately. A dedicated agent workflow would require evidence about the job itself. |
| [Jump Desktop](https://apps.apple.com/us/app/jump-desktop-rdp-vnc-fluid/id364876095) | A multi-protocol remote desktop client with RDP, VNC and Fluid. | Focus on the Mac owner who checks status several times a week and only occasionally needs a desktop. |
| [Apple Screen Sharing](https://support.apple.com/guide/mac-help/screen-sharing-type-options-on-mac-mchl1883115d/mac) and [Screens](https://edovia.com/en/screens/) | Virtual displays and display privacy on supported configurations. Apple's comparison is Mac to Mac. | Set expectations about the approved screen before the customer travels. Fit Front Window changes framing only. |

These are advertised capabilities and US prices, with different purchase models. They were checked against public listings and guides, without timing competitor sessions. A small sample of [Nimvo reviews](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) describes managing agents away from the desk and confusion around scrolling and sleep. That suggests two design tests for Horizon. Can a new owner discover scrolling immediately? Can they tell whether a dark screen, locked session or sleeping computer will stop control? The reviews do not establish how common either issue is.

**The defensible advantage to build** is a trustworthy history of what happened on this Mac, a quiet alert when help is needed and a verified recovery after intervention. Show which app stopped, when the Mac last responded and what action is currently possible. Keep an unreachable phone distinct from a failed app check. Treat a new passing observation as the evidence for recovery. That sequence could earn repeat use. More gauges alone will be easy to copy.

## Release decision and next tests

### Before making either app available

1. **Verify customer access end to end.** At 02:22 SGT, the read-only test membership check returned 204 and production returned 404. The test host had previously obtained connection approval. The live service cannot yet establish a customer's eligibility for encrypted fallback and task alerts. Direct connections and Apple's local subscription check are separate. Prove valid access, rejection after expiry, revocation and rollback before opening enrollment.
2. **Resolve the renewal risk.** Cross a real Apple test renewal while connected. Record the Mac's plan state, phone session and recovery after a delayed reply. No paid user should be prompted to purchase again while Apple confirms a renewal. A verified expiry must still stop paid hosting. Confirm that restoring a plan on another Mac never grants an old phone control. If the submitted version fails, send the corrected build through review before charging.
3. **Rehearse one trip away.** On the matching Apple-distributed pair, approve a harmless test surface. After 24 hours on cellular, verify fresh status while locked and blocked video and input. Separately, on an awake, unlocked Mac with the display asleep, require fresh status, a visible frame, a click and typed text. Remove the external display and confirm an honest status or approved backup. Revoke the phone and confirm access stops. Test both network routes.
4. **Check delivery and the published promises.** Confirm a single generic alert on a consenting iPhone with Horizon closed. Verify cancellation and access removal suppress it. Compare the [public privacy notice](https://horizon.x-dream.tech/privacy) and [help centre](https://horizon.x-dream.tech/help) with the [current policy](PRIVACY.md). The local site source already scopes remote unlock to other editions. The live copy lacks that distinction. Prepare the [availability page](https://horizon.x-dream.tech/downloads) for both Store links.
5. **Finish independent checks.** Confirm Apple's decisions on both apps and plans. Verify seller eligibility in the selected markets. Finish security, disclosure and licensing review and test the Apple upgrade path. Keep a working support route for an owner whose subscription is active but device access is unavailable.

### Evidence for a wider launch

The [Store pilot](Marketing/PILOT.md) has zero recorded participants out of ten first uses, zero attempts out of 100 cellular check-ins and zero participants out of ten repeat-use observations for build 112. These are missing measurements. There is no observed failure rate. Use the [decision rules](Marketing/LAUNCH.md) before widening availability.

- **First use.** At least 9 of 10 reach a live reading unaided in three minutes. No one shares a desktop accidentally or confuses a saved reading with a live one.
- **Away from home.** At least 95 of 100 cellular check-ins reach a fresh reading in 30 seconds across two carriers and two home networks. Record handoffs, direct and fallback paths and overnight results separately. A successful health check cannot count as a desktop test.
- **Value.** At least 5 of 10 return on three separate days. At least three can name an interruption they avoided and choose a paid plan. Record the decision before asking which features they want.
- **Capacity.** The [service model](Services/Discovery/Store/README.md) for eight Macs, ten pairings, 120 fallback minutes and 100 alerts estimates 33,292 daily Durable Object requests with stable streams, 68,692 with long waits and 109,352 with short waits. The short-wait case exceeds the [100,000 daily free allowance](https://developers.cloudflare.com/durable-objects/platform/pricing/). This is a traffic model. The supported customer count depends on measured traffic, reconnect patterns and the other service limits.

### Evidence quality

This review checked App Store Connect, package and media checksums, the seven customer screenshots, submitted and local source versions, public page contents, membership route status, the pilot report and capacity estimates. The [build record](RELEASE-REVIEW.md) reports 350 Swift tests with seven skips, 13 Mac Store tests, 125 release-tool tests, 35 service tests and 32 WebKit checks. Those results were reviewed from logs. This review made no purchase, sent no alert, changed no live service and initiated no new device session.

---

## Historical review · 0.48.8 (107)

**29 December 2026 · Hold sales.** A customer looking for remote control should be able to verify input before buying. The registered Store copy on the test Mac remained view only after relaunch. The checkout now explains what is available. The most important remaining demonstration is a paired iPhone clicking and typing in the approved test surface on a signed Store host.

The next risk is service availability. The subscription verifier is local. Both public purchase routes returned 404. The signed Apple sandbox confirmed both plans and the prior annual trial, renewal and expiry. The additional refund and cancellation checks used local StoreKit simulations. Repeat them against Apple before admitting a paid host.

The [build report](RELEASE-REVIEW.md) distinguishes installed builds, local simulations and outstanding real-device tests. Keep the historical scores below as a baseline. This candidate has insufficient field evidence for a 9/10 commercial rating across all categories.

## Previous assessment · 0.48.6 (105)

**27 December 2026 · Private beta.** Monitoring and support meet the 9/10 target. The next buying decision depends on whether a user can leave home for a day, check a real Mac over cellular and resume work on an approved display. A reliable status reading is useful even when screen sharing is unavailable.

## Commercial readiness

These estimates rate evidence in the intended environment. Nine requires a demonstrated core promise. Eight reflects working software with significant external verification outstanding. Seven reflects a substantial platform or capacity constraint. The equal-weight mean is 8.5/10. Launch blockers stand independently of that mean. Unattended Mac unlock is excluded.

| Area | Score | Next proof |
| --- | ---: | --- |
| Server monitoring | 9.1 | Keep checking shared app status after editing, revoking and reconnecting on each physical build. |
| UI and usability | 8.9 | Nine of ten first-time users should reach a fresh reading unaided in three minutes. Verify VoiceOver and large text on a physical phone. |
| Website and support | 9.0 | Time the first support response in the pilot. Monitor false positives in browser checks. No customer ticket was submitted. |
| Subscriptions | 8.9 | The annual test trial and renewal both passed. Access remained active and the group stopped offering a second trial. Check monthly checkout, hosted billing, grace, cancellation, second-Mac restore, expiry and refund. |
| Security | 8.5 | Commission an independent assessment of the signed products and service boundaries. Retest reported issues. The internal tests do not replace that review. |
| App Store distribution | 8.9 | Apple finished processing both private uploads. Resolve the two outstanding export decisions and verify installation and upgrades using TestFlight. |
| Automatic updates | 8.8 | Rehearse a real Store upgrade, including receipt, Keychain, saved pairing, device permissions and working recovery. The personal installer and simulator exercise different paths. |
| Remote connectivity | 8.5 | Verify 95 of 100 fresh cellular Monitor readings within 30 seconds on two carriers and two home networks. Include route changes and a return after 24 hours. Test video and input on an already unlocked Mac separately. |
| Privacy and legal | 8.1 | Review the final data map, retention, licence rights, terms, App Store privacy labels and export decisions for each selling territory. No legal clearance is claimed. |
| Background notifications | 8.2 | The signed companion passed the production push check. Verify delivery to a consenting phone with a compatible signed host and the companion closed. Test revocation and deduplication. |
| Infrastructure scalability | 7.9 | Measure peaks and quota recovery in a bounded pilot. Short waits for ten pairings plus the modeled traffic exceed the daily free limit. Provider disconnections do not measure failed user sessions. |
| Headless operation | 7.1 | Test sleeping, disconnected, restored and approved backup screens on hardware. A monitor-free desktop is still unavailable in the Store edition. It needs a supported display path and verification on a monitor-free Mac. |

See the [build evidence](RELEASE-REVIEW.md), [pilot](Marketing/PILOT.md) and [launch checklist](Marketing/LAUNCH.md). The older review below evaluated a different release and included remote unlock.

---

## Historical review · 0.41.2 (76)

25 December 2026 · [Build evidence](RELEASE-REVIEW.md) · [Field test guide](TESTER-GUIDE.md)

## Would I pay for it?

**For controlling my Mac from the sofa, I would buy Nimvo. For checking a Mac that is running unattended, I would keep Horizon installed. Before travelling, I would arrange a second way to reach the Mac.**

The deciding moment is a locked Mac at home and a phone on mobile data. Horizon can tell me the Mac is awake without exposing the screen. That is valuable. But if my work needs attention, an unlock attempt that ends with “check the Mac in person” defeats the reason I brought the phone.

**Horizon’s best customer owns one or two Macs, runs long jobs and wants to know when to intervene.** A good reason to pay would be knowing that a backup missed its deadline, seeing when it last succeeded, and verifying recovery from the phone. That experience is incomplete today. A widget with yesterday’s reading cannot do that job.

### Score for this use case

| What I would pay for | Points | Why |
| --- | ---: | --- |
| Getting back in from outside | 13 / 25 | Built-in route discovery and optional encrypted fallback. Real cellular handoffs, overnight return and unlock still need evidence. |
| Understanding the Mac and keeping it working | 18 / 20 | Read-only checks while locked, hardware health, power controls, app and service checks, task state and local trends work together. |
| Doing useful work on a small screen | 14 / 20 | Touch, keyboard, shortcuts, PiP, audio and files. Phone-sized display is development-only. Several routine actions take a trip through menus. |
| Setup and everyday clarity | 11 / 15 | Excellent first scan screen. Multiple confirmations, access choices, two different cellular tests and conflicting lock advice later. |
| Finding out while away | 4 / 10 | Useful in-app warnings and a dated widget. No dependable incident delivery while the phone app is closed. |
| Confidence buying and updating | 5 / 10 | Signed test builds, tests and clear permissions. Distribution is personal, purchases are simulated and independent review is still outstanding. |
| **Total** | **65 / 100** | **Promising personal beta. I would wait to charge.** |

These points reflect editorial judgment about one buyer's needs. They do not measure connection success or security. I reviewed the local source at `bd6f677`, build 76's first-launch render, earlier dashboard and Monitor previews, the reported unlock failure and the [release evidence](RELEASE-REVIEW.md). Build 76 passed 225 automated release tests and eight service tests. The Mac was updated. A physical iPhone login on the matching build was still unverified at review time. Competitor findings come from their public documentation, release notes and US storefronts. No side-by-side hardware race, install estimates or security audit is implied. Prices are snapshots in US dollars.

## Horizon versus Nimvo

**Nimvo sells one easy-to-picture moment.** Its [first lesson](https://nimvo.cwb.sh/guides/getting-started/) gets someone to pause a video across the room. Then it teaches the same interaction on cellular. Its [guides](https://nimvo.cwb.sh/guides/) are organized around jobs such as using a monitorless mini or answering Claude Code. The latest [US listing and version history](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) I reviewed showed version 1.12 and 4.7/5 from 39 ratings. Reviewers mentioned agent work and unlocking. One struggled with scrolling and sleep. This small sample supports some enthusiasm, without establishing how popular or reliable Nimvo is.

| Moment | Nimvo | Horizon 0.41.2 | Judgment |
| --- | --- | --- | --- |
| First useful result | A guided physical action you can see succeed. Short demos teach gestures. | The initial **Scan Mac Code** action is clear. A user can pair for health only without approving desktop capture. | Nimvo teaches better. Horizon can offer a lower-permission first win. |
| Check a signed-in, locked Mac | Battery widget and remote controls. I found no equivalent to Horizon’s full read-only health and named checks. | A permitted phone can check heat, memory, network activity, power and shared checks without starting video or input. | Horizon’s strongest advantage. |
| Unlock a Mac | Optional device-Keychain password reuse after biometric approval. | Enter the password for one attempt, approve biometrically, wait for a fresh lock reading, verify separately for desktop. Horizon does not retain the password. | Nimvo is easier for repeated use. Horizon reduces stored credentials. An unlock can expose the console to people nearby. |
| Recover from sleep or restart | Conditional wake. Its [headless guide](https://nimvo.cwb.sh/guides/headless-mac-mini-without-monitor/) spells out the first sign-in requirement. | Prevent idle sleep on power, optional closed-lid helper, authorized lock, sleep and restart. No general wake from another network. | Plan for awake, signed-in operation. Neither promises an ordinary cold login after restart. |
| Work away from Wi-Fi | The [store listing](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) specifies Tailscale. The publisher also documents [an existing VPN](https://nimvo.cwb.sh/guides/control-mac-from-iphone-with-your-own-vpn/). | No extra VPN app or Horizon account. Tries direct first. Both devices must agree to the capped Cloudflare fallback. | Horizon reduces setup dependencies. Neither end-to-end success rate was measured. |
| Use a Mac mini without a monitor | A shipping phone-shaped display that follows rotation, window movement and physical-screen privacy options. | Phone Workspace sizes at connection time, needs a reconnect to resize and uses undocumented interfaces restricted to local builds. Screen covers can be dismissed. | Nimvo. A local prototype cannot carry the commercial promise. |
| Find a command | Front-app keys, menu search, Quick Open, custom pinch actions and gesture practice. | Mac Actions can search available shortcuts, launch supported apps, move windows and pin sequences. The user curates the pins. | Nimvo makes the likely next action easier to find. |
| Type, draw and speak | Mac layout-aware keyboard, Pencil drawing, bilingual on-device dictation and [microphone routing](https://nimvo.cwb.sh/guides/use-iphone-as-mac-microphone/) after setup. | Automatic keyboard on supported fields, drag lock, Pencil pointing, system dictation and explicit push-to-talk. | Nimvo for prolonged input. Keep a visible microphone state. |
| Move data | Takes a photo or video directly for the Mac, sends files and exchanges text. | Camera photo, existing video and approved file offers in both directions up to 32 MiB. Explicit text transfer. | Both cover quick handoffs. Horizon’s size cap matters for video. |
| Act without opening the app | Watch, widgets, Siri, Shortcuts and Control Center. | Mac Health widget, foreground shortcuts and a shortcut usable in Control Center. No dedicated Watch app found. | Nimvo has more ways in. A current alert would be worth more to Horizon than another launcher. |

Horizon’s [setup and usage guide](README.md), [monitor permissions](PRIVACY.md) and [phone controls](Sources/App/MobileDesktop.swift) support this comparison. [Tailscale](https://tailscale.com/docs/reference/connection-types) can relay traffic when a direct link is unavailable. A vendor operating no relay of its own does not guarantee a direct physical path.

## The wider field

**Remzo and Peering are the most important comparisons after Nimvo.** Remzo competes for the same dashboard. Peering competes for the moment when a person needs to interrupt their day. Together they make it hard to charge just for bundling a desktop, charts and a keep-awake switch.

| Alternative | Reason to choose it | Consequence for Horizon |
| --- | --- | --- |
| [Remzo](https://remzo.app/) · [US listing](https://apps.apple.com/us/app/remzo-mac-remote-desktop/id6841804906) | Free observation, Mac sensors, agent activity, files and a phone-sized display. It also offers a terminal and tools for Docker and Homebrew. Uses Tailscale or an existing VPN away from home. | The closest all-in-one substitute. Hide controls for tools the Mac does not have. A successful check over cellular with no separate network app would be a meaningful win. |
| [Peering](https://getpeering.app/) · [US listing](https://apps.apple.com/us/app/peering-mac-control-agents/id6812658408) | Agent approvals, alerts for waiting shells even when the app is closed, relay connectivity, virtual displays, keep-awake schedules and an SSH terminal. | Competes directly on intervention. Prove that important events arrive once, open the right context and resolve. |
| [MARC](https://getmarc.app/) | A TestFlight alternative with direct SSH, process inspection, files, terminal and service control. | An administrator can often solve a problem without opening a desktop. Give nontechnical users a safe path to the same outcome. |
| [Jump Desktop](https://jumpdesktop.com/remote-desktop-iphone-ipad.html) | Advertises 4:4:4 color, up to 120 fps on compatible ProMotion devices, a [rotating virtual display](https://docs.jumpdesktop.com/viewer/virtual-displays/mobile/) and multiple sessions on iPad. | Benchmark code legibility at the same zoom and network conditions. A resolution label cannot establish parity. |
| [Screens 5](https://edovia.com/en/screens/) | Virtual displays, file access, clipboard exchange, Curtain Mode, observe/control and mixed-platform connections. | Make the privacy consequences of a session as obvious as its picture quality. |
| [Sill](https://apps.apple.com/us/app/sill-mac-streaming/id6816359860) | Free interactive window streaming from Mac to iPhone or iPad. | Horizon’s private window is intentionally view-only. Preserve that boundary. Explain it before selection. |
| [Apple Screen Sharing](https://support.apple.com/guide/mac-help/mchl1883115d/mac) and [Apple Remote Desktop](https://support.apple.com/guide/remote-desktop/welcome/mac) | Mac-to-Mac High Performance supports one or two virtual displays, HDR and 4:4:4 on compatible hardware. Remote Desktop covers administration. | A second Mac already has good options. Lead with the phone and evidence about work left running. |
| [Apple Switch Control](https://support.apple.com/en-gb/118667), [FaceTime](https://support.apple.com/guide/iphone/request-give-remote-control-a-facetime-call-iph5d70f34a3/ios) and [iPhone Mirroring](https://support.apple.com/en-euro/120421) | Same-network accessibility controls, assistance during a call, or operating the iPhone from the Mac. | Different needs from checking an unattended Mac over cellular. |
| [Chrome Remote Desktop](https://support.google.com/chrome/answer/1649523?co=GENIE.Platform%3DiOS&hl=en) and [Splashtop Personal](https://www.splashtop.com/products/personal) | Chrome offers computer selection and PIN access. Splashtop separates local personal use from paid access away. | “Choose my Mac and connect” is a baseline expectation. Avoid making owners diagnose transport settings. |
| [TeamViewer](https://www.teamviewer.com/en/solutions/use-cases/remote-access/mac/) and [AnyDesk](https://anydesk.com/en/features/unattended-access) | Remote support and unattended access across several operating systems. | Stay focused on an owner’s Mac. Enterprise fleet controls would complicate the main flow. |
| [RustDesk](https://rustdesk.com/docs/en/self-host/) and [Tailscale](https://tailscale.com/docs/reference/connection-types) | RustDesk lets users host their own connection infrastructure. Tailscale supplies a private network path for other apps. | Be explicit about which party carries a connection. Offer a plain-language route explanation on demand. |
| [Remote, Mouse & Keyboard Pro](https://apps.apple.com/us/app/remote-mouse-keyboard-pro/id884153085) and [Moonlight with Sunshine](https://docs.lizardbyte.dev/projects/sunshine/latest/index.html) | Dedicated media controls or low-latency game streaming. | Borrow their attention to common inputs and response time. Avoid expanding into TV control or gaming. |
| [iStat Menus](https://bjango.com/mac/istatmenus/) and [Amphetamine](https://apps.apple.com/us/app/amphetamine/id937984704) | Detailed sensors, fan control and configurable alerts from one. Flexible time, app and download triggers from the other. | Horizon covers common readings and sleep protection. The specialists still have more depth. Keep the simplest combined path. |
| [Beszel](https://beszel.dev/), [ServerCat](https://apps.apple.com/us/app/servercat-ssh-terminal-vps/id1501532023), [Uptime Kuma](https://github.com/louislam/uptime-kuma) and [Healthchecks.io](https://healthchecks.io/docs/configuring_checks/) | Host and container history, Linux administration, independent endpoint probes or detection of missing scheduled jobs. | A server monitor must handle silence. An app on a powered-off Mac cannot report its own outage. |
| [Codex on mobile](https://openai.com/index/work-with-codex-from-anywhere/) and [Claude Code Remote Control](https://code.claude.com/docs/en/remote-control) | Continue supported sessions directly in the tool that understands their context. | Let the native tool handle conversations and approvals. Horizon can explain the machine, resources and dependencies beneath multiple tools. |

## What the interface gets right and where it loses trust

**Keep the first screen.** The mark, “Pair your Mac,” a short same-network instruction and a clear scan button give the phone one job. The Mac’s history strip, stable rows and linked inspector are recognizable and easy to scan. In Monitor, a prominent job failure should keep priority over a healthy CPU. The existing [phone summary](Sources/App/DashboardReadings.swift) already considers task and service warnings.

**Change these moments before another visual redesign.**

1. **“Ready to connect” promises too much.** [Overview](Sources/App/HomeOverview.swift) knows the listener and grants. It cannot establish that this phone on this carrier can open a desktop now. Show “Listening on this Mac” and a dated last successful remote check when one exists.
2. **The Mac and phone disagree about locking.** Overview directs an eligible phone to Unlock Mac. [Before you leave](Sources/App/ReadinessPanel.swift) still says a locked Mac needs a local sign-in. [The power guide](README.md#power-requests-from-your-phone) conflicts with the unlock guide too. Draw all three explanations from the same eligibility rules. Distinguish display sleep, session lock, system sleep and restart.
3. **The trip check does not conclude.** The Mac’s away row always renders as informational. The phone’s [cellular test](Sources/App/TrustedDevices.swift) tests Monitor, while a separate diagnostic tests direct connectivity. A direct check can fail during working fallback. Show a dated result for each capability, with the route under Details.
4. **The failed unlock needs an exit.** The [new result sheet](Sources/App/MacUnlockSheet.swift) distinguishes a fresh locked report from no report. Lead back to useful work. For example, “Your Mac is still locked. You can keep checking its health.” Show the last report time. Offer a read-only refresh when status is missing. Never resend a password.
5. **Checking a job is too much work.** A one-use Terminal prefix and an optional marker file are developer features. Put a one-tap “Watch this” next to a detected app, container or supported job. Report “App open” for a process and “Job finished” only on explicit evidence. Keep names and logs local unless granted.

## Why the picture can disappoint

The route matters more than the label on the quality picker. [Build 75's video run](RELEASE-REVIEW.md) reached 57 fps at 4K in its final local simulator sample. That is useful evidence about generated video. A physical iPhone on cellular was outside that test.

On the **optional encrypted fallback**, [the budget](Sources/Core/Fallback.swift) ends the connection at the first of 30 minutes, 512 MiB combined or 240,000 messages, subject to earlier service limits. Using the full time gives about **2.39 Mbps total**. At 30 fps, the [fixed field](Sources/Core/Wire.swift) and safety margin reserve 0.564 Mbps. The current calculation reserves another 1.08 Mbps when sharing Mac audio. Rounded down, the initial [encoder targets](Sources/Core/Codec.swift) are about **1.8 Mbps without audio and 0.7 Mbps with it**. These numbers describe initial budgets. They can change during a session and cannot explain a particular Wi-Fi report without knowing its route.

For documents and code, test a phone-sized desktop, fewer frames when still, and more efficient audio before spending more on raw resolution. Measure how quickly a person can read a terminal error and correct it. Compare equivalent paths and disclose audio state.

## What I would build next

The strongest potential advantage is a record of **what worked on this Mac, what changed and what needs attention**, available with a read-only permission. It becomes valuable through accurate history across power changes, restarts, jobs and networks. A competitor can copy the charts quickly.

| Order | Deliverable | Proposed acceptance test |
| --- | --- | --- |
| 1 | One consistent readiness result. Separate permissions from observed Monitor, desktop and unlock outcomes. | On a real phone after 24, 48 and 72 hours, check cellular, Wi-Fi changes, display off, locked and headless states. Leave unknowns visible. A successful Monitor never certifies desktop control. |
| 2 | Finish the locked-Mac journey. Keep Monitor useful when desktop cannot open. | On a test account, exercise consent, cancellation, missing reply, an actual unlock, re-lock and revocation. No repeated submissions, stale success or automatic desktop grant. |
| 3 | Let the owner follow one job and receive a failure, missed check or recovery while the app is closed. | Run a harmless job, lose connectivity and restore it. One notification per change, no sensitive lock-screen detail, no stale notification after revocation. Get consent before using an independent service to detect missed check-ins. A lost connection alone leaves the cause unknown. |
| 4 | Make the phone workspace supportable and the first action obvious. | Verify the actual distributable build on a Mac mini with the monitor removed. Rotate, resize and reconnect. Confirm where windows end up, what is visible locally and whether a small text edit is possible without zooming. |
| 5 | Prove the paid promise. | Repeat the same tasks with ten people unfamiliar with Horizon. Aim for nine pairing and reading a real result unassisted within three minutes. Record first-try access, time to fresh data, time to first usable frame, battery use and recoveries separately by route. Complete distribution, update, privacy and independent security reviews. |

For a direct comparison, use the same test Mac, iPhone, account state, font and workload. Randomize app order. Compare Nimvo and Remzo with their recommended away setups, Peering with its relay and Horizon with both direct and permitted fallback paths. Count setup time, extra apps, repeated prompts and failures requiring a person at home. Share results by device state. A successful second try must not overwrite a failed first try.

## Pricing decision

[Nimvo](https://nimvo.cwb.sh/) lists $24.99 a year or $49.99 once. [Remzo](https://remzo.app/) lists free observation and $9.99 a year for Pro. [Peering](https://getpeering.app/) lists 30 daily relay minutes free and $2.99 a month or $24.99 once for paid access. [Jump Desktop for iPhone and iPad](https://apps.apple.com/us/app/jump-desktop-rdp-vnc-fluid/id364876095) lists $14.99 once. Those are strong alternatives to paying monthly for a dashboard.

**Keep a local Mac useful for free.** Include pairing, basic health, local access and ordinary keep-awake controls. Once the tests above pass, test **$19.99 a year** for reliable away access, closed-app alerts and multi-Mac history. This is a price hypothesis. Validate whether people return for an important alert, whether it saves a trip home, and whether the cost of sustained fallback fits the price. Avoid promising unlimited lifetime relay use. The existing [purchase preview](Sources/App/PlusPreview.swift) runs in the simulator only.

**Suggested positioning** — “Know what your Mac is doing. Step in when it needs you.” Today, demonstrate a live check while locked. Save claims about automatic alerts and continuous availability until field tests support them.

---

<details>
<summary>Historical review of 0.25 and 0.26 through build 42</summary>

The review below describes earlier builds. Use the build 76 assessment above for current features, pricing comparisons and limitations.

## Would I choose Horizon?

**I’d choose Nimvo to operate a Mac from my phone today. I’d choose Horizon to keep a plugged-in Mac working and check a local job without showing the desktop.** For a trip where access is essential, first prove the route and check lock behavior. I would still have a backup plan.

The most valuable moment is a glance at dinner. A build has been running for half an hour. Did it finish? Is the Mac overheating? Do I have to get involved? A remote desktop makes me navigate a tiny screen to answer these questions. Horizon 0.26 can answer the first two for a tracked command on a reachable Mac. If I need to inspect its output, I can request the desktop separately.

**What changed my assessment.** The previous comparison understated Horizon’s remote controls. It already had phone-shaped workspaces in local builds, a private window, menu search, file transfer, drag lock, and some Shortcuts support. Its largest problem was that a person who only wanted to look at health had to start a session with keyboard control. That permission cost made the new home-server positioning hard to believe.

**Where the promise breaks.** The first setup still asks people to prepare a saved display, even for a one-time check. Closing the dashboard instead of hiding it can release sleep protection. A locked Mac pauses access, and a network can allow discovery while blocking the session. For an owner an hour from home, any one of those failures outweighs an excellent video codec.

**Scope.** I reviewed the 0.25.0 source and flows, wrote the 28 changes below and reassessed build 42. I used public documentation, US storefronts, local tests and example screens. This is an editorial review. I did not benchmark competing apps side by side, estimate installs or conduct an independent security audit. A missing capability means I found no equivalent in the reviewed materials.

## Why Nimvo feels easier

The [US App Store listing](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) showed **4.7 from 37 ratings** at review time. That is a positive signal from a small regional sample. It cannot establish mass adoption, retention, sales or market share. A reviewer describes remotely unlocking a Mac to keep agents working. Another struggled to discover scrolling. Nimvo’s developer explained the gesture and offered help. Its [website](https://nimvo.cwb.sh/) highlights enthusiastic users, a curated sample.

**A concrete first win.** Its [first session guide](https://nimvo.cwb.sh/guides/getting-started/) starts with a video. Pause it from the couch. A black picture maps to one permission and a visible but unresponsive Mac maps to another. That is easier to follow than a tour of settings. Its [other guides](https://nimvo.cwb.sh/guides/) meet people searching for a specific situation, including leaving home. Horizon’s equivalent is to start a short task, walk away and see a result.

**A shorter path to the next action.** The [release history](https://apps.apple.com/us/app/nimvo-remote-control/id6826649334) describes contextual keys, gesture lessons and floating input. When a prompt appears, the person can act without repeatedly resizing the desktop or finding a buried command. Its [companion guide](https://nimvo.cwb.sh/blog/iphone-duo-mini-mac/) describes user-approved updates, a workspace that follows rotation and US pricing of $24.99 yearly or $49.99 lifetime at publication. Horizon still needs manual updates and a reconnect to resize the workspace.

| Workflow | Nimvo advantage | Horizon 0.26 |
| --- | --- | --- |
| Work in a small space | Floating controls, a customizable pinch menu, Quick Open and suggested keys for the front app. | Fullscreen touch, trackpad, zoom, automatic keyboard option and custom sequences. New pins are manual and cover supported apps and available menu shortcuts. |
| Type or talk | Layout-aware Mac keys, bilingual on-device dictation, local history and automatic phone mic routing after setup. | System keyboard and dictation, explicit text transfer and push-to-talk. A user still has to manage the mic. |
| Reach a locked Mac | Optional password entry from the phone’s Keychain after Face ID, lock, sleep and conditional wake. | Biometric approval authenticates a saved device. Horizon does not keep a Mac login password or unlock macOS. This is a deliberate limit. |
| Do something quickly | Watch, widgets, Control Center, Siri, gesture practice and broader device integration. | A foreground Siri shortcut connects a saved Mac. No Watch companion or widget. |
| Use a separate space | A shipping mobile workspace, privacy controls and Pencil drawing. | Experimental virtual display, window moves and dimming. Pencil pointing and dragging. A shared single window is view only. |
| Move content | In-app camera photo and video capture and send. | Text, camera photo and approved two-way transfers up to 32 MiB. Existing video files can be offered. |

## Who wins each use case?

| Need | Best starting point | What it means for Horizon |
| --- | --- | --- |
| Use a second Mac | [Apple Screen Sharing](https://support.apple.com/en-ie/guide/mac-help/mchl1883115d/27/mac/27). High Performance supports one or two virtual displays on compatible Macs. | Built-in Mac-to-Mac access is hard to beat on setup. Horizon adds an iPhone view and a one-time health check. |
| Help a family member | [FaceTime control](https://support.apple.com/guide/iphone/request-give-remote-control-a-facetime-call-iph5d70f34a3/ios) lets a participant request permission during a call. [iPhone Mirroring](https://support.apple.com/en-us/120421) operates the phone from the Mac. | Attended support and the reverse direction solve different problems from checking an unattended Mac. |
| Navigate a nearby Mac | [Apple Switch Control](https://support.apple.com/en-gb/118667) lets an iPhone user navigate a Mac on the same Wi-Fi and Apple Account. | Useful for accessible input at home. Horizon adds a streamed picture and task checks away from the desk. |
| Manage a fleet | [Apple Remote Desktop](https://support.apple.com/guide/remote-desktop/welcome/mac) offers reports and administration. [Jump Desktop](https://jumpdesktop.com/) offers virtual displays, managed access groups, logs and team controls. | Target a person with one or two Macs. Enterprise administration would distract from the main experience. |
| Reach several platforms | [Screens](https://edovia.com/en/screens/) supports multiple desktops including Linux, rich Mac clipboard exchange, display selection and privacy features. | The Mac-only audience needs a reason to prefer a specialist. Power preparation and job outcomes are more promising than another display picker. |
| Control one window for free | [Sill](https://apps.apple.com/us/app/sill-mac-streaming/id6816359860) advertises interactive windows, a first-run tour and no account. | Horizon’s private window limits interaction. Keep its view-only promise clear. A screen boundary alone cannot confine system-wide input. |
| Understand Mac hardware | [iStat Menus](https://bjango.com/mac/istatmenus/) offers extensive sensor data, disk detail and configurable alerts. | Put the action next to the warning. Tell owners when to stop a job or free space. |
| Review an agent’s work | [Codex on mobile](https://openai.com/index/work-with-codex-from-anywhere/) follows threads, reviews output and handles decisions in context. | A process exit never proves an agent did the right thing. Horizon can cover many local tools but lacks their native task context. |

**The away-from-home tradeoff.** Nimvo documents [setting up Tailscale](https://nimvo.cwb.sh/guides/getting-started/) and [using an existing VPN](https://nimvo.cwb.sh/guides/). Tailscale itself [can relay when a direct route fails](https://tailscale.com/docs/reference/connection-types). That does not establish that Nimvo operates a relay. Horizon needs no extra VPN app and has no session relay fallback. Its discovery service may see addresses and timing. “Mac replied” still cannot guarantee that either device can send the other a session packet.

## What could become a moat?

**The defensible product would be a trusted record of work across tools.** Today’s useful combination is power management, permissioned health, an explicit local result and an optional handoff to control. Others can copy those controls. A lasting advantage would come from consistently interpreting different tools’ events, protecting their contents and recovering gracefully across interruptions.

Imagine a Mac mini running an overnight backup and a MacBook reviewing code. Their owner wants one answer to “Does anything need me?” A backup that ended with an error, a tool waiting for approval and a lost connection are three different states. Guessing from CPU activity makes the answer untrustworthy. The current beta follows one command or one open app. Only the command reports an exit result. Neither detects a pending approval.

| Product test | Build 41 | Build 42 after the changes |
| --- | --- | --- |
| Useful before pairing | Live hardware dashboard with no job outcome. | More useful. Watch a task and check whether the Mac can stay awake. |
| Check with minimal access | Required desktop and keyboard control. | Strongest improvement. One biometric snapshot, then disconnect. Still requires initial saved display setup. |
| Finish setup unaided | Several scattered settings and a buried route test. | Better guidance and visible readiness. Real first-time completion rates remain unknown. |
| Act quickly on a phone | Repeated menu searches. | Pins and a direct handoff help. Nimvo still leads on input and gesture teaching. |
| Trust it away from home | A blocked route or lock stops the job check. | Better diagnosis. No measured improvement to reachability. |
| Pay every month | Hard to justify for screen control alone. | More useful for one job. Still no disconnected phone alerts, multi-job history or unattended recovery. |

**Commercial verdict.** Keep pairing, revocation, encryption and basic checks available to everyone. Test paid value around several Macs, tool-specific outcomes and opt-in delivery of a neutral alert. A subscription becomes plausible when the app saves a missed deadline or a trip home. A paid remote desktop alone faces free alternatives. I would keep this a private beta.

**A useful next trial.** Repeat the earlier ten-person onboarding exercise. Give each person a plugged-in Mac with a harmless task and the instruction “Find out on your phone whether it finished, without showing the screen.” A reasonable release target is eight unaided completions, all ten understanding the access they granted, zero unapproved desktop openings and no stale state mistaken for success. Record separate times for setup, the first check and the next check. These targets still need testing.

## Priorities for 0.26

I reviewed 0.25.0 build 41 against the needs of someone leaving a Mac running at home. The following acceptance criteria define what I want to change, in priority order. The first four must work together before a check is safe to use.

| # | Problem in build 41 | Recommended change |
| --- | --- | --- |
| 1 | Health requires opening the desktop. | Add a one-time Check Status action directly on a saved iPhone device card. |
| 2 | A user must grant keyboard control to check health. | Offer a separate, off-by-default Mac permission for each already approved biometric device. |
| 3 | A monitoring request could be mistaken for a connection. | Bind biometric approval to the purpose and reject any media or input for checks. |
| 4 | An old or incompatible host could fall back to sharing. | End an incompatible request safely. Never retry it as desktop access. |
| 5 | A cached reading looks live. | Distinguish a timestamped snapshot from a live stream and expire the snapshot. |
| 6 | A busy processor cannot prove a task is running. | Add a Tasks page for a real local job with explicit start and exit signals. |
| 7 | An orphaned task can claim to be running forever. | Mark the task unknown after a missed heartbeat, including sleep gaps. |
| 8 | A terminal-only monitor excludes creators. | Let users watch a chosen running Mac app for exit, with a clear limit on what it proves. |
| 9 | The dashboard shows load without a task outcome. | Surface the latest task and elapsed time in Overview. |
| 10 | Users have to keep checking for failures. | Use optional local notifications for task outcomes without filenames or output. |
| 11 | A phone needs the whole desktop to know if a job finished. | Let the owner opt into sharing only a task state with approved status readers. |
| 12 | An interrupted monitor leaves sensitive remnants. | Bound the local record, allow users to clear it and ignore stale writes after reset. |
| 13 | A healthy CPU can obscure a sleeping or unprepared host. | Add a before-you-leave checklist with real readiness signals. |
| 14 | Power readiness is ambiguous. | Separate plugged in, on battery, idle sleep protection and thermal pauses. |
| 15 | Users discover missing login or screen permissions after leaving. | Surface startup and screen readiness before departure, with routes to fix them. |
| 16 | The pairing card hides the cellular test. | Surface it in context for eligible devices, and keep it opt-in. |
| 17 | A device prompt uses jargon and technical troubleshooting. | Give a specific next step for missing access, unsupported checks and blocked direct paths. |
| 18 | The phone may show one warning and suppress others. | Show concurrent hardware warnings in priority order with guidance. |
| 19 | Phone graphs lack an explicit refresh time. | Show the time and freshness of the last response, with a manual retry. |
| 20 | Alerts repeat after a problem is resolved without context. | Show recovery events and distinguish them from current issues. |
| 21 | There is no way to clear the recent alerts list. | Clear historical events independently of active safety indicators. |
| 22 | A six-minute chart hides recent spikes. | Offer shorter network windows and make duration and sample count explicit. |
| 23 | Tiny charts are difficult to understand without sight. | Give charts spoken summaries including peaks and current rates. |
| 24 | The phone still looks like a desktop launcher. | Explain the difference between checking and controlling on first run, preserve Simple mode. |
| 25 | Marketing describes a server without demonstrating an outcome. | Show the journey from a running task to a safe phone check using synthetic examples. |
| 26 | Users cannot tell whether access could last beyond one glance. | Explain what the Mac shares in each mode, how to disable checks, and which data stays local. |
| 27 | A favorite app or menu item takes the same search every time. | Pin apps per Mac and menu shortcuts per frontmost app. Resolve each tap using the current Mac selection token. |
| 28 | Acting on a status check means finding the Mac again. | Offer Connect to Desktop from a successful check with a fresh connection and biometric approval. |

## What shipped locally and what remains

All 28 recommendations have a change in build 42. Coverage varies. In particular, a working local test cannot validate a cellular route or substitute for a person operating VoiceOver.

| Changes | Evidence and limits |
| --- | --- |
| 1–5 · Read-only checks | Synthetic paired sessions covered allowed and denied requests with no media or input. Purpose-specific approval was checked separately. Revocation also blocks cached samples. The time-stamped result hides when inactive and expires after one minute. Physical Face ID and old-version combinations need a device run. |
| 6–12 · Tasks | The Mac watches a chosen app or a command launched by its owner in Terminal. Tests exercised command success, failure, private temporary signals, stale readings and cleanup. The app reads no command output. Watching stops when Horizon quits. There is no remote command launcher. |
| 13–17 · Preparation | The Mac checklist links to power, startup, saved display, check permissions and health. The eligible iPhone shows its cellular test. None of these controls can make a blocked route work. Check again after changing networks. |
| 18–23 · Health | Multiple warnings, advice, recovery events, history clearing and accessible network summaries are in place. Tests covered warning combinations and gaps. Still run a physical device test with enlarged text, spoken navigation and real notifications. |
| 24–26 · First use and trust | Reviewed Mac layouts and iPhone simulator views. The local product tour uses fictional readings. Updated the three policy copies in source. The public endpoint has not been redeployed. |
| 27–28 · Repeated actions | Edit Pins ranks supported actions for each Mac. Opening the desktop from a reading asks for separate approval. Check the interaction with physical biometrics and changing foreground apps. |

**Build evidence.** All 136 Swift release tests and five discovery and policy tests passed. A local synthetic session opened one viewer, acknowledged 741 frames and passed six input events and one voice block. These counts are functional checks. They do not measure latency, throughput, speech quality or overnight reliability.

**First run.** Pair both updated devices locally and set up a saved display and biometrics. On the Mac turn on **Private Network → Allow status checks** for the phone. In **Tasks**, choose **Track a Command**, copy the prefix and append **/bin/sleep 10** in Terminal. Enable **Include task state in approved status checks** if desired. Try **Check Status** on the phone. Disable it on the Mac and verify access stops. The live desktop and Mac Health have their own permissions.

**Release decision.** Mac build 42 was installed and its existing power helper resumed. The iPhone build was signed, but the paired phone was offline at review time. Real network transitions, long idle periods, physical biometrics, independent security review and distribution checks remain open. A production score would imply evidence we do not have.

</details>
