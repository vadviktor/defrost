<#
.SYNOPSIS
    Builds Defrost (Windows 11 WinUI 3) locally, packs a Velopack installer + delta update,
    and uploads the release to GitHub Releases (https://github.com/vadviktor/defrost).

.EXAMPLE
    # Build & publish v0.1.0 to GitHub Releases (uses your authenticated `gh` token):
    .\windows\scripts\release.ps1 -Version 0.1.0

.EXAMPLE
    # Build and pack locally without uploading to GitHub:
    .\windows\scripts\release.ps1 -Version 0.1.0 -SkipUpload
#>
[CmdletBinding()]
param(
    [string]$Version,
    [ValidateSet('win-x64', 'win-arm64')]
    [string]$Runtime = 'win-x64',
    [string]$Channel = 'win',
    [string]$RepoUrl = 'https://github.com/vadviktor/defrost',
    [string]$ReleaseNotes,
    [string]$SentryDsn = $env:SENTRY_DSN,
    [string]$SentryOpRef = 'op://Projects/Defrost/SENTRY DSN',
    [switch]$SkipSentry,
    [switch]$SkipUpload,
    [switch]$Draft,
    [switch]$Prerelease
)

$ErrorActionPreference = 'Stop'

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$windowsDir = Join-Path $repoRoot 'windows'
$appProj = Join-Path $windowsDir 'Defrost.App\Defrost.App.csproj'
$testProj = Join-Path $windowsDir 'Defrost.Core.Tests\Defrost.Core.Tests.csproj'
$iconPath = Join-Path $windowsDir 'Defrost.App\Assets\Defrost.ico'
$splashPath = Join-Path $windowsDir 'Defrost.App\Assets\DefrostIcon.png'
$publishDir = Join-Path $windowsDir "publish\$Runtime"
$releasesDir = Join-Path $windowsDir 'releases'

$platform = if ($Runtime -eq 'win-arm64') { 'ARM64' } else { 'x64' }

# Resolve version from Defrost.App.csproj if not passed explicitly
if ([string]::IsNullOrWhiteSpace($Version)) {
    [xml]$csproj = Get-Content $appProj
    $Version = ($csproj.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($Version)) {
        throw "Could not determine <Version> from $appProj. Pass -Version explicitly (e.g. -Version 0.1.0)."
    }
}

Write-Host "=== Defrost Velopack Local Release ($Version | $Runtime | channel: $Channel) ===" -ForegroundColor Cyan

# 1. Restore local dotnet tools (vpk)
Push-Location $repoRoot
try {
    Write-Host "[1/5] Restoring dotnet tools (vpk)..." -ForegroundColor Yellow
    dotnet tool restore
    if ($LASTEXITCODE -ne 0) { throw "dotnet tool restore failed." }

    # 2. Run unit tests before building a release
    Write-Host "[2/5] Running Defrost.Core unit tests..." -ForegroundColor Yellow
    dotnet test $testProj -c Release
    if ($LASTEXITCODE -ne 0) { throw "Unit tests failed; aborting release." }

    # Resolve GitHub token (needed for downloading previous delta base + uploading to private repo)
    $token = $env:GITHUB_TOKEN
    if ([string]::IsNullOrWhiteSpace($token) -and (Get-Command gh -ErrorAction SilentlyContinue)) {
        $token = (gh auth token 2>$null)
        if ($token) { $token = $token.Trim() }
    }

    if (Test-Path $releasesDir) { Remove-Item -Recurse -Force $releasesDir }
    New-Item -ItemType Directory -Force -Path $releasesDir | Out-Null

    # 3. Download previous release into releasesDir so Velopack generates compact delta patches
    if (-not [string]::IsNullOrWhiteSpace($token)) {
        Write-Host "[3/5] Checking for previous GitHub release to enable delta updates..." -ForegroundColor Yellow
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $dlArgs = @('vpk', 'download', 'github', '--repoUrl', $RepoUrl, '--token', $token, '--channel', $Channel, '--outputDir', $releasesDir)
        if ($Prerelease) { $dlArgs += '--pre' }
        & dotnet @dlArgs
        $ErrorActionPreference = $prevPref
    } else {
        Write-Host "[3/5] Skipping previous release download (no GITHUB_TOKEN / gh auth token found)." -ForegroundColor DarkYellow
    }

    # 4. Publish self-contained Release build
    Write-Host "[4/5] Publishing Defrost ($Runtime, Release, v$Version)..." -ForegroundColor Yellow
    if (Test-Path $publishDir) { Remove-Item -Recurse -Force $publishDir }
    $publishArgs = @(
        'publish', $appProj,
        '-c', 'Release',
        '-r', $Runtime,
        '--self-contained', 'true',
        "-p:Platform=$platform",
        "-p:Version=$Version",
        '-p:PublishSingleFile=false',
        '-o', $publishDir
    )

    $prevSentryEnv = $env:SENTRY_DSN
    try {
        if ($SkipSentry) {
            $env:SENTRY_DSN = $null
            Write-Host "    Skipping Sentry DSN embedding (-SkipSentry)." -ForegroundColor DarkGray
            & dotnet @publishArgs
        }
        elseif (-not [string]::IsNullOrWhiteSpace($SentryDsn) -and -not $SentryDsn.StartsWith('op://')) {
            # Pass via child environment (not CLI args) so the DSN never appears in process args
            $env:SENTRY_DSN = $SentryDsn
            Write-Host "    Embedding build-time Sentry DSN from SENTRY_DSN / -SentryDsn." -ForegroundColor DarkGray
            & dotnet @publishArgs
        }
        elseif (Get-Command op -ErrorAction SilentlyContinue) {
            # Resolve secret directly into dotnet publish's environment via 1Password CLI (`op run`)
            $env:SENTRY_DSN = $SentryOpRef
            Write-Host "    Resolving Sentry DSN at build time via 1Password CLI ($SentryOpRef)..." -ForegroundColor DarkGray
            & op run -- dotnet @publishArgs
        }
        else {
            $env:SENTRY_DSN = $null
            Write-Host "    WARNING: 1Password CLI ('op') not found and SENTRY_DSN is unset; building without Sentry DSN." -ForegroundColor DarkYellow
            & dotnet @publishArgs
        }
    }
    finally {
        $env:SENTRY_DSN = $prevSentryEnv
    }
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed." }

    # Verify compiled WinUI 3 XAML (.xbf) and resource index (.pri) files are present in publish output
    $requiredPublishFiles = @(
        'Defrost.exe',
        'App.xbf',
        'Views\MainWindow.xbf',
        'Themes\DefrostTheme.xbf',
        'Assets\Defrost.ico',
        'Assets\DefrostIcon.png'
    )
    foreach ($rel in $requiredPublishFiles) {
        $full = Join-Path $publishDir $rel
        if (-not (Test-Path $full)) {
            throw "Missing required WinUI 3 asset in publish output: $rel ($full)"
        }
    }
    $priFiles = Get-ChildItem -Path $publishDir -Filter '*.pri' -ErrorAction SilentlyContinue
    if (-not ($priFiles | Where-Object { $_.Name -in @('resources.pri', 'Defrost.pri') })) {
        throw "Missing app PRI resource index (resources.pri / Defrost.pri) in $publishDir"
    }

    # 5. Pack with Velopack (creates Defrost-win-Setup.exe, full/delta .nupkg, releases.win.json)
    Write-Host "[5/5] Packing Velopack release..." -ForegroundColor Yellow
    $packArgs = @(
        'vpk', 'pack',
        '--packId', 'Defrost',
        '--packVersion', $Version,
        '--packTitle', 'Defrost',
        '--packAuthors', 'Defrost',
        '--packDir', $publishDir,
        '--mainExe', 'Defrost.exe',
        '--icon', $iconPath,
        '--splashImage', $splashPath,
        '--channel', $Channel,
        '--runtime', $Runtime,
        '--outputDir', $releasesDir
    )
    if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes) -and (Test-Path $ReleaseNotes)) {
        $packArgs += @('--releaseNotes', $ReleaseNotes)
    }

    & dotnet @packArgs
    if ($LASTEXITCODE -ne 0) { throw "vpk pack failed." }

    Write-Host "Velopack artifacts created in: $releasesDir" -ForegroundColor Green
    Get-ChildItem $releasesDir | Select-Object Name, Length | Format-Table -AutoSize

    if ($SkipUpload) {
        Write-Host "SkipUpload specified — skipping GitHub Release upload." -ForegroundColor Cyan
        return
    }

    if ([string]::IsNullOrWhiteSpace($token)) {
        throw "No GitHub token found. Sign in with 'gh auth login' or set GITHUB_TOKEN, or pass -SkipUpload."
    }

    Write-Host "Uploading Velopack release v$Version to $RepoUrl..." -ForegroundColor Yellow
    $uploadArgs = @(
        'vpk', 'upload', 'github',
        '--repoUrl', $RepoUrl,
        '--token', $token,
        '--outputDir', $releasesDir,
        '--channel', $Channel,
        '--releaseName', "Defrost v$Version",
        '--tag', "v$Version",
        '--merge'
    )
    if (-not $Draft) { $uploadArgs += '--publish' }
    if ($Prerelease) { $uploadArgs += '--pre' }

    & dotnet @uploadArgs
    if ($LASTEXITCODE -ne 0) { throw "vpk upload github failed." }

    Write-Host "=== Released Defrost v$Version to $RepoUrl/releases/tag/v$Version ===" -ForegroundColor Green
}
finally {
    Pop-Location
}
