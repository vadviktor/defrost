using Defrost.Core.Models;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class RestoreHeaderParserTests
{
    [Theory]
    [InlineData(S3StorageClass.Standard)]
    [InlineData(S3StorageClass.StandardIa)]
    [InlineData(S3StorageClass.OneZoneIa)]
    [InlineData(S3StorageClass.IntelligentTiering)]
    [InlineData(S3StorageClass.GlacierIr)]
    public void ImmediateStorageClasses_DoNotRequireRestore(S3StorageClass storageClass)
    {
        Assert.False(storageClass.RequiresRestore());
        var info = RestoreHeaderParser.Parse(storageClass, null);
        Assert.Equal(RestoreState.NotArchived, info.State);
        Assert.True(info.IsDownloadable);
    }

    [Theory]
    [InlineData(S3StorageClass.Glacier)]
    [InlineData(S3StorageClass.DeepArchive)]
    public void ArchivedStorageClass_WithoutHeader_IsFrozen(S3StorageClass storageClass)
    {
        Assert.True(storageClass.RequiresRestore());
        var info = RestoreHeaderParser.Parse(storageClass, null);
        Assert.Equal(RestoreState.Frozen, info.State);
        Assert.False(info.IsDownloadable);
    }

    [Fact]
    public void OngoingRequestTrue_IsRestoring()
    {
        var info = RestoreHeaderParser.Parse(S3StorageClass.DeepArchive, "ongoing-request=\"true\"");
        Assert.Equal(RestoreState.Restoring, info.State);
        Assert.False(info.IsDownloadable);
    }

    [Fact]
    public void OngoingRequestFalse_WithFutureExpiry_IsReady()
    {
        var now = new DateTimeOffset(2026, 12, 2, 12, 0, 0, TimeSpan.Zero);
        var header = "ongoing-request=\"false\", expiry-date=\"Wed, 09 Dec 2026 12:00:00 GMT\"";

        var info = RestoreHeaderParser.Parse(S3StorageClass.DeepArchive, header, now);

        Assert.Equal(RestoreState.Ready, info.State);
        Assert.True(info.IsDownloadable);
        Assert.NotNull(info.ExpiryDateUtc);
        Assert.Equal("7d", info.FormatRemainingWindow(now));
    }

    [Fact]
    public void OngoingRequestFalse_WithExpiredDate_ReturnsFrozen()
    {
        var now = new DateTimeOffset(2026, 12, 10, 12, 0, 0, TimeSpan.Zero);
        var header = "ongoing-request=\"false\", expiry-date=\"Wed, 09 Dec 2026 12:00:00 GMT\"";

        var info = RestoreHeaderParser.Parse(S3StorageClass.DeepArchive, header, now);

        Assert.Equal(RestoreState.Frozen, info.State);
        Assert.False(info.IsDownloadable);
    }
}
