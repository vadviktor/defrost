# AGENTS.md — Defrost

Guidelines for AI coding agents and contributors working on **Defrost**.

## Project Overview

**Defrost** is a multi-platform AWS S3 file manager for **macOS**, **Windows 11**, and **Android** (phones and tablets). It supports browsing buckets/prefixes, fuzzy search & filtering, uploading and downloading files (including multipart transfers), managing AWS credential profiles, and restoring ("defrosting") objects from **Amazon S3 Glacier Flexible Retrieval** and **S3 Glacier Deep Archive**.

## Monorepo Architecture

Defrost uses **platform-native UI** and **platform-native AWS SDKs** so every target feels first-class and matches its dedicated design system:

| Directory | Platform | UI Framework | Design System | AWS SDK |
| --- | --- | --- | --- | --- |
| `android/` | Android (Phone & Tablet) | Kotlin + Jetpack Compose | Material 3 (Material You) | `aws-sdk-kotlin` (`s3`) |
| `macos/` | macOS (Tahoe / macOS 26+) | Swift + SwiftUI | macOS Liquid Glass (dual-pane) | `aws-sdk-swift` (`AWSS3`) |
| `windows/` | Windows 11 | C# + WinUI 3 (Windows App SDK) | Fluent 2 / Mica (dual-pane) | `AWSSDK.S3` (.NET) |
| `docs/` | Shared | Architecture & design references | Stitch design specs | — |

## Design Source of Truth (Google Stitch)

All artboards and design tokens live in Google Stitch:

- **Stitch Project URL:** `https://stitch.google.com/projects/17822217211794586306`
- **Stitch Project Resource:** `projects/17822217211794586306`
- **Local Reference:** See [`docs/design-systems.md`](docs/design-systems.md) for the complete screen catalog, platform tokens, color palettes (light & dark), typography, and spacing specs.

### Working with Stitch Artboards

1. Before building or modifying a screen, fetch the exact artboard via Stitch MCP (`get_screen` / `list_screens`) so layout, visual hierarchy, spacing, and interactive states match the spec.
2. **Naming note:** Some older Stitch artboard labels still say `StrataS3` (the initial codename). Always use **Defrost** in code, bundle IDs, window titles, strings, and docs.
3. Implement both **Light** and **Dark** themes for every screen using each platform's Stitch palette.
4. Respect platform-native copy and conventions:
   - macOS: `Download to Mac`, POSIX paths (`/Users/...`), `⌘` shortcuts, Liquid Glass sidebar & capsule toolbar.
   - Windows 11: `Download to PC`, Windows paths (`C:\Users\...`), `Ctrl` / `F5` shortcuts, `NavigationView`, `CommandBar`, `BreadcrumbBar`, `ContentDialog`.
   - Android: `Download to Phone` / `Download`, Android storage paths (`/storage/emulated/0/Download/Defrost/`), adaptive layouts across Phone (`390dp`), Tablet Portrait (`768dp`), and Tablet Landscape (`1280dp`), `TopAppBar`, `NavigationBar` / `NavigationRail`, `FAB`, `ModalBottomSheet`, minimum `48dp` touch targets.
5. Use **monospace + tabular numerals** (`tabular-nums`) for S3 URIs, storage class codes, byte counts, transfer speeds, progress percentages, and timestamps.

## AWS S3 & Glacier Deep Archive Rules

Follow these domain invariants across all three clients:

1. **Storage Classes:** Display exact AWS storage class codes (`STANDARD`, `STANDARD_IA`, `ONEZONE_IA`, `INTELLIGENT_TIERING`, `GLACIER_IR`, `GLACIER`, `DEEP_ARCHIVE`) in uppercase monospace badges.
2. **Glacier & Deep Archive Restore Semantics:**
   - Objects in `GLACIER` (Glacier Flexible Retrieval) and `DEEP_ARCHIVE` (Glacier Deep Archive) cannot be downloaded directly with `GetObject` until restored via `RestoreObject`.
   - Objects in `GLACIER_IR` (Glacier Instant Retrieval) are immediately readable and do **not** require `RestoreObject`.
   - **Restore Tiers:**
     - `GLACIER`: supports `Expedited` (1–5 min), `Standard` (3–5 hrs), `Bulk` (5–12 hrs).
     - `DEEP_ARCHIVE`: supports **only** `Standard` (12 hrs) and `Bulk` (48 hrs). **Never** allow `Expedited` for `DEEP_ARCHIVE` objects.
   - **Restore Retention (`Days`):** Require a positive integer (e.g., 1–30 days) specifying how long the temporary restored copy remains downloadable.
   - **Restore Status Detection:** Inspect `HeadObject` response's `Restore` header:
     - Absent on archived object → **Frozen** (restore required).
     - `ongoing-request="true"` → **Restoring** (`RESTORING`, amber/warning semantic state).
     - `ongoing-request="false", expiry-date="..."` → **Ready** (`READY`, green/success semantic state; display expiration time and enable download).
3. **Transfers:**
   - Support multipart upload for large files and resumable/cancellable transfer queues with per-file progress, byte counts, throughput (`MB/s`), and `Cancel` / `Cancel All`.
   - Never block the UI thread on S3 network I/O or local filesystem enumeration.
4. **Credentials & Security:**
   - **Never** hardcode or commit AWS access keys, secret keys, session tokens, or `~/.aws` files.
   - Desktop apps (macOS & Windows) should support named AWS CLI profiles (`~/.aws/config` and `~/.aws/credentials`), custom S3 endpoints/regions, and OS-native secret storage (macOS Keychain / Windows Credential Manager).
   - Android should store credentials exclusively in Android Keystore-backed encrypted storage and never log secret keys or session tokens.
5. **Error Monitoring (Sentry):**
   - All three platforms report errors and traces to the shared Sentry project `vadviktor-ri/defrost` (EU region — see [`docs/sentry.md`](docs/sentry.md) for SDK conventions).
   - **Never** commit the Sentry DSN or Sentry auth tokens to source or docs; inject via `SENTRY_DSN` at runtime or local release build time.
   - Always set `app.name = "Defrost"`, `app.platform` (`windows-winui3` / `android-compose` / `macos-swiftui`), `release`, `environment`, `sendDefaultPii = false`, and scrub AWS keys in `beforeSend`.

## Development & Verification Expectations

### Android (`android/`)
- **Toolchain:** JDK 17+, Android SDK (`ANDROID_HOME`), Gradle (`./gradlew` once scaffolded).
- **Build & Test:**
  ```powershell
  cd android
  .\gradlew testDebugUnitTest
  .\gradlew assembleDebug
  ```
- **Target Devices / Emulators:** Verify adaptive phone and tablet layouts (including landscape) on Android emulators matching OnePlus phone and OnePlus Pad 3 form factors.

### macOS (`macos/`)
- **Toolchain:** Xcode / Swift toolchain on macOS.
- **Build & Test:** `swift test` or `xcodebuild test` once scaffolded.

### Windows 11 (`windows/`)
- **Toolchain:** .NET SDK + Windows App SDK / WinUI 3 (`winapp` CLI or `dotnet build`).
- **Build & Test:** `dotnet build` and `dotnet test` once scaffolded.

## Git & Contribution Conventions

- Keep platform changes scoped to their directory (`android/`, `macos/`, `windows/`) and shared specs in `docs/`.
- Use concise, imperative commit messages (e.g., `android: add Glacier restore bottom sheet`).
- Before completing a task, run the relevant platform's build and unit tests and confirm zero compiler warnings or test failures introduced by your changes.
