namespace Defrost.Core.Models;

public enum GlacierRestoreTier
{
    Expedited,
    Standard,
    Bulk
}

public sealed record RestoreTierOption(
    GlacierRestoreTier Tier,
    string Title,
    string WindowLabel,
    string Description,
    decimal? PricePerGbUsd,
    bool IsSupported);

public static class RestoreTierPolicy
{
    public const int MinRetentionDays = 1;
    public const int MaxRetentionDays = 30;

    public static bool IsTierAllowed(S3StorageClass storageClass, GlacierRestoreTier tier) => storageClass switch
    {
        S3StorageClass.DeepArchive => tier is GlacierRestoreTier.Standard or GlacierRestoreTier.Bulk,
        S3StorageClass.Glacier => tier is GlacierRestoreTier.Expedited or GlacierRestoreTier.Standard or GlacierRestoreTier.Bulk,
        _ => false
    };

    public static IReadOnlyList<RestoreTierOption> GetTierOptions(S3StorageClass storageClass)
    {
        if (storageClass == S3StorageClass.DeepArchive)
        {
            return
            [
                new RestoreTierOption(
                    GlacierRestoreTier.Standard,
                    "Standard (12 hours)",
                    "12h",
                    "Balanced retrieval window for Deep Archive",
                    0.02m,
                    true),
                new RestoreTierOption(
                    GlacierRestoreTier.Bulk,
                    "Bulk (48 hours)",
                    "48h",
                    "Lowest-cost overnight or weekend batch restore",
                    0.0025m,
                    true),
                new RestoreTierOption(
                    GlacierRestoreTier.Expedited,
                    "Expedited (1–5 minutes)",
                    "1–5m",
                    "Available for Glacier Flexible Retrieval only",
                    null,
                    false)
            ];
        }

        var isGlacier = storageClass == S3StorageClass.Glacier;
        return
        [
            new RestoreTierOption(
                GlacierRestoreTier.Standard,
                "Standard (3–5 hours)",
                "3–5h",
                "Balanced retrieval window for Glacier Flexible Retrieval",
                0.01m,
                isGlacier),
            new RestoreTierOption(
                GlacierRestoreTier.Bulk,
                "Bulk (5–12 hours)",
                "5–12h",
                "Lowest-cost batch retrieval for Glacier Flexible Retrieval",
                0.0025m,
                isGlacier),
            new RestoreTierOption(
                GlacierRestoreTier.Expedited,
                "Expedited (1–5 minutes)",
                "1–5m",
                "Urgent retrieval for Glacier Flexible Retrieval objects",
                0.03m,
                isGlacier)
        ];
    }

    public static void ValidateRestoreRequest(S3StorageClass storageClass, GlacierRestoreTier tier, int retentionDays)
    {
        if (!storageClass.RequiresRestore())
        {
            throw new InvalidOperationException(
                $"Objects in {storageClass.ToAwsCode()} are immediately readable and do not require Glacier restoration.");
        }

        if (!IsTierAllowed(storageClass, tier))
        {
            throw new InvalidOperationException(
                $"Restore tier '{tier}' is not supported for storage class {storageClass.ToAwsCode()}.");
        }

        if (retentionDays < MinRetentionDays)
        {
            throw new ArgumentOutOfRangeException(
                nameof(retentionDays),
                retentionDays,
                $"Retention days must be at least {MinRetentionDays}.");
        }
    }

    public static decimal EstimateRetrievalCostUsd(S3StorageClass storageClass, GlacierRestoreTier tier, long sizeBytes)
    {
        if (sizeBytes <= 0 || !IsTierAllowed(storageClass, tier))
        {
            return 0m;
        }

        var ratePerGb = (storageClass, tier) switch
        {
            (S3StorageClass.DeepArchive, GlacierRestoreTier.Standard) => 0.02m,
            (S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk) => 0.0025m,
            (S3StorageClass.Glacier, GlacierRestoreTier.Expedited) => 0.03m,
            (S3StorageClass.Glacier, GlacierRestoreTier.Standard) => 0.01m,
            (S3StorageClass.Glacier, GlacierRestoreTier.Bulk) => 0.0025m,
            _ => 0m
        };

        var sizeGb = (decimal)sizeBytes / 1_073_741_824m;
        return Math.Round(sizeGb * ratePerGb, 4, MidpointRounding.AwayFromZero);
    }

    public static string ToAwsTierName(this GlacierRestoreTier tier) => tier switch
    {
        GlacierRestoreTier.Expedited => "Expedited",
        GlacierRestoreTier.Standard => "Standard",
        GlacierRestoreTier.Bulk => "Bulk",
        _ => "Standard"
    };

    /// <summary>
    /// Returns the upper-bound AWS retrieval SLA window for estimating when a restored
    /// copy will become available.
    /// </summary>
    public static TimeSpan EstimateRestoreDuration(S3StorageClass storageClass, GlacierRestoreTier tier) =>
        (storageClass, tier) switch
        {
            (S3StorageClass.DeepArchive, GlacierRestoreTier.Standard) => TimeSpan.FromHours(12),
            (S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk) => TimeSpan.FromHours(48),
            (S3StorageClass.Glacier, GlacierRestoreTier.Expedited) => TimeSpan.FromMinutes(5),
            (S3StorageClass.Glacier, GlacierRestoreTier.Standard) => TimeSpan.FromHours(5),
            (S3StorageClass.Glacier, GlacierRestoreTier.Bulk) => TimeSpan.FromHours(12),
            _ => TimeSpan.FromHours(12)
        };
}
