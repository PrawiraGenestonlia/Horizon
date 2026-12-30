# Your first Horizon connection

Start with a Mac and a second device on the same trusted home network. Keep private material out of this test. Use Horizon 0.48.0 build 96 on both devices. Choose **Show Code** on the host, or **Add Device** if it already has a saved viewer. **Scan Mac Code** is for the device you hold.

## Build 96 · Backup display

1. Begin with an existing biometric control pairing on a test account. Confirm the saved external display still works and the backup is off. Test the missing-display case below first.
2. On the unlocked Mac, choose **Devices → … → Backup Display…** for a single phone. Cancel once, then choose **Built-in display → Allow Backup**. Confirm no other device gains access, previous monitoring choices survive and the old Monitor session closes.
3. Disconnect the external screen. With the built-in panel asleep, connect to Monitor and check the backup description. Monitor alone must leave the display asleep. Verify the separate Mac sign-in outcome before checking desktop access. Open Desktop and verify the correct screen and keyboard control using a disposable document.
4. Reattach the external screen mid-session. Verify the stream stays on the built-in display, including on network recovery. End the session and connect again to see the saved external screen. Remove the backup, reconnect and verify no backup is offered.
5. On the experimental build, repeat with **Phone Workspace**. Confirm a virtual display with audio off and no unexpected physical screen. Test removal of control and switching builds. The standard build must never replace an unavailable virtual screen with a physical one.

## Build 95 · Missing display

With a dedicated test account, save an external display and verify control. Lock the Mac, then disconnect the external screen while leaving the Mac awake. An eligible iPhone should stay in Monitor and show **Unlock Mac**. Open it once. If the saved display stays absent and a secure prompt is available, only **Unlock Only** should be offered. Cancel without submitting. Confirm no desktop, alternate screen or virtual display appeared. Reconnect the original screen and verify that the combined choice returns on a fresh request. A Monitor-only phone must never receive either unlock option.

For an authorized sign-in test, keep the Mac in a secure location. After **Unlock Only**, check for a new unlocked reading. Reconnecting the original screen must never start sharing by itself. Choose **Open Desktop**, verify again and confirm the correct display. Keep this test separate from recovery with a display that merely went to sleep.

## Cellular return and lock screen

For the read-only check, open **Devices → Manage → Health & power → Check lock screen compatibility**. Lock the Mac within a minute. Wait five seconds before unlocking locally to read the result. A secure field alone must never produce a positive button result. A button may only appear after input. If the phone warns that no sign-in button has appeared yet, you can cancel without sending a password. No password is needed for the check itself. Keep compatibility and end-to-end sign-in results separate.

1. Use a test account with no sensitive windows open. Confirm the phone can control that account while the Mac is unlocked. End the session. Check the paired device has live monitoring while locked, a saved display and keyboard and mouse control. Check Encrypted Fallback on both devices for the fallback test.
2. Lock the Mac and let its display sleep. Keep the system awake, signed in and running Horizon. Try Monitor on cellular with Wi-Fi off on the phone. Record whether a fresh reading arrived, its route and whether it shows a locked desktop. A successful reading alone only verifies Monitor. The preliminary direct test in Diagnostics can fail while encrypted fallback works. Record the result of **Test Monitor** separately. If a session fails after the Mac replies, record whether the phone tried fallback and the last message.
3. On a compatible prompt, choose **Unlock and Open Desktop** once or use the saved login button. Confirm the OS really unlocked, a new frame arrived and typing in a disposable document worked. Record the step that failed without recording passwords, codes, device names, addresses or screenshots. If login is uncertain, stop. “Mac is still locked” requires a new positive lock observation. Note whether the phone mentions the password field or the sign-in button. Neither means macOS accepted the password. “No recent lock status” means there was no reliable verdict. Check the Mac in person before the next trial.
4. Repeat after a full day without opening Horizon or testing the route during the idle period. Include the app launching while the screen is already locked in a separate trial. Keep the immediate, overnight and simulated results separate.
5. During an authorized test, check that a brief unknown lock state keeps the confirmation sheet open. Access loss, a busy desktop or a different session must stop the handoff. After an uncertain confirmation, an actual unlock can offer **Open Desktop** with fresh authentication. It must never start a session automatically or save a password.

## Build 84 · A return visit

