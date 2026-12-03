# Defrost — macOS (SwiftUI + Liquid Glass)

Native macOS application built with **Swift**, **SwiftUI** (macOS Tahoe Liquid Glass with seamless macOS 14+ material fallback), **AWS SDK for Swift (`aws-sdk-swift`)**, **Sparkle 2**, and **Sentry**.

## Project Structure

```text
macos/
├── project.yml                # XcodeGen specification (generates Defrost.xcodeproj)
├── Defrost.xcodeproj/         # Generated Xcode project
├── DefrostCore/               # Models, AWS S3 & STS client, Glacier policy, Restore parser, fuzzy search, Keychain vault, local cache
├── Defrost/                   # SwiftUI macOS app (Liquid Glass Light & Dark themes, all 5 Stitch views, Sparkle, Sentry)
├── DefrostCoreTests/          # XCTest unit test suite
└── scripts/
    ├── setup_sparkle_keys.py  # One-time EdDSA keypair setup in macOS Keychain + 1Password SDK backup/restore
    └── release.py             # Local build, test, Sparkle EdDSA signing, 1Password SDK secrets, appcast.xml & GitHub Release publisher
```

## Implemented Screens (Matched to Google Stitch)

1. **Bucket & File Browser (`BrowserView`)** — Dual-pane Local Mac + S3 Bucket commander with floating `228pt` Liquid Glass sidebar, capsule toolbar (`Upload to Bucket`, `Download to Mac`, `Restore from Glacier`, `Refresh`, `Search ⌘F`), POSIX & S3 breadcrumbs, quick filter pills, Glacier status banner, and bottom transfer/Glacier dock.
2. **Transfers & Glacier Status Modal (`TransfersSheetView`)** — Filter pills (`All`, `Uploads`, `Downloads`, `Glacier`), multipart upload & streaming download progress bars, `Cancel` / `Cancel All`, and Deep Glacier restoration table with 60s auto-polling and one-click `Download to Mac` when `Ready`.
3. **File & Bucket Search Filter View (`SearchView`)** — Cross-bucket fuzzy search (`⌘F`) with character-level match highlighting, persisted local index age, bucket scope picker, and storage-class filter pills (`All`, `DEEP_ARCHIVE`, `Restored / Ready`, `STANDARD`).
4. **Glacier Restore Configuration (`GlacierRestoreSheetView`)** — Retrieval tier cards (`Standard`, `Bulk`, and `Expedited` explicitly disabled for `DEEP_ARCHIVE`), retention day stepper (1–30 days) + `1d`/`7d`/`14d`/`30d` presets, and live USD cost estimate.
5. **AWS Credentials, Profile & Update Settings (`SettingsView`)** — Named `~/.aws/credentials` & `~/.aws/config` profile discovery (IAM / SSO / Role) or explicit IAM keys encrypted in **macOS Keychain**, live STS `GetCallerIdentity` test, Appearance (System / Light / Dark), and **Sparkle Software Updates**.

## Build, Test, and Run Locally

Prerequisites: Xcode (16+), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), [uv](https://docs.astral.sh/uv/) (`brew install uv`), GitHub CLI (`brew install gh`), and 1Password Desktop App with **Settings → Developer → Integrate with other apps** enabled.

```bash
cd macos

# Regenerate Xcode project if project.yml changed
xcodegen generate

# Run unit tests
xcodebuild test -project Defrost.xcodeproj -scheme Defrost -destination "platform=macOS" -skipPackagePluginValidation -only-testing:DefrostCoreTests

# Open in Xcode
open Defrost.xcodeproj
```

## Local Releases & Sparkle Auto-Updates (GitHub Releases — No CI/GitHub Actions)

Defrost on macOS uses **Sparkle 2** with **EdDSA** cryptographic signatures. Every build, signature, `appcast.xml` update, and GitHub Release upload runs **strictly on your own Mac**.

### 1. One-Time Sparkle Keypair Setup (macOS Keychain + 1Password SDK Backup)

```bash
# Creates/reuses the EdDSA keypair in your local macOS Keychain (account: defrost)
# AND backs up SPARKLE PUBLIC KEY + concealed SPARKLE PRIVATE KEY into
# 1Password (vault: Projects, item: Defrost — alongside SENTRY DSN) via onepassword-sdk:
./macos/scripts/setup_sparkle_keys.py

# On a new Mac later, restore the private key from 1Password into Keychain:
./macos/scripts/setup_sparkle_keys.py --restore-from-1password
```

The private key is stored only in your local macOS Login Keychain and your encrypted 1Password vault — it is never printed to stdout, never passed in CLI arguments, and never committed to git. If you ever run `./macos/scripts/release.py` on a Mac where the key isn't in Keychain yet, `release.py` automatically streams the private key from 1Password via `onepassword-sdk` directly into `sign_update --ed-key-file -` via stdin.

### 2. Build, Sign, and Publish a New Version Locally

Ensure you are authenticated with GitHub CLI (`gh auth login`). `release.py` uses PEP 723 inline dependencies (`uv run --script`) and the official `onepassword-sdk` (`DesktopAuth`) to read `SENTRY DSN` and Sparkle keys without writing secrets to git.

```bash
# Build Release .app, run unit tests, sign with Sparkle EdDSA, update appcast.xml,
# and upload Defrost-macos-0.1.0.zip + .dmg + appcast.xml to GitHub Releases:
./macos/scripts/release.py --version 0.1.0

# Build and package locally without uploading to GitHub:
./macos/scripts/release.py --version 0.1.0 --skip-upload

# Optional Developer ID signing + Apple notarization:
./macos/scripts/release.py \
  --version 0.1.0 \
  --codesign-identity "Developer ID Application: Your Name (TEAMID)" \
  --notary-profile "defrost-notary"
```

### How Sparkle Updates Work Alongside Windows Releases

- Release archives (`Defrost-macos-<Version>.zip` and `.dmg`) are attached to the versioned GitHub Release `v<Version>` (coexisting cleanly with Windows Velopack assets on the same tag).
- `appcast.xml` is published to the rolling `macos-appcast` GitHub Release asset (`https://github.com/vadviktor/defrost/releases/download/macos-appcast/appcast.xml`), so Windows-only releases never break the macOS Sparkle feed.
- Installed copies of Defrost check the feed automatically in the background (or via **Defrost → Check for Updates…** / **Settings → General & Updates**), verify the EdDSA signature, download the update from GitHub Releases, and relaunch.
