# Defrost

**Defrost** is a multi-platform, platform-native AWS S3 file manager for **macOS**, **Windows 11**, and **Android** (phones and tablets). It combines fast bucket/object browsing, multipart uploads and downloads, fuzzy search, and first-class **Amazon S3 Glacier / Deep Archive restoration** workflows.

## Key Features

- **Bucket & Object Browsing:** Dual-pane commander workflow on desktop (Local Filesystem + Remote S3) and adaptive Material 3 navigation on Android phones and tablets (portrait & landscape).
- **Uploads & Downloads:** Multipart transfers with real-time progress, speed (`MB/s`), queue management, and individual or bulk cancellation.
- **Deep Archive & Glacier Restore ("Defrosting"):** Configure restore tier (`Standard` / `Bulk`, plus `Expedited` for Glacier Flexible Retrieval) and retention days, track `RESTORING` jobs, and download `READY` objects before expiry.
- **Fuzzy Search & Filtering:** Filter across buckets and prefixes by key name, storage class, and restore status.
- **AWS Profiles & Credentials:** Manage multiple AWS profiles, regions, and credentials using each OS's native secure storage.
- **Light & Dark Mode:** Complete platform-native light and dark themes across all three platforms.

## Repository Structure

```text
defrost/
├── android/               # Kotlin + Jetpack Compose (Material 3) + aws-sdk-kotlin
├── macos/                 # Swift + SwiftUI (macOS Tahoe Liquid Glass) + aws-sdk-swift
├── windows/               # C# + WinUI 3 (Fluent 2 / Mica) + AWSSDK.S3
├── docs/
│   ├── design-systems.md  # Design tokens, color palettes, and Stitch artboard catalog
│   └── sentry.md          # Shared Sentry error monitoring project & multi-platform SDK conventions
├── AGENTS.md              # Instructions & conventions for AI coding agents
└── README.md
```

## Design Artboards

All UI artboards, platform design systems, interactive states, and app icon specs are maintained in Google Stitch:

- **Google Stitch Project:** https://stitch.google.com/projects/17822217211794586306
- **Summary & Screen Catalog:** See [`docs/design-systems.md`](docs/design-systems.md)

## Platform Development Setup

### Android (Windows 11 / macOS / Linux)

**Prerequisites:**
- JDK 17+ (`JAVA_HOME`)
- Android SDK (`ANDROID_HOME` with `cmdline-tools`, `platform-tools`, `platforms`, `build-tools`, and `emulator`)
- Gradle (or `./gradlew` once the Android module is initialized)

**Useful CLI commands:**
```powershell
# List installed SDK packages
sdkmanager --list_installed

# List configured Android Virtual Devices (AVDs)
emulator -list-avds

# Launch an emulator
emulator -avd <avd_name>

# Check connected devices / emulators
adb devices
```

### Windows 11

- .NET SDK + Windows App SDK (WinUI 3)
- See [`windows/README.md`](windows/README.md)

### macOS

- macOS with Xcode & Swift toolchain
- See [`macos/README.md`](macos/README.md)

## License

All rights reserved.
