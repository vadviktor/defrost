using CommunityToolkit.Mvvm.ComponentModel;
using Defrost.Core.Models;
using Defrost.Core.Services;

namespace Defrost.App.ViewModels;

public sealed record BreadcrumbSegment(string Label, string TargetPath);

public enum StatusBadgeKind
{
    Neutral,
    Glacier,
    Restoring,
    Ready
}

public sealed class LocalFileRowVm
{
    public LocalFileItem Model { get; }
    public string Name => Model.Name;
    public bool IsDirectory => Model.IsDirectory;
    public string SizeText => Model.IsDirectory ? "—" : FormattingHelpers.FormatBytes(Model.SizeBytes);
    public string ModifiedText => FormattingHelpers.FormatRelativeTimestamp(Model.LastModified);
    public string IconGlyph => Model.IsDirectory ? "\uE8B7" : PickFileGlyph(Model.Name);

    public LocalFileRowVm(LocalFileItem model) => Model = model;

    internal static string PickFileGlyph(string fileName)
    {
        var ext = Path.GetExtension(fileName).ToLowerInvariant();
        return ext switch
        {
            ".mp4" or ".mov" or ".mkv" or ".avi" => "\uE8B2", // Video
            ".wav" or ".mp3" or ".flac" or ".aac" => "\uE8D6", // Audio
            ".json" or ".xml" or ".yaml" or ".yml" or ".csv" => "\uE943", // Code/Data
            ".zip" or ".tar" or ".gz" or ".7z" => "\uF012", // Archive
            ".png" or ".jpg" or ".jpeg" or ".webp" or ".svg" => "\uEB9F", // Image
            _ => "\uE8A5" // Document
        };
    }
}

public sealed class S3ObjectRowVm
{
    public S3ObjectItem Model { get; }
    public string DisplayName => Model.DisplayName;
    public string Key => Model.Key;
    public string BucketName => Model.BucketName;
    public bool IsPrefix => Model.IsPrefix;
    public string SizeText => Model.IsPrefix ? "—" : FormattingHelpers.FormatBytes(Model.SizeBytes);
    public string IconGlyph => Model.IsPrefix ? "\uE8B7" : LocalFileRowVm.PickFileGlyph(Model.DisplayName);
    public bool CanDownload => Model.CanDownloadDirectly;
    public bool CanRestore => Model.CanStartRestore;

    public string BadgeText { get; }
    public string BadgeGlyph { get; }
    public StatusBadgeKind BadgeKind { get; }

    public S3ObjectRowVm(S3ObjectItem model)
    {
        Model = model;
        if (model.IsPrefix)
        {
            BadgeText = "Prefix";
            BadgeGlyph = string.Empty;
            BadgeKind = StatusBadgeKind.Neutral;
        }
        else if (model.RestoreInfo.State == RestoreState.Restoring)
        {
            BadgeText = "Restoring";
            BadgeGlyph = "\uE916"; // Clock / Hourglass
            BadgeKind = StatusBadgeKind.Restoring;
        }
        else if (model.RestoreInfo.State == RestoreState.Ready)
        {
            var rem = model.RestoreInfo.FormatRemainingWindow();
            BadgeText = string.IsNullOrEmpty(rem) ? "Ready" : $"Ready ({rem})";
            BadgeGlyph = "\uE73E"; // Checkmark
            BadgeKind = StatusBadgeKind.Ready;
        }
        else if (model.StorageClass.RequiresRestore())
        {
            BadgeText = model.StorageClass.ToAwsCode();
            BadgeGlyph = "\uE9CA"; // Snowflake / Cold
            BadgeKind = StatusBadgeKind.Glacier;
        }
        else
        {
            BadgeText = model.StorageClass.ToAwsCode();
            BadgeGlyph = string.Empty;
            BadgeKind = StatusBadgeKind.Neutral;
        }
    }
}

public sealed partial class TransferJobRowVm : ObservableObject
{
    public TransferJob Model { get; }

