using Defrost.Core.Models;
using Defrost.Core.Services;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class AwsProfileDiscoveryAndVaultTests
{
    [Fact]
    public void DiscoverProfiles_ParsesConfigAndCredentialsIniFiles()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"defrost-aws-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        try
        {
            File.WriteAllText(Path.Combine(tempDir, "config"), """
                [default]
                region = us-west-2

                [profile prod-us-west-2]
                sso_session = corp
                sso_account_id = 111122223333
                region = us-west-2

                [profile archive-readonly]
                role_arn = arn:aws:iam::111122223333:role/ReadOnly
                region = us-east-1

                [sso-session corp]
                sso_start_url = https://example.awsapps.com/start
                """);

            File.WriteAllText(Path.Combine(tempDir, "credentials"), """
                [staging-eu-central]
                aws_access_key_id = AKIATESTDUMMYKEY
                aws_secret_access_key = dummy-secret-value
                region = eu-central-1
                """);

            var svc = new AwsProfileDiscoveryService(tempDir);
            var profiles = svc.DiscoverProfiles();

            Assert.Equal(4, profiles.Count);
            Assert.Contains(profiles, p => p.Name == "prod-us-west-2" && p.AuthKind == "SSO" && p.Region == "us-west-2");
            Assert.Contains(profiles, p => p.Name == "staging-eu-central" && p.AuthKind == "IAM" && p.Region == "eu-central-1");
            Assert.Contains(profiles, p => p.Name == "archive-readonly" && p.AuthKind == "Role" && p.Region == "us-east-1");
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }
    }

    [Fact]
    public void DpapiVault_EncryptsSecretsOnDiskAndRoundTrips()
    {
        if (!OperatingSystem.IsWindows())
        {
            return;
        }

        var tempDir = Path.Combine(Path.GetTempPath(), $"defrost-vault-test-{Guid.NewGuid():N}");
        try
        {
            var vault = new DpapiCredentialVaultService(tempDir);
            const string dummySecret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY";
            const string dummyKeyId = "AKIAIOSFODNN7EXAMPLE";
            const string dummyGitHubToken = "github_pat_11EXAMPLETOKENVALUE";

            vault.Save(new AwsProfileConfig
            {
                AuthSource = AwsAuthSource.ExplicitKeys,
                Region = "eu-central-1",
                AccessKeyId = dummyKeyId,
                SecretAccessKey = dummySecret,
                PreferDarkTheme = true,
                AutoCheckUpdates = false,
                IncludePrereleases = true,
                GitHubUpdateToken = dummyGitHubToken
            });

            var rawOnDisk = File.ReadAllText(vault.SettingsFilePath);
            Assert.DoesNotContain(dummySecret, rawOnDisk, StringComparison.Ordinal);
            Assert.DoesNotContain(dummyKeyId, rawOnDisk, StringComparison.Ordinal);
            Assert.DoesNotContain(dummyGitHubToken, rawOnDisk, StringComparison.Ordinal);

            var loaded = vault.Load();
            Assert.Equal(AwsAuthSource.ExplicitKeys, loaded.AuthSource);
            Assert.Equal("eu-central-1", loaded.Region);
            Assert.Equal(dummyKeyId, loaded.AccessKeyId);
            Assert.Equal(dummySecret, loaded.SecretAccessKey);
            Assert.True(loaded.PreferDarkTheme);
            Assert.False(loaded.AutoCheckUpdates);
            Assert.True(loaded.IncludePrereleases);
            Assert.Equal(dummyGitHubToken, loaded.GitHubUpdateToken);
        }
        finally
        {
            if (Directory.Exists(tempDir))
            {
                Directory.Delete(tempDir, recursive: true);
            }
        }
    }
}
