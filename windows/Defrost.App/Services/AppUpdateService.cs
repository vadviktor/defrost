using System.Reflection;
using Defrost.Core.Models;
using Sentry;
using Velopack;
using Velopack.Sources;

namespace Defrost.App.Services;

public sealed record AppUpdateCheckResult(
    bool IsInstalled,
    bool IsUpdateAvailable,
    string CurrentVersion,
    string? TargetVersion,
    string StatusMessage,
    UpdateInfo? PendingUpdate,
    UpdateManager? Manager);

public sealed class AppUpdateService
{
    public const string GitHubRepoUrl = "https://github.com/vadviktor/defrost";

    public string GetFallbackAssemblyVersion()
    {
        var infoVer = Assembly.GetExecutingAssembly()
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (!string.IsNullOrWhiteSpace(infoVer))
        {
            var plusIdx = infoVer.IndexOf('+');
            return plusIdx > 0 ? infoVer[..plusIdx] : infoVer;
        }

        return Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "0.1.0";
    }

    public static string? ResolveGitHubToken(AwsProfileConfig config)
    {
        if (!string.IsNullOrWhiteSpace(config.GitHubUpdateToken))
        {
            return config.GitHubUpdateToken.Trim();
        }

        var envToken = Environment.GetEnvironmentVariable("DEFROST_GITHUB_TOKEN");
        if (!string.IsNullOrWhiteSpace(envToken))
        {
            return envToken.Trim();
        }

        var ghToken = Environment.GetEnvironmentVariable("GITHUB_TOKEN");
        return string.IsNullOrWhiteSpace(ghToken) ? null : ghToken.Trim();
    }

    public UpdateManager CreateManager(AwsProfileConfig config)
    {
        var token = ResolveGitHubToken(config);
        var source = new GithubSource(GitHubRepoUrl, token, config.IncludePrereleases);
        return new UpdateManager(source);
    }

    public bool IsInstalledViaVelopack(AwsProfileConfig config)
    {
        try
        {
            var mgr = CreateManager(config);
            return mgr.IsInstalled;
        }
        catch
        {
            return false;
        }
    }

    public string GetCurrentVersion(AwsProfileConfig config)
    {
        try
        {
            var mgr = CreateManager(config);
            if (mgr.IsInstalled && mgr.CurrentVersion is not null)
            {
                return mgr.CurrentVersion.ToString();
            }
        }
        catch
        {
            // Fall back to assembly version when running outside an installed Velopack folder
        }

        return GetFallbackAssemblyVersion();
    }

    public async Task<AppUpdateCheckResult> CheckForUpdatesAsync(AwsProfileConfig config)
    {
        var mgr = CreateManager(config);
        var currentVersion = mgr.IsInstalled && mgr.CurrentVersion is not null
            ? mgr.CurrentVersion.ToString()
            : GetFallbackAssemblyVersion();

        if (!mgr.IsInstalled)
        {
            return new AppUpdateCheckResult(
                IsInstalled: false,
                IsUpdateAvailable: false,
                CurrentVersion: currentVersion,
                TargetVersion: null,
                StatusMessage: $"Running local dev build (v{currentVersion}). Install via Defrost-win-Setup.exe to enable automatic Velopack updates.",
                PendingUpdate: null,
                Manager: null);
        }

        try
        {
            var update = await mgr.CheckForUpdatesAsync();
            if (update is null)
            {
                return new AppUpdateCheckResult(
                    IsInstalled: true,
                    IsUpdateAvailable: false,
                    CurrentVersion: currentVersion,
                    TargetVersion: null,
                    StatusMessage: $"You're up to date (v{currentVersion}).",
                    PendingUpdate: null,
                    Manager: mgr);
            }

            var targetVer = update.TargetFullRelease.Version.ToString();
            return new AppUpdateCheckResult(
                IsInstalled: true,
                IsUpdateAvailable: true,
                CurrentVersion: currentVersion,
                TargetVersion: targetVer,
                StatusMessage: $"Defrost v{targetVer} is available (currently on v{currentVersion}).",
                PendingUpdate: update,
                Manager: mgr);
        }
        catch (Exception ex)
        {
            SentrySdk.CaptureException(ex);
            return new AppUpdateCheckResult(
                IsInstalled: true,
                IsUpdateAvailable: false,
                CurrentVersion: currentVersion,
                TargetVersion: null,
                StatusMessage: $"Update check failed: {ex.Message}",
                PendingUpdate: null,
                Manager: null);
        }
    }

    public async Task DownloadAndRestartAsync(
        AppUpdateCheckResult checkResult,
        Action<int>? onProgress = null,
        CancellationToken cancellationToken = default)
    {
        if (checkResult.Manager is null || checkResult.PendingUpdate is null)
        {
            throw new InvalidOperationException("No pending Velopack update is available to install.");
        }

        await checkResult.Manager.DownloadUpdatesAsync(
            checkResult.PendingUpdate,
            progress => onProgress?.Invoke(progress),
            cancellationToken);

        checkResult.Manager.ApplyUpdatesAndRestart(checkResult.PendingUpdate);
    }
}
