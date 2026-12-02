using Defrost.Core.Services;
using Xunit;

namespace Defrost.Core.Tests;

public sealed class FormattingHelpersTests
{
    [Theory]
    [InlineData(512, "512 B")]
    [InlineData(1024, "1 KB")]
    [InlineData(43_827, "42.8 KB")]
    [InlineData(1_073_741_824, "1 GB")]
    public void FormatBytes_ProducesReadableUnits(long bytes, string expected)
    {
        Assert.Equal(expected, FormattingHelpers.FormatBytes(bytes));
    }

    [Fact]
    public void FormatSpeed_AndEta_ProduceExpectedStrings()
    {
        var speed = 42.5 * 1024 * 1024;
        Assert.Equal("42.5 MB/s", FormattingHelpers.FormatSpeed(speed));
        Assert.Equal("1m 12s remaining", FormattingHelpers.FormatEta((long)(72 * speed), speed));
    }

    [Fact]
    public void FormatUsdEstimate_FormatsSmallAndNormalAmounts()
    {
        Assert.Equal("Est. $0.12", FormattingHelpers.FormatUsdEstimate(0.12m));
        Assert.Equal("Est. $0.0025", FormattingHelpers.FormatUsdEstimate(0.0025m));
    }
}
