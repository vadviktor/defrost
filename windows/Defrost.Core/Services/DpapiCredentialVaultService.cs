using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Defrost.Core.Models;

namespace Defrost.Core.Services;

public interface ICredentialVaultService
{
    string SettingsFilePath { get; }
    AwsProfileConfig Load();
    void Save(AwsProfileConfig config);
}

/// <summary>
/// Persists Defrost profile settings locally while protecting explicit AWS secrets
/// with Windows DPAPI (CurrentUser scope). Never stores secret keys in plaintext.
/// </summary>
public sealed class DpapiCredentialVaultService : ICredentialVaultService
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("Defrost.WinUI3.AwsVault.v1");
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    public string SettingsFilePath { get; }

    public DpapiCredentialVaultService(string? settingsDirectory = null)
    {
        var dir = settingsDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Defrost");
        SettingsFilePath = Path.Combine(dir, "settings.json");
    }

    public AwsProfileConfig Load()
    {
        if (!File.Exists(SettingsFilePath))
        {
            return new AwsProfileConfig();
        }

        try
        {
            var json = File.ReadAllText(SettingsFilePath);
            var stored = JsonSerializer.Deserialize<StoredSettingsDto>(json, JsonOptions);
            if (stored is null)
            {
                return new AwsProfileConfig();
            }

            return new AwsProfileConfig
            {
                AuthSource = stored.AuthSource,
                ActiveProfileName = string.IsNullOrWhiteSpace(stored.ActiveProfileName) ? "default" : stored.ActiveProfileName,
                Region = string.IsNullOrWhiteSpace(stored.Region) ? "us-west-2" : stored.Region,
                AccessKeyId = UnprotectString(stored.ProtectedAccessKeyId),
                SecretAccessKey = UnprotectString(stored.ProtectedSecretAccessKey),
                SessionToken = UnprotectString(stored.ProtectedSessionToken),
                CustomServiceUrl = stored.CustomServiceUrl ?? string.Empty,
                PreferDarkTheme = stored.PreferDarkTheme,
                AutoCheckUpdates = stored.AutoCheckUpdates ?? true,
                IncludePrereleases = stored.IncludePrereleases,
                GitHubUpdateToken = UnprotectString(stored.ProtectedGitHubUpdateToken)
            };
        }
        catch
        {
            return new AwsProfileConfig();
        }
    }

    public void Save(AwsProfileConfig config)
    {
        var dir = Path.GetDirectoryName(SettingsFilePath);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }

        var dto = new StoredSettingsDto
        {
            AuthSource = config.AuthSource,
            ActiveProfileName = config.ActiveProfileName,
            Region = config.Region,
            ProtectedAccessKeyId = ProtectString(config.AccessKeyId),
            ProtectedSecretAccessKey = ProtectString(config.SecretAccessKey),
            ProtectedSessionToken = ProtectString(config.SessionToken),
            CustomServiceUrl = config.CustomServiceUrl,
            PreferDarkTheme = config.PreferDarkTheme,
            AutoCheckUpdates = config.AutoCheckUpdates,
            IncludePrereleases = config.IncludePrereleases,
            ProtectedGitHubUpdateToken = ProtectString(config.GitHubUpdateToken)
        };

        var json = JsonSerializer.Serialize(dto, JsonOptions);
        File.WriteAllText(SettingsFilePath, json);
    }

    private static string? ProtectString(string? plaintext)
    {
        if (string.IsNullOrEmpty(plaintext))
        {
            return null;
        }

        var bytes = Encoding.UTF8.GetBytes(plaintext);
        if (OperatingSystem.IsWindows())
        {
            var protectedBytes = ProtectWindows(bytes);
            return Convert.ToBase64String(protectedBytes);
        }

        throw new PlatformNotSupportedException("DPAPI credential protection requires Windows.");
    }

    private static string UnprotectString(string? encoded)
    {
        if (string.IsNullOrWhiteSpace(encoded))
        {
            return string.Empty;
        }

        var protectedBytes = Convert.FromBase64String(encoded);
        if (OperatingSystem.IsWindows())
        {
            var bytes = UnprotectWindows(protectedBytes);
            return Encoding.UTF8.GetString(bytes);
        }

        throw new PlatformNotSupportedException("DPAPI credential protection requires Windows.");
    }

    [SupportedOSPlatform("windows")]
    private static byte[] ProtectWindows(byte[] data) =>
        ProtectedData.Protect(data, Entropy, DataProtectionScope.CurrentUser);

    [SupportedOSPlatform("windows")]
    private static byte[] UnprotectWindows(byte[] data) =>
        ProtectedData.Unprotect(data, Entropy, DataProtectionScope.CurrentUser);

    private sealed class StoredSettingsDto
    {
        public AwsAuthSource AuthSource { get; set; }
        public string ActiveProfileName { get; set; } = "default";
        public string Region { get; set; } = "us-west-2";
        public string? ProtectedAccessKeyId { get; set; }
        public string? ProtectedSecretAccessKey { get; set; }
        public string? ProtectedSessionToken { get; set; }
        public string? CustomServiceUrl { get; set; }
        public bool PreferDarkTheme { get; set; }
        public bool? AutoCheckUpdates { get; set; }
        public bool IncludePrereleases { get; set; }
        public string? ProtectedGitHubUpdateToken { get; set; }
    }
}
