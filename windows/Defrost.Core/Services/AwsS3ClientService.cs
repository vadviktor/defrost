using System.Diagnostics;
using Amazon;
using Amazon.Runtime;
using Amazon.Runtime.CredentialManagement;
using Amazon.S3;
using Amazon.S3.Model;
using Amazon.S3.Transfer;
using Amazon.SecurityToken;
using Amazon.SecurityToken.Model;
using Defrost.Core.Models;
using S3StorageClass = Defrost.Core.Models.S3StorageClass;

namespace Defrost.Core.Services;

public interface IS3ClientService
{
    Task<CredentialTestResult> TestCredentialsAsync(AwsProfileConfig config, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<S3BucketItem>> ListBucketsAsync(AwsProfileConfig config, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<S3ObjectItem>> ListObjectsAsync(AwsProfileConfig config, string bucketName, string prefix, CancellationToken cancellationToken = default);
    Task<IReadOnlyList<S3ObjectItem>> ListAllObjectsInBucketAsync(AwsProfileConfig config, string bucketName, int maxObjects = 2000, CancellationToken cancellationToken = default);
    Task<RestoreInfo> GetRestoreStatusAsync(AwsProfileConfig config, string bucketName, string objectKey, S3StorageClass storageClass, CancellationToken cancellationToken = default);
    Task StartRestoreAsync(AwsProfileConfig config, string bucketName, string objectKey, S3StorageClass storageClass, GlacierRestoreTier tier, int retentionDays, CancellationToken cancellationToken = default);
    Task UploadFileAsync(AwsProfileConfig config, TransferJob job, Action<TransferJob>? onProgress = null, CancellationToken cancellationToken = default);
    Task DownloadFileAsync(AwsProfileConfig config, TransferJob job, Action<TransferJob>? onProgress = null, CancellationToken cancellationToken = default);
}

public sealed class AwsS3ClientService : IS3ClientService
{
    private const long MultipartThresholdBytes = 16L * 1024 * 1024;
    private const long StandardPartSizeBytes = 16L * 1024 * 1024;
    private const long LargeFilePartSizeBytes = 64L * 1024 * 1024;
    private const long LargeFileThresholdBytes = 2L * 1024 * 1024 * 1024;

    public async Task<CredentialTestResult> TestCredentialsAsync(AwsProfileConfig config, CancellationToken cancellationToken = default)
    {
        try
        {
            var creds = ResolveCredentials(config);
            var region = RegionEndpoint.GetBySystemName(string.IsNullOrWhiteSpace(config.Region) ? "us-west-2" : config.Region);
            using var sts = new AmazonSecurityTokenServiceClient(creds, region);
            var response = await sts.GetCallerIdentityAsync(new GetCallerIdentityRequest(), cancellationToken);
            return new CredentialTestResult(true, response.Account, response.Arn, null);
        }
        catch (Exception ex)
        {
            return new CredentialTestResult(false, null, null, ex.Message);
        }
    }

    public async Task<IReadOnlyList<S3BucketItem>> ListBucketsAsync(AwsProfileConfig config, CancellationToken cancellationToken = default)
    {
        using var client = CreateS3Client(config, config.Region);
        var response = await client.ListBucketsAsync(cancellationToken);
        var buckets = response.Buckets ?? [];

        var result = new List<S3BucketItem>(buckets.Count);
        foreach (var bucket in buckets.OrderBy(b => b.BucketName, StringComparer.OrdinalIgnoreCase))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var region = config.Region;
            try
            {
                var loc = await client.GetBucketLocationAsync(
                    new GetBucketLocationRequest { BucketName = bucket.BucketName },
                    cancellationToken);
                if (!string.IsNullOrWhiteSpace(loc.Location?.Value))
                {
                    region = loc.Location.Value;
                }
                else
                {
                    region = "us-east-1";
                }
            }
            catch
            {
                // Keep default region if GetBucketLocation is restricted by IAM policy
            }

            result.Add(new S3BucketItem(
                bucket.BucketName,
                region,
                bucket.CreationDate is DateTime dt ? new DateTimeOffset(DateTime.SpecifyKind(dt, DateTimeKind.Utc)) : null));
        }

        return result;
    }

    public async Task<IReadOnlyList<S3ObjectItem>> ListObjectsAsync(
        AwsProfileConfig config,
        string bucketName,
        string prefix,
        CancellationToken cancellationToken = default)
    {
        using var client = CreateS3Client(config, config.Region);
        var normalizedPrefix = NormalizePrefix(prefix);

        var request = new ListObjectsV2Request
        {
            BucketName = bucketName,
            Prefix = normalizedPrefix,
            Delimiter = "/",
            MaxKeys = 1000
        };

        var items = new List<S3ObjectItem>();
        ListObjectsV2Response response;
        do
        {
            response = await client.ListObjectsV2Async(request, cancellationToken);

            foreach (var commonPrefix in response.CommonPrefixes ?? [])
            {
                var displayName = TrimPrefix(commonPrefix, normalizedPrefix);
                if (string.IsNullOrEmpty(displayName))
                {
                    continue;
                }

                items.Add(new S3ObjectItem(
                    bucketName,
                    commonPrefix,
                    displayName,
                    IsPrefix: true,
                    SizeBytes: 0,
                    LastModified: null,
                    StorageClass: S3StorageClass.Standard,
                    RestoreInfo: new RestoreInfo(RestoreState.NotArchived)));
            }

            foreach (var obj in response.S3Objects ?? [])
            {
                if (string.Equals(obj.Key, normalizedPrefix, StringComparison.Ordinal))
                {
                    continue;
                }

                var displayName = TrimPrefix(obj.Key, normalizedPrefix);
                if (string.IsNullOrEmpty(displayName))
                {
                    continue;
                }

                var storageClass = S3StorageClassExtensions.ParseStorageClass(obj.StorageClass?.Value);
                var restoreInfo = storageClass.RequiresRestore()
                    ? new RestoreInfo(RestoreState.Frozen)
                    : new RestoreInfo(RestoreState.NotArchived);

                items.Add(new S3ObjectItem(
                    bucketName,
                    obj.Key,
                    displayName,
                    IsPrefix: false,
                    SizeBytes: obj.Size ?? 0,
                    LastModified: obj.LastModified is DateTime dt ? new DateTimeOffset(DateTime.SpecifyKind(dt, DateTimeKind.Utc)) : null,
                    StorageClass: storageClass,
                    RestoreInfo: restoreInfo,
                    ETag: obj.ETag));
            }

            request.ContinuationToken = response.NextContinuationToken;
        }
        while (response.IsTruncated == true && items.Count < 2000);

        // Enrich archived objects with exact HeadObject Restore status (bounded concurrency)
        var archivedIndices = new List<int>();
        for (var i = 0; i < items.Count; i++)
        {
            if (!items[i].IsPrefix && items[i].StorageClass.RequiresRestore())
            {
                archivedIndices.Add(i);
            }
        }

        if (archivedIndices.Count > 0)
        {
            using var gate = new SemaphoreSlim(6);
            var tasks = archivedIndices.Take(50).Select(async idx =>
            {
                await gate.WaitAsync(cancellationToken);
                try
                {
                    var item = items[idx];
                    var head = await client.GetObjectMetadataAsync(
                        new GetObjectMetadataRequest { BucketName = bucketName, Key = item.Key },
                        cancellationToken);
                    var restoreHeader = BuildRestoreHeaderFromMetadata(head);
                    items[idx] = item with { RestoreInfo = RestoreHeaderParser.Parse(item.StorageClass, restoreHeader) };
                }
                catch
                {
                    // Leave as Frozen if HeadObject is denied or fails
                }
                finally
                {
                    gate.Release();
                }
            });

            await Task.WhenAll(tasks);
        }

        return items
            .OrderByDescending(i => i.IsPrefix)
            .ThenBy(i => i.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public async Task<IReadOnlyList<S3ObjectItem>> ListAllObjectsInBucketAsync(
        AwsProfileConfig config,
        string bucketName,
        int maxObjects = 2000,
        CancellationToken cancellationToken = default)
    {
        using var client = CreateS3Client(config, config.Region);
        var request = new ListObjectsV2Request
        {
            BucketName = bucketName,
            MaxKeys = Math.Min(1000, maxObjects)
        };

        var results = new List<S3ObjectItem>();
        ListObjectsV2Response response;
        do
        {
            response = await client.ListObjectsV2Async(request, cancellationToken);
            foreach (var obj in response.S3Objects ?? [])
            {
                if (obj.Key.EndsWith('/'))
                {
                    continue;
                }

                var storageClass = S3StorageClassExtensions.ParseStorageClass(obj.StorageClass?.Value);
                var displayName = obj.Key.Contains('/') ? obj.Key[(obj.Key.LastIndexOf('/') + 1)..] : obj.Key;
                results.Add(new S3ObjectItem(
                    bucketName,
                    obj.Key,
                    displayName,
                    IsPrefix: false,
                    SizeBytes: obj.Size ?? 0,
                    LastModified: obj.LastModified is DateTime dt ? new DateTimeOffset(DateTime.SpecifyKind(dt, DateTimeKind.Utc)) : null,
                    StorageClass: storageClass,
                    RestoreInfo: storageClass.RequiresRestore()
                        ? new RestoreInfo(RestoreState.Frozen)
                        : new RestoreInfo(RestoreState.NotArchived),
                    ETag: obj.ETag));

                if (results.Count >= maxObjects)
                {
                    break;
                }
            }

            request.ContinuationToken = response.NextContinuationToken;
        }
        while (response.IsTruncated == true && results.Count < maxObjects);

        // Enrich archived objects with HeadObject so restores started outside Defrost are also discovered
        var archivedIndices = new List<int>();
        for (var i = 0; i < results.Count; i++)
        {
            if (results[i].StorageClass.RequiresRestore())
            {
                archivedIndices.Add(i);
            }
        }

        if (archivedIndices.Count > 0)
        {
            using var gate = new SemaphoreSlim(8);
            var tasks = archivedIndices.Take(200).Select(async idx =>
            {
                await gate.WaitAsync(cancellationToken);
                try
                {
                    var item = results[idx];
                    var head = await client.GetObjectMetadataAsync(
                        new GetObjectMetadataRequest { BucketName = bucketName, Key = item.Key },
                        cancellationToken);
                    var restoreHeader = BuildRestoreHeaderFromMetadata(head);
                    results[idx] = item with { RestoreInfo = RestoreHeaderParser.Parse(item.StorageClass, restoreHeader) };
                }
                catch
                {
                    // Keep Frozen if HeadObject is denied or fails
                }
                finally
                {
                    gate.Release();
                }
            });

            await Task.WhenAll(tasks);
        }

        return results;
    }

    public async Task<RestoreInfo> GetRestoreStatusAsync(
        AwsProfileConfig config,
        string bucketName,
        string objectKey,
        S3StorageClass storageClass,
        CancellationToken cancellationToken = default)
    {
        using var client = CreateS3Client(config, config.Region);
        var head = await client.GetObjectMetadataAsync(
            new GetObjectMetadataRequest { BucketName = bucketName, Key = objectKey },
            cancellationToken);
        var header = BuildRestoreHeaderFromMetadata(head);
        return RestoreHeaderParser.Parse(storageClass, header);
    }

    public async Task StartRestoreAsync(
        AwsProfileConfig config,
        string bucketName,
        string objectKey,
        S3StorageClass storageClass,
        GlacierRestoreTier tier,
        int retentionDays,
        CancellationToken cancellationToken = default)
    {
        RestoreTierPolicy.ValidateRestoreRequest(storageClass, tier, retentionDays);

        using var client = CreateS3Client(config, config.Region);
        var request = new RestoreObjectRequest
        {
            BucketName = bucketName,
            Key = objectKey,
            Days = retentionDays,
            Tier = new GlacierJobTier(tier.ToAwsTierName())
        };

        await client.RestoreObjectAsync(request, cancellationToken);
    }

    public async Task UploadFileAsync(
        AwsProfileConfig config,
        TransferJob job,
        Action<TransferJob>? onProgress = null,
        CancellationToken cancellationToken = default)
    {
        var fileInfo = new FileInfo(job.LocalPath);
        if (!fileInfo.Exists)
        {
            throw new FileNotFoundException("Local file to upload was not found.", job.LocalPath);
        }

        job.TotalBytes = fileInfo.Length;
        job.State = TransferState.InProgress;
        onProgress?.Invoke(job);

        using var linkedCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, job.Cancellation.Token);
        using var client = CreateS3Client(config, config.Region);
        using var transferUtility = new TransferUtility(client);

        var partSize = fileInfo.Length >= LargeFileThresholdBytes ? LargeFilePartSizeBytes : StandardPartSizeBytes;
        var uploadRequest = new TransferUtilityUploadRequest
        {
            BucketName = job.BucketName,
            Key = job.ObjectKey,
            FilePath = job.LocalPath,
            PartSize = fileInfo.Length >= MultipartThresholdBytes ? partSize : StandardPartSizeBytes
        };

        var sw = Stopwatch.StartNew();
        uploadRequest.UploadProgressEvent += (_, args) =>
        {
            job.TransferredBytes = args.TransferredBytes;
            job.TotalBytes = args.TotalBytes;
            var elapsed = Math.Max(0.25, sw.Elapsed.TotalSeconds);
            job.SpeedBytesPerSecond = args.TransferredBytes / elapsed;
            onProgress?.Invoke(job);
        };

        try
        {
            await transferUtility.UploadAsync(uploadRequest, linkedCts.Token);
            job.TransferredBytes = job.TotalBytes;
            job.State = TransferState.Completed;
            job.CompletedAtUtc = DateTimeOffset.UtcNow;
            onProgress?.Invoke(job);
        }
        catch (OperationCanceledException)
        {
            job.State = TransferState.Cancelled;
            onProgress?.Invoke(job);
        }
        catch (Exception ex)
        {
            job.State = TransferState.Failed;
            job.ErrorMessage = ex.Message;
            onProgress?.Invoke(job);
        }
    }

    public async Task DownloadFileAsync(
        AwsProfileConfig config,
        TransferJob job,
        Action<TransferJob>? onProgress = null,
        CancellationToken cancellationToken = default)
    {
        job.State = TransferState.InProgress;
        onProgress?.Invoke(job);

        using var linkedCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, job.Cancellation.Token);
        using var client = CreateS3Client(config, config.Region);
        using var transferUtility = new TransferUtility(client);

        var destinationDir = Path.GetDirectoryName(job.LocalPath);
        if (!string.IsNullOrEmpty(destinationDir))
        {
            Directory.CreateDirectory(destinationDir);
        }

        var downloadRequest = new TransferUtilityDownloadRequest
        {
            BucketName = job.BucketName,
            Key = job.ObjectKey,
            FilePath = job.LocalPath
        };

        var sw = Stopwatch.StartNew();
        downloadRequest.WriteObjectProgressEvent += (_, args) =>
        {
            job.TransferredBytes = args.TransferredBytes;
            job.TotalBytes = args.TotalBytes;
            var elapsed = Math.Max(0.25, sw.Elapsed.TotalSeconds);
            job.SpeedBytesPerSecond = args.TransferredBytes / elapsed;
            onProgress?.Invoke(job);
        };

        try
        {
            await transferUtility.DownloadAsync(downloadRequest, linkedCts.Token);
            job.TransferredBytes = job.TotalBytes;
            job.State = TransferState.Completed;
            job.CompletedAtUtc = DateTimeOffset.UtcNow;
            onProgress?.Invoke(job);
        }
        catch (OperationCanceledException)
        {
            job.State = TransferState.Cancelled;
            onProgress?.Invoke(job);
        }
        catch (Exception ex)
        {
            job.State = TransferState.Failed;
            job.ErrorMessage = ex.Message;
            onProgress?.Invoke(job);
        }
    }

    private static IAmazonS3 CreateS3Client(AwsProfileConfig config, string? regionName)
    {
        var creds = ResolveCredentials(config);
        var s3Config = new AmazonS3Config
        {
            RegionEndpoint = RegionEndpoint.GetBySystemName(string.IsNullOrWhiteSpace(regionName) ? "us-west-2" : regionName)
        };

        if (!string.IsNullOrWhiteSpace(config.CustomServiceUrl))
        {
            s3Config.ServiceURL = config.CustomServiceUrl.Trim();
            s3Config.ForcePathStyle = true;
        }

        return new AmazonS3Client(creds, s3Config);
    }

    private static AWSCredentials ResolveCredentials(AwsProfileConfig config)
    {
        if (config.AuthSource == AwsAuthSource.ExplicitKeys)
        {
            if (string.IsNullOrWhiteSpace(config.AccessKeyId) || string.IsNullOrWhiteSpace(config.SecretAccessKey))
            {
                throw new InvalidOperationException("AWS Access Key ID and Secret Access Key are required when using Explicit Keys.");
            }

            if (!string.IsNullOrWhiteSpace(config.SessionToken))
            {
                return new SessionAWSCredentials(
                    config.AccessKeyId.Trim(),
                    config.SecretAccessKey.Trim(),
                    config.SessionToken.Trim());
            }

            return new BasicAWSCredentials(config.AccessKeyId.Trim(), config.SecretAccessKey.Trim());
        }

        var chain = new CredentialProfileStoreChain();
        var profileName = string.IsNullOrWhiteSpace(config.ActiveProfileName) ? "default" : config.ActiveProfileName.Trim();
        if (chain.TryGetAWSCredentials(profileName, out var profileCreds))
        {
            return profileCreds;
        }

        throw new InvalidOperationException(
            $"AWS profile '{profileName}' could not be resolved from %USERPROFILE%\\.aws\\credentials or config.");
    }

    private static string? BuildRestoreHeaderFromMetadata(GetObjectMetadataResponse head)
    {
        if (head.RestoreInProgress == true)
        {
            return "ongoing-request=\"true\"";
        }

        if (head.RestoreExpiration is DateTime expiry)
        {
            var utc = DateTime.SpecifyKind(expiry, DateTimeKind.Utc);
            return $"ongoing-request=\"false\", expiry-date=\"{utc:R}\"";
        }

        return null;
    }

    private static string NormalizePrefix(string? prefix)
    {
        if (string.IsNullOrWhiteSpace(prefix))
        {
            return string.Empty;
        }

        var trimmed = prefix.TrimStart('/');
        return trimmed.EndsWith('/') ? trimmed : trimmed + "/";
    }

    private static string TrimPrefix(string key, string prefix)
    {
        if (!string.IsNullOrEmpty(prefix) && key.StartsWith(prefix, StringComparison.Ordinal))
        {
            return key[prefix.Length..];
        }

        return key;
    }
}