1. Schedule a task reminder for one paired Mac. After it arrives with the app closed, tap it. Check the Mac name and cancel. This must leave the screen private. Try a second time, choose **Open Monitor** and verify with Face ID or Touch ID. A general reminder with multiple Macs should offer a choice. Removing the pairing must clear its reminders and never redirect to a different Mac.
2. With history enabled, check a waiting task, end Monitor, let the task run and return. Check **Activity** for separately dated readings. Disable history and confirm they disappear. On the Mac confirm the old waiting notification clears when the task continues.
3. Follow the day-long protocol below. In diagnostics find the time to the first reading, the route and the lock indication if available. A new reading in an existing session must not change the initial time. Use the [offline pilot worksheets](Marketing/PILOT.md#record-the-results-privately) to record your observations. Do not substitute a simulator result or a successful network probe.

## Build 83 · Home server pilot

1. On the Mac, open **More → Advanced**. Check Screen sharing, Video limits, Alerts and sharing preferences on one scrollable page. Return to **Activity** with no events, follow **View Mac health**, then return. Repeat with **Always** and **When scrolling** as the macOS scrollbar preference. Expand the menu bar temperatures and verify alignment while scrolling. Restore your original preference.
2. Pair two test Macs, pick the second by name, then open and end Monitor. Confirm the first Mac never receives that request. A quiet first reading alone should leave Activity empty. Have a permitted named check fail and recover twice, keeping the count steady between readings. Look for one change per transition. Withdraw sharing and verify no private names remain.
3. On iPhone, open **… → Advanced → Run diagnostics → Test Monitor and Desktop** (or **Test Monitor**). Set the 24-hour reminder. It should contain no names and should never initiate a connection. Test denying notifications and canceling the reminder. A normal test must leave **Monitor after 24 hours** empty. After a day of uninterrupted Mac sampling, make a fresh connection on cellular with Wi-Fi off. Check the timestamp and route. The timer resets on Mac relaunch or a reading gap over 15 seconds. Test desktop and input separately.
4. On a test pairing, review the Mac’s **Devices → … → Revoke Device Access…** confirmation and cancel. Check that Monitor still works. Then confirm revocation while monitoring, verify immediate closure and deny all reconnections until paired again. Test the help links and inspect the redacted report without posting it.

## Returning after a lock · build 82

1. Use a saved device and open Monitor → Health. Lock the iPhone for 15 seconds, unlock with Face ID or Touch ID and return. Check for a new reading in Health without a second prompt. Repeat with the phone passcode. A new connection after a dropped link must still ask for verification.
2. Repeat on a desktop containing only test content. Try with and without Picture in Picture. Locking must hide the desktop and stop audio and held input. Return to the same desktop, check for fresh video and verify push-to-talk remains muted.
3. Switch apps, wait four minutes and lock the phone for two more. Returning must require a new session. Check that explicit disconnect and revocation while away remain final. Unlock Mac and power actions must still ask for fresh verification.
4. Watch the illustrated sky on both devices. The stars should move in arcs around the sun and fade into the horizon. Check the transition from Home to Connecting. With Reduce Motion or Low Power Mode on, the sky should be still.

## Session and motion · build 81

1. Start live monitoring on iPhone. Check that the fourth tab is **Session** and that Home, Health and Activity have no Done button. From Session, choose **End monitoring…**, cancel and check for new readings. Repeat, confirm and check that the Mac releases the session. Switching apps must never undo that decision.
2. With both devices updated, switch apps without Picture in Picture. Look for **Viewer paused** on the Mac. Return after 10 seconds, then after 4 minutes 50 seconds. Check the same session continues with a fresh frame or reading. Revoke access while paused and verify the viewer cannot resume.
3. On a test simulator, run `bash Tools/simulator.sh booted --mac-initiates --background 290` with the simulator build and release benchmark available. It checks that frame delivery pauses and that one viewer receives new frames on return.
4. Check launch, the laptop sky, the active sharing line and Health. Try Reduce Motion, switch away and come back. Status must stay readable without animation.

## Switching apps and returning · build 80

1. Open Monitor on iPhone. Check the time of the latest reading. Open Health and return to Home. Switch to another app for ten seconds and return. Check that Home stays visible, retains its scroll position and receives another reading. Repeat from a detail screen and with Face ID cancelled. No black screen or empty tab should appear.
2. Repeat while viewing a harmless desktop, with Picture in Picture on and off. Check audio and verify that no held key, drag or open microphone carries over. If the connection drops, a saved pairing may reconnect in the same mode with fresh authentication. A Monitor session must never turn into control.
3. Stay away for over five minutes. The next visit must require a new connection, even if iOS suspended the timer. Also test locking the phone, revoking a grant at the Mac and ending the session deliberately.
4. On a test account with a compatible lock screen, choose **Monitor → Unlock Mac**. Keep **Save password on this device** off first. Then try it with saving on. Only a timely confirmed unlock may save it. On a subsequent lock check that one fresh biometric approval from the saved login form can unlock and open the desktop. Cancel once and check that nothing is submitted. Remove the saved password from the device menu.
5. In **Advanced**, compare the default fallback choice with a saved off choice after relaunch. Try **Run diagnostics**. No diagnostic should start a desktop session without a separate action.

## Unattended access · build 78

Use a test Mac with a local person available for recovery. Leave it signed in, awake, on power and running Horizon. Keep automatic locking enabled. Use an empty scratch document for input. Record times and route labels only. Keep credentials, desktop contents and device identifiers out of the report.

1. At the start and after 24, 48 and 72 hours, use cellular away from nearby Wi-Fi. Keep the Mac idle between attempts. Use a fresh connection at each checkpoint. The history in Advanced → Run diagnostics can expire before the saved approval.
2. Start with the display off. Open Desktop must use the previously approved display. Check the first readable frame and type into the scratch document. A physically disconnected monitor must never cause a different screen to be shared. Test Phone Workspace as a separate approved configuration.
3. With macOS locked, open Monitor. Check fresh readings, a locked status and no desktop, microphone or input access. Test Open Desktop first as well. It should lead to a new authenticated Monitor if permitted. Use Unlock Mac only when macOS offers a compatible prompt. Confirm the new state and start a fresh Desktop. Record any local intervention. Never retry an uncertain submission.
4. Repeat on a network blocking direct traffic with fallback allowed on both devices. Record the observed route separately for Monitor and Desktop. Turn fallback off on one device and verify a blocked direct connection fails safely. Restore the test settings.
5. Interrupt the Mac’s network while idle and reconnect it. Verify fresh discovery after recovery. Check revocation, a different console user, system sleep and wake. No revoked access may resume. The test passes only if all applicable stages, including actual input, were observed.

## Other reliability checks

- With a paired phone choose **Advanced → Run diagnostics**. Verify Wi-Fi blocks the cellular buttons. Probes, a working LAN desktop, a local Monitor and a cached widget must leave both results blank. A fresh cellular health reading updates Monitor only. A display-ready frame updates Desktop only. With a monitor-only grant there is no Desktop option. Revoke and forget, then check that old results disappear. Check the fallback qualifier separately.
- Try very slow scrolling, change direction, then lift and scroll again. Try the keyboard command symbol with Finder, a browser and an editor. Pin an item, switch apps on the Mac, then try the stale item. The other app must receive no action. Test loss of control while the strip is open.
- Watch a harmless task and choose **Remind me in 15 minutes**. Check refusal, cancellation and a reminder while the app is closed. No name, task or result should appear. Observe completion in live Monitor before a second timer expires and check cancellation. Disconnect during a failed check and confirm no recovery is invented. Reconnect and observe a fresh passing check.
- Compare a legacy peer and two updated peers over a controlled link. Use 30 fps and test video alone and with Mac audio. Confirm real audio remains audible, visible text stays sharp and the fallback cap is unchanged. Log frame rate and bytes separately.


Use a test Mac you can reach in person. Write down the time, device, action, last visible message and whether you had to retry. Keep codes, addresses, credentials and personal files out of the report.

| Situation | Expected result |
| --- | --- |
| Open the app after installing or updating | A first-time user sees **Pair your Mac** and **Scan Mac Code**. A returning user sees the saved Mac. Restarting the app should never leave an empty page. |
| Mac awake, display asleep | **Monitor** returns a fresh reading. **Open Desktop** rechecks your identity and uses only the display you approved. |
| Mac locked during sharing | Input and screen sharing stop. A viewer with permission can still use Monitor. Opening a desktop requires a separate authenticated connection to an unlocked session. |
| Mac asleep, then awake | Wait for the Mac to wake normally. Reconnect and check the timestamp. A pre-sleep reading must never appear as a fresh reading. |
| Wi-Fi stays connected but the path briefly stalls | With a live Monitor in the foreground, expect one fresh attempt and a new identity check. A second interruption within a minute on that same local route should leave a manual retry. End Monitoring must stay ended. |
| Two approved devices in Monitor | Check that both timestamps advance. Open and cancel Manage on the Mac. End one Monitor in the menu bar and verify that the other gets a fresh reading. |
| One desktop and another device in Monitor | Try both connection orders. Only one device can share the screen. Remove monitoring access on the second device and confirm the desktop stays active. |
| Discovery unavailable | Check for a warning in Home, Devices and the menu bar. A successful discovery check clears the warning. Nearby access remains independently authorized. |
| An approved fallback approaches a limit | Tap the badge for an estimate. Confirm the session stops at the limit. Only pressing Reconnect should start a fresh connection attempt. Check that the new request keeps the original Monitor or desktop mode. |
| No physical display | Use the previously approved Phone Workspace. Reconnect and verify a fresh virtual display. A missing workspace must never expose another screen. |
| Leave Wi-Fi during Monitor and again during desktop use | Check that a new connection can form from mobile data when a route exists. Verify that the app leaves the current search with a useful result if no route works. Repeat on return to Wi-Fi. |
| Background the viewer for at least three minutes | With PiP active, verify moving content and return to one viewer. Without PiP, return within five minutes. Expect a live session or a fresh verified reconnect if suspended. Repeat after five minutes and verify no automatic return. Choosing **Disconnect** explicitly must end the session. |
| Leave the Mac app running for 24, 48 and 72 hours | Check Monitor and Desktop at each interval. Record time to the first live reading and first usable frame. Check that removing a viewer still stops its access. |

## Checking in with build 69

1. On a test Mac with no checks configured, look for **Home**, **Devices**, **Health** and **Activity**. A new dashboard should have no task prompt. Confirm that pairing and Monitor work without setting up any checks.
2. On iPhone, use **Monitor**. Compare CPU, memory and battery with the readings shared by the Mac. A Mac without a battery should have no battery percentage. Look for **… → Advanced → Run diagnostics**.
3. Open **Health → Checks** on the Mac. Verify **Add Check** and **One-time checks → Track a task…**. Check that **⌘K** finds Checks when you type “tasks”. On a test profile, clear the last tracked result and check that its row disappears if there are no saved checks.
4. Return to **Home**. Open a check from **Activity** and verify it selects the right check. Switch to another section and confirm the dashboard and menu bar still show an active warning.

## Health in the menu bar in build 65

1. In Home Server mode, open Horizon from the menu bar. Compare two readings with **Health**. Look for CPU, GPU, memory pressure, power and fan speeds where supported. Unavailable GPU readings should disappear and a measured zero should remain visible.
2. Expand **More temperatures** and wait for two updates. The rows should stay open. Click **Battery** or **Energy**, return to **Home server** and open **Power**. Verify that the switches still reflect the dashboard without changing settings.
3. Check upload above the line and download below. Choose **Network activity** to see network details. Choose **Mac health** for the overview. Repeat while sharing and make sure **Stop Sharing** stays available even on a small display.
4. In **Horizon menu bar icon → Menu bar**, select **CPU, GPU & Memory** for the menu bar. During sharing or an alert, check that the status indicator takes priority. Restore your original setting.

## Battery and energy in build 64

1. Open **Battery** in the Mac menu bar. Compare charge, maximum capacity and cycle count with Battery Health and System Information. Check that only real observations appear in the graph and it begins empty after relaunch. A Mac without an internal battery should show **Energy** without a pair of empty rings.
2. In **Health → Overview**, expand the same row. Leave it visible for at least two readings. Check that the app bars update during a familiar workload and drop closed apps. Do not compare the bars with a wattmeter.
3. Select **Horizon menu bar icon → Menu bar → Battery**. Confirm that a live sharing or warning indicator takes priority. Return to your original preference.
4. Tap **Monitor** on an approved phone. Check that charge, health and energy mode match the Mac. Verify that app rankings and cycle counts are absent and that a new check-in starts a fresh graph.

## Setup and monitoring in build 66

1. Pair with **Monitor only** and separately with a saved display. Check that both devices explain locked health checks. A new biometric pairing should include monitoring, even while locked. A one-time share, a window and a legacy desktop approval must not gain it.
2. Check Home at narrow and wide widths. Use **Power & Startup** and **More → Advanced → Screen sharing** directly. Confirm **Health → Alerts → Alerts & Sharing** opens just that panel and the menu bar picker works.
3. On iPhone open an approved desktop, tap a text field and check that the keyboard appears. Existing choices should be respected. Check **… → Desktop Controls** and **… → Advanced → Widget & reminders** on Home.
4. On an already approved Mac choose **Run in Menu Bar**. Start and end Monitor twice, including after locking the Mac with locked monitoring approved. Verify no desktop or audio starts. Unlock during Monitor and verify it stays read-only. Stop hosting and confirm new requests fail until you reopen Home. Repeat after revoking access.

## Display sleep and locked monitoring

1. Confirm a newly paired viewer has **Monitor this Mac** on in Devices → Manage → Health & power. Verify remote power permissions and named checks remain off. Pause and resume, then revoke Monitor and confirm pausing and resuming cannot undo revocation.
2. With the Mac awake and unlocked and the saved display asleep, request **Open Desktop**. Only that display may wake for capture. A display that has been removed, replaced or mirrored must never cause a different display to be shared. Monitor alone must never wake the display.
3. Lock the Mac and try **Open Desktop** from the foreground. An approved phone should start a separate biometric check for Monitor. Cancel the check and verify that no reading or desktop opens. Repeat and authenticate. Verify only health and approved task data arrive. Revoke locked monitoring and confirm access stops. Do not change the Mac’s lock policy for these tests.

## Dashboard and pairing in build 67

- On Mac, check Overview at 1120, 900 and 740 points wide. Select Mac health, resize, navigate Back and open Power & startup. Press ⌘K to find a screen. Cancelling should leave settings unchanged.
- After a full minute of readings, click the history strip, move a minute with an arrow key and wait for a refresh. Check that the selected time stays put. Escape returns to Now.
- Check the iPhone at 320 and 390 points wide. On the phone, choose Monitor for a paired Mac. Test Home, Health, Activity, Session, the system Back gesture and the separate Open Desktop action. Test a monitoring-only grant as well.
- Check both appearances, long names, large text, right-to-left layout, increased contrast, Reduce Motion, Reduce Transparency and VoiceOver. The status and actions should remain accessible without relying on colour or animation.
- When the connection drops, confirm that old readings cannot be mistaken for live ones. Return to the device list and retry.

- On a fresh Mac, verify **Show Code** is the primary action. Pair from an iPhone and from a second Mac. Check **Scan Mac Code** on the phone and **Connect to another Mac** on the second Mac open the camera only on the viewer.
- Cancel a mismatched code and verify nothing is saved. Repeat with matching codes. Check keyboard and audio are off. Enable control, then change the source and verify the new source starts with control and audio off. Try **Use Once** and verify no saved grant appears.
- After both devices confirm, verify **Finish pairing** names the device only for pending local enrollment. Compare Home and the menu bar for a paused grant, Monitor only, a missing display and a fully approved desktop. With two devices, ensure a monitoring approval cannot supply desktop access to the other device.
- Choose **Run in Menu Bar**, then use **Open Desktop**. Check that reopening the dashboard preserves the session and your sleep preferences. Check **Advanced → Run diagnostics** on the phone. Repeat with large text and Reduce Motion.
- A Mac that only controls one other computer should offer **Connect** on Home. With several saved Macs it should offer a choice. Verify **Show Code** still lets that Mac become a host.

### Monitor and Activity

- Track one harmless command through running, waiting for input and completion. Check the first two lines on Mac and iPhone at each change. A critical health warning takes priority over a waiting task. A waiting task takes priority over an ordinary change to battery power.
- Swap two approved failing checks without changing the number of failures. Verify both changes in the live Activity list. Revoke one label and confirm it disappears. Reopen saved history and confirm no names are present.
- Open a check from Mac Activity and confirm the correct row is highlighted. Open a task or health event and confirm the task or alert details appear. On iPhone verify **Mac health** switches to **Health** and the tab preserves the same history.
- With two approved devices, pause one and confirm the overview gives a count. In **Advanced → Run diagnostics**, switch between devices and check Monitor and Desktop independently. Test with display sleep and screen lock separately.

## Screen off and lock

Use a test account and keep someone near the Mac. Save work before changing displays. Leave the system lock and sleep settings intact.

1. With a desktop-capable pair, choose **Devices → … → Replace Display with Phone Workspace…**. Finish the new binding over local Wi-Fi. Check that the phone gets a separate desktop and that the virtual display disappears after disconnect. If the physical display is asleep, check again when it wakes.
2. While it is unlocked, change or disconnect a different physical monitor. Confirm the phone still receives current frames on the same virtual display and that pointer mapping is correct. A mirrored, removed or invalid workspace must end sharing. Check display sleep and system sleep separately.
3. Turn off **Monitor this Mac** in **Devices → Manage → Health & power**. Save, lock the Mac and verify monitoring is denied. Unlock and turn it back on. Check that an older unlocked-only approval for a second device still stops at lock.
4. Open Monitor, then lock the Mac. Confirm that fresh timestamps continue with a lock indicator and no desktop, audio, files, power or control actions. Close and reopen Monitor while locked and verify a new biometric check. Request Desktop while locked and check that a foreground request starts a separate Monitor check. When a running desktop is interrupted and **Open Monitor** is offered, verify a new check is required.
5. Unlock the Mac locally. Monitor must stay read-only. **Open Desktop** should reappear after a fresh reading and require a new biometric check. Verify user switching and system sleep stop both paths, and that turning off live monitoring removes locked access.

## Check the home server in build 54

- **While sharing.** Watch a harmless app or task and share a clean display. Open Health, then Checks, then Sharing. Verify the timer continues and Stop Sharing stays visible. Click the traffic rates and check that Network opens. Click a task to see its report. Open Mac status as a separate window and close it. Verify that the viewer stays connected. Check that desktop covers and file transfers stay active through tab changes. Confirm Simple mode still opens details separately.
- **Motion.** With Reduce Motion on, check that the header and chart lines appear immediately. With motion enabled, switch between sections quickly, then wait for fresh data. The header should settle once, with no repeated reveal on each reading.
- **Small windows.** Shrink the sharing window and verify that **Stop Sharing** is reachable. Repeat in read-only Monitor and check that **End Monitoring** stays visible while the status card scrolls. Confirm that no desktop appears on the phone during Monitor.

- **First reading.** Use a fresh test pair in Home Server mode. Compare the codes and choose **Monitor only → Codes Match · Pair for Monitor** on the Mac. Tap **Pair Both Devices** on the phone. Verify biometric setup and a fresh reading with no screen picker, capture or input. Try cancelling at each step with a disposable pair. Confirm cancelled setups grant no access. Adding a desktop requires another local pairing.
- **An issue wins.** Choose **Health → Checks → Add Check**. Leave it running. Follow a separate harmless job that needs input. Confirm Home leads with the waiting job and opens that task. Enable Task history. Interrupt a watch by quitting, reopen and confirm that the outcome is unknown.
- **One shared check.** Use **Share Check…** on a check and assign a fictional label to one phone. Only that reader should see the label. Test another approved reader, remove the label and revoke the first reader. Verify count sharing remains independent.
- **History.** Turn on **Keep check-in history**. Watch a failure, recovery and second failure. Verify both failures appear as changes. Close Monitor and reopen. Check that no entries fill the gap. Turning history off should clear it. A reminder after an hour without readings is a prompt to check, never proof of an outage.
- **Closing.** With a test Mac plugged in and hosting active, close the window. Cancel should leave it open. Keeping it running should hide the window and maintain hosting. Stopping should release the request. Check power state locally. Keep the lid open throughout.

- **Separate access.** With an already paired and biometrically enrolled phone, allow live monitoring. Check Monitor from the phone without starting Control. With an unavailable saved display, Monitor should still show readings. Control should stay unavailable. Lock the Mac and confirm access pauses. Revoke monitoring and ensure a new Monitor request is declined.
- **Widget.** Enable Health Summary on iPhone, open Monitor and add Mac Health to your Home Screen. Check the Mac name and reading time, disconnect and confirm the time reflects the last check. Turn Health Summary off. After the widget refreshes it should show no readings. Optional check-in notifications are reminders.
- **Mobile route.** Run **Advanced → Run diagnostics** as described below. Record each actual route, outcome and elapsed time. Test fallback separately with both switches on. Check that an explicit opt-out survives an upgrade. Switch back to Wi-Fi and verify reconnection. End the connection and check it stays closed.
- **Mac.** Review power settings before changing them. Try a timer with the lid open and a short watched job. Confirm the temporary request ends when the job finishes. Check Health → Trends, then disable history to clear the samples. Test backup markers with a disposable file. Test restart only on a disposable local container.

## Install

- **This Mac** — Use [Horizon Development](README.md#install-or-update-a-locally-signed-mac-build) for Xcode and subscription tests. Install the customer version of Horizon only from the Mac App Store when available.
- **Personal iPhone or iPad** — If already installed, open Horizon. For a source build, sign in under Xcode → Settings → Apple Accounts and open Horizon.xcodeproj. Follow the [local signing instructions](README.md#iphone-and-ipad) to set your team and a unique bundle identifier outside the shared project. Verify them under Signing & Capabilities. Connect your unlocked device, trust the Mac, enable Developer Mode if prompted, select that device and choose Product → Run. Personal Team builds require periodic renewal. [Apple explains personal testing](https://developer.apple.com/help/account/basics/about-your-developer-account).
- **Ad Hoc testers** — Only a signed IPA covering your registered device can be used for this route. Install through Xcode or Apple Configurator. An unsigned archive or simulator ZIP will not install. See [Apple’s device distribution guide](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices).

## Check both modes

1. Launch a fresh Mac build without a phone. In **Home**, select a reading, the Network row and the alert badge in turn. Each should open the corresponding tab in **Health**. Return to Home between checks.
2. In Home, expand **Power & Startup**. Confirm the controls open in place, then collapse them and check that the status stays visible. Try **Power** and **More checks → Open at login** in **Advanced → Run diagnostics**. Both should open the same Home controls. Narrow the window until the sidebar becomes a menu. Check that each section is still reachable and the selected page remains visible when you widen it again.
3. Note your power settings. Choose **More → Desktop Only**. Check that pairing and screen sharing are available without navigating through server options. Quit and reopen. Use **Home Server** to return and confirm your settings stayed the same.
4. On iPhone choose **… → Desktop Only**. Confirm only this device changes. Use **Show Home Server** to return.
5. Check nearby discovery on a new pairing without changing any preferences. For an older hidden Mac, confirm that it stays hidden until **Resume Nearby Discovery** in Devices is selected.

## Pair on the same network for desktop use

1. Join the same Wi-Fi or Ethernet network. Check the Mac’s computer name and the phone’s name or model on their home screens. On the Mac, choose **Show Code**.
2. Tap **Scan Mac Code** on the second device. Keep the code private and hold steady until the scan finishes.
3. Compare all six digits. Cancel if they differ. On the Mac, choose **Screen**, **One window** or **Phone Workspace**. Review control and check sound under **More options** for a screen. Leave **Remember both devices** on to save the pairing. Click **Codes Match** and choose the intended screen or window. Cancelling the picker should return to the code without starting a share.
4. For a one-time connection the share starts automatically. When saving, the Mac should keep the screen private until you answer on the phone. Confirm the source type, permissions and Mac name. Tap **Pair Both Devices** to save, or **Use Once** for this session. Both paths should open exactly the selected source without going back to the Mac. Cancelling the request must end setup without streaming.
5. Leave the app open on the unlocked Mac. Choose **Open Desktop** on the phone or **Connect** on another Mac and verify with Face ID or Touch ID. A display saved for this viewer should open without a click on the Mac.

Use **Devices → Manage** before sharing or **Settings…** while sharing to change your viewer’s name and permissions. Screen recording permission is needed for automatic display restore. When granting control during a session, saved viewers can get permission for just this session or future connections. Revoking control clears the saved grant. The viewer microphone starts muted.

You can save several devices and share with one viewer at a time. Older pairings limited to one network retain that restriction. To replace an old pairing, remove an exposed invitation, recover from an interrupted save or approve connections across networks, forget the viewer on the Mac and forget the Mac on the viewer, then pair again.

### Check Max quality

Choose **Max** on the Mac with **More → Advanced → Screen sharing → Frame rate → Up to 60 fps** and **Video limits → Bitrate → Use preset**. Open **Connection → Advanced** and compare the encoder target, measured traffic, and delivered frame rate. A static page needs fewer bits than motion. Compare the video dimensions to the Mac display’s backing resolution. A compatible 3024 × 1964 Mac should settle at 3024 × 1964 on an unconstrained local connection. Compare to High Fidelity at 3840 × 2160. On the phone, try **Actual Pixels** from the viewer’s size menu, rotate, pan and check small text and pointer alignment. Reconnect to the same saved Mac and confirm Actual Pixels is restored. Switch to 1080p and back to Max while moving a window. Check playback, touch alignment and audio after every switch. A private route should never receive the 120 Mbps target.

Repeat the scrolling comparison at 30 fps. Switch between 30 and 60 fps and check that playback continues. Try Automatic on a fast local connection and wait for its upgrade. On a native 1080p display, verify Max stays at 1920 × 1080. Apply a lower bitrate limit and confirm the target respects it after the switch.

### Check Mac unlock from iPhone

Use a test account on an awake Mac, in person. Keep credentials out of logs and recordings.

For build 85, observe the Mac and phone separately. Record only the stage that appeared and whether the Mac reached the desktop. While the Mac is locked, a working Monitor reading alone does not establish that sign-in succeeded. If an attempt fails, unlock locally. Within ten minutes, open **Devices → Manage → Health & power** for that phone and check **Last request**. Check that another phone’s settings never show the same result. A missing acknowledgement must not save a password or open the desktop, even if a later check reports an unlocked Mac. Confirm that the app does not send the password again.

1. Check a new pairing and an existing pairing with biometric approval, a saved display or Phone Workspace, keyboard and mouse control, and live monitoring while locked. Lock the Mac and open **Monitor**. **Unlock Mac** should appear without a separate setting. Opening Monitor alone must leave the Mac locked.
2. Tap **Unlock Mac**. If no compatible prompt is available, confirm that the phone never asks for a password. Unlock at the Mac. The Mac’s **Devices → Manage → Health & power → Check lock screen compatibility** can check the field and default button without submitting anything.
3. On a compatible Mac, cancel verification and confirm the Mac stays locked. Unlock locally with the sheet open and check that it closes. Test a real unlock only with the test account. With **Unlock Only**, wait for a fresh unlocked reading before **Open Desktop** appears. For a combined request the desktop must still receive a separate valid proof.
   - Start with a sleeping display. Leave the form open for 15 seconds. Check that the prompt stays awake while supported. Cancel and verify the temporary display request ends.
   - When the Mac submits the request, verify that the sheet stays visible for the result. A fresh locked reading after 12 seconds should show **Mac is still locked**. Missing readings should never be reported as a rejected password.
   - After **Mac unlocked**, lock the Mac again before opening the desktop. Check that the old confirmation no longer enables the action.
4. Confirm that Horizon never retries a submission or accepts a second submission during the same lock. Remove keyboard and mouse access and confirm the action disappears. Repeat with a Monitor-only device, a snapshot, and a revoked device. Each must lack unlock access.

### Saved login on iPhone

- With a test account, check that saving starts off. Cancel Face ID and verify that neither a password nor an approval is retained.
- Opt in to **Save password on this device**. Verify an acknowledged unlock and a new unlocked reading. On the next lock, enter Monitor and choose **Open with Face ID**. The combined request can use one prompt after Monitor, and the Mac must verify both requests. Try **Other options → Unlock Only** and confirm that the desktop remains closed.
- Lose the reply, change the grant or background the prompt. Verify that the app neither saves a new password nor opens the desktop by itself. Check that removing the password in the Mac’s device menu leaves biometric monitoring intact.
- With a synthetic session, switch apps briefly, return, then repeat after five minutes. Test phone lock separately. No microphone input, held controls or expired session may resume automatically.

### Verify automatic connections

1. Leave **Remember both devices** on, verify **More options → Reuse this screen** is on, select a screen and confirm on the viewer. For an older saved pairing with an approved display, tap **Connect** on the same network and verify once.
2. Disconnect and reconnect from the phone without touching the Mac. Cancel the biometric prompt. Confirm no display opens. Connect again and authenticate.
3. Choose **… → Pause Connections** on the Mac for that viewer. Check that connections fail until you choose **Resume Connections**. Verify that reopening the app retains the same state. Try a second paired viewer separately.
4. In **Home → Power & startup**, turn on **Keep awake on power**. Confirm that the app reports an active request on external power. Unplug and verify release. Repeat after reconnecting power and after quitting. Lock or sleep the Mac and confirm the session stops. Unlock, reopen if needed and verify a new biometric check.
5. On a prepared Mac without a monitor, select **Phone workspace** during initial setup or **… → Replace Display with Phone Workspace…** for a saved viewer. Connect on the same Wi-Fi. Disconnect, detach the physical monitor and reconnect without using the Mac. Verify the virtual desktop is the only source. Reconnect once in portrait and once in landscape. Check the pointer reaches all four corners in both orientations. Check movement and dimming commands with control on and off. Confirm the workspace disappears on disconnect. Reconnect after 24 hours.
6. Repeat with **Use Once**, **One window** and a missing physical display. None should create a new automatic fallback to an unrelated screen. Forget the viewer and check that it can no longer connect.

### Check Mac Health

1. On the Mac, check that **Home** shows CPU, memory, free space and current traffic. Open **Health**. Repeat from **Mac health** in the menu bar. Wait for two samples. Cross-check CPU and memory trends against Activity Monitor. Compare network rates during a normal transfer. A short spike should not generate an alert. Unavailable hardware should never produce made-up readings.
2. With no display shared, open **Network → Show Addresses & Apps**. Allow two readings for process rates. Check that switching windows hides details and that returning requires another click. Avoid including addresses or app names in screenshots.
3. In **Alerts**, test a low traffic threshold using a local transfer for over a minute. Check the active issue, recent history and, if authorized, a single notification. End the transfer and verify recovery and cooldown. Return the threshold to Off. Never overheat a computer or deliberately fill the system disk to test a warning.
4. On a biometric iPhone desktop connection, open **… → Mac Health**. Check readings with monitoring approved and their absence after revocation. Check an unpaired one-time session cannot see a health summary.

### Check the menu bar power controls

Use a test account and keep the lid open. Note the original settings and restore them after testing.

1. Compare **Home → Power & startup** in the dashboard and **Power** in the menu. Toggle **Keep awake on power** in one and verify the other reflects it immediately. Check with the dashboard hidden, during a share and in Simple mode.
2. On a supported MacBook with the helper already approved, turn on the lid switch and cancel. It should remain off. Dismissing the menu before confirming must also leave it off. A Mac without a lid should omit the option.
3. With both switches enabled, turn off just the lid switch. Verify that the ordinary idle-sleep request stays on. Turn off the main switch and enable it again. Closed-lid mode must remain off.
4. Check that unplugging shows a pause. Close the dashboard with the main setting on, reopen the menu and verify the status is paused. Turn it off in the menu and reopen the dashboard. It should stay off.
5. If testing login registration, change **Open at login** and verify the dashboard, menu and Login Items agree. Check that the two sleep preferences stay unchanged.

### Check closed-lid hosting

Use a spare test MacBook with a local administrator available. Keep it on a hard surface with airflow. Make sure another app is not already preventing system sleep. Never leave the Mac in a bag during this test.

1. Confirm that idle sleep prevention alone does not register a power helper. Choose **Closed-lid hosting → Set Up…** and cancel. Verify the option stays off. Repeat, confirm setup and approve the helper in **General → Login Items & Extensions** if prompted. A setup failure should display the macOS error. After approval, return to **Home → Power & startup**, enable **Keep awake with lid closed** and confirm **Turn On**. Stop unless the status reads **Awake with lid open or closed**.
2. Save **Phone Workspace**, authenticate on the same Wi-Fi and disconnect. Hide the dashboard. With power connected, remove the monitor, close the lid and try Connect. Verify a second session after the display goes dark. If macOS locks, verify that the desktop stays private. Reopen the lid to unlock it.
3. With the lid open, test unplugging during and between sessions, then reconnect power. Verify the Mac resumes its normal sleep policy on battery. Repeat after turning the option off, quitting the app and force-quitting the app. A missed renewal should expire after 15 seconds plus the next watchdog check.
4. With normal sleep restored, test **Remove Power Helper**. Check that it stays unregistered on the next launch until explicitly requested. Verify **Open at login** separately. Sign in locally after reboot. Check the menu bar, biometric reconnect and a full day of idle operation.

**If sleep remains disabled**, keep the lid open and turn the option off. Leave the app installed and its background item approved while the helper retries. Check for another power utility or management policy. If Horizon was the only owner and automatic recovery failed, a Mac administrator can restore normal sleep with `sudo /usr/bin/pmset disablesleep 0`. This is a machine-wide change. Never run it to override a setting managed by another application or your administrator.

### If the network changes

Leave the app open on both devices. After a drop, Horizon tries to reconnect for up to two minutes for eligible pairs. Keep Wi-Fi on if the devices are near each other. For an older pairing limited to the same local network, the retry window is 45 seconds. To use that device away from home, pair it again locally with **Remember both devices**, then remember the display.

### Switching apps during a session

On a supported iPhone or iPad, switch to another app while a live display is visible. The desktop should continue in a floating window. You can also tap the Picture in Picture icon in the top bar. **… → Automatic PiP** controls automatic presentation. iOS may prevent it. The desktop can be visible above other apps, so turn this option off if that’s a privacy concern. Keyboard, pointer and talkback stop when leaving the app. Audio you chose to hear can keep playing. Return to Horizon to regain control.

Keep the desktop floating for at least 20 seconds. Check that motion continues and the same session timer runs on the Mac. Return to Horizon, then switch apps a second time without reconnecting. Repeat with the PiP button while Horizon is in front. After each return, check zoom and input. You should see the same desktop without a new scan or unlock. Then close the floating video while away. If iOS closes or declines Picture in Picture, Horizon can suspend the transport. It does not ask the Mac to forget a trusted device. The Mac must still be awake, authorized and reachable. For a reliable stop, use **Stop Sharing** on the Mac.

### Keyboard and mouse

Opening **Settings…** during sharing pauses control. Enable **Keyboard & mouse**, then choose **Save & Enable Control** to activate it on the current display. Cancel restores only a previously active grant when the same display and permission are still available. A saved control preference needs macOS Accessibility. Screen Recording is separate and lets Horizon restore the approved display. Switching displays suspends control until approved again.

### Check Mac Actions and file transfers

1. With control approved, tap **… → Mac Actions**. Check battery or plug status. In **Apps**, open TextEdit. Use **Menu** to find an enabled shortcut, then switch the foreground Mac app before selecting it. Horizon should require a refresh. Try **Windows** with two disposable windows and bring one to the shared display.
2. In **Keys**, save a short sequence such as Select All followed by Copy. Run it in a disposable document. Verify local persistence for this Mac only. With **… → Show keyboard in text fields** enabled, tap a regular text field, then a secure field. The latter should never trigger an automatic keyboard request.
3. Use **… → Transfer a File** on iPhone and **Transfer File…** on Mac. Send a disposable file each way. Decline one offer. Accept a second and save it using the system picker. Check its contents. Revoke control during another transfer and check it stops. Try a file larger than 32 MiB, then check the same tools are unavailable in view-only and private-window sessions.

### Read the connection panel

Look for the paired device’s name or model. A local nickname takes precedence. **Advanced** shows the device fingerprint and delivery measurements. Mbps is current outbound data use, including audio and control messages. RTT is the smoothed TCP round trip on the video connection when available. The frame acknowledgement includes decoding and the reply, without measuring screen presentation. Click the information button next to **Encrypted session** for an explanation of TLS 1.3 and X-Wing.

### If the Mac shows a code but the phone is waiting

Tap **Scan Mac Code** or **Add Mac** on the iPhone. Keep the Mac code visible and hold the camera steady for both frames. Compare the six digits on the two devices. Choose **Remember both devices** and review permissions on the Mac. Confirm **Update Pairing** on the phone if it already knows this Mac. **Use Once** keeps the old record. If Horizon detects a different Mac identity, check the Mac in person before deciding whether to forget your old pairing.

### Check a saved device

- Check **Seen nearby** for an active grant. Pause connections and confirm the nearby hint expires. It never grants access by itself.
- From a saved viewer’s **…** menu on Mac, choose **Choose What to Share…**. Test Private window using disposable content. Overlap another window, display a notification, minimize, close and quit the selected app. Verify that unrelated content, sound, input and automatic fallback never appear. Repeat in PiP.
- In the experimental Mac build, check Phone workspace in portrait with an unrelated physical screen. Move a non-sensitive window there. Check that only approved control is restored. Revoke it and verify that it stays off next time. Confirm screen removal on disconnect. Review any windows moved back to physical displays.
- Check the shortcut editor, a short dictated draft, Send Text and explicit Copy on This Device. Verify revoking control clears the pending transfer.
- Try Simple mode and the narrow Mac dashboard, the menu bar, large text and reduced motion. Practice a drag on the phone and verify that the Mac pointer stays still. Check that Stop Sharing and control revocation work from the Mac.

## If you cannot connect

- **No QR on Mac** — Bring Horizon to the front. The code is hidden while inactive and expires after two minutes. Check for a Keychain prompt. If a viewer is already saved, use Connect on that viewer.
- **Camera unavailable** — Tap **Advanced → Pair Manually** on the viewer and enter the Mac fingerprint and 48-character phrase under **Show Code → Advanced** on the Mac.

### Check a home server

1. Choose **Health → Checks → Add Check** and select an open app. Click **Add Check** and verify it appears once. Check the same row is marked Added when you return. Pick a second app and cancel. Also try **Browse Apps…** with a closed app and verify it stays closed. Reopen Horizon. Confirm it checks again before showing anything as available.
2. Close that app. After two misses, expect one warning in Home, Health → Checks, Advanced → Run diagnostics and the menu bar. Reopen the app and check **… → Recent Changes**. Enable alerts to test a local notification in both directions.
3. If you already run a test service on this Mac, try its local TCP port. Stop and restart your test service to verify the transitions. For a spare mounted drive, eject it safely in Finder and reconnect it. Skip hardware steps when unavailable.
4. Approve status on one phone, with count sharing off. Monitor should omit the checks. Turn on count sharing, monitor again, then revoke it and monitor again. Confirm only aggregate app and service counts appear while enabled. Verify each new Monitor session requires a new biometric check and stays read-only. The Mac can report a missing drive even if every app and service is available.
5. Remove the last entry. Confirm monitoring stops and no app is closed or drive ejected. A new check should start with alerts and count sharing off.

### Check monitoring on a desktop pairing

1. In Home Server mode, pair locally, remember the Mac, save an approved screen and finish biometric setup. Turn keyboard control off. Open **Advanced → Run diagnostics** on the Mac and verify that any missing permissions lead to the right settings.
2. Check **Devices → Manage → Health & power** for a fresh biometric pair. Turn off **Monitor this Mac**, cancel and confirm it stays on. Tap **Monitor** on the phone. Verify no desktop opens, including on cancel, failure or timeout. Expect an updated time about every three seconds with no screen, audio, controls or file access. Leave Monitor open for two minutes and verify it still updates. Check the Mac menu says read-only. Use **End Monitoring** there and confirm readings disappear on the phone.
3. On the Mac under **Health → Checks → One-time checks → Track a task… → Watch an App Once…**, watch a harmless app, then quit that app. Look for app closure only. Clear the result. Choose **Track a Command → Copy Command Prefix**. Paste it in a Mac Terminal, append `/bin/sleep 35` and press Return. Turn on **Include task state in approved status checks**. Check from the phone while it runs and again after it ends. Look for a change from running to finished with no output, name or command.
4. Test a fresh prefix with `/usr/bin/false` to verify failure and optional Mac notification. Verify the old prefix is unusable. Stopping monitoring should leave a running job alone. A lost heartbeat for more than 20 seconds should show unknown.
5. Check the Live label, background the phone and return. Monitor must have closed. Open it again, then choose **Open Desktop**. Cancel the new biometric prompt and confirm no desktop opens. Repeat with approval and check saved keyboard and mouse permissions. Verify lock, sleep and device removal stop access. Upgrade an old one-time grant separately and confirm Snapshot closes within a minute unless live access is explicitly enabled.
6. Open Health on the Mac for one, three and six minute network charts. Try VoiceOver and large text. Clear history while an issue is active. Verify the warning survives and its recovery is recorded. Under **Mac Actions**, pin an app and a menu shortcut. Change the frontmost app and confirm the old shortcut cannot perform an unrelated action.

### Test fallback separately

Start with fallback off and verify a local session. Enable **More → Advanced → Encrypted Fallback** on both devices. On a network where a direct route fails, open **Monitor**. Wait for the fallback indicator, approve with biometrics and check that the Mac stays private. End Monitor. Tap **Open Desktop** and expect a new approval for the desktop. A direct session without the indicator means direct traffic succeeded. Disabling fallback on either end should prevent new relayed sessions.

Keep an operator at the Mac for any real power test. Confirm the buttons are absent from Monitor and disabled by default for new pairings. Use a temporary workspace with no unsaved work. Cancel the prompt and verify there was no effect. A real lock, sleep or restart can end access until local login.

### Check a cellular connection

1. Update both apps. Check the saved phone shows **Listening for connections**. Keep the app open on the awake, unlocked Mac. On a supported iPhone, choose **… → Advanced → Run diagnostics**. Turn off Wi-Fi, then tap **Test Monitor**. Require a new biometric check and reading. Record the displayed route and time. A previous reading or a discovery reply is insufficient. Restore Wi-Fi after the test.
2. Away from the Mac, tap **Open Desktop** on mobile data. Expect the same progress screen you see at home. No network choice or address entry should appear.
3. Unlock and confirm that the desktop appears. Test a click in a disposable document if control is allowed. End the session explicitly.
4. Try **Monitor** while the Mac is available. Change networks during the initial search. A fresh search should still open only Monitor, within the original deadline. Denying approval or ending Monitor should stop the attempt.
5. If you see **Your Mac answered**, let the automatic retry finish. A matching response means the devices found each other. It does not guarantee that both networks allow a direct session.

Under **Advanced → Run diagnostics**, the direct route check retries once on a temporary network or path failure. Both attempts must stay on cellular for the direct probes, with no screen sharing or biometric request. Monitor should distinguish a Mac that answered during setup from one that never answered.

If the Mac answered but no direct reply arrived, try **Open Desktop** on another network, such as Wi-Fi away from home. Keep the saved pairing. Setup can succeed even if direct traffic gets through in only one direction or fails entirely. A verification failure means the app rejected a reply. The screen stays private. If the Mac never answered, check that the Mac lists the phone as ready and the saved display is available.

While the viewer is checking the direct connection, move between Wi-Fi and mobile data. The app should replace the pending request on the new network within the original search window. When a second attempt fails, the viewer should still show that it found the Mac. A successful connection still requires verification and unlocking.

Only record the last step, the time to first frame and whether input worked. Keep codes, addresses and screenshots private. Repeat after changing networks, after 24 hours, and after locking and unlocking the Mac.

### Other connection issues

- **Waiting for your Mac** — During first pairing, verify both devices are on the same trusted Wi-Fi or Ethernet network. For a saved phone, check that the Mac is awake, unlocked and showing Listening for connections. USB is for installation. Guest Wi-Fi can isolate devices. Check Local Network access for Horizon on each device. If the code expires while Wi-Fi is reconnecting, scan again.
- **Discovery unavailable** — Use **Show Code → Advanced** on the Mac and **Advanced → Pair Manually** on the viewer. Open **Advanced** on the viewer. On the Mac, enter the viewer address, current port and, for first pairing, its fingerprint. Click **Use Address**. The viewer port changes each session. First pairing requires both devices to be on the same local network. Do not open any router port.
- **Numbers differ or request times out** — Cancel on both devices and start fresh. Never approve a session you did not initiate.

## Use the whole phone screen

- **Fill** uses the whole screen without stretching the image. Some of the desktop will be outside the screen. Rotate to landscape for a wider view, tap **Fit** to see everything or pinch to zoom. iPad starts in Fit.
- In view-only mode drag to look around. With control on, slide one finger like a trackpad. The view follows the pointer. Tap the hand to pan without clicking, then tap it again to resume control. **… → Direct Touch** lets you tap the exact location instead.
- Tap the keyboard icon to type. The strip above the keyboard has modifiers and arrow keys. Use the keyboard down button to finish.
- Tap the down arrow to hide the toolbar. Drag the floating sliders toward any corner or tap them to restore the controls. **… → Gesture Guide** explains the gestures. Choose **… → Disconnect** to end the session.
- In **More → Help & About → Technical details → Debugging → Try Local Demo**, use the diagonal arrows to enter or leave full screen.

## Set up keyboard and mouse on Mac

Click **Enable Control…** on the home window if you see a warning or turn on **Keyboard and mouse** under Viewer access after choosing a display. If permission is missing, click **Request Access…** and review the macOS prompt. Grant only if you want this app to control your Mac.

In **System Settings → Privacy & Security → Accessibility**, turn on Horizon. If you cannot find the app, click **Show in Finder** in the setup panel and add the selected copy using **+**. The panel shows its exact path. macOS may require local authentication. Do not share your credentials. Return to Horizon and check for the green confirmation. If macOS requires a relaunch, stop sharing and reopen the same signed app.

First use stays view-only until you explicitly allow control. Neither Input Monitoring nor a firewall exception is part of this setup. See [Apple’s Accessibility guide](https://support.apple.com/guide/mac-help/mh43185/mac).

## Test a clean display only

On the host, optionally select **Share Mac audio** when comparing codes or enable **Mac audio** during sharing. Choose one non-sensitive display in the system picker. View-only is the default. Audio can include other apps. The viewer can select **Hear Mac** and use headphones.

For a trusted tester only, enable Horizon in macOS Privacy & Security → Accessibility if needed. Choose **Keyboard and mouse → Allow This Session Only**. A controller can operate your account and change files. Choosing a display limits what is captured but does not confine keyboard commands to that display. Test in a disposable document. Turn **Keyboard and mouse** off or choose **Revoke Control** from the Mac menu bar before switching tasks.

For voice, turn on **Viewer microphone**. Choose **Horizon Microphone** in the receiving Mac app while the route is active. This input is visible to other local apps. No driver installation is needed. On the viewer, grant microphone access if desired and hold the microphone button to talk. Release to mute. Reconnecting never starts the viewer microphone. Disable the Mac switch to remove the input. If a receiving app loses the selection, select it again. Review how the receiving app handles microphone data.

**Stop Sharing** ends the session. To pause future connections, choose **… → Pause Connections** on the Mac. Forget the viewer to revoke its approval.

If a connection fails, check both versions, the address, Local Network permission, and whether guest Wi-Fi isolates devices. Reopen the pairing sheets for fresh codes. Report only device model, OS, step, expected behavior and observed behavior. Leave out QR codes, pairing phrases, device identifiers, desktop images, typed text and recordings.

### Check push-to-talk after updating

Use a private test session with the Mac input meter visible and any recording apps closed. After enabling **Viewer microphone** on the Mac, allow the iPhone microphone when prompted. Hold the mic button, speak briefly and release. Check that the meter responds only during the hold and the session stays connected. Repeat quickly, then repeat while listening to Mac audio. Switch to another app during a hold. Return and verify the mic stays muted. Repeat after revoking and restoring the Mac permission. Check built-in audio and a headset separately.
