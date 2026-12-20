<img src="Artwork/Horizon.iconset/icon_128x128@2x.png" width="88" alt="Horizon app icon">

# Horizon

Horizon lets you view and control a Mac from an iPhone, iPad or another Mac. The devices pair in person on a local network. Screen video, audio and input travel directly between them. Horizon runs without an account, hosted directory or streaming relay.

**0.10.5 · Experimental build for personal testing.** Start with a non-sensitive display. The protocol and permission controls are still awaiting independent review. Read the [privacy boundaries](SECURITY.md) and [release checklist](RELEASE-REVIEW.md) before using it with sensitive data.

[Build](#build-from-source) · [Pair](#first-connection) · [Reconnect](#connect-again) · [Troubleshoot](TESTER-GUIDE.md#if-you-cannot-connect) · [Contribute](CONTRIBUTING.md)

## What you can do

- Stream a selected display at 1080p or 4K. Check the connection type, throughput and round-trip time on the Mac.
- Use the phone as a trackpad, switch to direct touch, type with the keyboard, zoom and pan, or watch in Picture in Picture.
- Grant keyboard and mouse access separately from viewing. Share Mac audio or use push-to-talk through the bundled Horizon Microphone helper.
- Remember a trusted viewer and a specific display. Let the viewer request a session later with a master passphrase while the Mac is awake and unlocked.

## Build from source

The targets require macOS 26 or later and iOS or iPadOS 26 or later. Use full Xcode with Swift 6.2 or newer and Python 3. The project uses Apple frameworks and has no external Swift package dependencies.

```sh
git clone https://github.com/PrawiraGenestonlia/Horizon.git
cd Horizon
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Tools/mac.sh
open .build/Horizon.app
```

The Mac script builds the app and microphone helper with a local signature. To look around before pairing, open **… → Debugging → Try Local Demo**. The demo generates its own video.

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

1. Put both devices on the same trusted Wi-Fi or Ethernet subnet. Allow Local Network access when prompted.
2. **On the Mac you want to share**, select your video quality, then choose **Show Code**.
3. **On the viewing device**, choose **Scan Mac Code**. Hold steady until Horizon reads both parts of the changing code. Use **Pair Manually** if a camera is unavailable.
4. Compare all six digits in person. Cancel if they differ. For a trusted device, select **Remember both devices** on the Mac and confirm the save on the viewer.
5. Choose a display on the Mac. Begin in view-only mode. Grant Accessibility only if you want the viewer to control the Mac. A keyboard command can affect apps outside the shared display.

On iPhone, tap **Fit** to see the entire desktop or **Fill** to use the screen. Pinch to zoom and use the hand tool to pan without clicking. On supported devices, switch apps for view-only Picture in Picture. Return to Horizon to resume control.

## Connect again

| What you want | On the Mac | On the viewer |
| --- | --- | --- |
| Start a saved session together | Choose **Start Sharing** | Tap **Connect** |
| Connect later without a click on the Mac | Choose **Remote Standby… → While Horizon is open**, set a master passphrase and start standby | Tap **Connect** and enter the passphrase |
| Keep access available after leaving | Leave Horizon open or minimized | Choose **… → Disconnect & Keep Standby** |
| End access | Choose **Stop Sharing** or **End Standby** | Choose **Disconnect & End Standby** when available |

Standing permission is optional. A saved pairing alone does not start sharing. Standby needs a saved display and Screen Recording permission. **While Horizon is open** has no 24-hour cutoff. Sleep and lock stop the stream. After wake and unlock, a fresh connection requires a new passphrase check. Quitting the app or three failed attempts ends standby. Timed standby also ends on sleep or lock.

### Where it works

**Same network** is the simplest route. **Nearby** devices that opted in to other networks can also try Apple peer-to-peer Wi-Fi. Keep Wi-Fi turned on. **Away from home**, both devices need a reachable private route. A Horizon address identifies the pair but cannot create a route through a home router. A phone on mobile data alone usually cannot reach a distant home Mac.

The Mac initiates the connections to the viewer. Horizon leaves the firewall, router and Mac sleep settings alone. See the [full setup and troubleshooting guide](TESTER-GUIDE.md) for manual pairing, private IP connections, permissions, audio and gestures.

## Returning to development

Start with `git status`, run `swift test -c release`, then run `swift run -c release HorizonBench --smoke`. The [release checklist](RELEASE-REVIEW.md) records what still needs physical testing. The next useful check is to arm standby, leave it overnight, reconnect and verify that the same display and access choices return only after authentication.

| Area | Start here |
| --- | --- |
| Mac and mobile navigation | [Horizon.swift](Sources/App/Horizon.swift), [StartScreen.swift](Sources/App/StartScreen.swift), [Connected.swift](Sources/App/Connected.swift) |
| Pairing, discovery and trust | [Pairing.swift](Sources/App/Pairing.swift), [LocalNetwork.swift](Sources/Core/LocalNetwork.swift), [Pair.swift](Sources/Core/Pair.swift) |
| Session, transport and standby | [PrivateSession.swift](Sources/Core/PrivateSession.swift), [Standby.swift](Sources/Core/Standby.swift), [ConnectionFlow.swift](Sources/Core/ConnectionFlow.swift) |
| Display capture, video and PiP | [Display.swift](Sources/Core/Display.swift), [Codec.swift](Sources/Core/Codec.swift), [DesktopPicture.swift](Sources/App/DesktopPicture.swift) |
| Tests and build scripts | [CoreTests.swift](Tests/CoreTests.swift), [Tools](Tools), [contributor guide](CONTRIBUTING.md) |

For a bug report, share versions, steps and the observed result. Keep codes, addresses, device identifiers and desktop content private. See [security reporting](SECURITY.md#reporting-a-security-issue) for sensitive findings.
