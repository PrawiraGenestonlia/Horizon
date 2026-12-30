# Your Mac at home

**Build 49 update · 25 December 2026**

The setup now separates access to health from permission to see the desktop. For an enrolled phone, a missing display no longer blocks approved monitoring. A direct cellular check and optional daily checks give dated evidence. The fallback reports time and data limits. The optional widget shows the last authorized reading, never an unverified online indicator.

On the Mac, Home has power presets, timers and Trends. Health reports gaps in sampling, the monitoring start time and saved check results. Apps & Tasks covers app recovery, attached drive space, backup completion files, local Docker Desktop, service presets and optional model API verification. A cooperating script can flag when it needs input. The app does not monitor terminal text.

**Field work still needed.** Validate cellular handoff on multiple carriers, restart recovery after local login, a physical headless Mac, sleep and drive removal, widget refresh on real hardware and safe local Docker recovery. A file date cannot verify a backup. An in-app alert or reminder cannot report an unexpected outage while disconnected. App Store signing and an independently reviewed update channel remain outstanding. See [the current release review](RELEASE-REVIEW.md).

**Build 47 update · 24 December 2026**

The phone now offers **Monitor** and **Control** side by side, with a separate, read-only **Check Mac Health** shortcut. Before You Leave covers a monitor-free setup and the optional encrypted fallback. A live Monitor can surface failures and separately authorized low-storage warnings. A saved controller can request lock, sleep and restart with a fresh biometric check if enabled on the Mac. These controls do not unlock macOS.

The [current release review](RELEASE-REVIEW.md) separates what passed in the lab from the remaining field tests. The most important product test is a successful check-in on an unrelated carrier without local Wi-Fi or an outside VPN client. The optional fallback passed a synthetic session over the live service. Real-world success and recovery rates are still unknown.

**Earlier review of Horizon 0.28.0, build 45 · 24 December 2026**

Horizon makes sense for someone who leaves a Mac mini running an assistant, keeps a media library on an external drive, or starts an overnight export on a MacBook. Give that person three answers within seconds.

1. **Can I leave the Mac running?** Show power, startup, access and anything that needs fixing.
2. **Is my work still available?** Show the app, service or drive that matters and the time of the last check.
3. **Do I need to step in?** Let a phone check status privately, then open a separate desktop session if needed.

The strongest promise today is **“Keep your Mac working at home. Check in from your phone.”** The product is a Mac companion. Someone looking for automatic backups, a shared family drive or an app hosting platform still needs other tools.

## A better default path

![Mac dashboard with three passing sample checks](Marketing/dashboard.png)

Open **Apps & Tasks → Add Check** before pairing anything. Pick a familiar app. Once the user sees a real result, introduce power management, then the phone. Enable **Monitor on iPhone** on the Mac and open **Monitor** on the phone. Use **Connect to Control** to start a separate desktop session. A user who only wants screen sharing can keep **Simple mode**.

| Moment | What changed | What a good result looks like |
| --- | --- | --- |
| First launch | Overview offers a real check, a pairing action and the power state. | Someone can start monitoring on the Mac without a phone. |
| Leaving home | Before You Leave includes saved checks. The menu bar keeps the power switches close. | A missing drive or stopped service is visible even when CPU and temperature look fine. |
| While away | Monitor shows live Mac health, power and network activity plus optional task and service information. | A new reading arrives about every three seconds. Connect to Control requires another biometric check. |
| An interruption | A first miss stays pending. A confirmed outage appears in Overview, the sidebar, menu bar and check list. | A brief restart can recover without a warning. A stale reading stops counting as a pass. |
| Recovery | Recent changes shows outages and recoveries. Optional Mac alerts are generic. | One notice per transition, with a next step in the app. |
| Reopening Horizon | Saved checks start fresh. One-time tasks remain separate. | Old results never appear as fresh readings after relaunch. |

### What the readings mean

| Reading | What it proves | What still needs checking |
| --- | --- | --- |
| App open | A running Mac app matches the saved bundle identifier. | An export can be paused or a dialog can require attention. |
| Service responding | The chosen local TCP port accepted a connection. | The app may return errors or have the wrong model loaded. |
| Drive mounted | A matching local volume is mounted. | The files may be stale, inaccessible or missing a usable backup. |
| Command finished | The watched command reported a successful exit. | Check the output before relying on it. |
| Device ready | Horizon has an eligible saved device and local access is available. | A usable network path and fresh biometric approval are still required. |