    public Guid Id => Model.Id;
    public TransferDirection Direction => Model.Direction;
    public string FileName => Model.FileName;
    public string IconGlyph => LocalFileRowVm.PickFileGlyph(Model.FileName);

    public string Subtitle
    {
        get
        {
            if (Model.Direction == TransferDirection.Upload)
            {
                var part = Model.MultipartPartSizeMb is int mb ? $" · Multipart ({mb} MB parts)" : string.Empty;
                return $"→ s3://{Model.BucketName}/{Model.ObjectKey}{part}";
            }

            var targetDir = Path.GetDirectoryName(Model.LocalPath) ?? Model.LocalPath;
            return $"s3://{Model.BucketName}/{Model.ObjectKey} → {targetDir}";
        }
    }

    [ObservableProperty]
    public partial double ProgressPercent { get; set; }

    [ObservableProperty]
    public partial string ProgressLabel { get; set; } = "0%";

    [ObservableProperty]
    public partial string BytesSummary { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string SpeedAndEta { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string StateLabel { get; set; } = "Queued";

    [ObservableProperty]
    public partial bool IsActive { get; set; } = true;

    [ObservableProperty]
    public partial bool IsCompleted { get; set; }

    [ObservableProperty]
    public partial bool IsFailedOrCancelled { get; set; }

    public TransferJobRowVm(TransferJob model)
    {
        Model = model;
        SyncFromModel();
    }

    public void SyncFromModel()
    {
        ProgressPercent = Model.ProgressPercent;
        ProgressLabel = $"{(int)Math.Round(Model.ProgressPercent)}%";
        BytesSummary = Model.TotalBytes > 0
            ? $"{FormattingHelpers.FormatBytes(Model.TransferredBytes)} of {FormattingHelpers.FormatBytes(Model.TotalBytes)}"
            : FormattingHelpers.FormatBytes(Model.TransferredBytes);

        IsActive = Model.State is TransferState.Queued or TransferState.InProgress;
        IsCompleted = Model.State == TransferState.Completed;
        IsFailedOrCancelled = Model.State is TransferState.Failed or TransferState.Cancelled;

        if (Model.State == TransferState.Completed)
        {
            StateLabel = Model.Direction == TransferDirection.Upload ? "Uploaded" : "Downloaded";
            SpeedAndEta = FormattingHelpers.FormatBytes(Model.TotalBytes);
        }
        else if (Model.State == TransferState.Cancelled)
        {
            StateLabel = "Cancelled";
            SpeedAndEta = "Cancelled";
        }
        else if (Model.State == TransferState.Failed)
        {
            StateLabel = "Failed";
            SpeedAndEta = Model.ErrorMessage ?? "Transfer failed";
        }
        else
        {
            StateLabel = Model.State == TransferState.Queued ? "Queued" : "In Progress";
            var remaining = Math.Max(0, Model.TotalBytes - Model.TransferredBytes);
            SpeedAndEta = $"{FormattingHelpers.FormatSpeed(Model.SpeedBytesPerSecond)} · {FormattingHelpers.FormatEta(remaining, Model.SpeedBytesPerSecond)}";
        }
    }
}

public sealed partial class GlacierRestoreRowVm : ObservableObject
{
    public GlacierRestoreJob Model { get; }

    public string FileName => Model.FileName;
    public string BucketName => Model.BucketName;
    public string ObjectKey => Model.ObjectKey;
    public string MetaSubtitle => $"{Model.BucketName} · {FormattingHelpers.FormatBytes(Model.SizeBytes)} · {Model.StorageClass.ToAwsCode()}";

    public string TierAndRetentionText
    {
        get
        {
            var window = (Model.StorageClass, Model.Tier) switch
            {
                (S3StorageClass.DeepArchive, GlacierRestoreTier.Standard) => "12h",
                (S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk) => "48h",
                (S3StorageClass.Glacier, GlacierRestoreTier.Expedited) => "1–5m",
                (S3StorageClass.Glacier, GlacierRestoreTier.Standard) => "3–5h",
                (S3StorageClass.Glacier, GlacierRestoreTier.Bulk) => "5–12h",
                _ => ""
            };
            var tierLabel = Model.IsTierEstimated ? $"{Model.Tier} (est. {window})" : $"{Model.Tier} ({window})";
            return $"{tierLabel} · {Model.RetentionDays}d copy";
        }
    }

    [ObservableProperty]
    public partial string StatusBadgeText { get; set; } = "Restoring";

    [ObservableProperty]
    public partial StatusBadgeKind StatusBadgeKind { get; set; } = StatusBadgeKind.Restoring;

    [ObservableProperty]
    public partial string ExpectedAvailabilityText { get; set; } = string.Empty;

    [ObservableProperty]
    public partial string LastCheckedText { get; set; } = string.Empty;

    [ObservableProperty]
    public partial bool IsReady { get; set; }

    [ObservableProperty]
    public partial bool IsRestoring { get; set; } = true;

    public GlacierRestoreRowVm(GlacierRestoreJob model)
    {
        Model = model;
        SyncFromModel();
    }

    public void SyncFromModel()
    {
        var nowUtc = DateTimeOffset.UtcNow;
        IsReady = Model.RestoreInfo.State == RestoreState.Ready;
        IsRestoring = Model.RestoreInfo.State == RestoreState.Restoring;

        if (IsReady)
        {
            var rem = Model.RestoreInfo.FormatRemainingWindow(nowUtc);
            StatusBadgeText = string.IsNullOrEmpty(rem) ? "Ready" : $"Ready ({rem})";
            StatusBadgeKind = StatusBadgeKind.Ready;
            ExpectedAvailabilityText = Model.RestoreInfo.ExpiryDateUtc is DateTimeOffset exp
                ? $"Available until {FormattingHelpers.FormatExpectedAvailability(exp)}"
                : "Ready to download";
        }
        else if (IsRestoring)
        {
            var expectedUtc = Model.GetEffectiveExpectedReadyUtc();
            var countdown = FormattingHelpers.FormatCountdown(expectedUtc, nowUtc);
            StatusBadgeText = $"Restoring · {countdown}";
            StatusBadgeKind = StatusBadgeKind.Restoring;
            ExpectedAvailabilityText = $"Expected ~{FormattingHelpers.FormatExpectedAvailability(expectedUtc)}";
        }
        else
        {
            StatusBadgeText = "Expired";
            StatusBadgeKind = StatusBadgeKind.Glacier;
            ExpectedAvailabilityText = "Temporary copy expired — restore again to download";
        }

        LastCheckedText = Model.LastPolledAtUtc is DateTimeOffset polled
            ? $"Checked {FormattingHelpers.FormatAge(polled, nowUtc)}"
            : $"Requested {FormattingHelpers.FormatAge(Model.RequestedAtUtc, nowUtc)}";
    }
}

public sealed class SearchResultRowVm
{
    public FuzzySearchMatch Match { get; }
    public S3ObjectRowVm ObjectVm { get; }
    public S3ObjectItem Model => Match.Item;
    public string DisplayName => Match.Item.DisplayName;
    public string FullKey => Match.Item.Key;
    public string BucketName => Match.Item.BucketName;
    public string SizeText => ObjectVm.SizeText;
    public string BadgeText => ObjectVm.BadgeText;
    public string BadgeGlyph => ObjectVm.BadgeGlyph;
    public StatusBadgeKind BadgeKind => ObjectVm.BadgeKind;
    public string IconGlyph => ObjectVm.IconGlyph;
    public IReadOnlyList<int> DisplayNameMatchIndices => Match.DisplayNameMatchIndices;
    public IReadOnlyList<int> KeyMatchIndices => Match.KeyMatchIndices;

    public SearchResultRowVm(FuzzySearchMatch match)
    {
        Match = match;
        ObjectVm = new S3ObjectRowVm(match.Item);
    }
}
