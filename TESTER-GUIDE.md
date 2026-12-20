# Your first Horizon connection

Start with a Mac and a second device on the same trusted home network. Keep private material out of this test. Use Horizon 0.10.5 on both devices. **Show Code** makes the Mac the host. **Scan Mac Code** is for the device you hold.

## Install

- **This Mac** — Open the freshly built Horizon.app. If you have Xcode and the source kit, run `Tools/mac.sh` followed by `open .build/Horizon.app` in the extracted Horizon directory. Keep Gatekeeper enabled. The local Mac ZIP has no Developer ID signature or notarization.
- **Personal iPhone or iPad** — If already installed, open Horizon. For a source build, sign in under Xcode → Settings → Apple Accounts and open Horizon.xcodeproj. Follow the [local signing instructions](README.md#iphone-and-ipad) to set your team and a unique bundle identifier outside the shared project. Verify them under Signing & Capabilities. Connect your unlocked device, trust the Mac, enable Developer Mode if prompted, select that device and choose Product → Run. Personal Team builds require periodic renewal. [Apple explains personal testing](https://developer.apple.com/help/account/basics/about-your-developer-account).
- **Ad Hoc testers** — Only a signed IPA covering your registered device can be used for this route. Install through Xcode or Apple Configurator. An unsigned archive or simulator ZIP will not install. See [Apple’s device distribution guide](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices).

## Pair on the same network

1. Connect both devices to the same trusted private IPv4 subnet. Choose **1080p** on the Mac for lower bandwidth, or **4K** for high-resolution displays. Click **Show Code**.
2. Choose **Scan Mac Code** on your iPhone, iPad or second Mac. Hold steady while the camera reads two parts. Keep the code private. It changes every 30 seconds. A short overlap allows a scan that has just finished to reach the Mac.
3. Compare all six digits on both devices. Cancel if they differ. Leave **Remember both devices** off for a one-time session. To pair, turn it on and choose whether to resume the selected display, allow keyboard and mouse, share Mac audio or allow access from other networks. Control can affect your entire account.
4. Confirm on the Mac. If requested, choose **Pair Both Devices** on the viewer, or **Use Once** to skip saving. The Mac still chooses the first display with the system picker. A viewer that declines saving can use the current session with the permissions you granted for it.
5. For later connections, choose **Start Sharing** on the Mac and **Connect** on the viewer. A saved connection should open a single progress screen. If the Mac asks to compare numbers, tap **Compare Codes** on the viewer once it appears. Cancel if the numbers differ. A passphrase prompt still appears for standby. If macOS cannot restore the exact saved display, the picker opens. Use **Change Display…** to switch. Control stops when the picker opens. The original display stays visible until the switch.

Use **Manage Access** before sharing or **Settings…** while sharing to change your viewer’s name and permissions. Screen recording permission is needed for automatic display restore. When granting control during a session, saved viewers can get permission for just this session or future connections. Revoking control clears the saved grant. The viewer microphone starts muted.

Horizon stores one peer per role. Existing pairings stay local unless remote access was agreed during setup. To replace an old pairing, remove an exposed invitation, recover from an interrupted save or add remote access, forget the viewer on the Mac and forget the Mac on the viewer, then pair again.

### Move between networks

During first pairing on the same network, allow remote access on other networks and confirm on the viewer. Pairs that already approved this setting in 0.8 can continue using it. The two devices show a matching **Horizon address**. It identifies this pair inside the app and stays the same as IPs change. It does not provide an internet route.

- **Nearby** — Keep Wi-Fi on, even if the phone uses mobile data. Choose **Start Sharing** on the Mac and **Connect** on the viewer. If both devices support Apple peer-to-peer Wi-Fi, Horizon can discover the viewer without a shared router. Keep both apps open. No VPN, account, directory or relay is needed.
- **Far apart** — Both devices need a reachable private IPv4 route. On the viewer, choose **Connect by IP** and select the address the Mac can reach. On the Mac, choose **Start Sharing → Connect by address**. Enter that address and port 49183. Avoid a VPN that uses third-party infrastructure if you require a completely local service. Keep router ports closed.
- **Switching** — Quick connect can retry for up to two minutes with remote access, or 45 seconds for a local-only pair. While Picture in Picture is playing, the existing connection stays open. If the stream stops, return promptly so Horizon can check the pairing and re-establish both channels. A previously verified private route is eligible only if the viewer still has that address. If macOS asks you to choose a display, approve it locally to resume sharing. Selecting **Disconnect** or **Stop Sharing** ends the session.
- **No route** — A cellular connection alone cannot locate a distant Mac behind a private router. Horizon gives up after the retry period. Bring the devices closer or restore a reachable private route before connecting again.

### Remote standby

Standby is optional and off by default. It works with the saved device only. It does not let a phone reach the Mac over the public internet. If you have just home Wi-Fi and mobile data, plan for nearby use only.

1. Pair on the same private network. Enable **Remember both devices** and automatic sharing of the chosen display. **Allow remote access on other networks** is optional for devices on the same network. Confirm on the viewer. Review **Manage Access** before arming standby. Turn off control or Mac audio there if you don’t want them shared. Automatic restore needs Screen Recording permission. Keyboard and mouse also need Accessibility.
2. On the Mac, open **Remote Standby…**. Select **While Horizon is open** for access after 24 hours or longer. Keep the Horizon window open or minimized. Sleep and lock pause standby and end any live session. After you wake and unlock the Mac, look for **Ready to connect** and start a fresh connection from your phone. Horizon never wakes your Mac. For a shorter window, choose 1, 4, 8 or 24 hours, 3 days or 7 days. Sleep and lock end timed standby.
3. Set a unique Horizon passphrase of at least 15 characters with at least 6 different characters. The maximum is 256 UTF-8 bytes. Use a phrase you have never used for your Mac login. Enter it twice and choose **Start Standby**. If the fields are invalid, the message above the button explains what to change. Do not send the passphrase to another person.
4. Join the same Wi-Fi and tap **Connect** on the paired viewer. If you enabled access on other networks, nearby Wi-Fi can also work without joining the same network. Enter the standby passphrase when Horizon asks. The Mac checks it before opening the video channel. No second click on the Mac is required. A fresh connection after interruption can ask again.
5. For a distant viewer you already have a private route to, complete **Connect by IP** once with the Mac user present, as described above. Then enable the verified route in the standby sheet. Use **Connect by IP** on the viewer with that same private address. The Mac checks that address about every 20 seconds. A changed address, a sleeping Mac or an unavailable route can prevent a connection.
6. **End Standby**, stopping sharing, quitting Horizon, a timer expiring or three failed passphrase checks end authorization. Arm standby again after reopening Horizon. Your saved pairing remains. An intentional stop on the Mac takes effect locally. If connectivity has already failed, Disconnect on the phone may never reach the Mac. Check the Mac or use **End Standby** there.

### Auto standby after a drop

**While Horizon is open** includes automatic standby. For timed standby, turn on **Auto standby** if you want to reconnect after a drop. During normal sharing, you can instead choose **Auto Standby…** below Connection. Use the saved display. If none is saved, choose **Save a Display for Standby…**, enable sharing this whole screen by default and save. The Mac pauses viewer input during setup. Choose the availability and enter a unique master passphrase twice. A fixed duration also limits the active session.

While **Auto standby on** is visible, you can choose **… → Disconnect & Keep Standby** on your iPhone. Check that the Mac returns to **Ready to connect** or shows the time remaining for a timed session. For a full stop, choose **Disconnect & End Standby**. If the Mac is on the home screen and says standby is off, choose **Start Sharing** or set up **Remote Standby…** again. A saved pairing by itself cannot start sharing. A nearby saved-device search waits up to 20 seconds for the Mac to respond. **Connect by IP** waits up to 35 seconds.

If transport drops, the Mac closes the stream and waits for the same paired device. Reopen Horizon on the phone. If the brief automatic retry has finished, tap **Connect** again. Enter the master passphrase on the phone each time. Previously saved keyboard and audio choices still apply. Push-to-talk starts off. Changing the approved display, losing permissions or changing an explicitly selected route can end standby. Keep the Mac secure and within reach.

A fixed timer starts when you enable standby. Reconnecting never extends a timer or resets the three failed attempts. The master passphrase is specific to this standby period. Horizon keeps a verifier in memory only. Stop Sharing on the Mac to end both the session and standby. Turning off auto standby in a normal session leaves that session running and prevents automatic recovery on its next drop.

### Switching apps during a session

On a supported iPhone or iPad, switch to another app while a live display is visible. The desktop should continue in a floating window. You can also tap the Picture in Picture icon in the top bar. **… → Automatic PiP** controls automatic presentation. iOS may prevent it. The desktop can be visible above other apps, so turn this option off if that’s a privacy concern. Keyboard, pointer and talkback stop when leaving the app. Audio you chose to hear can keep playing. Return to Horizon to regain control.

Keep the desktop floating for at least 20 seconds. Check that motion continues and the same session timer runs on the Mac. Return to Horizon, then switch apps a second time without reconnecting. Repeat with the PiP button while Horizon is in front. After each return, check zoom and input. You should see the same desktop without a new scan or passphrase. Then close the floating video while away. If iOS closes or declines Picture in Picture, Horizon can suspend the transport. It does not ask the Mac to end standby. The Mac must still be awake, authorized and reachable. For a reliable stop, use **Stop Sharing** on the Mac.

### Keyboard and mouse

Opening **Settings…** during sharing pauses control. Enable **Allow keyboard and mouse now and on future connections**, then choose **Save & Enable Control** to activate it on the current display. Cancel restores only a previously active grant when the same display and permission are still available. A saved control preference needs macOS Accessibility. Screen Recording is separate and lets Horizon restore the approved display. Switching displays suspends control until approved again.

### Read the connection panel

The label is the viewer device type or your local nickname. **Details** shows the full device fingerprint. Mbps is current outbound data use, including audio and control messages. RTT is the smoothed TCP round trip on the video connection when available. The frame acknowledgement includes decoding and the reply, without measuring screen presentation. Click the information button next to **Encrypted session** for an explanation of TLS 1.3 and X-Wing.

### If the Mac shows a code but the phone is waiting

Tap **Scan Mac Code** on the iPhone, even if the Mac used to be paired. Keep the Mac code visible and hold the camera steady for both frames. Compare the six digits on the two devices. Choose **Remember both devices** and review permissions on the Mac. Confirm **Update Pairing** on the phone if it already knows this Mac. **Use Once** keeps the old record. If Horizon detects a different Mac identity, check the Mac in person before deciding whether to forget your old pairing.

### If you cannot connect

- **No QR on Mac** — Bring Horizon to the front. The code is hidden while inactive and expires after two minutes. Check for a Keychain prompt. If a viewer is already saved, use Connect on that viewer.
- **Camera unavailable** — Tap **Pair Manually** on the viewer and enter the Mac fingerprint and 48-character phrase under **Show Code → Pair manually instead** on the Mac.
- **Waiting for your Mac** — Verify both devices are on the same private Wi-Fi or Ethernet subnet. USB is for installation. Guest Wi-Fi can isolate devices. Check Local Network access for Horizon on each device. If the code expires while Wi-Fi is reconnecting, scan again.
- **Discovery unavailable** — Use **Pair manually instead** on the Mac and **Pair Manually** on the viewer. Open **Connection Details** on the viewer. On the Mac, enter the viewer address, current port and, for first pairing, its fingerprint. Click **Use Address**. The viewer port changes each session. This still requires a direct route. A different subnet requires a previously saved pair. Do not open any router port.
- **Numbers differ or request times out** — Cancel on both devices and start fresh. Never approve a session you did not initiate.

## Use the whole phone screen

- **Fill** uses the whole screen without stretching the image. Some of the desktop will be outside the screen. Rotate to landscape for a wider view, tap **Fit** to see everything or pinch to zoom. iPad starts in Fit.
- In view-only mode drag to look around. With control on, slide one finger like a trackpad. The view follows the pointer. Tap the hand to pan without clicking, then tap it again to resume control. **… → Direct Touch** lets you tap the exact location instead.
- Tap the keyboard icon to type. The strip above the keyboard has modifiers and arrow keys. Use the keyboard down button to finish.
- Tap the down arrow to hide the toolbar. Drag the floating sliders toward any corner or tap them to restore the controls. **… → Gesture Guide** explains the gestures. Choose **… → Disconnect** to end the session.
- In **… → Debugging → Try Local Demo**, use the diagonal arrows to enter or leave full screen.

## Set up keyboard and mouse on Mac

Click **Review Access…** on the home window if you see a warning or turn on **Keyboard and mouse** under Viewer access after choosing a display. If permission is missing, click **Request Access…** and review the macOS prompt. Grant only if you want this app to control your Mac.

In **System Settings → Privacy & Security → Accessibility**, turn on Horizon. If you cannot find the app, click **Show in Finder** in the setup panel and add the selected copy using **+**. The panel shows its exact path. macOS may require local authentication. Do not share your credentials. Return to Horizon and check for the green confirmation. If macOS requires a relaunch, stop sharing and reopen the same signed app.

First use stays view-only until you explicitly allow control. Neither Input Monitoring nor a firewall exception is part of this setup. See [Apple’s Accessibility guide](https://support.apple.com/guide/mac-help/mh43185/mac).

## Test a clean display only

On the host, optionally select **Share Mac audio** when comparing codes or enable **Mac audio** during sharing. Choose one non-sensitive display in the system picker. View-only is the default. Audio can include other apps. The viewer can select **Hear Mac** and use headphones.

For a trusted tester only, enable Horizon in macOS Privacy & Security → Accessibility if needed. Choose **Keyboard and mouse → Allow This Session Only**. A controller can operate your account and change files. Choosing a display limits what is captured but does not confine keyboard commands to that display. Test in a disposable document. Turn **Keyboard and mouse** off or choose **Revoke Control** from the Mac menu bar before switching tasks.

For voice, turn on **Viewer microphone**. Choose **Horizon Microphone** in the receiving Mac app while the route is active. This input is visible to other local apps. No driver installation is needed. On the viewer, grant microphone access if desired and hold the microphone button to talk. Release to mute. Reconnecting never starts the viewer microphone. Disable the Mac switch to remove the input. If a receiving app loses the selection, select it again. Review how the receiving app handles microphone data.

**Stop Sharing** on the Mac window or menu bar ends the session. Stop before locking or leaving the Mac. To remove saved trust, use **Manage Access… → Forget Viewer…** on the host and **… → Forget Mac…** on the viewer. Forget both sides before replacing one device or after exposing a code.

If a connection fails, check both versions, the address, Local Network permission, and whether guest Wi-Fi isolates devices. Reopen the pairing sheets for fresh codes. Report only device model, OS, step, expected behavior and observed behavior. Leave out QR codes, pairing phrases, device identifiers, desktop images, typed text and recordings.
