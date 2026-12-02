# Defrost — Windows 11

Native Windows 11 application built with **C#**, **WinUI 3 / Windows App SDK** (Fluent 2 / Mica), and **AWS SDK for .NET (`AWSSDK.S3`)**.

## Planned Stack

- .NET + WinUI 3 (`NavigationView`, `CommandBar`, `BreadcrumbBar`, `ContentDialog`, dual-pane Local PC / Remote S3 commander)
- `AWSSDK.S3` + `AWSSDK.SSO` / `AWSSDK.SecurityToken`
- Windows Credential Manager & shared `%USERPROFILE%\.aws` profile support
- MSIX packaging via `winapp` CLI / Visual Studio

## Design Reference

See [`../docs/design-systems.md`](../docs/design-systems.md) and the WinUI 3 artboards in [Google Stitch](https://stitch.google.com/projects/17822217211794586306).
