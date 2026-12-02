# Defrost — Android

Native Android application built with **Kotlin**, **Jetpack Compose**, **Material 3**, and **AWS SDK for Kotlin (`aws-sdk-kotlin`)**.

## Target Form Factors

- **Phone** (e.g., OnePlus Nord 4 — 1240 × 2772, 450 ppi)
- **Tablet Portrait & Landscape** (e.g., OnePlus Pad 3 — 3392 × 2400, 315 ppi, 7:5 aspect ratio)

## Planned Stack

- Kotlin + Coroutines / Flow
- Jetpack Compose + Material 3 Adaptive (`material3-adaptive`)
- `aws.sdk.kotlin:s3` for S3 bucket browsing, multipart transfers, and Glacier/Deep Archive `RestoreObject`
- Android Keystore-backed encrypted credential storage
- WorkManager / Foreground Service for reliable background uploads and downloads

## Design Reference

See [`../docs/design-systems.md`](../docs/design-systems.md) and the Android Material 3 artboards in [Google Stitch](https://stitch.google.com/projects/17822217211794586306).
