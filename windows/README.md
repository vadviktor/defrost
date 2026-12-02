# Defrost — Windows 11 (WinUI 3)

Native Windows 11 desktop application built with **C#**, **WinUI 3 / Windows App SDK 2.7**, **Fluent 2 / Mica**, and **AWS SDK for .NET (`AWSSDK.S3`)**.

## Solution Structure

```text
windows/
├── Defrost.sln
├── Defrost.Core/          # Models, AWS S3 & Glacier restore client, profile discovery, DPAPI vault, fuzzy search
├── Defrost.App/           # WinUI 3 desktop UI (Fluent 2 Light & Dark themes, all 5 Stitch views)
└── Defrost.Core.Tests/    # xUnit test suite for Glacier restore rules, header parsing, fuzzy search, DPAPI vault
```

## Implemented Screens (Matched to Google Stitch)

1. **Bucket & File Browser (`BrowserPage`)** — Dual-pane Local PC + S3 Bucket commander with `BreadcrumbBar`s, `CommandBar` actions (`Upload to Bucket`, `Download to PC`, `Restore from Glacier`, `Refresh`), uppercase monospace storage-class badges, Glacier `InfoBar`, and bottom transfer status bar.
2. **Transfer & Glacier Status Modal (`TransfersDialog`)** — `ContentDialog` with filter pills (`All`, `Uploads`, `Downloads`, `Glacier`), multipart upload/download progress bars, aggregate throughput, `Cancel` / `Cancel All`, and Deep Glacier restoration status table with 60s auto-polling and one-click `Download` when `Ready`.
3. **File & Bucket Search Filter View (`SearchPage`)** — Cross-bucket fuzzy search (`Ctrl+F`) with character-level match highlights and storage-class filter pills (`All Matches`, `DEEP_ARCHIVE`, `Restored / Ready`, `STANDARD`).
4. **Glacier Restore Configuration (`GlacierRestoreDialog`)** — `ContentDialog` with retrieval tier cards (`Standard`, `Bulk`, and `Expedited` explicitly disabled for `DEEP_ARCHIVE`), retention day stepper + `1d`/`7d`/`14d`/`30d` presets, and live USD retrieval cost estimate.
5. **AWS Credentials & Profile Settings (`SettingsPage`)** — Choose discovered `%USERPROFILE%\.aws` CLI profiles (IAM / SSO / Role) or explicit IAM keys encrypted locally with Windows DPAPI (`CurrentUser`), plus live STS `GetCallerIdentity` credential verification.

## Build, Test, and Run

```powershell
cd windows

# Restore & build (x64)
dotnet restore Defrost.sln -p:Platform=x64
dotnet build Defrost.sln -p:Platform=x64

# Run unit tests
dotnet test Defrost.Core.Tests\Defrost.Core.Tests.csproj

# Launch the WinUI 3 app
dotnet run --project Defrost.App\Defrost.App.csproj -p:Platform=x64
```

## Design Reference

See [`../docs/design-systems.md`](../docs/design-systems.md) and the WinUI 3 artboards in [Google Stitch](https://stitch.google.com/projects/17822217211794586306).
