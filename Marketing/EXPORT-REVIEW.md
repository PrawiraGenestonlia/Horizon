# Horizon · encryption review inventory

## Build 114 review record

On 30 December 2026 the owner separately approved “None of the algorithms mentioned above” for the algorithm question on the Mac and companion 1.0 (114) builds. The response was saved on each build. Both changed from Missing Compliance to Ready to Submit before submission. The audio changes affect capture scheduling, buffering and playback. The encryption algorithms and wire format are unchanged from 113. This records the owner's decision for these two builds only.

## Build 113 review record

Build 113 adds a separate, five-second rotating viewer reply using CryptoKit HMAC-SHA256. The LAN reply is a discovery hint. It cannot open a session or grant control. This uses an existing system algorithm with a new message context. The Internet wait change affects request timing and the response header. Neither change replaces the authenticated session handshake. The owner separately confirmed the exact “None of the algorithms mentioned above” selection for both 113 uploads on 30 December. Both answers were recorded in App Store Connect. Each build 113 row then showed Ready to Submit. This does not extend to future versions or other questions.

## Build 112 review record

**1.0 (112) · 30 December 2026.** The owner expressly approved “None of the algorithms mentioned above” for the algorithm question on each build. Both selections were recorded in App Store Connect. Apple cleared the missing compliance flags and accepted both submissions into the review queue. Both apps use encryption. This answer applies to these two builds only.

## What shipped in the submitted build 112

Both distribution files passed the archived SHA-256 checks. The 26 Core and App Swift files importing or referencing CryptoKit, Security or HPKE matched the build 112 source inventory. The counts below refer to the distribution exports. Later changes to local installer names and test fixtures are outside those archives.

The signed local exports for build 112 linked only system dynamic dependencies under `/System/Library/Frameworks` and `/usr/lib`. The Mac app linked 61 distinct paths across its two architectures, the companion 58 and the widget 25. None supplied `ITSAppUsesNonExemptEncryption`. The private release folder contains paths and local binary and package checksums in `Distribution.json`. These describe the locally exported packages. Apple can re-sign or repackage uploads. The library list alone cannot determine export status or rule out compiled-in implementations.

| Scope | Evidence to review |
| --- | --- |
| Mac and phone | Apple Network, Security, CryptoKit and LocalAuthentication. The connection identity uses TLS 1.3. Horizon defines the pairing flow, message formats, channel binding and replay protections. See [Identity](../Sources/Core/Identity.swift), [Pair](../Sources/Core/Pair.swift) and [PrivateSession](../Sources/Core/PrivateSession.swift). |
| End-to-end session | Apple CryptoKit supplies HPKE with the X-Wing suite, AES-GCM, HMAC and key derivation. The application also protects discovery records and control messages. The encrypted fallback carries session traffic. See [discovery](../Sources/Core/LocalNetwork.swift), [input](../Sources/Core/Interaction.swift) and [fallback](../Sources/Core/Fallback.swift). |
| Mac subscription | StoreKit verifies purchases on the Mac. A device-specific P-256 signing key in Keychain authorizes requests for supported hosted features. See [StoreHosting](../Sources/Core/StoreHosting.swift). The companion and widget have no checkout. |
| Widget | Security framework access to the companion’s shared Keychain group for an optional saved health summary. No standalone desktop or payment session. |
| Separate service | Apple’s server library and the service dependencies belong to the separately staged Worker. The client packages contain no provider signing keys. See [service scope and license inventory](../Services/Discovery/Store/README.md). |

## Session protection in build 112

- [Device identity and transport](../Sources/Core/Identity.swift#L85) set TLS 1.3 as the minimum on both the TCP and QUIC paths. Peers authenticate using P-256 identities and SHA-256 certificate fingerprints. [Fallback](../Sources/Core/Fallback.swift#L276) uses the same settings for the connection between the paired devices. Apple negotiates the TLS cipher for each connection. There is no fixed TLS cipher or measured negotiation in this report. Separate HTTPS requests have their own system settings.
- [Media](../Sources/Core/Pair.swift#L432) uses [Apple CryptoKit’s HPKE suite](https://developer.apple.com/documentation/cryptokit/hpke/ciphersuite/xwingmlkem768x25519_sha256_aes_gcm_256) with X-Wing (ML-KEM-768 and X25519), SHA-256 and AES-256-GCM. [Session setup](../Sources/Core/PrivateSession.swift#L1481) uses the library’s key exporter. [Control records](../Sources/Core/Interaction.swift#L120) and [discovery](../Sources/Core/LocalNetwork.swift#L180) call CryptoKit AES-GCM. Authentication and key derivation also use HMAC and HKDF with SHA-256 or SHA-384.
- The code defines its own pairing sequence, transcript binding, service discovery records and authenticated message formats. The client source and package inventory show no separate cipher library or app-written cipher implementation. Consider the protocol as well as the libraries when applying [Apple’s encryption documentation table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/). A TLS version does not establish a legal classification.

## For future builds and territory changes

1. Review the exact submitted versions and proposed territories using Apple’s [export compliance overview](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) and [documentation workflow](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation/). Check the app-defined protocol and its use of Apple implementations independently.
2. Record the authorized determination and any document, reporting or regional requirements privately for each app. Keep identifiers, filing references and account data outside this repository.
3. Have the authorized account holder complete both declarations. Reopen the corresponding records to confirm the resulting processing status before planning any TestFlight installation.
4. Repeat this review if the protocol, included dependencies, export scope or supported regions change. Do not infer an answer from an earlier build or change the property lists solely to clear a prompt.
