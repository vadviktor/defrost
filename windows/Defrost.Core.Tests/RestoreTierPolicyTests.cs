using Defrost.Core.Models;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class RestoreTierPolicyTests
{
    [Fact]
    public void DeepArchive_NeverAllowsExpedited()
    {
        Assert.False(RestoreTierPolicy.IsTierAllowed(S3StorageClass.DeepArchive, GlacierRestoreTier.Expedited));
        Assert.True(RestoreTierPolicy.IsTierAllowed(S3StorageClass.DeepArchive, GlacierRestoreTier.Standard));
        Assert.True(RestoreTierPolicy.IsTierAllowed(S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk));

        Assert.Throws<InvalidOperationException>(() =>
            RestoreTierPolicy.ValidateRestoreRequest(S3StorageClass.DeepArchive, GlacierRestoreTier.Expedited, 7));

        var options = RestoreTierPolicy.GetTierOptions(S3StorageClass.DeepArchive);
        var expedited = options.Single(o => o.Tier == GlacierRestoreTier.Expedited);
        Assert.False(expedited.IsSupported);
    }

    [Fact]
    public void GlacierFlexibleRetrieval_AllowsAllThreeTiers()
    {
        Assert.True(RestoreTierPolicy.IsTierAllowed(S3StorageClass.Glacier, GlacierRestoreTier.Expedited));
        Assert.True(RestoreTierPolicy.IsTierAllowed(S3StorageClass.Glacier, GlacierRestoreTier.Standard));
        Assert.True(RestoreTierPolicy.IsTierAllowed(S3StorageClass.Glacier, GlacierRestoreTier.Bulk));

        RestoreTierPolicy.ValidateRestoreRequest(S3StorageClass.Glacier, GlacierRestoreTier.Expedited, 3);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-5)]
    public void RetentionDays_MustBePositive(int invalidDays)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            RestoreTierPolicy.ValidateRestoreRequest(S3StorageClass.DeepArchive, GlacierRestoreTier.Standard, invalidDays));
    }

    [Fact]
    public void GlacierInstantRetrieval_RejectsRestoreRequest()
    {
        Assert.Throws<InvalidOperationException>(() =>
            RestoreTierPolicy.ValidateRestoreRequest(S3StorageClass.GlacierIr, GlacierRestoreTier.Standard, 7));
    }

    [Fact]
    public void RetrievalCostEstimate_ComputesExpectedUsd()
    {
        var sixGb = 6L * 1024 * 1024 * 1024;
        var stdCost = RestoreTierPolicy.EstimateRetrievalCostUsd(S3StorageClass.DeepArchive, GlacierRestoreTier.Standard, sixGb);
        var bulkCost = RestoreTierPolicy.EstimateRetrievalCostUsd(S3StorageClass.DeepArchive, GlacierRestoreTier.Bulk, sixGb);

        Assert.Equal(0.12m, stdCost);
        Assert.Equal(0.015m, bulkCost);
    }
}
