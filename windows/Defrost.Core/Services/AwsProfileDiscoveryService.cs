using Defrost.Core.Models;

namespace Defrost.Core.Services;

public interface IAwsProfileDiscoveryService
{
    string CredentialsFilePath { get; }
    string ConfigFilePath { get; }
    IReadOnlyList<AwsProfileEntry> DiscoverProfiles();
}

public sealed class AwsProfileDiscoveryService : IAwsProfileDiscoveryService
{
    public string CredentialsFilePath { get; }
    public string ConfigFilePath { get; }

    public AwsProfileDiscoveryService(string? awsDirectory = null)
    {
        var dir = awsDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
            ".aws");
        CredentialsFilePath = Path.Combine(dir, "credentials");
        ConfigFilePath = Path.Combine(dir, "config");
    }

    public IReadOnlyList<AwsProfileEntry> DiscoverProfiles()
    {
        var profiles = new Dictionary<string, Dictionary<string, string>>(StringComparer.OrdinalIgnoreCase);

        MergeIniFile(ConfigFilePath, stripProfilePrefix: true, profiles);
        MergeIniFile(CredentialsFilePath, stripProfilePrefix: false, profiles);

        var result = new List<AwsProfileEntry>(profiles.Count);
        foreach (var (name, values) in profiles.OrderBy(kvp => kvp.Key, StringComparer.OrdinalIgnoreCase))
        {
            values.TryGetValue("region", out var region);
            var authKind = DetermineAuthKind(values);
            result.Add(new AwsProfileEntry(name, region, authKind));
        }

        return result;
    }

    private static string DetermineAuthKind(Dictionary<string, string> values)
    {
        if (values.ContainsKey("sso_start_url") || values.ContainsKey("sso_session") || values.ContainsKey("sso_account_id"))
        {
            return "SSO";
        }

        if (values.ContainsKey("role_arn"))
        {
            return "Role";
        }

        if (values.ContainsKey("aws_access_key_id"))
        {
            return "IAM";
        }

        return "Profile";
    }

    private static void MergeIniFile(
        string filePath,
        bool stripProfilePrefix,
        Dictionary<string, Dictionary<string, string>> target)
    {
        if (!File.Exists(filePath))
        {
            return;
        }

        string? currentSection = null;
        foreach (var rawLine in File.ReadLines(filePath))
        {
            var line = rawLine.Trim();
            if (string.IsNullOrEmpty(line) || line.StartsWith('#') || line.StartsWith(';'))
            {
                continue;
            }

            if (line.StartsWith('[') && line.EndsWith(']'))
            {
                var sectionName = line[1..^1].Trim();
                if (stripProfilePrefix)
                {
                    if (sectionName.StartsWith("sso-session ", StringComparison.OrdinalIgnoreCase))
                    {
                        currentSection = null;
                        continue;
                    }

                    if (sectionName.StartsWith("profile ", StringComparison.OrdinalIgnoreCase))
                    {
                        sectionName = sectionName["profile ".Length..].Trim();
                    }
                }

                if (string.IsNullOrWhiteSpace(sectionName))
                {
                    currentSection = null;
                    continue;
                }

                currentSection = sectionName;
                if (!target.ContainsKey(currentSection))
                {
                    target[currentSection] = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                }

                continue;
            }

            if (currentSection is null)
            {
                continue;
            }

            var eqIndex = line.IndexOf('=');
            if (eqIndex <= 0)
            {
                continue;
            }

            var key = line[..eqIndex].Trim();
            var value = line[(eqIndex + 1)..].Trim();
            if (!string.IsNullOrEmpty(key))
            {
                target[currentSection][key] = value;
            }
        }
    }
}
