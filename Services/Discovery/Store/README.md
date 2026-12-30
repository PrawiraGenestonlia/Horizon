# Subscription service for the Mac App Store edition

**Sandbox enabled for one test host on December 29.** The deployed service includes the v3 migration, rate limiter and encrypted billing settings. The sandbox probe returned 204 with the expected environment marker. Production returned 404. A read-only Apple sandbox query confirmed the replacement key. A separate signed monthly test purchase passed the Apple status check and received a grant scoped to connections. No live traffic or alert delivery was required. See [verification steps](../../../Marketing/STORE.md#check-the-sandbox-catalog). Production enrollment and Apple server notices remain off. Preserve the existing discovery, personal and pilot paths. Both checked-in Wrangler configurations are local. Deploying either one over the live service would omit settings.

## What gets restored

The purchasing Apple Account can restore on another Mac. Each Mac has its own non-synchronizing Keychain key. The app checks an active StoreKit entitlement locally. Only enabled connection and alert features request service access. A purchase never creates a pairing, copies control grants or authorizes an unlock. There is no Horizon account or fixed Mac count. Family Sharing is outside this offer.

1. The Store app checks the fixed HTTPS endpoint and environment with a HEAD request. Without a match it keeps direct access available and withholds the signed transaction. Xcode receipts never leave the machine.
2. The Mac signs the requested features, time and signed StoreKit transaction. The service checks the host signature, body limits and rate limit. Apple's [server library](https://github.com/apple/app-store-server-library-node) verifies the transaction against the pinned Apple Root CA G3. A restored purchase is verified at signing time only to identify the purchase. The current Apple response and server notification envelope require online certificate checks. Failure to reach the certificate service cannot produce a new approval. Confirm the complete path with Apple’s signed sandbox data before deployment.
3. Each grant requires a fresh [Apple subscription status](https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses) for the same original purchase and a verified current transaction. App, environment, subscription group, product, owner, transaction and period must agree. Verified billing grace ends at Apple's signed grace deadline. During an Apple outage an existing approval expires normally. The service cannot issue an offline renewal.
4. An [app transaction ID](https://developer.apple.com/documentation/storekit/apptransaction/apptransactionid) scopes an account to one app. Each account partition records host and transaction fingerprints, scopes and timestamps. No private key, email, receipt, raw device token or desktop content belongs in those records. Treat the fingerprints as linked identifiers. A signed transaction is sensitive. The host signature proves key possession. It does not independently attest the Mac or exclude reuse of a stolen current transaction. Include this boundary in independent review.
5. Grants last at most 30 minutes and are rechecked on each new admission. A verified withdrawal invalidates the matching period across Macs. A short-lived withdrawal record blocks late approvals. Cleanup uses alarms, and a delayed alarm cannot extend authorization. A prior approval can last until expiry if no withdrawal has been observed. An active Store fallback reads the account record every 45 seconds and stops at the earlier of its known expiry and 60 seconds without a fresh check. Late replies belong to the original connection only. Local desktop and pairing decisions remain on the Mac.
6. One shared notification budget applies across a subscription. The Mac must allow task sharing and alerts. A phone needs current monitoring permission and must follow the task. Provider acceptance cannot establish phone delivery. No automatic retry follows an uncertain result.

## App Store events

The notification handler is disabled by default. Before enabling it, publish the corresponding notice, approve the service configuration and test the exact environment. Only then enable the appropriate path in the rollout table below for [Apple’s version 2 notifications](https://developer.apple.com/documentation/appstoreservernotifications/notificationtype). Keep the sandbox and production configurations separate.

The handler verifies the outer signature and transaction. Refund, expiry, loss of billing grace and failed renewal events trigger a fresh Apple status lookup for a matching active period. A verified negative response withdraws that period for all Macs. A test, renewal, resolved billing problem or reversed refund cannot grant service through a notification. Legitimate recovery requires a verified request from the Mac. A duplicate notice for an already withdrawn period has no effect. The service discards old events beyond the grant window and never stores the raw body. A temporary verification error returns a retryable response.

This route is separate from phone task alerts. Receiving an Apple subscription update cannot send a push to a phone. Rehearse missing credentials, stale and reordered events, provider outages and a real sandbox refund before accepting production traffic.

## Private rollout

Enrollment and notification handling give Apple verification ten seconds in total for the read phase. A late lookup cannot grant access or revoke a device. After a timeout retain the previous deadline and wait for a verified update.

Only send a signed transaction after a matching HEAD response at the exact address. The Mac selects the path from StoreKit’s verified environment. The service chooses the verifier from its own configuration and the path. Reject a mismatch or redirect.

| Operator setting | Enrollment | Signed Apple events |
| --- | --- | --- |
| `STORE_ENVIRONMENT=Sandbox` | `/membership/sandbox` | `/membership/sandbox/notifications` with `STORE_NOTIFICATIONS=enabled` |
| `STORE_ENVIRONMENT=Production` | `/membership` | `/membership/notifications` with `STORE_NOTIFICATIONS=enabled` |
| Production plus `STORE_ALLOW_SANDBOX=enabled` | Adds the sandbox path | Enable test events separately with `STORE_SANDBOX_NOTIFICATIONS=enabled` |

Keep test access off outside approved testing and review. Test account names start with `test-` and use a separate environment-specific fingerprint. Disabling sandbox access stops new test admissions. If both environments are enabled, test clients can use real service capacity. Keep the pilot small and monitor service usage.

Set `STORE_HOST_LIMIT` explicitly as a decimal string. Start at `1` for a single test Mac. A missing or invalid limit blocks new Store approvals. Set `0` to pause new registrations while existing unexpired hosts can still renew. A verified Mac needs a slot before a grant can be issued. A single capacity partition under StoreAccount (migration v3) records a host fingerprint and expiry for up to 30 minutes. A declined grant can retain its reservation until expiry. At capacity new requests receive HTTP 429. This controls fleet size separately from the Apple Account that holds the subscription. It cannot limit traffic per pairing or across the entire provider account.

## Model local presence

From the project root, run the following offline. The base day includes all eight Macs renewing at the normal rate. It budgets no polling and uses the same video, alert and other traffic for each run.

```sh
python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 0 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100 --short-pairs 5 --local-pairs 5
```

| Transport mix for ten pairs | Worker requests | Object requests | Below the 80% planning limit |
| --- | ---: | ---: | --- |
| Ten continuous streams, ten switches | 16,236 | 33,292 | Yes |
| Ten long waits | 33,956 | 68,692 | Yes |
| Ten short waits | 54,296 | 109,352 | No |
| Five short waits and five always local | 33,786 | 68,382 | Yes |

Count a pair as local only for an entire period with uninterrupted evidence. For an intermittent phone budget the remote transport, including restarts. The phone usually stops advertising when suspended. The model deliberately continues to charge the Mac for renewals. It also includes storage, duration, reads and unrelated traffic in the reserve check. Use [Cloudflare’s current pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/) and account metrics for admissions.

Add `--viewer-attempts 100 --reply-ms 1100` to model 100 viewer exchanges with the host responding at 1.1 seconds. Compare with `--legacy-replies`. The new request waits up to 1.5 seconds and returns early on a reply. A timely answer can take one viewer request instead of three. The model charges for the added wait time. It excludes network transit and assumes no competing viewer. Count the host traffic and other requests in `--extra`. Older clients keep immediate responses.

## Repeatable local checks

Use Node 24 and pnpm 11. Run from this directory. Keep the public Apple root outside the repository. Obtain Apple Root CA G3 from [Apple PKI](https://www.apple.com/certificateauthority/). The adapter checks its SHA-256 fingerprint before use. The fixture generates its own keys, intercepts all outgoing service traffic and uses a simulated status response.

    python3 ../../../Tools/site.py
    pnpm install --frozen-lockfile --ignore-scripts
    pnpm run build
    pnpm test
    node native.integration.mjs
    pnpm run integration /absolute/path/to/AppleRootCA-G3.cer
    node store.integration.mjs /absolute/path/to/AppleRootCA-G3.cer --native
    NODE_PATH="$PWD/node_modules" node ../pilot.integration.mjs
    NODE_PATH="$PWD/node_modules" node ../pilot.integration.mjs --production --idle --handoff
    wrangler deploy --dry-run --config wrangler.jsonc --assets ../../../.build/beta-site --outdir /tmp/horizon-store-check

The optional `--native` run sends a signed request from the actual Swift subscription client to a temporary local Worker. It checks a duplicate alert, simulated withdrawal and a subsequent refusal. Apple billing and notification delivery are simulated. The fixture routes exist only inside the local harness.

The separate native fallback test needs Xcode and a free loopback port 8847. It creates a temporary test key and discards it after the run. It uses the built service, an awake simulated host and two synthetic app identities. It never reads the Mac screen or attempts a real unlock. On a Mac with Apple Root CA G3 in System Roots, `security find-certificate -c "Apple Root CA - G3" -p /System/Library/Keychains/SystemRootCertificates.keychain | openssl x509 -outform DER -out /path/to/private-test-directory/AppleRootCA-G3.cer` provides the public test certificate. Keep the test output directory outside the service package.

The release build emits the bundle digest, package lock digest and license inventory. Save that JSON outside the deployment directory. The bundle carries the licenses of all included runtime packages. The npm release of jsrsasign omits its license file, so [the upstream 11.1.5 notice](https://github.com/kjur/jsrsasign/blob/11.1.5/LICENSE.txt) is included in Notices with trailing spaces and line endings normalized. The build checks its digest. Recheck the license and rights on any dependency change. An inventory does not establish legal clearance.

The production simulation still runs locally. Inspect the output for a single worker module. The distribution root is dist. Never upload this source tree, tests, node_modules, local configuration or evidence folders.

## Stage the sandbox billing key

Use the existing team’s [In-App Purchase key](https://developer.apple.com/help/app-store-connect/configure-in-app-purchase-settings/generate-keys-for-in-app-purchases/). Keep the original file outside the repository with owner-only access. Provide `HORIZON_STORE_APP_ID` for the numeric Mac app, `HORIZON_STORE_GROUP_ID` for the real group, and `HORIZON_STORE_ISSUER` in the operator environment. Use the approved account for `CLOUDFLARE_ACCOUNT_ID`. Never paste secrets into a ticket or put key material on the command line. The offline check takes two file paths.

    python3 -B Tools/store_billing.py "$BILLING_KEY_PATH" "$APPLE_G3_DER_PATH"

Before the first installation, confirm the approved Worker, the v3 migration, Sandbox environment, one-host limit, existing push setup and unchanged public pages. With an authenticated local Wrangler session, the explicit installation command adds missing secrets through a private pipe. It refuses a prior or partial installation and checks the public site and endpoint states before and after the write.

    python3 -B Tools/store_billing.py "$BILLING_KEY_PATH" "$APPLE_G3_DER_PATH" --wrangler "$WRANGLER_PATH" --apply

If the result is ambiguous, inspect the secret names and run `python3 Tools/store_readiness.py` before any more writes. A successful sandbox probe only establishes local key readiness. Production must still return 404. A controlled two-Mac test needs space for both hosts within the measured free allowance. The one-host guard currently prevents that test on the live service. Test real Apple verification before changing capacity or enabling notices.

## Before activating the service

- Check the existing app records, Mac subscription group and both products against the catalog. Set the numeric app and group identifiers and the exact Mac bundle. Start with Sandbox only. Confirm the separate paths for TestFlight and App Review before opening production. A development or StoreKit simulator result does not qualify.
- The worker needs STORE_ENVIRONMENT, STORE_APP_ID, STORE_BUNDLE, STORE_GROUP, STORE_ROOT_G3 in base64 DER, STORE_KEY_ID, STORE_ISSUER and an authorized In-App Purchase signing key in the encrypted STORE_IAP_KEY secret. The push key cannot sign these requests. Do not put private keys into the app or version control. The isolated configuration contains no billing key.
- Review the SQLite account binding, rate limiter, worker migration history, existing website assets, personal listener, pilot registry and provider configuration together. The isolated local configuration is incomplete for live operation. Preserve current service bindings and test rollback before any change. Publish the matching privacy notice before enabling receipts.
- Keep Workers Free. Model all active Macs, pairings, incoming messages, reconnects and other account traffic. Run the following from the repository root with the relevant counts. Repeat with a day of polling and more renewal attempts during failures.

      python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 0 --stream-switches 10 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100
      python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 0 --buffered-pairs 10 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100
      python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 0 --held-pairs 10 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100
      python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 0 --short-pairs 10 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100
      python3 Tools/store_capacity.py --macs 8 --pairs 10 --polling-minutes 1440 --messages 240000 --extra 12000 --fallback-sessions 12 --fallback-minutes 120 --alerts 100

  The short-wait and all-day polling scenarios should stop expansion. Count up to 24 additional socket attempts per day for each short, held or buffered connection. The example with ten short waits requires 109,412 object requests per day. At this load, at most six of the ten pairs can use 25-second waits within the reserve when the other four keep continuous connections. This is a planning limit for this workload only. Use `--buffered-pairs` for 55-second responses with heartbeats, `--held-pairs` for older 55-second responses and `--short-pairs` for 25-second responses. Classify a pairing once per scenario. Count each phone delivery attempt separately under `--alerts`, including failures and uncertain results. The reported polling allowance is the number of minutes all pairs can fall back to steady polling in the same day while keeping a 20% reserve. Give aggregate session minutes across all pairs, counting attempted sessions separately. Add non-session object time and other read usage with `--other-seconds` and `--other-reads`. Count extra reconnects under `--stream-switches` and minutes without any wait path under `--polling-minutes` per pair. These are scenarios. Verify actual readings on the provider dashboard. The calculation covers selected [Worker limits](https://developers.cloudflare.com/workers/platform/limits/) and [object limits](https://developers.cloudflare.com/durable-objects/platform/pricing/). Measure CPU per real purchase, reads, writes, duration, traffic peaks and failure recovery separately. The rate limiter applies per location. It cannot enforce an account-wide daily budget.
- Complete a real purchase and restore on a second Mac, cancellation through expiry, grace, refund, revocation, replacement and device-loss checks. Confirm an unrelated account cannot use either Mac's grants. Retest with every optional route off. Keep the existing service unchanged until the provider, privacy, operational and security reviews are complete.
