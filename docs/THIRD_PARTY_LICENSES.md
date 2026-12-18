# Third-party software and data

The app target links ZIPFoundation (MIT) to inspect TV Time data-export ZIP archives in memory. [`project.yml`](../project.yml) owns the exact version requirement, and the committed shared [`Package.resolved`](../OpenTVTracker.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) owns the resolved revision. ZIPFoundation is Copyright © 2017-2025 Thomas Zoechling and contributors; its license is available in the [upstream repository](https://github.com/weichsel/ZIPFoundation/blob/development/LICENSE).

The remaining app dependencies are Apple system frameworks: SwiftUI, Observation, Foundation, SwiftData, CloudKit, UIKit, UniformTypeIdentifiers, Speech, and WebKit. No third-party binary SDK is embedded.

Development uses XcodeGen through the checksum-verified repository entrypoint. XcodeGen is MIT licensed. The existing iOS build-and-test job runs [SwiftLint](https://github.com/realm/SwiftLint/blob/0.65.0/LICENSE) under its MIT license through the checksum-verified [`.github/scripts/run-swiftlint.sh`](../.github/scripts/run-swiftlint.sh) entrypoint; [`.swiftlint.yml`](../.swiftlint.yml) owns the lint configuration. GitHub Action versions are owned by the workflow manifests in [`.github/workflows`](../.github/workflows).

The optional Bun proxy depends on `node-app-attest` (MIT) for Apple App Attest verification. Its cryptography and CBOR dependency tree includes `asn1js` and `pkijs` (BSD-3-Clause) and `cbor2` (MIT), plus their transitive dependencies recorded in `server/bun.lock`. Distribution of a self-hosted proxy must retain the dependency license notices shipped in `server/node_modules` or the corresponding package archives.

Catalog metadata, artwork, and reviews are sourced from TMDB; streaming provider data is JustWatch-backed through TMDB and is attributed in-app. IMDb is accessed only through user-initiated outbound search links. Malta cinema links point to Eden Cinemas, Embassy Cinemas, and Citadel Cinema official sites. Live showtimes are Embassy-only. Their content is not redistributed by this repository.

# Data sources

- TVmaze API data is licensed under CC BY-SA. Each TVmaze-backed detail screen links to its original TVmaze page.
- TMDB metadata is used only through the operator proxy and is attributed in the app.
- Regional streaming availability returned by TMDB is backed by JustWatch and visibly attributed.
- Embassy Cinemas showtimes link directly to the official booking page for each performance. Eden and Citadel remain official booking links.
