# Horizon on the Mac App Store

**1.0 · Build 114 waiting for App Review · Manual release** · [Submission record and review steps](APP-REVIEW.md)

Sell one subscription on Mac. Keep iPhone, iPad and the widget free of purchase controls. Use Horizon Development for testing and reserve Horizon for the Mac App Store. A subscription enables hosting on the Store build. It cannot pair a device, enable input or turn on task sharing.

## Restoring on another Mac

Use the same purchasing Apple Account and choose **Restore Purchases**. Pair the new Mac independently. The same subscription covers each Mac without a fixed slot count. Keep Family Sharing off for this offer. A person who paid for hosting still needs explicit permission to monitor, see or control each Mac. On a replacement, confirm the old Mac is removed where appropriate.

The [subscription service](../Services/Discovery/Store/README.md) checks each signed purchase against Apple, separately approves the features requested on that Mac and shares an alert budget across the account. The live sandbox endpoint is configured for one test host and returned 204 with its Sandbox marker. It previously verified a test monthly purchase for connections. Verify alert eligibility and access with the TestFlight builds separately. Production enrollment is off. Check a full trial, renewal, switching, billing grace, refund and replacement under Apple sandbox before opening subscriptions.

## Private offer

Keep one auto-renewable subscription group named **Horizon for Mac**, with both products at the same level. Use the same product identifiers in [the catalog](../Config/MacPlans.storekit), [the Mac app](../Store/MacSubscription.swift) and App Store Connect. See [Apple’s subscription guidance](https://developer.apple.com/app-store/subscriptions/).

| Product | Period | US price | Eligible introductory offer |
| --- | --- | --- | --- |
| `horizon.mac.monthly` | Month | $4.99 | 14 days free |
| `horizon.mac.annual` | Year | $49.99 | 14 days free |

There is one introductory trial across the group. The sheet uses StoreKit’s localized prices, billing periods and eligibility. It waits for both products. Confirmation checks the price, currency, duration and trial eligibility again. A change requires a fresh choice before purchase. Only one purchase or restore can run at once on this Mac. A missing product leaves Restore Purchases and Try Again available. Prices are never hardcoded into a live purchase. The [purchase action](https://developer.apple.com/documentation/storekit/purchaseaction) hands confirmation to Apple.

**When a subscription ends**, the Mac blocks new connections at the verified deadline. If an automatic renewal is expected, a running host waits up to 15 seconds from that deadline for a verified renewal. The wait cannot extend itself or grant access. Without renewal the host stops and clears pending task alerts. A verified refund revokes access immediately. Home still shows local health, checks and activity. Devices is disabled. Use **More → Saved Devices…** to forget a device or **Restore Purchases** in the bottom bar to check for an existing subscription. Expiry preserves the saved devices. Restoring the subscription can make prior permissions usable again. Remove a lost device immediately even if the subscription has expired.

## What the Store build offers

| Capability | Current scope |
| --- | --- |
| Health, pairing, Monitor, desktop | Built into the sandboxed Mac target. Confirm capture, input, Keychain persistence, network paths and permission prompts on a clean distribution build. |
| Mac purchase and updates | The Mac App Store handles both. Keep Sparkle, installer scripts and administrator helpers out of the Store build. Test in-place upgrades through Apple. |
| Watching a task | The Store target can watch a Mac app close. Do not promise command hooks or agent approvals in the Store. |
| Phone task notification | Opt-in for approved hosts only. The signed companion supports production notifications. Prove delivery on a physical iPhone before advertising it. Existing local reminders are independent. |
| Phone-sized view | With control permission, **Desktop size → Fit Front Window** frames the focused standard window on the iPhone. The full authorized desktop remains shared. If its bounds are unavailable, pinch to zoom. **Fit** restores the display. No Mac windows move. |
| One private window | Select one window on the Mac using the system picker. An eligible portrait phone and tall window use a portrait video format. Control and Mac audio stay off. This requires an attended selection and provides no new display. |
| Power and external display | **Keep awake on power** requests an idle-sleep assertion. **Using a closed MacBook** checks power and an external display. The readiness check separately compares the approved screen. Supply a keyboard and mouse and try the setup locally. Verify actual lid behavior, display sleep and system sleep independently. |
| Hardware | Show charge current, battery voltage, temperature and adapter rating only when available. A rating is capacity, never live draw. Show system thermal state without inventing temperatures. |
| Excluded implementations | No undocumented virtual display, privileged sleep override, low-level fan or die sensors, or virtual microphone installer. Do not promise a monitor-free desktop. |
| Locked Macs | A previously approved Monitor can be read-only. Desktop requires an unlocked console. Do not advertise remote unlocking or headless control until independently verified for this build. |
| Connecting away from home | Requires a reachable path and, for hosted fallback, an approved host. Automatic registration is implemented locally. Live onboarding and production capacity remain unverified. |

Apple requires public interfaces and limits privileged processes in the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/). See [single-window capture](https://developer.apple.com/documentation/screencapturekit/sccontentfilter) and [Apple’s closed-lid requirements](https://support.apple.com/en-us/102501). Check supported configurations on hardware before advertising them.

## Check the Apple sandbox

### Match the private test devices

Use the registered **Horizon Development** host. Close the installed host before running it in Xcode. The registered test app and customer release use the same app identifier. Keep simulated purchases separate and never copy credentials or permissions between builds. Keep the private folder outside the repository. Put the registered development build at `Device-Tests/Horizon Development.app` and the matching signed device build, including the widget, at `Device-Tests/iPhone/Horizon.app`. Use Release builds with Xcode deployment postprocessing and product stripping enabled to remove local paths. An archive awaiting production signing cannot serve as the device copy.

Run from the project root before connecting a phone.

~~~sh
python3 -B Tools/phone.py --prepared ../output/Horizon-1.0-112/Device-Tests --check-only
~~~

This checks the local Mac, project build, app identities, discovery address, signatures, expiration dates, notification settings and widget access. For installation, connect one unlocked paired iPhone over USB and run the same command with `--check-only` removed. The installer verifies the profile coverage of that phone and checks its identity again before updating. It never registers another device or rebuilds these copies. The companion update replaces its previous installation. Keep production push testing for the exported pair.

### Check the sandbox catalog

**Build 112 checks.** Use Horizon Development for local checks. **Add App Check…** opens a picker on Home and under Health → Checks. Local checks are available when hosting is paused. Adding a check does not enable device sharing. Devices with app sync already enabled can see the new check.

**Build 110 restore behavior.** If Apple takes more than 12 seconds, the welcome screen, plan sheet and menu offer **Check Again**. It only rereads current access. A second sign-in and checkout stay blocked while the first restore is pending. Finish any sign-in on the Mac. After a canceled or failed request, restore is available again. Never use a second checkout as a test for a missing receipt.

**Build 110 result.** Both Singapore plans were available. Apple verified the earlier annual trial, renewal and expiry. After a delayed response to the monthly checkout, a later signed history check verified the test purchase, renewal and current access. The service approved a connection grant. No second checkout was needed.

To check a returning tester’s monthly purchase, set the UTC time just before checkout. The following timestamp is specific to the December 29 session. The command reads signed history and current access. It does not initiate checkout or restore.

~~~sh
python3 -B Tools/store_sandbox.py --group-id "$HORIZON_STORE_GROUP_ID" --monthly-since 2026-12-29T14:30:00Z
~~~

For one authorized check of the test service, add `--test-hosting` to the monthly command while the test subscription is active. This sends a verified test transaction for one connection grant. It cannot be combined with the input check. It does not initiate checkout, subscribe to alerts or start a desktop session. A successful grant does not prove a cellular connection.

In the Store copy, open **More → Advanced → Screen sharing**. If **Keyboard and mouse** is not ready, choose **Enable Control…**. **Show in Finder** and **Copy App Path** identify that exact app. The macOS 27.3 override can give an app broad control over personal data. Use a disposable Mac for input tests. Monitoring and view-only testing can continue without that override.

**Build 112 result.** Both Apple plans were available. The monthly test purchase, renewal and subsequent expiry were verified. The signed development app reopened with its paired device and two working app checks after renaming. Pairing survives an expired plan. Hosting pauses until the test account has current access.

Check the [sandbox provisioning steps](../Services/Discovery/Store/README.md#stage-the-sandbox-billing-key) before testing hosted features. A purchase can succeed locally while the hosting service remains unavailable.

**Build 107 result.** The registered test app verified both Singapore plans and the previous annual trial, renewal, expiry and loss of introductory eligibility. No new purchase was made. Keyboard and mouse authorization remained unavailable in the registered copy on macOS 27.3.1 after relaunch. A permission on the personal installation does not establish a grant on another signed app.

`Tools/store_sandbox.py` labels its app **Horizon Development**. The shipping name stays **Horizon**. The normal catalog run reads event permission without requesting access. To test the signed XCTest host only, add `--test-local-input` to the catalog command on an unlocked test Mac. With permission, the diagnostic posts a tagged click and keystroke to its own process and intercepts them there. It never targets another app. If preflight fails, it sends neither event. Even a pass needs a separate paired-phone test on an approved display.

**Build 106 result.** The signed Mac test app read both live test products in Singapore. Apple’s verified history showed the annual trial, renewal and subsequent expiry for the same purchase. The subscription group did not offer another trial. This was a read-only check. The monthly plan still needs an actual test purchase.

**Build 105 result.** Both private plans cover all 175 current storefronts. The registered Mac verified the Singapore offers at S$6.98 per month and S$69.98 per year. Apple’s no-charge checkout for the annual plan opened Horizon’s dashboard. A separate read-only check verified the original trial and a later renewal of the same annual subscription. Access was active during the trial and after renewal. The group no longer offered another trial. The monthly plan was checked for price and offer terms only.

Local purchase testing and hosted service verification are separate steps. The unused original key was revoked. A replacement was secured outside the repository and configured on the test service. A read-only Apple request succeeded. Avoid creating another key or repeating the installation. Use [Apple’s key instructions](https://developer.apple.com/help/app-store-connect/configure-in-app-purchase-settings/generate-keys-for-in-app-purchases/). Never send the key in chat, commit it or reuse the push key.

**Choose HorizonSandbox to read Apple’s catalog.** Use HorizonStore for local simulations and release archives. Both Run actions are named **Horizon Development**. Only the release archive should contain **Horizon.app**. The iPhone companion never sells a subscription.

1. Use the team that owns the registered Mac bundle ID. Set up the ignored local configuration as described below. On Apple silicon, use the [provisioning UDID](https://developer.apple.com/help/account/devices/register-a-single-device). If Xcode rejects a long computer name, use a short label for the developer portal entry. Keep the computer name unchanged.
2. Find the numeric group ID on the Mac subscription group in App Store Connect. Run `python3 Tools/store_sandbox.py --group-id GROUP_ID` with that number from the repository. To let Xcode refresh the development profile for a registered Mac, add `--allow-provisioning-updates`. The tool checks the release and test host identifiers, signing rights, device, expiry and test resources before running a read-only lookup. It verifies both products, their billing periods, exact group, localized prices and two-week offers. It compares amounts and currencies for US and Singapore storefronts. It never registers devices, uploads builds or starts a purchase.
3. If the sample group persists even after rebuilding, open the project in Xcode. Select **HorizonSandbox → My Mac**, confirm **Edit Scheme → Run → Options → StoreKit Configuration → None** and choose **Product → Run**. Stop the launched app and repeat step 2. This cleared the local store selection on the development Mac without modifying system files or signing out. Keep simulations on their separate identifier. See [Apple’s Xcode instructions](https://developer.apple.com/documentation/xcode/setting-up-storekit-testing-in-xcode). Stop on any group, plan, price or profile mismatch.
4. For a purchase test, close any Xcode run, install the verified build with `xcrun swift Tools/install-mac.swift` and use **Horizon Development**. Use a dedicated [Sandbox Apple Account](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/create-a-sandbox-apple-account/). Check that Apple’s confirmation sheet identifies a no-charge test and shows the intended tester. A matching price alone cannot establish which tester is signed in. If the account differs, cancel. On this Mac, the **Sandbox Account** row appeared in **App Store → Settings** after the first purchase attempt. Switch only that test account with the Mac owner’s permission. Keep the regular Apple Account signed in. Cancel if the environment is uncertain. Follow [Apple’s testing guidance](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox) for TestFlight and other devices.
5. Record the UTC time just before the first trial with `date -u +%Y-%m-%dT%H:%M:%SZ`. After completing the test trial, close the test app and repeat step 2 with `--trial-since UTC_TIME`. This reads verified Apple transaction history for Horizon and looks for the original free introductory transaction after that time. It rejects simulated, production, unrelated, unverified and revoked purchases. It reports the billing period without account, receipt or transaction identifiers. It does not refresh credentials or consume transactions.
6. Keep the same time and add `--require-renewal` after the test renewal is due. The check requires a later verified renewal on the same subscription and billing period. If it has not arrived, repeat only the read-only check. Never repeat the purchase to obtain evidence. The report lists current access and repeat trial eligibility separately. Historical trial evidence can remain after access ends.
7. With the same start time, add `--require-expiry` once the plan has ended. An empty entitlement list is insufficient. The checker requires a verified expired subscription for the same test account, product and original transaction. No second purchase is needed.
8. Check access after changing or canceling a plan and restoring on a second Mac. Test refund, expiry and lost-device removal. Verify the private [account service](../Services/Discovery/Store/README.md) independently. Keep Apple signing keys, device IDs, receipts and passwords out of reports.

## Reproduce without charging

From the repository root with full Xcode, use a separate Mac identifier in the ignored `.env` under `HORIZON_STORE_MAC_ID`. The checked-in placeholder is for local use only. Generate `Config/Local.xcconfig` with `python3 Tools/config.py`. Never put a password, transaction, provider key, certificate or profile in source control.

1. Open **Horizon.xcodeproj**. Select **HorizonStore → My Mac → Product → Test**. StoreHostTests uses the local catalog under its own Debug identifier. Never give that simulation the registered app’s identifier. Private light and dark screenshots of the purchase views stay in the Xcode test report. The separate Apple check uses StoreCatalogTests and its own build folder. Only that check overrides the Debug identifier for a read-only lookup with a verified profile.
2. **MacPlanTests** runs the same logic separately in an iPhone simulator. Only the tests include the purchase source and catalog. The companion and widget must pass the no-checkout check in their Release archives.
3. To inspect the checkout sheet, use **HorizonStore → Edit Scheme → Run → Options**. Confirm the StoreKit configuration is **MacPlans.storekit** before running Debug. The release target rejects local Xcode transactions. Check decline, cancellation, restore and the management sheet separately.
4. Select **Product → Archive** for **HorizonStore** on Mac, then for **Horizon** with a physical iOS destination. The widget is embedded. Keep both archives with their dSYMs. The following equivalent local commands use existing development signing assets. They do not request new provisioning, upload a build or install on a device.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
(
umask 077
mkdir -p .build/StorePair
umask 022
xcodebuild -project Horizon.xcodeproj -scheme HorizonStore \
  -configuration Release -destination 'generic/platform=macOS' \
  -archivePath .build/StorePair/HorizonStore.xcarchive -derivedDataPath .build/StorePair/Store \
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
  HORIZON_PUSH_ENVIRONMENT=production archive
xcodebuild -project Horizon.xcodeproj -scheme Horizon \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath .build/StorePair/Companion.xcarchive -derivedDataPath .build/StorePair/Companion \
  HORIZON_PUSH_ENVIRONMENT=production HZ_PHONE_ENTITLEMENTS=Config/PhoneAlerts.entitlements archive
)
python3 -m unittest discover -s Tools -p 'test_*.py'
python3 Tools/store_check.py .build/StorePair/HorizonStore.xcarchive .build/StorePair/Companion.xcarchive
```

Keep the archive parent directory private. Use the standard file creation mask for Xcode inside it. A restrictive mask can cause macOS to install signature metadata that only root can read. The export tool checks the expanded app. The companion check reads both shortcut descriptions from Xcode’s generated metadata. Check the processing outcome after upload as Apple can reject content after successful validation.

For a local Release build, run `python3 Tools/store_payload.py /path/to/Mac/Horizon.app /path/to/iOS/Horizon.app` to check the catalog, matching versions, embedded widget, privacy manifests and service addresses before signing. It does not verify signatures or profiles.

You can also pass two unsigned .xcarchive paths to the local payload check. It verifies the archive metadata and compares crash symbols for every architecture of the Mac, companion and widget. Repeat the comparison on the final signed export.

**Distribution** requires the signed products and the archives used to produce them. Add `--distribution` to the last command to fail on development signatures or missing production configuration. If Xcode re-signs the products at export, pass the two extracted, signed `.app` paths first, then `--symbols-from .build/HorizonStore.xcarchive .build/Companion.xcarchive --distribution`. Retain the original signed bundles. The checker compares binary UUIDs for each architecture to the dSYMs, checks versions, permissions, team, widget storage, catalog, privacy manifests and the separation of paid and free features. It cannot verify live prices, trial eligibility, seller status or App Review.

**Run a local export** once the team has Store signing assets. Use the two current archives, in Mac then iOS order.

```sh
python3 Tools/store_export.py .build/StorePair/HorizonStore.xcarchive .build/StorePair/Companion.xcarchive
```

The tool checks both archives against the configured team and asks Xcode to re-sign locally. By default it uses existing signing assets. Only with the owner’s approval, add `-allowProvisioningUpdates` to the archive commands and `--allow-provisioning-updates` to the export command to let Xcode manage signing assets. The exporter disables app uploads, symbol uploads and automatic build numbering. It does not install either app.

Xcode may sign the intermediate iOS archive with a development push profile. That exception requires a development signature and matching provisioning profile in the archive. The final IPA must have the production push entitlement on the companion and none on the widget. A distribution hold on an intermediate archive is never approval to ship.

The checker verifies the Mac installer signature and team, unpacks both products and checks the signed app and widget against their original crash symbols. A private directory under `Releases` holds the verified pair, `SHA256SUMS` and the matching symbols for the Mac, companion and widget. Verify the packages from that directory with `shasum -a 256 -c SHA256SUMS`. Keep both original archives. Only the packages are candidates for submission. A failed check leaves earlier exports intact.

If Xcode reports that the saved sign-in is unavailable, first unlock the Mac and confirm the existing team under Xcode Settings. A Keychain error does not establish enrollment status. [Apple's membership guide](https://developer.apple.com/support/compare-memberships/) explains development on personal devices and distribution through TestFlight. The account holder handles enrollment, legal agreements and payment separately.

If Apple rejects the team for lack of eligible membership, compare its team identifier with the one shown in [Membership details](https://developer.apple.com/account/). For an expired membership, check [Apple’s renewal guidance](https://developer.apple.com/support/renewal/). A successful development build alone does not establish that distribution is available. Stop before making a second payment or changing teams. A denial of profile creation on its own can also indicate a permissions issue.

Use `--upgrade-from-release` with a retained local release folder containing `Horizon.pkg`, `Horizon.ipa` and `SHA256SUMS`. This checks the pair for changes, validates the Mac installer and extracts both into a private temporary directory without installing them. Alternatively, append `--upgrade-from` and the paths to the previous signed Mac and iPhone apps. The checker compares signed identities, the widget, versions, minimum OS, signing team and access to Keychain, sandbox and shared data. Confirm that actual pairings and preferences survive an installed upgrade.

Leave `HORIZON_PUSH_ENVIRONMENT` empty for development without push. The Store candidate needs the signed iPhone to match the Mac’s environment, a separately enrolled host and consent on both devices. An unavailable, stale or mismatched Monitor offer cannot start a new follow. Do not enable push on the widget. Xcode must regenerate the local configuration after a change. Keep private credentials out of all targets.

## Required before a sale

1. **Seller and identity.** Confirm enrollment, business details, an active [Paid Apps Agreement](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements/), banking and tax. Register the separate Store Mac ID and the correct iPhone and widget IDs. Use the release team and distribution profiles. Confirm whether a user must re-pair when moving from the personal installation. Never migrate a trust grant silently.
2. **Sandbox and review.** Configure both durations in one group with localizations and review materials. Include both with the [first Mac app version submitted for subscription review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/). Use [Apple’s sandbox](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/overview-of-testing-in-sandbox/) with a new and a returning account. Test trial eligibility across both products, interrupted checkout, renewal, billing retry and grace, upgrade, cancellation, expiry, refund and restore on a second Mac. Verify that revocation ends an active session. Confirm that a second Mac with the same purchasing Apple Account can restore hosting without inheriting device access. Verify that switching accounts and a family member’s account cannot use the previous purchaser’s grant.
3. **Apple policy.** Review [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) sections 2.4.5, 2.5.1, 3.1 and 4.2.7. Confirm the pairing and companion model with App Review. Audit every system integration against public APIs and sandbox rules. Supply working review access with disposable test devices and no real credentials. Test Apple updates, settings migration and interruption recovery.
4. **Hosted access.** Provision the test purchase service and validate enrollment, renewal, safe key rotation, withdrawal, host limits and incident response. Measure traffic and refuse additional enrollment when free capacity is insufficient. A local transaction never proves entitlement to the service. See the [discovery pilot](../Services/Discovery/README.md#registered-host-and-alert-pilot).
5. **Push.** An opted-in test profile needs `HZ_PHONE_ENTITLEMENTS=Config/PhoneAlerts.entitlements` plus matching `HORIZON_PUSH_ENVIRONMENT` on both apps and provider. Use development for Apple sandbox push tests and production for signed distribution. Test on a real iPhone with alerts declined, app closed, lock, power loss, canceled follow and revoked approval. Verify that opening an alert only brings up the device chooser. [Register with APNs](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns) before relying on delivery.
6. **Privacy and support.** Review [privacy declarations](https://developer.apple.com/app-store/app-privacy-details/), service retention, subprocessors, rights and licenses, [export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) and local consumer obligations. Verify the suitability of Apple’s standard terms or secure reviewed custom terms. Publish matching approved privacy text before enabling the service. Include [help](help.html), [Apple cancellation](https://support.apple.com/en-us/118428) and [refund requests](https://support.apple.com/en-us/118223). Commission independent review and retest findings.
7. **Evidence.** Complete the [three pilot phases](PILOT.md) on the actual candidate. Hold sales for unresolved safety, privacy, revocation or billing failures regardless of aggregate scores.
