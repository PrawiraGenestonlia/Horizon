# Contributing to Horizon

Horizon turns a Mac into a personal home server. It connects paired devices directly first. Encrypted Fallback requires approval on both devices. Changes to discovery, authentication, capture or input should explain how the user grants access and how they can revoke it.

## Start a change

1. Read the [README](README.md) and [security boundaries](SECURITY.md). Check the [release checklist](RELEASE-REVIEW.md) for gaps where a reproducible test would help.
2. Fork the repository, clone your fork and create a short branch such as `git switch -c fix/standby-resume`.
3. Reproduce the problem with synthetic data. Include a failing test when practical. Keep platform-specific UI in `Sources/App` and shared behavior in `Sources/Core`.
4. Keep the change focused. Explain any change to on-device storage, permission lifetime, network traffic or compatibility with older peers.

The Mac app uses the HorizonStore Xcode target. Swift Package Manager builds the shared libraries and test tools. The iOS Xcode target uses synchronized folders for `Sources/App` and `Sources/Core`. Keep generated files, credentials and local fixtures outside those folders. Put platform-specific APIs behind the appropriate compilation conditions. The Mac helper and the synthetic benchmark each have a separate executable target.

## Run the checks

From the repository root with full Xcode installed, run the checks that cover your change.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test -c release
xcrun swiftc -swift-version 6 -parse-as-library Sources/App/HorizonPalette.swift Tools/CheckTheme.swift -o .build/check-theme
.build/check-theme
xcrun swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 6 -whole-module-optimization -parse-as-library Sources/Core/*.swift Sources/App/DashboardReadings.swift Tools/CheckDashboard.swift -o .build/check-dashboard
.build/check-dashboard
swift run -c release HorizonBench --smoke
swift run -c release HorizonBench --cycles 100
Tools/ios.sh
bash Tools/check-launch.sh
Tools/ios.sh iOS
python3 Tools/site.py
xcrun swiftc -swift-version 6 -parse-as-library Tools/CheckSite.swift -o .build/check-site
.build/check-site
```

The smoke test uses generated video and exercises stalls, loss, disconnection and a fresh session. Run `Tools/benchmark.sh` for a one-minute pipeline benchmark without opening another Mac app. The report stays under `Reports/`.

The site check uses the staged beta pages in an isolated WebKit view with network requests blocked. It opens help sections, switches previews and checks content width at 320, 390, 740 and 1120 points with normal and doubled text. Staging drops free text and EXIF from screenshots. Review the visible content before publishing.

### Simulator tests

After `Tools/ios.sh`, run `bash Tools/check-launch.sh` to verify the pairing heading and scan button in both appearances. The check creates and removes its own simulator and uses local text recognition. Screenshots stay in `.build/launch.*`. To check an iPad, pass the installed device type, for example `bash Tools/check-launch.sh iPad-mini-A20-Pro`.

Run `bash Tools/check-simulator-upgrade.sh /path/to/previous/Horizon.app` with an older trusted simulator build from this project. It uses a new simulator, verifies both installed builds and their embedded widgets, checks the pairing controls and a persistent data marker, then removes the simulator. The [signed upgrade check](Marketing/STORE.md) covers identity and access continuity separately.

Use a dedicated simulator. The script installs the test build, relaunches Horizon and captures the simulator display into `.build/`. Pick a device from `xcrun simctl list devices available` and substitute its name below. Skip the boot command if it is already running.

```sh
device="iPhone 17e"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
swift build -c release --product HorizonBench
Tools/ios.sh
Tools/simulator.sh "$device" --mac-initiates
Tools/simulator.sh "$device" --mac-initiates --background
HORIZON_TEST_MAX=1 Tools/simulator.sh "$device" --mac-initiates
```

In the cycle test, every tenth connection changes from Max to a lower target and back. The Max simulator run uses a generated 4K scene and checks the encoder target, input, voice and video acknowledgements. These checks exercise loopback transport. Measure actual Wi-Fi, input-to-display latency and thermal throttling separately.

Repeat with an iPad simulator for layout changes. The background test disables automatic PiP for that launch and verifies passive suspension. Use a physical device for PiP playback, moving between networks, sleep and wake, camera pairing and permissions. Follow the [tester guide](TESTER-GUIDE.md) with a clean display.

### Before opening a pull request

- Run `swift format lint --strict` with the paths of changed Swift files. Format only files you touched.
- Stage named files, then inspect `git diff --cached --stat`, `git diff --cached --check` and the full staged diff. Review images and file metadata separately.
- If [Gitleaks](https://github.com/gitleaks/gitleaks) is installed, run `gitleaks git --staged --redact .` before committing and `gitleaks git --redact .` before pushing. A clean scan cannot detect every private value.
- Keep `.env`, generated signing settings, Apple profiles, archives, device logs, screenshots of real sessions, pairing data and personal notes out of Git. Check that Xcode has not added a team ID to `project.pbxproj`. Use a GitHub no-reply address if you want to keep your email private.
- Describe the problem, the user-visible change, devices or simulators tested, commands run and any remaining gaps. Use generated data for UI examples. Send sensitive reports through [private reporting](SECURITY.md#reporting-a-security-issue).

## Local signing and distribution

The simulator and local Swift tests need no signing settings. For a signed Mac test, use the [development installer](README.md#install-or-update-a-locally-signed-mac-build). Copy `.env.example` to `.env` only when local settings are needed. Use one literal `NAME=value` per line, with no quotes, interpolation or shell commands. Environment variables override the file. Run `python3 Tools/config.py` after editing it to update Xcode. Keep both generated files local.

| Setting | Purpose |
| --- | --- |
| `HORIZON_TEAM` | Your Apple development team ID for device signing |
| `HORIZON_IOS_ID` | Unique bundle identifier for the iOS and iPadOS app |
| `HORIZON_STORE_MAC_ID` | Registered Mac identifier for development, Apple subscription tests and release archives |
| `HORIZON_PROFILE` | Optional Ad Hoc provisioning profile UUID |

Signing keys stay in Keychain and profiles stay with Xcode. Never put passwords, Apple account credentials, GitHub tokens, pairing secrets or standby passphrases in source files. The app uses Keychain for local identities and saved pairings. The standby verifier lives in memory.

| Command | Result |
| --- | --- |
| `Tools/mac.sh` | Build Horizon Development from the registered Xcode target |
| `xcrun swift Tools/install-mac.swift` | Install or update only Horizon Development in the user’s Applications folder |
| `Tools/package.py check` | Count available distribution signing identities and matching profiles |
| `Tools/package.py source` | Create a source ZIP from an allowlist |
| `Tools/package.py simulator` | Package the simulator app |
| `Tools/package.py archive` | Build an unsigned iOS archive |
| `Tools/package.py ios` | Export an Ad Hoc IPA using an existing Apple Distribution identity and matching profile |

Packages go into the ignored `Releases/` directory. Check ZIP and IPA hashes with `(cd Releases && shasum -a 256 -c *.sha256)`. Inspect any artifact separately before distributing it. Development signatures, profiles and debug data can identify a developer or device.

`Tools/phone.py` installs and launches the app on one trusted wired iPhone using existing signing assets. Only use `Tools/phone.py --provision` when you intend to let Xcode register that device with Apple and create provisioning assets. An update can interrupt sharing and clear in-memory standby.

Use the [Mac App Store workflow](Marketing/STORE.md) for Mac distribution and the [pilot checklist](Marketing/PILOT.md) for upgrade testing. Keep archives and credentials out of Git.

## Visual identity

Start with the [brand guide](Marketing/Brand.md) for the logo, palette, motion and product voice. The theme check above also compares the launch page with the app in both appearances.

Use `Sources/App/HorizonPalette.swift` for colors in both apps and the health widget. Use the named chart colors so CPU, memory, temperature and network direction stay consistent. Check the dashboard, add-device flow, connection, Monitor and sharing controls in both appearances. Include large text and Reduce Motion.

The vector drawing in `Sources/Core/Brand.swift` defines the logo. Run `Tools/icons.sh` to regenerate `Artwork/Mark.png` and the macOS and iOS icon sets. Keep the tinted icon and menu bar template monochrome. Check the silhouette at 16 and 20 points after changes.
