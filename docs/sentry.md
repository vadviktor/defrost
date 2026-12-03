# Defrost — Shared Sentry Error Monitoring

All Defrost clients (**Windows 11**, **Android**, and **macOS**) report crashes, handled exceptions, and traces to a single shared Sentry project so cross-platform issues can be triaged together and filtered by platform.

## Project Details

- **Organization:** `vadviktor-ri` (`https://vadviktor-ri.sentry.io`)
- **Region:** EU (`https://de.sentry.io`)
- **Project:** `defrost`
- **DSN Configuration:** **Never commit the Sentry DSN to this repository.** Provide it at runtime or local release build time via the `SENTRY_DSN` environment variable (or `-SentryDsn` in `windows/scripts/release.ps1`). When `SENTRY_DSN` is unset, Sentry initialization is skipped cleanly.

## Shared Tagging & Privacy Conventions

Every platform client MUST configure:

| Field / Tag | Windows 11 (`windows/`) | Android (`android/`) | macOS (`macos/`) |
| --- | --- | --- | --- |
| `app.name` | `Defrost` | `Defrost` | `Defrost` |
| `app.platform` | `windows-winui3` | `android-compose` | `macos-swiftui` |
| `release` | `defrost-windows@<version>` | `defrost-android@<version>` | `defrost-macos@<version>` |
| `environment` | `development` / `production` | `development` / `production` | `development` / `production` |
| `sendDefaultPii` | `false` | `false` | `false` |

### Credential Scrubbing (Mandatory)
- Never commit Sentry DSNs, auth tokens, or AWS credentials to source or docs.
- Never attach AWS access keys, secret keys, session tokens, or `~/.aws` file contents to Sentry breadcrumbs, contexts, extras, or tags.
- Scrub AWS access key patterns (`AKIA...` / `ASIA...`) in `beforeSend` on every client.

## Platform SDK Reference

### Windows 11 (Implemented)
- Package: `Sentry` (`7.1.0`) in [`windows/Defrost.App/Defrost.App.csproj`](../windows/Defrost.App/Defrost.App.csproj)
- Initialized in `App()` constructor in [`windows/Defrost.App/App.xaml.cs`](../windows/Defrost.App/App.xaml.cs) using `SENTRY_DSN` (runtime environment variable or build-time `AssemblyMetadata("SentryDsn")` injected via `-p:SentryDsn=...` during local releases).
- Uses `IsGlobalModeEnabled = true`, `AutoSessionTracking = true`, `DisableWinUiUnhandledExceptionIntegration()`, and explicit `[SecurityCritical]` `Application.UnhandledException` capture + flush.
- Local release builds: set `$env:SENTRY_DSN` before running `.\windows\scripts\release.ps1` (or pass `-SentryDsn`).

### Android (Planned)
- Dependency: `io.sentry:sentry-android` + `io.sentry.android.gradle` plugin (for automatic ProGuard/R8 mapping upload)
- Read DSN from `local.properties` / `SENTRY_DSN` environment variable into `BuildConfig` (never committed), set `app.platform = "android-compose"`, `sendDefaultPii = false`, and scrub AWS keys in `beforeSend`.

### macOS (Planned)
- Dependency: `sentry-cocoa` via Swift Package Manager (`Sentry`)
- Inject DSN via local `.xcconfig` (gitignored) or `SENTRY_DSN` environment variable, set `app.platform = "macos-swiftui"`, `sendDefaultPii = false`, and upload `.dSYM` bundles on release builds.
