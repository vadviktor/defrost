using Defrost.Core.Models;
using Defrost.Core.Services;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class FuzzySearchEngineTests
{
    private static readonly IReadOnlyList<S3ObjectItem> SampleCorpus =
    [
        new("prod-media-archive", "2026-q4/proxies/", "proxies/", true, 0, null, S3StorageClass.Standard, new(RestoreState.NotArchived)),
        new("prod-media-archive", "2026-q4/cam-a-raw-0042.mov", "cam-a-raw-0042.mov", false, 6_592_774_963, null, S3StorageClass.DeepArchive, new(RestoreState.Restoring)),
        new("prod-media-archive", "2026-q4/cam-b-raw-0019.mov", "cam-b-raw-0019.mov", false, 6_335_076_761, null, S3StorageClass.DeepArchive, new(RestoreState.Ready, DateTimeOffset.UtcNow.AddDays(7))),
        new("backup-vault-us-east", "2026-q4/b-roll/cam-c-broll-0108.mov", "cam-c-broll-0108.mov", false, 4_745_938_534, null, S3StorageClass.DeepArchive, new(RestoreState.Frozen)),
        new("prod-media-archive", "2026-q4/proxies/cam-a-proxy-1080p.mp4", "cam-a-proxy-1080p.mp4", false, 432_013_312, null, S3StorageClass.Standard, new(RestoreState.NotArchived))
    ];

    [Fact]
    public void SubsequenceQuery_MatchesAcrossPathAndFilenameWithIndices()
    {
        var engine = new FuzzySearchEngine();
        var results = engine.Search(SampleCorpus, "26q4/cam", SearchStorageFilter.All);

        Assert.Equal(4, results.Count);
        Assert.All(results, r =>
        {
            Assert.Equal("26q4/cam".Length, r.KeyMatchIndices.Count);
            Assert.NotEmpty(r.DisplayNameMatchIndices);
        });
    }

    [Fact]
    public void StorageFilters_PartitionResultsAccurately()
    {
        var engine = new FuzzySearchEngine();

        Assert.Equal(3, engine.Search(SampleCorpus, "cam", SearchStorageFilter.DeepArchive).Count);
        Assert.Single(engine.Search(SampleCorpus, "cam", SearchStorageFilter.RestoredReady));
        Assert.Single(engine.Search(SampleCorpus, "cam", SearchStorageFilter.Standard));
    }
}
