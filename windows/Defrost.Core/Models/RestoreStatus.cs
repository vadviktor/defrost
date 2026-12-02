using System.Globalization;
using System.Text.RegularExpressions;

namespace Defrost.Core.Models;

public enum RestoreState
{
    NotArchived,
    Frozen,
    Restoring,
    Ready
}

public sealed record RestoreInfo(
    RestoreState State,
    DateTimeOffset? ExpiryDateUtc = null,
    string? RawHeader = null)
{
    public bool IsDownloadable => State is RestoreState.NotArchived or RestoreState.Ready;

    public string FormatRemainingWindow(DateTimeOffset? nowUtc = null)
    {
        if (State != RestoreState.Ready || ExpiryDateUtc is null)
        {
            return string.Empty;
        }

        var remaining = ExpiryDateUtc.Value - (nowUtc ?? DateTimeOffset.UtcNow);
        if (remaining <= TimeSpan.Zero)
        {
            return "Expired";
        }

        if (remaining.TotalDays >= 1)
        {
            return $"{(int)Math.Ceiling(remaining.TotalDays)}d";
        }

        if (remaining.TotalHours >= 1)
        {
            return $"{(int)Math.Ceiling(remaining.TotalHours)}h";
        }

        return $"{Math.Max(1, (int)Math.Ceiling(remaining.TotalMinutes))}m";
    }
}

public static partial class RestoreHeaderParser
{
    [GeneratedRegex(@"ongoing-request\s*=\s*""(?<val>true|false)""", RegexOptions.IgnoreCase)]
    private static partial Regex OngoingRequestRegex();

    [GeneratedRegex(@"expiry-date\s*=\s*""(?<val>[^""]+)""", RegexOptions.IgnoreCase)]
    private static partial Regex ExpiryDateRegex();

    /// <summary>
    /// Parses the S3 HeadObject/GetObject "Restore" header combined with the object's storage class.
    /// </summary>
    public static RestoreInfo Parse(S3StorageClass storageClass, string? restoreHeader, DateTimeOffset? nowUtc = null)
    {
        if (!storageClass.RequiresRestore())
        {
            return new RestoreInfo(RestoreState.NotArchived, null, restoreHeader);
        }

        if (string.IsNullOrWhiteSpace(restoreHeader))
        {
            return new RestoreInfo(RestoreState.Frozen, null, null);
        }

        var ongoingMatch = OngoingRequestRegex().Match(restoreHeader);
        if (!ongoingMatch.Success)
        {
            return new RestoreInfo(RestoreState.Frozen, null, restoreHeader);
        }

        var isOngoing = string.Equals(ongoingMatch.Groups["val"].Value, "true", StringComparison.OrdinalIgnoreCase);
        if (isOngoing)
        {
            return new RestoreInfo(RestoreState.Restoring, null, restoreHeader);
        }

        DateTimeOffset? expiry = null;
        var expiryMatch = ExpiryDateRegex().Match(restoreHeader);
        if (expiryMatch.Success)
        {
            var rawDate = expiryMatch.Groups["val"].Value.Trim();
            if (DateTimeOffset.TryParse(
                    rawDate,
                    CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal,
                    out var parsed))
            {
                expiry = parsed;
            }
        }

        var referenceNow = nowUtc ?? DateTimeOffset.UtcNow;
        if (expiry is not null && expiry.Value <= referenceNow)
        {
            return new RestoreInfo(RestoreState.Frozen, expiry, restoreHeader);
        }

        return new RestoreInfo(RestoreState.Ready, expiry, restoreHeader);
    }
}
