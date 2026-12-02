using System.Text.Json;
using System.Text.RegularExpressions;
using Defrost.Core.Models;

namespace Defrost.Core.Services;

public sealed class LocalProfileCacheState
{
    public string ProfileKey { get; set; } = string.Empty;
    public DateTimeOffset? LastIndexedAtUtc { get; set; }
    public List<S3BucketItem> Buckets { get; set; } = [];
    public List<S3ObjectItem> IndexedObjects { get; set; } = [];
    public List<GlacierRestoreJob> GlacierRestores { get; set; } = [];
}

public interface ILocalIndexStoreService
{
    string GetProfileKey(AwsProfileConfig config);
    LocalProfileCacheState Load(string profileKey);
    void Save(LocalProfileCacheState state);
}

/// <summary>
/// Stores per-profile S3 bucket/object indexes and active/ready Glacier restore jobs
/// locally under %LOCALAPPDATA%\Defrost\cache so restarts immediately show index age
/// and ongoing restorations without reindexing all buckets on every launch.
/// </summary>
public sealed partial class LocalIndexStoreService : ILocalIndexStoreService
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = false,
        PropertyNameCaseInsensitive = true
    };

    private readonly string _cacheDirectory;

    public LocalIndexStoreService(string? cacheDirectory = null)
    {
        _cacheDirectory = cacheDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Defrost",
            "cache");
    }

    [GeneratedRegex(@"[^a-zA-Z0-9._-]+")]
    private static partial Regex UnsafeFileCharsRegex();

    public string GetProfileKey(AwsProfileConfig config)
    {
        var raw = config.AuthSource == AwsAuthSource.ExplicitKeys
            ? $"explicit_{config.Region}_{config.CustomServiceUrl}"
            : $"profile_{config.ActiveProfileName}_{config.Region}";
        var sanitized = UnsafeFileCharsRegex().Replace(raw.Trim(), "_");
        return string.IsNullOrWhiteSpace(sanitized) ? "default" : sanitized.ToLowerInvariant();
    }

    public LocalProfileCacheState Load(string profileKey)
    {
        var path = GetStateFilePath(profileKey);
        if (!File.Exists(path))
        {
            return new LocalProfileCacheState { ProfileKey = profileKey };
        }

        try
        {
            var json = File.ReadAllText(path);
            var dto = JsonSerializer.Deserialize<PersistedCacheDto>(json, JsonOptions);
            if (dto is null)
            {
                return new LocalProfileCacheState { ProfileKey = profileKey };
            }

            var nowUtc = DateTimeOffset.UtcNow;
            var restores = new List<GlacierRestoreJob>();
            foreach (var r in dto.GlacierRestores ?? [])
            {
                // Re-evaluate expiry against current clock so expired copies aren't shown as Ready
                var restoreInfo = RestoreHeaderParser.Parse(r.StorageClass, r.RestoreRawHeader, nowUtc);
                if (restoreInfo.State == RestoreState.Frozen && r.RestoreState == RestoreState.Restoring)
                {
                    restoreInfo = new RestoreInfo(RestoreState.Restoring, null, r.RestoreRawHeader);
                }
                else if (restoreInfo.State == RestoreState.Frozen && r.RestoreState == RestoreState.Ready && r.RestoreExpiryUtc is DateTimeOffset exp && exp > nowUtc)
                {
                    restoreInfo = new RestoreInfo(RestoreState.Ready, exp, r.RestoreRawHeader);
                }

                restores.Add(new GlacierRestoreJob
                {
                    BucketName = r.BucketName,
                    ObjectKey = r.ObjectKey,
                    FileName = r.FileName,
                    SizeBytes = r.SizeBytes,
                    StorageClass = r.StorageClass,
                    Tier = r.Tier,
                    RetentionDays = r.RetentionDays,
                    RestoreInfo = restoreInfo,
                    RequestedAtUtc = r.RequestedAtUtc,
                    ExpectedReadyAtUtc = r.ExpectedReadyAtUtc,
                    LastPolledAtUtc = r.LastPolledAtUtc,
                    IsTierEstimated = r.IsTierEstimated
                });
            }

            var objects = (dto.IndexedObjects ?? []).Select(o =>
            {
                var info = o.RestoreState switch
                {
                    RestoreState.Restoring => new RestoreInfo(RestoreState.Restoring, null, o.RestoreRawHeader),
                    RestoreState.Ready when o.RestoreExpiryUtc is null || o.RestoreExpiryUtc > nowUtc
                        => new RestoreInfo(RestoreState.Ready, o.RestoreExpiryUtc, o.RestoreRawHeader),
                    RestoreState.Ready => new RestoreInfo(RestoreState.Frozen, o.RestoreExpiryUtc, o.RestoreRawHeader),
                    RestoreState.Frozen => new RestoreInfo(RestoreState.Frozen, o.RestoreExpiryUtc, o.RestoreRawHeader),
                    _ => new RestoreInfo(RestoreState.NotArchived, null, o.RestoreRawHeader)
                };

                return new S3ObjectItem(
                    o.BucketName,
                    o.Key,
                    o.DisplayName,
                    IsPrefix: false,
                    o.SizeBytes,
                    o.LastModified,
                    o.StorageClass,
                    info,
                    o.ETag);
            }).ToList();

            return new LocalProfileCacheState
            {
                ProfileKey = profileKey,
                LastIndexedAtUtc = dto.LastIndexedAtUtc,
                Buckets = dto.Buckets ?? [],
                IndexedObjects = objects,
                GlacierRestores = restores
            };
        }
        catch
        {
            return new LocalProfileCacheState { ProfileKey = profileKey };
        }
    }

    public void Save(LocalProfileCacheState state)
    {
        Directory.CreateDirectory(_cacheDirectory);
        var path = GetStateFilePath(state.ProfileKey);
        var tempPath = path + ".tmp";

        var dto = new PersistedCacheDto
        {
            ProfileKey = state.ProfileKey,
            LastIndexedAtUtc = state.LastIndexedAtUtc,
            Buckets = state.Buckets,
            IndexedObjects = state.IndexedObjects.Where(o => !o.IsPrefix).Select(o => new PersistedObjectDto
            {
                BucketName = o.BucketName,
                Key = o.Key,
                DisplayName = o.DisplayName,
                SizeBytes = o.SizeBytes,
                LastModified = o.LastModified,
                StorageClass = o.StorageClass,
                RestoreState = o.RestoreInfo.State,
                RestoreExpiryUtc = o.RestoreInfo.ExpiryDateUtc,
                RestoreRawHeader = o.RestoreInfo.RawHeader,
                ETag = o.ETag
            }).ToList(),
            GlacierRestores = state.GlacierRestores.Select(r => new PersistedGlacierRestoreDto
            {
                BucketName = r.BucketName,
                ObjectKey = r.ObjectKey,
                FileName = r.FileName,
                SizeBytes = r.SizeBytes,
                StorageClass = r.StorageClass,
                Tier = r.Tier,
                RetentionDays = r.RetentionDays,
                RestoreState = r.RestoreInfo.State,
                RestoreExpiryUtc = r.RestoreInfo.ExpiryDateUtc,
                RestoreRawHeader = r.RestoreInfo.RawHeader,
                RequestedAtUtc = r.RequestedAtUtc,
                ExpectedReadyAtUtc = r.ExpectedReadyAtUtc,
                LastPolledAtUtc = r.LastPolledAtUtc,
                IsTierEstimated = r.IsTierEstimated
            }).ToList()
        };

        var json = JsonSerializer.Serialize(dto, JsonOptions);
        File.WriteAllText(tempPath, json);
        File.Move(tempPath, path, overwrite: true);
    }

    private string GetStateFilePath(string profileKey)
    {
        var safeKey = UnsafeFileCharsRegex().Replace(profileKey, "_");
        return Path.Combine(_cacheDirectory, $"state-{safeKey}.json");
    }

    private sealed class PersistedCacheDto
    {
        public string ProfileKey { get; set; } = string.Empty;
        public DateTimeOffset? LastIndexedAtUtc { get; set; }
        public List<S3BucketItem>? Buckets { get; set; }
        public List<PersistedObjectDto>? IndexedObjects { get; set; }
        public List<PersistedGlacierRestoreDto>? GlacierRestores { get; set; }
    }

    private sealed class PersistedObjectDto
    {
        public string BucketName { get; set; } = string.Empty;
        public string Key { get; set; } = string.Empty;
        public string DisplayName { get; set; } = string.Empty;
        public long SizeBytes { get; set; }
        public DateTimeOffset? LastModified { get; set; }
        public S3StorageClass StorageClass { get; set; }
        public RestoreState RestoreState { get; set; }
        public DateTimeOffset? RestoreExpiryUtc { get; set; }
        public string? RestoreRawHeader { get; set; }
        public string? ETag { get; set; }
    }

    private sealed class PersistedGlacierRestoreDto
    {
        public string BucketName { get; set; } = string.Empty;
        public string ObjectKey { get; set; } = string.Empty;
        public string FileName { get; set; } = string.Empty;
        public long SizeBytes { get; set; }
        public S3StorageClass StorageClass { get; set; }
        public GlacierRestoreTier Tier { get; set; }
        public int RetentionDays { get; set; }
        public RestoreState RestoreState { get; set; }
        public DateTimeOffset? RestoreExpiryUtc { get; set; }
        public string? RestoreRawHeader { get; set; }
        public DateTimeOffset RequestedAtUtc { get; set; }
        public DateTimeOffset? ExpectedReadyAtUtc { get; set; }
        public DateTimeOffset? LastPolledAtUtc { get; set; }
        public bool IsTierEstimated { get; set; }
    }
}
