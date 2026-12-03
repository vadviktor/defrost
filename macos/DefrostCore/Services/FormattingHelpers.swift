import Foundation

public enum FormattingHelpers {
    private static let sizeUnits = ["B", "KB", "MB", "GB", "TB", "PB"]

    public static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 0 { return "—" }
        if bytes < 1024 { return "\(bytes) B" }

        var value = Double(bytes)
        var unitIndex = 0
        while value >= 1024.0 && unitIndex < sizeUnits.count - 1 {
            value /= 1024.0
            unitIndex += 1
        }

        let formatted: String
        if value >= 100 {
            formatted = trimTrailingZeros(String(format: "%.1f", value))
        } else {
            formatted = trimTrailingZeros(String(format: "%.2f", value))
        }
        return "\(formatted) \(sizeUnits[unitIndex])"
    }

    public static func formatSpeed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0, bytesPerSecond.isFinite else {
            return "0 MB/s"
        }
        let mbPerSec = bytesPerSecond / (1024.0 * 1024.0)
        if mbPerSec >= 1.0 {
            return String(format: "%.1f MB/s", mbPerSec)
        }
        let kbPerSec = bytesPerSecond / 1024.0
        return String(format: "%.1f KB/s", kbPerSec)
    }

    public static func formatEta(remainingBytes: Int64, bytesPerSecond: Double) -> String {
        guard remainingBytes > 0, bytesPerSecond > 0, bytesPerSecond.isFinite else {
            return "—"
        }
        let seconds = Int(ceil(Double(remainingBytes) / bytesPerSecond))
        if seconds < 60 {
            return "\(seconds)s remaining"
        }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours >= 1 {
            return "\(hours)h \(minutes)m remaining"
        }
        return String(format: "%dm %02ds remaining", minutes, secs)
    }

    public static func formatRelativeTimestamp(_ timestamp: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let timestamp else { return "—" }
        if calendar.isDate(timestamp, inSameDayAs: now) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "Today, \(f.string(from: timestamp))"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(timestamp, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let yearNow = calendar.component(.year, from: now)
        let yearTs = calendar.component(.year, from: timestamp)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = yearNow == yearTs ? "MMM d" : "yyyy-MM-dd"
        return f.string(from: timestamp)
    }

    public static func formatUsdEstimate(_ usd: Decimal) -> String {
        if usd <= 0 {
            return "Est. $0.00"
        }
        let doubleVal = NSDecimalNumber(decimal: usd).doubleValue
        if doubleVal < 0.01 {
            return String(format: "Est. $%.4f", doubleVal)
        }
        return String(format: "Est. $%.2f", doubleVal)
    }

    public static func formatAge(_ timestampUtc: Date?, now: Date = Date()) -> String {
        guard let timestampUtc else { return "Never" }
        let elapsed = now.timeIntervalSince(timestampUtc)
        if elapsed < 60 {
            return "Just now"
        }
        if elapsed < 3600 {
            return "\(Int(elapsed / 60))m ago"
        }
        if elapsed < 86_400 {
            let hours = Int(elapsed / 3600)
            let mins = Int((elapsed.truncatingRemainder(dividingBy: 3600)) / 60)
            return mins > 0 ? "\(hours)h \(mins)m ago" : "\(hours)h ago"
        }
        let days = Int(elapsed / 86_400)
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    public static func formatCountdown(targetUtc: Date, now: Date = Date()) -> String {
        let remaining = targetUtc.timeIntervalSince(now)
        if remaining <= 0 {
            return "Completing soon"
        }
        if remaining >= 86_400 {
            let days = Int(remaining / 86_400)
            let hours = Int((remaining.truncatingRemainder(dividingBy: 86_400)) / 3600)
            return hours > 0 ? "~\(days)d \(hours)h" : "~\(days)d"
        }
        if remaining >= 3600 {
            let hours = Int(remaining / 3600)
            let mins = Int((remaining.truncatingRemainder(dividingBy: 3600)) / 60)
            return mins > 0 ? "~\(hours)h \(mins)m" : "~\(hours)h"
        }
        return "~\(max(1, Int(ceil(remaining / 60))))m"
    }

    public static func formatExpectedAvailability(targetUtc: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"
        if calendar.isDate(targetUtc, inSameDayAs: now) {
            return "Today, \(timeFormatter.string(from: targetUtc))"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(targetUtc, inSameDayAs: tomorrow) {
            return "Tomorrow, \(timeFormatter.string(from: targetUtc))"
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, HH:mm"
        return f.string(from: targetUtc)
    }

    public static func formatShortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    private static func trimTrailingZeros(_ string: String) -> String {
        guard string.contains(".") else { return string }
        var s = string
        while s.last == "0" { s.removeLast() }
        if s.last == "." { s.removeLast() }
        return s
    }
}
