# Automatic discovery for paired devices

Pair locally with **Remember Both** and confirm on the viewer. With a configured setup endpoint, **Connect** tries nearby first and then looks up the saved Mac automatically. An awake Mac running Horizon answers approved requests. Locked monitoring requires its own grant. Earlier same-network-only pairings retain that restriction. The local path works without this service.

The [App Store subscription service](Store/README.md) is enabled for sandbox testing only. Ordinary discovery has no purchase-verification endpoint. Its deployment does not activate the Store service.

## When a phone is at home

On build 113 and later, an active iPhone or iPad that sees a recognized host advertises a separate, short-lived Bonjour reply. The Mac matches it with the existing pair, suspends only that device’s Internet discovery and continues its local listener. Other pairs stay reachable. The reply contains no device name, address or persistent identifier. It grants no access. The usual session and device checks still run.

A reply rotates every five seconds. The Mac tolerates one adjoining interval of clock skew. When replies stop, disappear or expire, or browsing fails, the host can resume Internet discovery. This also protects a phone that switches to cellular. An idle phone in the background cannot reliably advertise. Being on the same Wi-Fi alone is insufficient.

An established local connection needs no standby search for its pair. A Store host can delay a connections-only renewal when all active grants are local. Alerts still need registration, and a manual retry covers one attempt. Expiration, access removal and service quotas still apply. See the [capacity model](Store/README.md#model-local-presence).

## Official address

[horizon.x-dream.tech](https://horizon.x-dream.tech/) serves the website, [help](https://horizon.x-dream.tech/help) and [privacy notice](https://horizon.x-dream.tech/privacy) from the same Worker that handles discovery. Set `HORIZON_SETUP_HOST=horizon.x-dream.tech` in the official build's ignored `.env`. Keep `workers_dev` enabled for installed builds through 97. Both hostnames need to reach the same Worker and Durable Objects. Redirects break discovery and WebSocket connections.

To verify a migration with disposable offers, set `HORIZON_TRIAL_HOST` to the new host and `HORIZON_TRIAL_PEER_HOST` to the original host for `swift test -c release --filter publicSetupTrial`. The test also checks public address discovery. It never opens a desktop.

## Setup for your own builds

For an authorized live check on your own private deployment, use a dedicated test registration. Set `HORIZON_BRIDGE_TEST` to the path of its private configuration file, `HORIZON_TRIAL_HOST` to the approved host and `HORIZON_TRIAL_WAITS=1` to exercise the socket and all four HTTPS wait modes with `swift test -c release --filter syntheticEncryptedFallback`. Keep the key out of command arguments, logs and Git. Use the local fixture first. The remote test creates disposable offers and encrypted test sessions. It consumes service capacity and does not prove cellular reachability.

The discovery-only configuration is for local development. For an independent deployment, choose your own name, enable `workers_dev` and set up your own bindings. Never deploy this file over the combined Horizon service. It omits the Store account migration and rate limiter. The [Store guide](Store/README.md) covers the separate sandbox checks.

Use a Cloudflare account with Workers Free, a workers.dev subdomain, and Wrangler 4. Use the [Workers Free limits](https://developers.cloudflare.com/workers/platform/limits/) and [Durable Objects pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/) to plan your own usage. Do not enable paid billing for this experiment. The limits apply to the whole account and can interrupt discovery.

From this directory, choose your own Worker name in `wrangler.jsonc`. Run `node --test *.test.mjs`, then `npx wrangler@4 deploy --keep-vars` on a new, service-only deployment. For the combined site, first run `python3 Tools/site.py` at the project root. From this service directory use `npx wrangler@4 deploy --keep-vars --assets ../../.build/beta-site` for every deployment. Omitting assets can remove the site. Never serve the source tree. New deployments use the SQLite-compatible Durable Object class. Discovery uses transient room state. Optional pilot registration and notification rate limits use separate storage. The separate encrypted fallback is disabled without an authorized host key.

Set `HORIZON_SETUP_HOST` in the repository’s ignored `.env` to the deployed workers.dev hostname, without a scheme or path. Run `python3 Tools/config.py` at the repo root and rebuild both apps. The public hostname is visible in the built apps. No API token or provider credential belongs in a build. Omitting the hostname disables internet discovery. If you need to suspend a service, check all of its routes and custom domains. Disabling a single hostname leaves the others reachable.

## Optional encrypted fallback

For a private, single-host deployment, run this from the repository root on the host Mac.

```sh
swift Tools/bridge-key.swift "$HOME/Library/Application Support/Horizon/Connection"
```

The helper creates a private host credential in that folder’s owner-only `.env` and prints only the public verification key. Configure that public value as the Worker variable `BRIDGE_KEY`. Keep the public binding in your local deployment configuration when updating the Worker. Losing the binding disables new fallback connections. Never ship the private credential, copy it to the phone or add it to Git. Rotating the binding revokes the previous host for future joins. Multi-customer provisioning is outside this personal trial.

### Private pilot with several Macs

The local pilot supports up to four independently registered Macs. The live beta remains on the single-key setting. Generate a separate credential on each supervised test host as above. Configure the private deployment’s `BRIDGE_KEYS` binding with a JSON array of only the public base64 verification keys. The binding replaces `BRIDGE_KEY` entirely. Remove the old single-key binding when migrating to avoid reauthorizing it later. Empty, malformed, duplicate or oversized lists deny new wait and fallback admissions. Keep these bindings outside version control. Never collect or transfer the host files.

Removing a key blocks future joins using that key after the configuration takes effect. A live session can continue until ended or capped. Revoke a lost viewer in the app as well. Neither the key list nor a service admission grants desktop or Monitor permissions. Test quotas and contact the release owner before expanding beyond the current host. Keep the public service unchanged during local trials.

### Registered host and alert pilot

The public beta retains its existing personal connection key. The separately bound `PILOT_REGISTRY` starts empty. The `v2` migration adds only the SQLite-backed `AlertBudget` class and retains the original `Meeting` class. The registry holds approved host fingerprints and expiring grants. Rate limits hold random event IDs and times. Neither stores phone tokens or task details. No host has been enrolled for notifications during setup.

Use Node with Web Crypto for `node --test *.test.mjs`. With Miniflare 4 or 5 installed, run both `node pilot.integration.mjs` and `node pilot.integration.mjs --production`. They intercept every outgoing request, verify the provider signature with a temporary public key, and exercise the actual Worker with a local registry, SQLite-backed rate limits and 64 isolated rooms. The second run checks the original personal connection before and after the registered pilot. Neither run uses real provider credentials.

**Updating the combined service.** Retain the existing assets or upload the complete allowlisted site, including its security headers. Preserve the original `BRIDGE_KEY`, the private namespace ID for `PILOT_REGISTRY`, both Durable Object bindings and any encrypted provider settings. The checked-in example deliberately omits account-specific IDs. Supply the binding from private configuration on every deploy. Never replace it with `HOST_REGISTRY` on the personal deployment. Check the website, original hostname, current discovery, legacy fallback and the list of bindings after deployment. Do not deploy the example by itself over the live service.

- An isolated pilot uses a read-only `HOST_REGISTRY` KV binding. From the repository root, run `swift Tools/bridge-key.swift .build/isolated-host --register-pilot > .build/pilot-registration.json` to prepare a fresh test enrollment. The private signing key stays in the test directory’s owner-only `.env`. The local registration marker binds the key to the 14-day expiry. Keep both the key and the enrollment out of source control. No upload happens. Never run this against an active personal host.
- The operator independently approves the registration. Records use `host-v1:` plus the public key fingerprint. The worker checks the request signature and the independent wait, bridge or alert permission. An unavailable lookup fails closed. A matching registration never grants access to a Mac. An exclusive `HOST_REGISTRY` disables all legacy lists and takes precedence over the pilot even when a lookup fails. A parallel `PILOT_REGISTRY` requires a distinct host key and is supported alongside the original single `BRIDGE_KEY` only. A personal key cannot submit an alert. Grants longer than 14 days fail admission. Keep pilot keys separate from the legacy list. [KV changes can propagate with a delay](https://developers.cloudflare.com/kv/reference/faq/). Remove device access locally for immediate revocation. A registry change cannot end an open session.
- A test registration only requests alerts when `--task-alerts` is also present. Bind `ALERT_BUDGET` to the SQLite-backed `AlertBudget` class. Set `APNS_ENVIRONMENT`, `APNS_TOPIC`, `APNS_KEY_ID`, `APNS_TEAM_ID` and `APNS_PRIVATE_KEY` as encrypted Worker secrets. Use a production key restricted to the signed iOS companion topic. Use separate credentials and a separate service for sandbox tests. Never put provider credentials in either app, the source tree, command arguments or logs. Automatic customer enrollment and billing verification remain separate work.
- One signed request carries version 1, the environment, eight-byte timestamp, 16-byte event ID and one device token. The provider receives a fixed generic message with no task content. The worker accepts at most four events per minute and 24 per hour per approved pilot host or Store account. It stores a random nonce and timestamp for about an hour. The budget is reserved before delivery. The worker never replays an uncertain send. HTTP 202 means provider acceptance only. The candidate requests an [Apple delivery window](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns) ending five minutes after the earlier of the signed event and receipt, including brief offline periods. Publish the corresponding privacy notice with this change. An accepted message may arrive after cancellation.
- Verify on real phones, review APNs provider authentication and transport, audit logging and prove headroom within [free limits](https://developers.cloudflare.com/workers/platform/limits/) before enabling a hosted trial. Test the phone and Mac switches independently. A local simulator cannot validate Apple delivery or capacity.

### First-time provider setup

Keep the Apple production key restricted to the iOS app. Check the topic and environment in Apple Developer before using the key. After the signed export passes, run `python3 Tools/push_setup.py PATH_TO_IPA PATH_TO_KEY` from the repository root on the release Mac. The original key belongs outside the repository with owner-only access. By default the tool checks the IPA, embedded profile, team, service host and key format locally. It cannot verify Apple’s topic restriction or delivery without Apple.

For an authorized initial setup, use the approved Cloudflare account in `CLOUDFLARE_ACCOUNT_ID` and sign in with temporary Worker script permission. Verify the target Worker and bindings first. For a temporary login from the Mac, use `wrangler login --device --scopes workers_scripts:write --use-keyring`. Confirm the code on the new Cloudflare page against the current Terminal window. This flow does not require a localhost callback. If a request expires, ignore the old tab and start a new device approval. Wait for Terminal to confirm the sign-in before proceeding. Add `--apply --wrangler /absolute/path/to/wrangler` to install all five encrypted settings as one update. The tool blocks an overwrite and checks the returned secret names. A timeout requires inspection of the names before another attempt. Run `wrangler logout` to close the temporary session after the operation, including on failure. Verify that the temporary login is gone with `wrangler auth list`. This operation neither enrolls a Mac nor sends a test. Keep an encrypted backup of the one-time key.

### Plan a supervised batch offline

Review every request independently. A public registration file proves neither ownership nor payment. Run this from the project root against disposable test requests. Keep the input and any output private. This tool does not upload, rotate or revoke anything.

```sh
python3 Tools/enrollment.py .build/pilot-registration.json --pairs 10 --polling-minutes 15 --frames 240000 --other-requests 10000
```

Account for all hosts, including other deployments. Add `--allow-alerts` only for explicitly approved requests and `--save` with a new private JSON path outside the repository to prepare a reviewed batch. An operator must provision separately. The estimate counts first-day listeners, overlap polling and aggregate fallback frames. The operator supplies headroom for other calls. The tool blocks its own export above 80% of the common 100,000 daily request allowance. This is a planning threshold, not a runtime quota. Check [Workers](https://developers.cloudflare.com/workers/platform/limits/), [KV reads](https://developers.cloudflare.com/kv/platform/limits/) and [Durable Objects](https://developers.cloudflare.com/durable-objects/platform/pricing/) separately, including compute, storage and message accounting. A shared account can hit other limits first.

The local integration run opens 64 independently registered rooms concurrently, checks each wake signal and verifies distinct payloads in both directions. It also simulates Apple acceptance, invalidated tokens, provider unavailability, rate limiting, duplicate suppression and registration removal. The separate Node suite exercises 256 simulated rooms over two attempts, including delayed timers and closed sockets. Neither check measures public capacity or real phone delivery.

### How fallback works

A viewer opens `/bridge` with a rotating room and a timestamped 64-byte pairing-authenticated offer. Operation 6 allows opted-in hosts to poll for the offer. The host checks it locally and signs the room and offer for admission. The Worker pairs only the waiting viewer and the matching authorized host. Neither side can ask the service to connect to an arbitrary network destination. The two binary lanes carry the ordinary encrypted control and media connections. There is a 22-second join timeout, then limits of 30 minutes, 512 MiB combined or 240,000 frames. A viewer can issue one new invitation after a clean unanswered timeout, within its original search deadline. This requires a new offer and a fresh pairing check. A peer joining, an admission failure or reaching a session limit rules it out. Workers Free quotas apply separately. Do not enable a paid plan.

## Contract

After Connect the viewer gives local discovery two seconds first. Older viewers can send a check-only request without starting a session. Eligible hosts wait on a signed connection. Without a working wait path, the Mac polls roughly every six seconds while available. Around the five-minute room change, the Mac also checks the adjacent room. Address discovery uses the [Cloudflare STUN endpoint](https://developers.cloudflare.com/realtime/turn/) on UDP 3478. The Mac gathers addresses only after validating a request. While waiting for an answer, the viewer sends a STUN Binding Indication every four seconds to keep its mappings active. Build 28 authenticates direct replies and checks the return path at the actual observed endpoint before switching to QUIC. The checks run between the paired devices and use the same verified endpoints as QUIC. No peer check or session data is sent through the Worker.

The public **GET /privacy** and **HEAD /privacy** routes serve the approved static policy. The HTML needs no scripts or Durable Object binding. Keep the policy in sync with the app and PRIVACY.md. Discovery uses binary **POST /v1**. The separate **/wait** and **/bridge** routes accept WebSocket upgrades. **POST /alert** needs a registered host with an explicit alert grant, a valid request, provider credentials and a rate limiter. The checked-in example alone cannot deliver notifications.

An operation byte and 32-byte room identifier precede any candidate. Integers use network byte order.

| Operation | Payload | Response |
| --- | --- | --- |
| 0 · Legacy Mac poll | Empty | Pending IPv4-only offer or 204 |
| 3 · Current Mac poll | Empty | Pending offer or 204 |
| 1 · Viewer request | Viewer candidate | Mac answer or 204 |
| 2 · Mac response | One family answering the viewer challenge | 204 |

An IPv4 record is 78 bytes. It contains an eight-byte Unix timestamp, four-byte IPv4 address, two-byte UDP port, 16-byte random nonce, 16-byte challenge and 32-byte HMAC. An extended record is 96 bytes. It adds a 16-byte IPv6 address and two-byte port before the HMAC and can omit IPv4 by zeroing both IPv4 fields. A viewer can offer both families. A Mac answers with one offered family. Check-only offers use a separate authenticated purpose, and the host never forwards a check into a session.

Records expire after 15 seconds. Devices check the time, role, response challenge, addresses and HMAC locally. No new request can overwrite an unexpired record. The Mac skips answered offers. A client retries a busy room with a fresh nonce. Eviction can lose an attempt. No storage or relay participates in setup.

Cloudflare can see IP addresses, UDP ports, traffic timing and opaque lookup data. Worker observability and preview URLs are disabled. Provider-level network metadata may still exist. The service never receives pairing secrets, certificate private keys or plaintext session content. With fallback enabled it forwards ciphertext.

## Known limits

- An approved host waits on a signed `/wait` connection. A hint prompts a new authenticated lookup. No waiting connection can forward traffic or grant access. The server rejects browser origins, stale signatures, unexpected content and signatures for a different transport.
  1. A WebSocket returns `ready` and a one-time `check` hint. If the upgrade fails, an empty signed HTTPS POST can receive a stream from the same sleeping room. The first byte is 1, each five-second heartbeat is 0 and a final 2 requests a lookup. Heartbeats stay in the outer Worker. Reads time out after 11 seconds of silence. The stream ends within 345 seconds.
  2. If a proxy delays the first bytes, the Mac can request a 55-second response with `X-HZ-Wait: 4` signed under `Horizon/hold/3/`. The Worker keeps sending heartbeat bytes, but the Mac can read the entire response together. It requires 1, up to eleven zeros and a final 2 or 3. A 3 after a quiet wait renews the listener without waking a session. Truncated and oversized responses fail.
  3. Older services can still complete a 55-second wait with one byte, 2 or 3, using `X-HZ-Wait: 2` signed under `Horizon/hold/1/`. If a gateway drops a long wait after 10 to 68 seconds, a 25-second response uses `X-HZ-Wait: 3` and `Horizon/hold/2/`. Prompt denials skip the shorter wait. Allow seven long or fourteen short requests per uninterrupted room, plus failed routes and rechecks.
  4. With all five listeners unavailable, healthy direct lookups continue every six seconds. Repeated service failures back off to five minutes plus up to twelve seconds of jitter. A successful response resets the delay. A failed direct link keeps the fast retry to find an incoming fallback offer. A new authenticated listener can replace the oldest socket after 30 seconds when both slots are occupied.
- The uninterrupted 24-hour model opens 290 rooms per pairing including two partial rooms. Each additional full day uses 288. Count disconnects, lookups, traffic and retries separately. Compare the [capacity model](Store/README.md) with actual usage before adding pairings. A closed waiting request does not establish whether a viewer connected.
- When a network changes, the HTTP handler listens for the [client disconnect signal](https://developers.cloudflare.com/workers/configuration/compatibility-flags/#enable-request-signal). A buffered connection can leave two wait slots occupied before the close reaches the room. During the first 30 seconds, replacement requires at least one second of age on the oldest slot, the same host on both waits and a signed timestamp newer than both. A room-specific tag and signed time stay on just those sockets. The room never accepts a client-supplied tag. The cap remains two active waits and four total sockets including closing waits. Established desktop sessions are independent.
- Run `node pilot.integration.mjs --production --idle --handoff` with Miniflare installed. This exercises 16 sequences of six waits within the 64 local rooms. It uses a loopback server, disposable registrations and simulated notifications. No remote device is contacted.
- A direct connection needs a compatible address family and a working UDP route. Some carrier mappings and filters prevent all direct paths. The devices’ clocks should agree. QUIC transport reassignment is checked against the selected endpoints, and recovery needs fresh validation.
- Sign-in is unnecessary. Consequently outsiders can also consume the free request allowance. The endpoint has strict message sizes and a short matching window. Quota exhaustion can deny discovery. It cannot authorize remote access.
- Use a non-sensitive test display until independent security and real carrier testing are complete.
