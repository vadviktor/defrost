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

## Local Releases & Auto-Updates (Velopack + GitHub Releases)

Defrost uses **Velopack** (`1.2.161`) for installation and automatic delta updates hosted on GitHub Releases (`https://github.com/vadviktor/defrost`).

### Building & Uploading a Release Locally

1. Ensure you are authenticated with GitHub CLI (`gh auth status`) or set `$env:GITHUB_TOKEN`.
2. Run the local release script from the repo root:
   ```powershell
   # Build, run unit tests, generate Velopack Setup + delta .nupkg, and publish to GitHub Releases
   .\windows\scripts\release.ps1 -Version 0.1.0

   # Or pack locally without uploading:
   .\windows\scripts\release.ps1 -Version 0.1.0 -SkipUpload
   ```
3. Install using the generated `windows\releases\Defrost-win-Setup.exe` (or download it from GitHub Releases).

### Automatic Updates

Because `vadviktor/defrost` is a public repository, installed copies of Defrost check GitHub Releases automatically on launch with **no GitHub token required** and prompt with an **Update & Restart** banner whenever a newer version is published. (An optional GitHub token can still be saved in **Settings → App Updates (Velopack)** if you ever want higher GitHub API rate limits.)

## Design Reference

See [`../docs/design-systems.md`](../docs/design-systems.md) and the WinUI 3 artboards in [Google Stitch](https://stitch.google.com/projects/17822217211794586306).