Names, ports and drive status stay local during phone checks. Aggregate app and service counts require explicit sharing and a separately approved device. The phone can correctly report all apps and services available while the Mac shows a drive warning. A person with permission to see the desktop can see whatever is on it.

## Where the product can stand out

[Uptime Kuma](https://github.com/louislam/uptime-kuma) is a useful reference for monitoring. [iStat Menus](https://bjango.com/mac/istatmenus/) shows the depth of hardware information an enthusiast may want. [CasaOS](https://www.casaos.io/) and [umbrelOS](https://umbrel.com/umbrelos) put a catalog of installable apps near the center of the home server experience. Horizon’s advantage is that people can keep their existing Mac apps, see a problem in the menu bar, check from a trusted phone and take action in the same product. A growing list of charts alone is unlikely to earn a subscription.

## Original review priorities before build 49

| Priority | Missing capability | First useful version and acceptance test |
| --- | --- | --- |
| 1 | Away-from-home reliability | Show when a direct route last succeeded and distinguish unreachable, locked and sleeping only where evidence exists. Verify on multiple carriers and home networks. Keep the no-relay promise. |
| 2 | Backup confidence | Offer a separate, read-only check for the last successful [Time Machine backup](https://support.apple.com/guide/mac-help/back-up-files-mh35860/mac). Distinguish unavailable evidence from a stale backup. Walk a tester through restoring one disposable file. |
| 3 | Alerts away from the Mac | Start with an incident summary on the next authenticated check. A powered-off Mac cannot send its own outage alert. Real disconnected alerts need a separately reviewed design and user consent. |
| 4 | Recovery after restart | Show last monitoring start, recent gaps, login requirements and whether saved checks resumed. Reboot a test Mac and verify the exact point at which it is reachable again. |
| 5 | Service health beyond an open port | Offer explicit local checks for popular tools, starting with a read-only health response. Treat timeouts, redirects and unexpected content conservatively. Never forward credentials. |
| 6 | Agent progress | Support a local progress signal for waiting, running, blocked and finished. A stalled job should become unknown. Keep prompts, files and transcripts private. |
| 7 | Storage planning | Show per-drive free space, unusual growth and estimated time to full after enough samples. Verify safe ejection and remount handling. |
| 8 | Longer history | Offer a bounded, local daily summary with clear deletion and gap markers. A reboot or sleep interval should never count as uptime. |
| 9 | Guided recovery | Let the Mac owner approve a specific action for an app. Begin with opening a closed app locally. Rate-limit repeated attempts. Avoid unattended arbitrary commands. |
| 10 | Multiple Macs | Show the most recent authorized reading for each device with a visible age and a way to clear it. Keep fresh access behind biometrics. |
| 11 | App setup | Provide optional recipes for a media library, developer service and local assistant. Explain what will be checked and let the user remove each check independently. |
| 12 | Dependable distribution | Test signed updates, rollback and recovery on clean hardware. Verify supported features separately from local-only power, display and sensor helpers. |

Start with reliability and backup confidence. A new app catalog or file server would carry more support and security obligations. Validate the basics first with new users who have never set up a server.

## Acceptance criteria for the next usability session

- Ask ten first-time users to add an app, find the power controls, pair a phone and check status without assistance. Target at least nine successful runs and record the first point of confusion.
- Ask users to explain the difference between an open app and a finished job. Show a missing drive alongside a healthy Mac. Check whether they know what to do.
- Test a working Mac for at least 24 hours, including sleep, wake, lock, power removal and a network change. Keep a separate record for unsupported routes and hardware.
- Confirm that disabling a reader blocks new status requests and that removing the last saved check clears its preferences. Recheck with VoiceOver, large text, dark mode and narrow windows.

The [tester guide](TESTER-GUIDE.md#check-a-home-server) covers repeatable steps. The [release review](RELEASE-REVIEW.md) distinguishes automated checks from work still awaiting hardware verification.
