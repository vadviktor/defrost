using System.Globalization;

namespace Defrost.Core.Services;

public static class FormattingHelpers
{
    private static readonly string[] SizeUnits = ["B", "KB", "MB", "GB", "TB", "PB"];

    public static string FormatBytes(long bytes)
    {
        if (bytes < 0)
        {
            return "—";
        }

        if (bytes < 1024)
        {
            return $"{bytes} B";
        }

        double value = bytes;
        var unitIndex = 0;
        while (value >= 1024.0 && unitIndex < SizeUnits.Length - 1)
        {
            value /= 1024.0;
            unitIndex++;
        }

        var format = value >= 100 ? "0.#" : "0.##";
        return $"{value.ToString(format, CultureInfo.InvariantCulture)} {SizeUnits[unitIndex]}";
    }

    public static string FormatSpeed(double bytesPerSecond)
    {
        if (bytesPerSecond <= 0 || double.IsNaN(bytesPerSecond) || double.IsInfinity(bytesPerSecond))
        {
            return "0 MB/s";
        }

        var mbPerSec = bytesPerSecond / (1024.0 * 1024.0);
        if (mbPerSec >= 1.0)
        {
            return $"{mbPerSec.ToString("0.0", CultureInfo.InvariantCulture)} MB/s";
        }

        var kbPerSec = bytesPerSecond / 1024.0;
        return $"{kbPerSec.ToString("0.0", CultureInfo.InvariantCulture)} KB/s";
    }

    public static string FormatEta(long remainingBytes, double bytesPerSecond)
    {
        if (remainingBytes <= 0 || bytesPerSecond <= 0)
        {
            return "—";
        }

        var seconds = (int)Math.Ceiling(remainingBytes / bytesPerSecond);
        if (seconds < 60)
        {
            return $"{seconds}s remaining";
        }

        var ts = TimeSpan.FromSeconds(seconds);
        if (ts.TotalHours >= 1)
        {
            return $"{(int)ts.TotalHours}h {ts.Minutes}m remaining";
        }

        return $"{ts.Minutes}m {ts.Seconds:00}s remaining";
    }

    public static string FormatRelativeTimestamp(DateTimeOffset? timestamp, DateTimeOffset? nowLocal = null)
    {
        if (timestamp is null)
        {
            return "—";
        }

        var localNow = nowLocal ?? DateTimeOffset.Now;
        var localTs = timestamp.Value.ToLocalTime();

        if (localTs.Date == localNow.Date)
        {
            return $"Today, {localTs:HH:mm}";
        }

        if (localTs.Date == localNow.Date.AddDays(-1))
        {
            return "Yesterday";
        }

        if (localTs.Year == localNow.Year)
        {
            return localTs.ToString("MMM d", CultureInfo.InvariantCulture);
        }

        return localTs.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    }

    public static string FormatUsdEstimate(decimal usd)
    {
        if (usd <= 0m)
        {
            return "Est. $0.00";
        }

        if (usd < 0.01m)
        {
            return $"Est. ${usd.ToString("0.0000", CultureInfo.InvariantCulture)}";
        }

        return $"Est. ${usd.ToString("0.00", CultureInfo.InvariantCulture)}";
    }

    public static string FormatAge(DateTimeOffset? timestampUtc, DateTimeOffset? nowUtc = null)
    {
        if (timestampUtc is null)
        {
            return "Never";
        }

        var elapsed = (nowUtc ?? DateTimeOffset.UtcNow) - timestampUtc.Value;
        if (elapsed < TimeSpan.FromMinutes(1))
        {
            return "Just now";
        }

        if (elapsed.TotalHours < 1)
        {
            return $"{(int)elapsed.TotalMinutes}m ago";
        }

        if (elapsed.TotalDays < 1)
        {
            var hours = (int)elapsed.TotalHours;
            var mins = elapsed.Minutes;
            return mins > 0 ? $"{hours}h {mins}m ago" : $"{hours}h ago";
        }

        var days = (int)elapsed.TotalDays;
        return days == 1 ? "1 day ago" : $"{days} days ago";
    }

    public static string FormatCountdown(DateTimeOffset targetUtc, DateTimeOffset? nowUtc = null)
    {
        var remaining = targetUtc - (nowUtc ?? DateTimeOffset.UtcNow);
        if (remaining <= TimeSpan.Zero)
        {
            return "Completing soon";
        }

        if (remaining.TotalDays >= 1)
        {
            var days = (int)remaining.TotalDays;
            var hours = remaining.Hours;
            return hours > 0 ? $"~{days}d {hours}h" : $"~{days}d";
        }

        if (remaining.TotalHours >= 1)
        {
            var hours = (int)remaining.TotalHours;
            var mins = remaining.Minutes;
            return mins > 0 ? $"~{hours}h {mins}m" : $"~{hours}h";
        }

        return $"~{Math.Max(1, (int)Math.Ceiling(remaining.TotalMinutes))}m";
    }

    public static string FormatExpectedAvailability(DateTimeOffset targetUtc, DateTimeOffset? nowLocal = null)
    {
        var localNow = nowLocal ?? DateTimeOffset.Now;
        var localTarget = targetUtc.ToLocalTime();

        if (localTarget.Date == localNow.Date)
        {
            return $"Today, {localTarget:HH:mm}";
        }

        if (localTarget.Date == localNow.Date.AddDays(1))
        {
            return $"Tomorrow, {localTarget:HH:mm}";
        }

        return localTarget.ToString("MMM d, HH:mm", CultureInfo.InvariantCulture);
    }
}
