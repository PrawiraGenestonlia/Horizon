<img src="Artwork/Horizon.iconset/icon_128x128@2x.png" width="88" alt="Horizon app icon">

# Horizon

## Your Mac at home.

[Website](https://horizon.x-dream.tech/) · [Help centre](https://horizon.x-dream.tech/help) · [Privacy](https://horizon.x-dream.tech/privacy) · [App availability](https://horizon.x-dream.tech/downloads)

Horizon turns the Mac you already own into a personal home server. Keep it awake on power, see how it’s doing and check in from your iPhone, iPad or another Mac.

- **Check in.** Pair once at home. Tap **Monitor** on your phone to see Mac health, battery and network status without sharing the screen.
- **Open the desktop.** With desktop access, tap **Open Desktop** and verify again. You choose which devices can type, click or transfer files.
- **Keep the Mac available.** Under **Home → Power & startup**, choose **Keep awake on power** if you want the Mac to keep working while the display sleeps.

Pair at home, then keep the Mac awake, signed in and running Horizon. While the Mac is locked, approved phones can still check status. Desktop needs a usable, approved display and an unlocked session. Horizon tries local and direct connections first. If both devices allow Encrypted Fallback and the Mac has service access, Cloudflare can carry encrypted session traffic. It sees network addresses, timing and data volume. See [Privacy](PRIVACY.md).

**1.0 · Waiting for Apple review.** Both apps use manual release. Try Monitor on your own Wi-Fi first. The protocol and permission controls are still awaiting independent review. Read the [privacy policy](PRIVACY.md), [privacy boundaries](SECURITY.md) and [release checklist](RELEASE-REVIEW.md) before using it with sensitive data. For the Mac App Store version, see the [submission record](Marketing/APP-REVIEW.md). Xcode runs **Horizon Development**. The name **Horizon** is reserved for the Mac App Store release.

[Pilot guide](Marketing/PILOT.md) · [General help](https://github.com/PrawiraGenestonlia/Horizon/issues) · [Report a security concern privately](https://github.com/PrawiraGenestonlia/Horizon/security/advisories/new) · [Home server review](HOME-SERVER-REVIEW.md) · [Build](#build-from-source) · [Pair](#first-connection) · [Reconnect](#connect-again) · [Troubleshoot](TESTER-GUIDE.md#if-you-cannot-connect) · [Contribute](CONTRIBUTING.md)

## Set up your home server

**Mac App Store edition.** The Mac shows local health and app checks immediately. To host, use **Subscribe…** or **Restore Purchases** in the bottom bar. If Apple is still confirming a renewal, check the status before trying to pay again. The companion has no checkout. The [Store feature table](Marketing/STORE.md#what-the-store-build-offers) covers what ships. Some sections below describe development-only hardware and automation experiments.

1. On your home Mac, open **Devices** and choose **Show Code**. On the same private network, choose **Scan Mac Code** on the iPhone or iPad, or **Connect to another Mac** on another Mac.
2. Match the six digits. For desktop access, choose **Monitor & desktop**. Choose **Screen** to see the existing desktop. Turn on **Allow keyboard and mouse** if you want control. The control grant applies across the Mac.
3. Confirm on the Mac, then choose **Pair Both Devices** on the other device. Complete biometric setup. When Home says **Listening for connections**, choose **Run in Menu Bar** to leave the Mac listening. If you see **Finish pairing**, tap **Open Desktop** on the named device on this Wi-Fi and verify your identity.

On a paired phone choose **Monitor** for status or **Open Desktop** for the screen. A Mac used only as a viewer can connect from Home. For a computer that also hosts, open **Devices** and select the saved Mac. **Run in Menu Bar** hides the dashboard and preserves your current power choices. For extended jobs, check **Home → Power & startup** before leaving.

## Check in without opening the desktop

1. Pair at home on the same trusted network. Compare all six digits. On the Mac choose **Monitor only → Codes Match · Pair for Monitor**. Tap **Pair Both Devices** on the phone and complete biometric setup. This choice skips screen selection and grants no desktop access.
2. Tap **Monitor** on your phone and verify with Face ID or Touch ID. An awake Mac can respond with its display off or its screen locked. It needs neither a physical monitor nor Screen Recording permission for health checks. Sleep pauses access.
3. For a Home Screen summary, enable **… → Advanced → Widget & reminders → Show last reading and widget** in Horizon on iPhone. Open **Monitor**, then add **Mac Health** from the iPhone widget gallery. It shows the most recently monitored Mac, including its name and any shared task state. Check the timestamp. A saved reading does not prove the Mac is still reachable. Readings expire after 24 hours. Turn the option off to clear them.
4. To check cellular access, use **… → Advanced → Run diagnostics**. After the direct check, turn off Wi-Fi and expand **Test Monitor**. Start a test and look for a fresh reading and route. Turn Wi-Fi back on when you finish. The direct check and the optional **Daily direct route check** can use mobile data even while on Wi-Fi.

### Before a trip

1. Check **Advanced → Run diagnostics** on the Mac. **Listening for connections** describes the Mac only. Leave it connected to power, awake and signed in with Horizon running. For a long absence, use **Keep awake on power** instead of a timer. Check the phone’s permission to monitor while locked and its saved keyboard and mouse access.
2. Some cellular networks block a direct connection. If needed, check **Advanced → Encrypted Fallback** on both devices. It starts on and respects prior opt-outs. Cloudflare sees addresses, timing and data volume and carries encrypted traffic. The fallback is optional and limited to 30 minutes or 512 MiB per session, subject to service limits.
3. On iPhone turn Wi-Fi off, open **… → Advanced → Run diagnostics → Test Monitor and Desktop** and tap **Test Monitor**. Return after a current reading. If you have desktop access, use **Test Desktop** with the Mac unlocked. Check video, then type in a harmless scratch document if you need control. Each test uses regular approvals.
4. While still at home, lock the Mac and confirm that Monitor receives a fresh reading over cellular. Desktop should be paused. Unlock at the Mac and test **Open Desktop** separately before leaving.
5. The checklist keeps Monitor and video results separate for up to 24 hours in memory. On a new cellular Monitor connection, **First reading** includes time spent verifying. Check the timestamp, route and lock status. Later refreshes don’t change that timing. The saved pairing and approved unattended access continue after these results clear. A fallback labelled **Cellular default** means cellular was the default network. iOS does not expose the exact interface for that connection. Recheck when changing networks. Turn Wi-Fi back on.

During a desktop session, scroll with two fingers. Open the keyboard and tap the command symbol to see pins and enabled shortcuts from the active app. **All Shortcuts** opens the searchable menu. If the window changes, refresh before selecting a shortcut.

In live Monitor, open the work row to check a task or see when Horizon first noticed a failed check. The phone can set a one-time 15-minute reminder for ongoing work. It cancels when Monitor observes the work end. Without an open Monitor the reminder only asks you to check again.

### What happens when the screen goes dark?

While you're signed in, Horizon listens at the app level. **Monitor** can connect without opening the dashboard or starting a display, audio or input. Unlocking the Mac leaves that connection read-only. Start a separate **Open Desktop** connection to control it. Horizon still needs a reachable network, an awake Mac and a running app.


| Mac state | Monitor on the phone | Desktop on the phone |
| --- | --- | --- |
| Signed in, awake and unlocked, saved display asleep | Available with permission | Horizon asks macOS to wake that exact display on authenticated desktop access. This can light up the monitor. |
| Signed in, awake and unlocked, no usable display | Available with permission | Unavailable in the Store edition until an approved display is available |
| Signed in, awake and locked | Included for new biometric pairings with Monitor or a reusable display | Paused until macOS confirms the Mac is unlocked |
| Sleeping, signed out, switching users or restarting | Unavailable | Unavailable |

On a new saved pairing with a reusable display, the Mac includes Monitor when you finish biometric setup. Monitor alone grants no screen access. Use **Devices → Device Settings → Health & power** on an unlocked Mac to turn off **Monitor this Mac**. Older pairings keep their previous limits. If needed, turn monitoring on there or extend an older approval to locked checks. Pausing connections suspends monitoring. Resuming restores live monitoring and any automatic app sync you approved for that device. Other individually shared checks and power actions require separate approval.

### Development experiments outside the Mac App Store

The following unlock and virtual display experiments are excluded from both Store apps. For a Mac with no display, plan for monitoring only. A remote view of a window still needs an unlocked graphical session on the Mac.

#### Unlock from iPhone in a development build

When the Mac is awake, signed in and locked, open **Monitor → Unlock Mac** on an eligible iPhone. The action appears automatically for new and existing biometric pairings that have a saved display or Phone Workspace, keyboard and mouse control, and live monitoring while locked. A Monitor-only or view-only device cannot request an unlock.

1. Horizon checks the Mac’s lock screen. If macOS offers a compatible secure field, enter your Mac login password on the phone and confirm with Face ID or Touch ID. **Anyone physically at the Mac could use the unlocked desktop.**
2. The Mac requests up to a minute of display wake time for the prompt. Cancel to close it early. Wait for a new status reading. Choose **Unlock and Open Desktop** for a combined request or **Unlock Only** to stay in Monitor.
3. **Mac is still locked** means Monitor got a fresh locked reading. Unlock at the Mac before trying again. **No recent lock status** means Horizon couldn’t confirm the outcome. Keep Monitor open for a new reading. Neither message tells you whether the password was correct.

**If you usually use an external monitor**, keep it as your main display. On the unlocked Mac, go to **Devices → Device Settings → Actions** beside your phone and choose **Backup Display…**. This requires a saved desktop with biometric access, keyboard and mouse control, and macOS Screen Recording permission.

- **Built-in display** shares the whole MacBook screen, including any windows on it. macOS decides where windows go when a monitor disconnects.
- **Phone Workspace** creates a separate virtual screen in the same Mac account. It starts without Mac audio and is available only in the experimental local build. Neither option limits keyboard and mouse control to one display.

Choose **Allow Backup**, then reconnect on the phone. No new pairing is needed. Monitor tells you when the backup is ready. A sleeping monitor that macOS still lists remains the first choice. If the monitor is missing, the next approved desktop connection can use the backup. Reconnecting the monitor during a session leaves the current desktop in place. The next new connection prefers your main monitor. To remove permission, choose **Only my saved display → Remove Backup**. Removing saved control also clears the backup.

**If Monitor can’t find an approved display**, tap **Unlock Mac** to check again. If the screen comes back, you can choose **Unlock and Open Desktop**. If it stays missing, **Unlock Only** leaves the Mac accessible to anyone nearby and keeps your phone in Monitor. Cancel if that isn’t safe. When your saved display returns, choose **Open Desktop** and verify again. Horizon never chooses an unapproved screen.

With build 85, the phone distinguishes a request that never left the device, a refusal before sign-in, and a missing reply. If the Mac still reports a lock, check **Devices → Device Settings → Health & power → Unlock from iPhone** on the Mac within ten minutes. The last local result is limited to that device approval and disappears when the app quits. A successful Face ID check on the phone authorizes a request. Only the Mac can confirm an unlocked desktop.

Horizon never retries the password. **Save password on this device** is off by default. After a confirmed unlock it saves the password in the local Keychain for this pairing. On your next visit to Unlock Mac, choose **Open with Face ID** or **Open with Touch ID**. Remove the saved password from this Mac’s menu on your phone. There is one submission per lock. To remove unlock access for a phone, turn off its keyboard and mouse access or monitoring on the Mac. Pausing the device also blocks requests.

This feature is experimental. Test it at home before relying on it. **Devices → Device Settings → Health & power → Check lock screen compatibility** checks the secure password field and the sign-in form’s default button separately. If the Mac only offers the field, the iPhone warns you before you approve. A failed or missing confirmation means you may need to unlock in person. The compatibility check reads no password and submits nothing. An unavailable or disabled button can change after input. The check cannot confirm that sign-in works. If the field is unavailable or the Mac stays locked, unlock at the Mac. After a restart, sign in locally.

For an existing desktop pairing moving to a headless setup, choose **Devices → Device Settings → Actions → Replace Display with Phone Workspace…** on the Mac. Connect once on the same trusted Wi-Fi to confirm the new display. Then open **Devices → Device Settings → Health & power**, choose your monitoring permissions and save. A Monitor-only pairing shows the health controls directly in **Manage**. If you change the saved source again, review these permissions after rebinding.

While the Mac is locked, open **Monitor** and authenticate. If you try **Open Desktop** first and the Mac offers Monitor, Horizon starts a separate read-only check in the foreground. A fresh reading includes the lock state. After someone unlocks the Mac, **Open Desktop** starts another connection and requires fresh verification. The workspace belongs to the signed-in account. It cannot sign in, unlock that account or restart a sleeping Mac. If the Keychain is unavailable, a new connection must wait until it becomes available.

### Switch apps on iPhone

You can switch apps or lock your iPhone for up to five minutes. For an active session with a saved Mac, unlock your phone with Face ID, Touch ID or its passcode and reopen Horizon. If the same connection is still available, you’ll go back to Monitor or Desktop without another prompt. Anyone who can unlock the phone during that time can resume that session. Use **End monitoring** or **Disconnect** before handing over your phone.

Switching apps releases held controls and mutes the microphone. Picture in Picture can keep the desktop visible while you use another app. Locking the phone hides the desktop and pauses the stream. The five minutes start when you leave or lock, whichever happens first. iOS can end background work earlier. If the connection is lost, a saved device must verify again. Starting a new protected session, unlocking the Mac or using power controls still requires fresh biometrics.

### Leave the Mac working

- Open **Home → Power & startup** to adjust sleep and login settings without leaving Home. **Power profile** offers normal sleep, continuous use on power and **Away**. Away requests the same idle-sleep protection while plugged in and caps nonlocal video at 6 Mbps and 30 fps. It leaves local video quality alone. For closed-lid use, review **Using a closed MacBook** first.
- For a temporary session, start in **Normal sleep**, then choose a timer or follow a running task. When closing an active dashboard, choose **Keep Running in Menu Bar** to continue or **Stop Hosting and Close** to stop. Quitting also ends the temporary request. Unplugging releases the active power assertion.
- **Health → Trends** can save up to 30 days of summaries on this Mac. Enter your electricity rate to estimate cost when power readings are available. The estimate covers measured intervals and is approximate.
- In **Health → Checks**, check local Ollama or LM Studio availability, a Docker Desktop container, or the date of a file your backup job updates on success. A listening port shows that a service answered. A recent file date does not verify that a backup can be restored. Container restarts require local confirmation and biometric verification.

## Choose a view

**Home server** opens with the Mac dashboard. Expand a status row in **Home** to see details. For readings, trends and optional checks, open **Mac health → All health readings**. Use the Home button to go back. Press **⌘K** to find a screen.

On iPhone, tap **Monitor** to see **Home**, **Health**, **Activity** and **Session** for that Mac. Open **Session** to check the connection or end monitoring. Health shows the measurements shared with this device. Activity shows changes during the session and any history you elected to keep. **Open Desktop** starts a separate connection and still needs desktop permission.

| Section | What you can do |
| --- | --- |
| Home | Check device readiness and health. Select **Power & startup** to manage sleep and login. Use **Advanced → Run diagnostics** to review setup. |
| Devices | Pair a phone, choose a display and manage each device’s monitoring and control permissions. |
| Activity | See recent health changes and any checks or tasks you’re following. |

Once a minute has finished, the health strip shows readings from the current dashboard or live Monitor session. On the phone, tap **Mac health** on Home or open **Health**. Both show the same session. Short marks mean no health warning was reported. Tall marks indicate a warning, split marks mean critical thermal pressure, and dots indicate missing or incomplete readings. Select a minute to read it. Use **Now** or press Escape on Mac to clear the selection.

During a live check-in, **Activity** shows changes to the checks you’ve been allowed to see. Tap an event to review the current reading. Check names stay out of saved history. Live updates stop when you leave the app. A one-time reading closes after a minute.

Use **Advanced → Run diagnostics** on the Mac to check each paired device. Monitor while locked and Desktop while unlocked have separate requirements. Check **More checks** for login, connection and display settings. Test from your phone to verify an actual route.

### Where to find controls

Pair once on the same Wi-Fi. Use **Monitor** for a quick check or **Open Desktop** to use your Mac. Screen control and power changes still require approval. You can disable encrypted fallback in Advanced.

| What you want to do | Where to go |
| --- | --- |
| Manage access or forget a device | **Devices → Device Settings** on the Mac |
| Keep the server awake | **Home → Power & startup** or **Power** in the Mac menu bar |
| See a reading on the menu bar | Click Horizon’s menu bar icon and choose **Menu bar** |
| Adjust image quality | **More → Advanced → Screen sharing** on the Mac |
| Configure alerts or share task totals | **More → Advanced → Alerts & sharing** on the Mac |
| Set up the iPhone widget | **… → Advanced → Widget & reminders** on the phone |
| Change keyboard or pointer behavior | **… → Desktop Controls** during a phone session |
| View privacy, connection or support options | **More** on Mac or **…** on iPhone |

Open **Devices → Device Settings** to review Desktop and Health & power together. Click **Save** to apply both sections. Use **Actions** for backup displays or to pause connections.

Horizon connects approved devices inside the app. It leaves other apps’ traffic alone. The Mac and iPhone apps do not include a Tailscale client or join a VPN. A separate [local experiment](Prototypes/DirectOnly/README.md) uses Tailscale’s STUN library. A saved pairing identifies a trusted device. A nearby signal is a recent observation. Neither guarantees a direct path from another network. A Mac previously hidden from nearby devices stays hidden until you choose **Resume Nearby Discovery** in Devices. To block automatic requests, use **Devices → Device Settings → Actions → Pause Connections** for that device.

### See Mac health in the menu bar

In Home Server mode, click the Horizon icon to see CPU, GPU and memory use, temperatures, fans, power and the last three minutes of network traffic. The readings refresh about every three seconds. Upload appears above the center line and download below it. Hardware details appear only when available.

- Expand **More temperatures** to see readings for storage, the battery, palm rest or Wi-Fi. Click **Mac health** or **Network activity** for the full view, including during screen sharing.
- To see percentages with the menu closed, choose **Horizon menu bar icon → Menu bar → CPU, GPU & Memory**. Sharing and alert indicators take priority.
- Selecting **Battery** as the menu bar reading opens the battery details first when idle. Click **Home server** to return to the summary.

### Change power settings from the menu bar

Click the Horizon menu bar icon and choose **Power**. Changes here also appear in the dashboard.

- **Keep awake on power** pauses idle sleep while the Mac is plugged in. The display can still sleep.
- On a MacBook, check **Home → Power & startup → Using a closed MacBook** before closing the lid.
- **Open at login** starts the app after you sign in. If macOS requests approval, use **Review Login Items…**.

Hiding or minimizing the dashboard keeps the request running. **Stop Hosting and Close** pauses it until you reopen the dashboard. You can still switch off a saved setting from the menu.

## Check battery and energy use

Click Horizon in the Mac menu bar and choose **Battery**, or open **Health → Overview → Battery**. On a desktop Mac, choose **Energy**. For a battery percentage in the menu bar, select **Horizon menu bar icon → Menu bar → Battery**. Session and warning indicators take priority.

- **Charge** is the current level. **Health** is the maximum capacity macOS reports compared with a new battery. The panel also shows the cycle count, energy mode, system power and time estimate when available.
- **Last hour** keeps one charge reading per minute in memory while Horizon runs. Gray columns indicate missing minutes, including time before launch or during sleep.
- **Recent app energy** compares up to three apps using changes in macOS process energy counters over up to 30 seconds. The first comparison takes about three seconds. Longer bars indicate higher relative use. Some helper processes and apps with no readable counters may be missing. These bars are separate from total system watts.
- On a paired iPhone, open **Monitor** and scroll to **Battery**. The chart starts with the current check-in. App names, cycle counts and earlier Mac charge samples stay off the monitoring connection. A shared desktop can show anything visible on it.

## Monitor a home server

Open **Health** from the dashboard or **Mac health** in the menu bar. Monitoring runs in memory every three seconds while Horizon is open. It does not change power or fan settings.

- **Home** shows processor and graphics use, memory pressure, home volume space, macOS thermal state and battery or power details. Open **Hardware details** for available temperatures, fan readings, wattage estimates and monitoring history. To change the menu bar reading, open **Horizon menu bar icon → Menu bar**. Missing sensors stay blank or are omitted.
- **Network** shows combined Wi-Fi and Ethernet rates with up to six minutes of history. Choose one, three or six minutes. Gray bars point up for uploads. Copper or apricot bars point down for downloads. **Show Addresses & Apps** temporarily reveals current local addresses and process totals. It shows a recently observed public address only when ordinary connection discovery supplied one within two minutes. It makes no new lookup. Hide the panel before sharing a display with someone else.
- **Alerts** shows active issues and the last 30 events since launch, including recoveries. Clearing history leaves active warnings in place. Open **More → Advanced → Send notifications** and allow alerts in macOS for local notifications. You can set a sustained traffic threshold in MB/s. Leave it off to avoid alerts during streaming.
- During a biometric desktop connection, a device approved for both control and live monitoring can also check Mac health. On the iPhone or iPad, go to **… → Mac Health**. The phone reads the current summary over the existing connection. Close the view to stop its refresh. Disk, addresses and process names are excluded. There is no push service for disconnected phones.

## Watch what you leave running

Checks are optional. New dashboards show device access, health, network and power. Saved checks and tracked tasks appear when you use them. Press **⌘K** and search for **Checks** to jump straight there.

1. Click **Add App Check…** on Home or in **Health → Checks**. Choose an open app or select **Browse Apps…** to find one that’s closed. Selecting an app does not start it. You can also add an app check from the separate Mac Health window while hosting is paused.
2. Confirm the highlighted name and click **Add Check**. **Cancel** discards the selection. A saved app appears in the list and is marked **Added** in the picker.
3. On the dashboard, choose **Other Checks…** in **Health → Checks** to check a drive, backup, local service or Docker container. Once the list has entries, **Other Checks…** is in the **…** menu next to **Add App Check…**. For a single job, expand **One-time checks** and choose **Track a task…**.

- A saved check resumes each time Horizon opens. Checks run roughly every 15 seconds. A first miss shows **Checking…**. A second miss at least ten seconds later confirms an outage. A gap over 40 seconds starts a fresh observation.
- An ordinary service check verifies that the chosen port on this Mac accepts connections. The Plex and Web app presets are editable port checks. With **Verify the model API**, the [Ollama](https://docs.ollama.com/api/openai-compatibility) and [LM Studio](https://lmstudio.ai/docs/developer/openai-compat/models) presets request `/v1/models` on their default local ports. Horizon expects a small JSON list response and discards it. An empty list can pass. This does not test inference. A protected endpoint, redirect, slow reply or response over 64 KiB may fail even when the service is running. Choose a port check if you require an API key. An open app can still be waiting for you. A mounted drive can still need a backup.
- For local alerts, turn on **More → Advanced → Send notifications** and **App or service stops or recovers**. **… → Recent Changes** holds up to 30 transitions in memory. Removing a check clears its history and leaves the app, service or drive alone.
- **Health → Checks → Add Check** lets you add your first availability check. A watched app can stay open even if its work has stopped. To track a command’s result, choose **One-time checks → Track a task…**. **Task history** optionally keeps the last 30 changes and their times on the Mac. An interrupted watch leaves the outcome unknown.
- To see current and future app checks on one phone, open **Devices → Device Settings → Health & power** on the Mac. Turn on **Sync app checks** and save. On the phone, open **Monitor → Home → Checks**. This includes each app check’s name, result and last passing time. It works with totals off. Use **Manage Sharing… → Stop Sharing** on a check to hide it from that phone. Disabling automatic sync leaves checks you shared individually. Turning off Monitor removes both kinds of sharing.
- To share totals with approved readers, enable **More → Advanced → App and service counts**. Totals cover apps and services only. To share an individual result, open its menu and choose **Share Check…**. Select a device approved for live monitoring. Give the check a neutral label such as “Render queue”. The label, kind, state and last passing time go to that device. A label can reveal private information. Manage it separately from totals.

## Check Mac status while sharing

Use the Mac sidebar to switch between **Sharing**, **Health** and **Checks**. Narrow windows show the same choices below the sharing banner. **Stop Sharing** stays at the top. Selecting the traffic rates opens Network and selecting a task opens its read-only report. Choose **Sharing** to return to the controls.

For a second window, click **Mac status** or choose **Mac health** from the menu bar. Read-only monitoring uses that separate window for details. The new header and chart animations follow Reduce Motion.

These readings are local to the Mac. If you open details on a display you’re sharing, the viewer can see them. Move the window to an unshared display before opening sensitive details.

## Monitor from your iPhone

**Monitor** stays read-only. **Open Desktop** opens a separate desktop session.

1. Pair on the same Wi-Fi and complete biometric setup. Choose Monitor for read-only access. To add a desktop later, pair again at the Mac. Keep the Mac awake and running Horizon. Monitoring uses your existing saved connection and needs no keyboard or mouse permission.
2. For a new biometric pairing, no further setup is required. For a previously restricted device, check **Devices → Device Settings → Health & power** on the Mac.
3. On the phone, tap **Monitor** and verify with Face ID or Touch ID. Read current CPU, GPU, memory, temperature, power and network activity where available. Network history is held only in the open monitor. No screen, keyboard, mouse, audio or file session starts.
4. A live session updates roughly every three seconds. On iPhone, choose **Session → End monitoring** and confirm. Switching apps briefly keeps your place. Scheduled reminders work while disconnected. Live health and outage updates require an active Monitor. The Mac can also end the session. If you previously approved only a single reading, **Snapshot** remains available for a minute until you enable live monitoring.
5. With a separate desktop grant, choose **Open Desktop** to close Monitor and start a separate, freshly verified desktop session. Your Mac’s existing permissions still apply. A view-only device stays view-only.

Tap a check-in reminder to choose **Open Monitor** for the intended Mac. A general reminder lets you choose a saved Mac. If that pairing is gone, the reminder cannot open a different Mac. The reminder schedules a time to look. You still authenticate to get new information.

Optional **More → Privacy & History → Keep check-in history** shows up to 96 changes from the last seven days in Monitor. Activity compares task status and health warning counts when they differ between visits. A gap in updates does not prove that a specific job resumed or a check recovered. Turning this off clears the history. You can also request a reminder after about an hour without a new reading. It runs locally on your phone and cannot detect an outage.

On the phone, **Check Mac Health** in Shortcuts opens Monitor for your only Mac or a single favorite. You can add the shortcut to the Home Screen or a Shortcuts control in Control Center. Monitoring ends when you leave the app. While open it shows alerts for shared warnings and job failures. Disk sizes and low storage warnings stay on the Mac.

## Power requests from your phone

On the Mac, approve keyboard and mouse for a saved phone. Under **Devices → Device Settings → Health & power**, enable **Allow lock, sleep and restart** for that device and click **Save**. During desktop control, open **Mac Actions → Apps**. Choose the action, review its effect and confirm with Face ID or Touch ID. If the list is more than a minute old, refresh first. Health monitoring has no power controls.

These are requests to macOS. They can require local approval or be blocked by system settings, active work or closed-lid protection. Test only with someone at the Mac and save your work first. Locking, sleeping or restarting may make the Mac unreachable. Eligible iPhones can request a single unlock through Monitor. Signing in after a restart requires someone at the Mac. Horizon cannot wake a sleeping Mac over the internet.

## Check a task without opening the desktop

For Codex or Claude Code, open **Track a Command** and choose **Copy Agent Hooks**. Merge the generated entries into the existing hooks in a trusted project. Use `.codex/hooks.json` or `.claude/settings.local.json` as appropriate. Review them locally and start the agent with the copied command prefix. Unwatched processes have no signal to update. These hooks can report a permission request and subsequent work. They neither grant permission nor read the prompt. Some interactions never emit a hook, so a running process alone cannot confirm progress. Remove the entries if you move or uninstall the Mac app.

1. Set up **Monitor** as described above.
2. To include the current task, enable **More → Advanced → Task status** after selecting a task. That choice applies to all approved readers.
3. In **Health → Checks → One-time checks → Track a task…**, choose **Watch an App Once…** to see whether a selected app stays open. For a command, choose **Track a Command → Copy Command Prefix**. Paste the prefix into Terminal on the same Mac, append `/bin/sleep 10` for a harmless trial, then press Return. Use a fresh prefix for each executable. It tracks one command, so pipelines and background jobs can give misleading results. Keep secrets out of Terminal history.
4. Choose **More → Advanced → Run diagnostics** on the Mac. Try **Monitor** on the phone and approve with Face ID or Touch ID. Watch the task state change as the command ends.
5. Optional task alerts need both Mac notifications and the task notification switch. Stopping the watch or quitting Horizon ends monitoring and leaves the work alone.

**Optional script integration.** A command launched with the one-use prefix receives the path `HORIZON_NEEDS_INPUT_FILE`. To signal a pause, have your script create an empty owner-only file there, for example with `(umask 077 && : > "$HORIZON_NEEDS_INPUT_FILE")`. Remove just that marker when the prompt is resolved. Only use this inside a watched job. Horizon does not inspect your Terminal or detect prompts automatically. A stale heartbeat takes priority over the waiting marker. Use build 49 or newer on both devices for this state.

A normal exit only means the command returned zero. An open app may be idle, stuck or awaiting input. An interrupted signal becomes unknown. Horizon never sends the command, output or app name in a status check. Your independently approved desktop and file permissions still apply if you choose to connect. See the [product review](PRODUCT-REVIEW.md) for comparisons, limits and the next tests.

## When you need the screen

- Stream a selected display at 1080p or 4K. Automatic quality adjusts to frame delivery time and playback rate. Check the connection type, throughput and round-trip time on the Mac.
- Use the phone as a trackpad, switch to direct touch, type with the keyboard, zoom and pan, or watch in Picture in Picture.
- Grant keyboard and mouse access separately from viewing. Choose Mac audio separately.
- From iPhone or iPad with control enabled, open **… → Mac Actions**. Launch a supported Mac app, search available menu shortcuts, bring a window to the display or run a saved key sequence. Use **Edit Pins** to keep favorite apps and available menu actions at the top for that Mac. On iPhone and iPad, tapping a supported text field opens the keyboard automatically by default. Change this under **… → Desktop Controls**.
- Use **… → Transfer a File** on iPhone or **Transfer File…** on Mac to offer a document, photo or video up to 32 MiB. You can take a photo on iPhone first. The recipient accepts before bytes are sent and chooses where to save the file.
- Keep separate pairings for multiple Macs and viewers. Give each viewer its own saved permissions and display. Let the viewer request a session later with Face ID or Touch ID while the Mac is awake and unlocked.

## Choose what to share

For a saved viewer, open **… → Choose What to Share…** on the Mac before tapping **Open Desktop** on the phone. This bypasses automatic display selection for one session.

- **Private window** shares the single window you choose in the macOS picker. Input, cursor capture, shared text, Mac audio and microphone are disabled. Closing the window ends the stream. Reconnect explicitly to share something else.
- **Fit Front Window** on a phone zooms in on the active window. The approved display remains shared. Use **Private window** when you only want to share that window.
- In iPhone Shortcuts, use **Connect to Saved Mac**. With several Macs, mark exactly one as a favorite. You still verify with Face ID or Touch ID.
- On iPad, touch the screen with Apple Pencil for direct pointing and dragging. For longer trackpad drags, enable **Pointer → Hold drag until next tap**. Tap again or choose **Drop here** to release.
- With control enabled, use **… → Edit Shortcuts** or **Send & Copy Text** on iPhone. Use the system keyboard for dictation if enabled. Check the focused Mac field before sending. To transfer text back, use **Send Text…** in the Mac sharing window. Copying on iPhone requests a local clipboard item expiring in two minutes.
- Before leaving home, choose **… → Advanced → Run diagnostics** on the phone. A fresh Monitor reading proves the health check worked on the reported route. Test Desktop separately if needed. A failed direct diagnostic can coexist with a working encrypted fallback. Keep your pairing and check whether fallback is enabled on both devices.

## Mac App Store and free iPhone companion

**The Mac App Store is the planned sales channel.** The development features described elsewhere in this repository have different requirements. For the Store build, use these paths.

- On a paired iPhone with desktop control, choose **Desktop size → Fit Front Window** to zoom in on the active Mac window. Choose **Fit** to return. The whole authorized desktop is still shared. For private viewing, choose a single window at the Mac instead. Tall windows use a matching phone format when available. Window-only sharing keeps audio and control off.
- On a MacBook, open **Home → Power & startup → Using a closed MacBook**. Connect power, an external display, a keyboard and a mouse. Approve the external display and test the setup nearby. Keep the lid open without that equipment. **Keep awake on power** prevents idle sleep only.
- In **Health**, look for battery current, voltage, temperature and adapter rating. Readings depend on the Mac and charger. The rating describes the adapter’s capacity. It is separate from live power use.
- With no usable display, use **Monitor** on a previously approved phone. A desktop still requires an available display and unlocked session.

One subscription follows the purchasing Apple Account. Restore purchases on another Mac, then pair that Mac independently. The planned offer is US$4.99 monthly or US$49.99 annually. Eligible Apple Accounts get one 14-day trial. The iPhone companion and widget have no purchase flow.

The [Store setup and release checklist](Marketing/STORE.md) covers subscription tests, privacy and release checks. See the [current assessment](RELEASE-REVIEW.md) before making availability claims.

## Build from source

The targets require macOS 26 or later and iOS or iPadOS 26 or later. Use full Xcode with Swift 6.2 or newer and Python 3. The project uses Apple frameworks and has no external Swift package dependencies.

```sh
git clone https://github.com/PrawiraGenestonlia/Horizon.git
cd Horizon
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cp -n .env.example .env
chmod 600 .env
```

### Install or update a locally signed Mac build

Use **Horizon Development** for Mac testing. In the ignored `.env`, set `HORIZON_TEAM` and `HORIZON_STORE_MAC_ID` to the team and registered Mac app identifier. Use the existing identifier for upgrades. Close any running host before switching from Xcode to the installed copy.

```sh
Tools/mac.sh
xcrun swift Tools/install-mac.swift
```

The installer verifies the signature, updates only `~/Applications/Horizon Development.app` and opens it. Use `--check-only` to verify the build without installing. A failed upgrade restores the previous development app. The installer never writes to `/Applications/Horizon.app`.

Use the **HorizonSandbox** scheme for Apple’s no-charge subscription tests. **HorizonStore** runs a separate simulated catalog in Debug and produces the App Store archive in Release. Keep the simulation inside Xcode. Close the installed app before running another copy from Xcode. The registered test build and release use the same app identifier. Test them one at a time. See [subscription testing](Marketing/STORE.md#check-the-apple-sandbox).

### iPhone and iPad

To compile without a development team, run `Tools/ios.sh` for the simulator or `Tools/ios.sh iOS` for an unsigned device build. The unsigned build cannot be installed on a phone.

For a physical device, sign in to Xcode with your Apple account. In the project root, create your local settings once.

```sh
cp -n .env.example .env
chmod 600 .env
```

1. Set `HORIZON_TEAM` to your Apple team ID and `HORIZON_IOS_ID` to a unique bundle identifier you control. Keep existing identifiers on upgrades. Enter literal values without quotes.
2. Run `python3 Tools/config.py` and open `Horizon.xcodeproj`. Repeat the configuration command after editing the file.
3. Select the **Horizon** scheme and your device. Confirm the signing team, then choose **Product → Run**. Review any device registration or Developer Mode prompts yourself.

The scripts read the ignored `.env`. Xcode reads the generated, ignored `Config/Local.xcconfig`. Apple signing keys and runtime pairing credentials belong in Keychain. Keep passphrases, tokens and private keys out of both the repository and the app bundle. See [local signing and distribution](CONTRIBUTING.md#local-signing-and-distribution).

## First connection

1. Join the same trusted Wi-Fi or Ethernet network. Allow Local Network access when prompted.
2. On the Mac you want to share, choose **Show Code**. For another device, open **Devices → Add Device**.
3. On the other device, tap **Scan Mac Code**. Hold steady until the scan finishes. Without a camera, use **Advanced → Pair Manually**.
4. Compare all six digits. Cancel if they differ. For health only, choose **Share → Monitor only → Codes Match · Pair for Monitor**, tap **Pair Both Devices** on the phone and complete biometric verification. For a desktop, choose **Screen**, **One window** or **Phone Workspace**. Both devices save the pairing after you confirm. For one session, open **Pairing options** and turn off **Remember both devices**. The same section lets you share Mac audio and reuse the display. Turn off reuse to choose again each time.
5. Click **Codes Match** on the Mac and select your screen or window in the macOS picker. A phone workspace creates a separate display. For a one-time share you’re done.
6. If you chose to remember the devices, check the Mac name and permissions on the phone and tap **Pair Both Devices**. Sharing starts automatically. **Use Once** continues without saving the new pairing.

A private window is view only, silent and never saved. Only enable keyboard control on trusted devices. Keyboard commands can affect apps outside the shared display. During setup the animated link indicates activity. Turn on Reduce Motion to keep it still.

On iPhone, open the size menu for **Fit**, **Fill** or **Actual Pixels**. Tap the overview in Pan mode to jump to a different part of the screen. Choose **End** to disconnect. Pinch to zoom and use the hand tool to pan without clicking. On supported devices, switch apps for view-only Picture in Picture. Return to Horizon to resume control. Choose **… → Shortcuts** to access Copy, Paste, Undo, Search, Switch App, Escape and Right Click. Copy and Paste operate on the Mac clipboard. Choose **… → Advanced** for live network measurements.

## Fine detail on a local network

Choose **More → Advanced → Screen sharing → Video quality → Max** on the Mac for up to 60 fps. With two current builds on a fast local link, Horizon uses the Mac display’s backing pixels when the size and shape fit the encoder. A 3024 × 1964 display can send exactly 3024 × 1964, preserving small text. Older viewers and unsupported display sizes use the 4K preset. Leave **Video limits → Bitrate → Use preset** selected to let the encoder target up to 120 Mbps on eligible local Wi-Fi or Ethernet. A slow connection can reduce this target. Routed, constrained and metered paths retain the 40 Mbps ceiling. On a 1920 × 1080 display, Max keeps those pixels at their original size and targets up to 40 Mbps. **Automatic** can also use the original pixels once sustained good delivery allows it to upgrade.

On supported Mac hardware, Max can spend more of the existing budget on fine details like scrolling text. Choosing 30 fps tells the encoder to budget for 30 pictures per second. If a picture would exceed the 4 MiB limit, Horizon discards its dependent pictures and requests a fresh key frame with a temporarily reduced target. Repeated failure to produce a usable key frame ends the stream.

On iPhone or iPad, choose **Actual Pixels** from the size menu to see one video pixel per screen pixel. Pan to move across the desktop. Horizon remembers this choice for each saved Mac. **Fit** shows the full picture again. Check **… → Advanced** as you scroll. The encoder target is a budget. Traffic measures data actually sent and can be much lower on a still desktop. The Mac’s display resolution stays unchanged. Video is compressed, so fine colored text may still differ from the source. Local video consumes network capacity and battery.

## Managing devices

Use **Add Device** on a previously paired Mac and **Add Mac** on the viewer. Pair each new device on the same network. One device at a time can open the desktop. Other approved devices can use **Monitor** alongside it. Each device authenticates separately. Use **End Monitoring** in the Mac menu bar to stop one or all live Monitors. To remove future access, open **Devices → Device Settings** for that device.

If a live Monitor loses its connection while the phone app is open, it can try again even on the same Wi-Fi. You may see a new biometric prompt. Ending a session yourself stops automatic retries. If the Mac can’t check for requests from away, look for a warning in Home, the device row or the menu bar.

Each device shows its own name on the home screen. macOS supplies the computer name. When [Apple restricts the personal name](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.device-information.user-assigned-device-name), Horizon uses the iPhone or iPad model if known, otherwise the device family. The Mac shares its name in the encrypted invitation after you approve the matching code. Accepting sends the other device’s label back. Saved pairs refresh on connection, so existing users can just tap **Connect**. A nickname you set takes priority and stays on that device.

For manual setup, use **Advanced** on the code and waiting screens. **More → Help & About** holds device identities, encryption details and debugging. During sharing, open **Advanced** to see traffic and latency.

Open **More → Privacy & History**. Activity history starts off. If enabled, the last 30 completed sessions with trusted devices can be reviewed or cleared on this device. The Mac menu bar provides immediate control revocation and Stop Sharing.

On iPhone and iPad, open **… → Gesture Guide** to try dragging without sending clicks. Adjust tracking speed and the pointer highlight to suit your screen.

## Connect again

On the phone, tap **Monitor** for health or **Open Desktop** to start a desktop session. **Seen nearby** means the Mac recently announced it was waiting. You can connect even when that hint is missing. Both devices verify each other on every connection.

| What you want | On the Mac | On the viewer |
| --- | --- | --- |
| Connect to a saved display | Leave Horizon open or minimized and the Mac unlocked | Tap **Open Desktop** and verify with Face ID or Touch ID |
| End this session | **Stop Sharing** | **… → Disconnect** |
| Pause future connections | **Device Settings → Actions → Pause Connections** under the device | No action needed |
| Resume a paused device | **Device Settings → Actions → Resume Connections** | Tap **Open Desktop** |
| Remove access | **Device Settings → Forget Device** | **… → Forget Mac** |

New devices still require local pairing and confirmation on both sides. A saved display allows that trusted device to initiate connections. **Use Once** and private windows do not create this approval. A Mac without Screen Recording permission needs permission before it can restore a display. Cancelling biometric verification keeps the display private.

**Updating an existing pairing.** If the device already has a saved display, Quick Connect and permission to connect across networks, tap Connect on the same local network once and verify with biometrics. The Mac can bind the public key to that existing pairing. Paused or retired credentials require action at the Mac. A lost phone should be removed on the Mac immediately. Three rejected signatures revoke the grant. A new connection needs a fresh signature.

### Use a Mac without a monitor

Pair locally and approve Monitor while you have access to the Mac. Keep it awake on power and leave Horizon running. Without an available display you can still check the Mac’s status. The desktop needs an unlocked session and an approved display. Sign in locally after a restart.

### Close a MacBook lid

Open **Home → Power & startup → Using a closed MacBook**. Check power, an external display, keyboard and mouse. Test your connection nearby before leaving. Keep the lid open if that setup is unavailable. The current app does not install a system sleep override. For help retiring an older installation, see [power helper recovery](TESTER-GUIDE.md#check-closed-lid-hosting).

### When you’re away

1. Open **More → Advanced → Run diagnostics** on the Mac. Confirm your phone is ready. For a monitor-free setup, choose **Phone Workspace** as the main or backup display for that phone and verify the desktop with the monitor removed.
2. For the optional fallback, choose **More → Advanced → Encrypted Fallback** on the Mac and on the iPhone. The switch starts on unless you previously turned it off. The Mac also needs an authorized [host key](Services/Discovery/README.md#optional-encrypted-fallback). Keep the switch off to require a direct session.
3. From another network, tap **Monitor** to check health or **Open Desktop** to open the desktop. Both require biometric approval. Look for **Encrypted fallback** when Cloudflare is carrying a session. Direct connections remain the first choice. **Run diagnostics** checks only direct traffic and can fail even when Monitor works.
4. The fallback is for occasional check-ins. Each connection ends at 30 minutes, 512 MiB of combined traffic or 240,000 messages, whichever comes first. Mobile data usage and the shared Workers Free limits can interrupt it earlier. Desktop video adjusts to the remaining allowance and uses up to 30 fps on this route. Tap the fallback badge for an estimate. If a session ends near a limit, choose **Reconnect** to start a fresh attempt. Horizon tries a direct connection first.

First pairing still requires the same local network. Older pairings restricted to that network keep their original permissions. To change that, pair again in person and choose **Remember both devices**. A Monitor-only pairing cannot start a desktop session.

If the Mac answers but the direct check fails, keep your pairing. Try Monitor with fallback enabled or try another network. Some networks block direct connections. Horizon leaves your firewall and router settings alone. See [troubleshooting](TESTER-GUIDE.md#if-you-cannot-connect) and [configuration for developers](Services/Discovery/README.md).

## Get help and manage access

Open **More → Help & About** on Mac or **… → Help & About** on iPhone. Expand **Review support summary** to see the version and a few connection settings. Nothing is sent automatically. GitHub issues are public. Use the private security link for sensitive problems and omit names, passwords, codes, network addresses and screenshots.

If a phone goes missing, open **Devices** on each Mac where it was paired. Use the phone’s **… → Revoke Device Access…** and check the name before confirming. This ends that pairing. To use the phone again, pair it in person. Revoking one pairing cannot erase information already on a missing device.

## Product overview

Build the public beta pages with `python3 Tools/site.py`. The [landing page](Marketing/index.html) also has an offline demo. Run `python3 Tools/package.py preview` to generate a single, self-contained `Releases/Horizon-Preview.html` with fictional data. See [the commercial launch plan, pilot and local subscription test](Marketing/LAUNCH.md) and [positioning](Marketing/positioning.md). The installed beta is free.

## Returning to development

The original [direct connection experiment](Prototypes/DirectOnly/README.md) tests account-free discovery with a temporary local setup service. It uses synthetic content on loopback and is excluded from both apps.

Start with `git status`, run `swift test -c release`, then run `swift run -c release HorizonBench --smoke`. The [release checklist](RELEASE-REVIEW.md) records what still needs physical testing. The next useful check is to leave a ready device overnight, reconnect and verify that the same display and access choices return only after authentication.

| Area | Start here |
| --- | --- |
| Mac and mobile navigation | [Horizon.swift](Sources/App/Horizon.swift), [StartScreen.swift](Sources/App/StartScreen.swift), [Connected.swift](Sources/App/Connected.swift) |
| Pairing, discovery and trust | [Pairing.swift](Sources/App/Pairing.swift), [LocalNetwork.swift](Sources/Core/LocalNetwork.swift), [Pair.swift](Sources/Core/Pair.swift) |
| Session, transport and authorization | [PrivateSession.swift](Sources/Core/PrivateSession.swift), [Standby.swift](Sources/Core/Standby.swift), [ConnectionFlow.swift](Sources/Core/ConnectionFlow.swift) |
| Display capture, video and PiP | [Display.swift](Sources/Core/Display.swift), [Codec.swift](Sources/Core/Codec.swift), [DesktopPicture.swift](Sources/App/DesktopPicture.swift) |
| Tests and build scripts | [CoreTests.swift](Tests/CoreTests.swift), [Tools](Tools), [contributor guide](CONTRIBUTING.md) |

For a bug report, share versions, steps and the observed result. Keep codes, addresses, device identifiers and desktop content private. See [security reporting](SECURITY.md#reporting-a-security-issue) for sensitive findings.
