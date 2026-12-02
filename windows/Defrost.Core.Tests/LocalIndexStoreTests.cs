using Defrost.Core.Models;
using Defrost.Core.Services;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class LocalIndexStoreTests
{
    [Fact]
    public void SaveAndLoad_RoundTripsIndexTimestampObjectsAndGlacierRestores()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"defrost-cache-test-{Guid.NewGuid():N}");
        try
        {
            var store = new LocalIndexStoreService(tempDir);
            var indexedAt = new DateTimeOffset(2026, 12, 2, 18, 30, 0, TimeSpan.Zero);
            var requestedAt = DateTimeOffset.UtcNow.AddHours(-2);
            var expectedReadyAt = requestedAt.AddHours(12);
            var futureExpiry = DateTimeOffset.UtcNow.AddDays(5);
            var pastExpiry = DateTimeOffset.UtcNow.AddHours(-3);

            var state = new LocalProfileCacheState
            {
                ProfileKey = "profile_prod-us-west-2_us-west-2",
                LastIndexedAtUtc = indexedAt,
                Buckets =
                [
                    new S3BucketItem("prod-media-archive", "us-west-2")
                ],
                IndexedObjects =
                [
                    new S3ObjectItem(
                        "prod-media-archive",
                        "2026-q4/cam-a.mov",
                        "cam-a.mov",
                        IsPrefix: false,
                        SizeBytes: 6_000_000_000,
                        LastModified: indexedAt,
                        StorageClass: S3StorageClass.DeepArchive,
                        RestoreInfo: new RestoreInfo(RestoreState.Restoring, null, "ongoing-request=\"true\""))
                ],
                GlacierRestores =
                [
                    new GlacierRestoreJob
                    {
                        BucketName = "prod-media-archive",
                        ObjectKey = "2026-q4/cam-a.mov",
                        FileName = "cam-a.mov",
                        SizeBytes = 6_000_000_000,
                        StorageClass = S3StorageClass.DeepArchive,
                        Tier = GlacierRestoreTier.Standard,
                        RetentionDays = 7,
                        RestoreInfo = new RestoreInfo(RestoreState.Restoring, null, "ongoing-request=\"true\""),
                        RequestedAtUtc = requestedAt,
                        ExpectedReadyAtUtc = expectedReadyAt
                    },
                    new GlacierRestoreJob
                    {
                        BucketName = "prod-media-archive",
                        ObjectKey = "2026-q4/cam-b.mov",
                        FileName = "cam-b.mov",
                        SizeBytes = 5_000_000_000,
                        StorageClass = S3StorageClass.DeepArchive,
                        Tier = GlacierRestoreTier.Bulk,
                        RetentionDays = 14,
                        RestoreInfo = new RestoreInfo(RestoreState.Ready, futureExpiry, $"ongoing-request=\"false\", expiry-date=\"{futureExpiry:R}\""),
                        RequestedAtUtc = requestedAt.AddDays(-2)
                    },
                    new GlacierRestoreJob
                    {
                        BucketName = "prod-media-archive",
                        ObjectKey = "2026-q4/expired.mov",
                        FileName = "expired.mov",
                        SizeBytes = 1_000_000_000,
                        StorageClass = S3StorageClass.DeepArchive,
                        Tier = GlacierRestoreTier.Standard,
                        RetentionDays = 1,
                        RestoreInfo = new RestoreInfo(RestoreState.Ready, pastExpiry, $"ongoing-request=\"false\", expiry-date=\"{pastExpiry:R}\""),
                        RequestedAtUtc = requestedAt.AddDays(-3)
                    }
                ]
            };

            store.Save(state);
            var loaded = store.Load(state.ProfileKey);

            Assert.Equal(indexedAt, loaded.LastIndexedAtUtc);
            Assert.Single(loaded.Buckets);
            Assert.Single(loaded.IndexedObjects);
            Assert.Equal(3, loaded.GlacierRestores.Count);

            var restoring = loaded.GlacierRestores.Single(r => r.FileName == "cam-a.mov");
            Assert.Equal(RestoreState.Restoring, restoring.RestoreInfo.State);
            Assert.Equal(expectedReadyAt, restoring.GetEffectiveExpectedReadyUtc());
            Assert.Equal(GlacierRestoreTier.Standard, restoring.Tier);
            Assert.Equal(7, restoring.RetentionDays);

            var ready = loaded.GlacierRestores.Single(r => r.FileName == "cam-b.mov");
            Assert.Equal(RestoreState.Ready, ready.RestoreInfo.State);
            Assert.NotNull(ready.RestoreInfo.ExpiryDateUtc);

            var expired = loaded.GlacierRestores.Single(r => r.FileName == "expired.mov");
            Assert.Equal(RestoreState.Frozen, expired.RestoreInfo.State);
        }
        finally
        {
            if (Directory.Exists(tempDir))
            {
                Directory.Delete(tempDir, recursive: true);
            }
        }
    }

    [Fact]
    public void ProfileKeys_IsolateDifferentProfilesAndAuthModes()
    {
        var store = new LocalIndexStoreService();
        var keyA = store.GetProfileKey(new AwsProfileConfig { AuthSource = AwsAuthSource.Profile, ActiveProfileName = "prod", Region = "us-west-2" });
        var keyB = store.GetProfileKey(new AwsProfileConfig { AuthSource = AwsAuthSource.Profile, ActiveProfileName = "staging", Region = "eu-central-1" });
        var keyC = store.GetProfileKey(new AwsProfileConfig { AuthSource = AwsAuthSource.ExplicitKeys, Region = "us-west-2" });

        Assert.NotEqual(keyA, keyB);
        Assert.NotEqual(keyA, keyC);
    }

    [Fact]
    public void RestoreDurationAndAgeFormatting_ProduceExpectedValues()
    {
        Assert.Equal(TimeSpan.FromHours(12), RestoreTierPolicy.EstimateRestoreDuration(S3StorageClass.DeepArchive, GlacierRestoreTier.Standard));
        Assert.Equal(TimeSpan.FromHours(48), RestoreTierPolicy.EstimateRestoreDuration(S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk));
        Assert.Equal(TimeSpan.FromMinutes(5), RestoreTierPolicy.EstimateRestoreDuration(S3StorageClass.Glacier, GlacierRestoreTier.Expedited));

        var now = new DateTimeOffset(2026, 12, 2, 12, 0, 0, TimeSpan.Zero);
        Assert.Equal("Never", FormattingHelpers.FormatAge(null, now));
        Assert.Equal("Just now", FormattingHelpers.FormatAge(now.AddSeconds(-20), now));
        Assert.Equal("15m ago", FormattingHelpers.FormatAge(now.AddMinutes(-15), now));
        Assert.Equal("3h 20m ago", FormattingHelpers.FormatAge(now.AddHours(-3).AddMinutes(-20), now));
        Assert.Equal("2 days ago", FormattingHelpers.FormatAge(now.AddDays(-2), now));

        Assert.Equal("~3h 40m", FormattingHelpers.FormatCountdown(now.AddHours(3).AddMinutes(40), now));
        Assert.Equal("Completing soon", FormattingHelpers.FormatCountdown(now.AddMinutes(-1), now));
    }
}
