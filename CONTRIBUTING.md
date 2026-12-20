# Contributing to Horizon

Horizon is a native Swift remote desktop project. Its core constraint is a direct connection between two consenting devices. Changes to discovery, authentication, capture or input should explain how the user grants access and how they can revoke it.

## Start a change

1. Read the [README](README.md) and [security boundaries](SECURITY.md). Check the [release checklist](RELEASE-REVIEW.md) for gaps where a reproducible test would help.
2. Fork the repository, clone your fork and create a short branch such as `git switch -c fix/standby-resume`.
3. Reproduce the problem with synthetic data. Include a failing test when practical. Keep platform-specific UI in `Sources/App` and shared behavior in `Sources/Core`.
4. Keep the change focused. Explain any change to on-device storage, permission lifetime, network traffic or compatibility with older peers.

The Mac builds with Swift Package Manager. The iOS Xcode target uses synchronized folders for `Sources/App` and `Sources/Core`. Keep generated files, credentials and local fixtures outside those folders. Put platform-specific APIs behind the appropriate compilation conditions. The Mac helper and the synthetic benchmark each have a separate executable target.

## Run the checks

From the repository root with full Xcode installed, run the checks that cover your change.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test -c release
swift run -c release HorizonBench --smoke
Tools/mac.sh
Tools/ios.sh
Tools/ios.sh iOS
```

The smoke test uses generated content and exercises stalls, loss, disconnection and a fresh session. For a rendering benchmark, build the Mac app, then run `Tools/benchmark.sh`. Keep the demo window visible for one minute. Its local report stays under `Reports/`.

### Simulator tests

Use a dedicated simulator. The script installs the test build, relaunches Horizon and captures the simulator display into `.build/`. Pick a device from `xcrun simctl list devices available` and substitute its name below. Skip the boot command if it is already running.

```sh
device="iPhone 17e"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b
swift build -c release --product HorizonBench
Tools/ios.sh
Tools/simulator.sh "$device" --mac-initiates
Tools/simulator.sh "$device" --mac-initiates --background
```

Repeat with an iPad simulator for layout changes. The background test disables automatic PiP for that launch and verifies passive suspension. Use a physical device for PiP playback, moving between networks, sleep and wake, camera pairing and permissions. Follow the [tester guide](TESTER-GUIDE.md) with a clean display.

### Before opening a pull request

- Run `swift format lint --strict` with the paths of changed Swift files. Format only files you touched.
- Stage named files, then inspect `git diff --cached --stat`, `git diff --cached --check` and the full staged diff. Review images and file metadata separately.
- If [Gitleaks](https://github.com/gitleaks/gitleaks) is installed, run `gitleaks git --staged --redact .` before committing and `gitleaks git --redact .` before pushing. A clean scan cannot detect every private value.
- Keep `.env`, generated signing settings, Apple profiles, archives, device logs, screenshots of real sessions, pairing data and personal notes out of Git. Check that Xcode has not added a team ID to `project.pbxproj`. Use a GitHub no-reply address if you want to keep your email private.
- Describe the problem, the user-visible change, devices or simulators tested, commands run and any remaining gaps. Use generated data for UI examples. Send sensitive reports through [private reporting](SECURITY.md#reporting-a-security-issue).

## Local signing and distribution

No configuration file is needed for the default Mac or simulator build. Copy `.env.example` to `.env` only when local settings are needed. Use one literal `NAME=value` per line, with no quotes, interpolation or shell commands. Environment variables override the file. Run `python3 Tools/config.py` after editing it to update Xcode. Keep both generated files local.

| Setting | Purpose |
| --- | --- |
| `HORIZON_TEAM` | Your Apple development team ID for device signing |
| `HORIZON_IOS_ID` | Unique bundle identifier for the iOS and iPadOS app |
| `HORIZON_MAC_ID` | Stable Mac bundle identifier, also used to locate local credentials |
| `HORIZON_MAC_LOCAL_ID` | Optional local signing identity, such as `Apple Development` |
| `HORIZON_MAC_CERT` | Optional Developer ID Application certificate fingerprint for distribution |
| `HORIZON_PROFILE` | Optional Ad Hoc provisioning profile UUID |

Signing keys stay in Keychain and profiles stay with Xcode. Never put passwords, Apple account credentials, GitHub tokens, pairing secrets or standby passphrases in source files. The app uses Keychain for local identities and saved pairings. The standby verifier lives in memory.

| Command | Result |
| --- | --- |
| `Tools/package.py check` | Count available distribution signing identities and matching profiles |
| `Tools/package.py source` | Create a source ZIP from an allowlist |
| `Tools/package.py local-mac` | Build a universal Mac ZIP for local testing |
| `Tools/package.py simulator` | Package the simulator app |
| `Tools/package.py archive` | Build an unsigned iOS archive |
| `Tools/package.py mac` | Sign using Developer ID and request a timestamp. Notarization is separate |
| `Tools/package.py ios` | Export an Ad Hoc IPA using an existing Apple Distribution identity and matching profile |

Packages go into the ignored `Releases/` directory. Check ZIP and IPA hashes with `(cd Releases && shasum -a 256 -c *.sha256)`. Inspect any artifact separately before distributing it. Development signatures, profiles and debug data can identify a developer or device.

`Tools/phone.py` installs and launches the app on one trusted wired iPhone using existing signing assets. Only use `Tools/phone.py --provision` when you intend to let Xcode register that device with Apple and create provisioning assets. An update can interrupt sharing and clear in-memory standby.

The app icon is generated locally. To regenerate the artwork, run `swift Tools/Icon.swift` followed by `iconutil -c icns Artwork/Horizon.iconset`.
