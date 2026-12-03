namespace Defrost.Core.Models;

public sealed record S3BucketItem(
    string Name,
    string Region,
    DateTimeOffset? CreationDate = null);

public sealed record S3ObjectItem(
    string BucketName,
    string Key,
    string DisplayName,
    bool IsPrefix,
    long SizeBytes,
    DateTimeOffset? LastModified,
    S3StorageClass StorageClass,
    RestoreInfo RestoreInfo,
    string? ETag = null)
{
    public string S3Uri => $"s3://{BucketName}/{Key}";

    public bool CanDownloadDirectly => !IsPrefix && RestoreInfo.IsDownloadable;

    public bool CanStartRestore =>
        !IsPrefix &&
        StorageClass.RequiresRestore() &&
        RestoreInfo.State == RestoreState.Frozen;
}

public sealed record LocalFileItem(
    string FullPath,
    string Name,
    bool IsDirectory,
    long SizeBytes,
    DateTimeOffset LastModified);

public enum TransferDirection
{
    Upload,
    Download
}

public enum TransferState
{
    Queued,
    InProgress,
    Completed,
    Failed,
    Cancelled
}

public sealed class TransferJob
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required TransferDirection Direction { get; init; }
    public required string FileName { get; init; }
    public required string LocalPath { get; init; }
    public required string BucketName { get; init; }
    public required string ObjectKey { get; init; }
    public long TotalBytes { get; set; }
    public long TransferredBytes { get; set; }
    public double SpeedBytesPerSecond { get; set; }
    public int? MultipartPartSizeMb { get; init; }
    public TransferState State { get; set; } = TransferState.Queued;
    public string? ErrorMessage { get; set; }
    public DateTimeOffset StartedAtUtc { get; init; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? CompletedAtUtc { get; set; }
    public CancellationTokenSource Cancellation { get; } = new();

    public double ProgressPercent =>
        TotalBytes <= 0 ? (State == TransferState.Completed ? 100.0 : 0.0) : Math.Clamp((double)TransferredBytes / TotalBytes * 100.0, 0.0, 100.0);

    public string S3Uri => $"s3://{BucketName}/{ObjectKey}";
}

public sealed class GlacierRestoreJob
{
    public required string BucketName { get; init; }
    public required string ObjectKey { get; init; }
    public required string FileName { get; init; }
    public required long SizeBytes { get; init; }
    public required S3StorageClass StorageClass { get; init; }
    public required GlacierRestoreTier Tier { get; init; }
    public required int RetentionDays { get; init; }
    public RestoreInfo RestoreInfo { get; set; } = new(RestoreState.Restoring);
    public DateTimeOffset RequestedAtUtc { get; init; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? ExpectedReadyAtUtc { get; set; }
    public DateTimeOffset? LastPolledAtUtc { get; set; }
    public bool IsTierEstimated { get; set; }

    public string S3Uri => $"s3://{BucketName}/{ObjectKey}";

    public DateTimeOffset GetEffectiveExpectedReadyUtc() =>
        ExpectedReadyAtUtc ?? RequestedAtUtc + RestoreTierPolicy.EstimateRestoreDuration(StorageClass, Tier);
}

public enum AwsAuthSource
{
    Profile,
    ExplicitKeys
}

public sealed record AwsProfileEntry(
    string Name,
    string? Region,
    string AuthKind)
{
    public string DisplayLabel =>
        string.IsNullOrWhiteSpace(Region) ? $"{Name} ({AuthKind})" : $"{Name} ({Region} · {AuthKind})";
}

public sealed class AwsProfileConfig
{
    public AwsAuthSource AuthSource { get; set; } = AwsAuthSource.Profile;
    public string ActiveProfileName { get; set; } = "default";
    public string Region { get; set; } = "us-west-2";
    public string AccessKeyId { get; set; } = string.Empty;
    public string SecretAccessKey { get; set; } = string.Empty;
    public string SessionToken { get; set; } = string.Empty;
    public string CustomServiceUrl { get; set; } = string.Empty;
    public bool PreferDarkTheme { get; set; }
    public bool AutoCheckUpdates { get; set; } = true;
    public bool IncludePrereleases { get; set; }
    public string GitHubUpdateToken { get; set; } = string.Empty;
}

public sealed record CredentialTestResult(
    bool IsSuccess,
    string? AccountId,
    string? Arn,
    string? ErrorMessage);
