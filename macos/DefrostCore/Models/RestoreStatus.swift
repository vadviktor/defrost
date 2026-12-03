import Foundation

public enum RestoreState: String, Codable, Sendable, Hashable {
    case notArchived
    case frozen
    case restoring
    case ready
}

public struct RestoreInfo: Codable, Sendable, Hashable {
    public let state: RestoreState
    public let expiryDateUtc: Date?
    public let rawHeader: String?

    public init(state: RestoreState, expiryDateUtc: Date? = nil, rawHeader: String? = nil) {
        self.state = state
        self.expiryDateUtc = expiryDateUtc
        self.rawHeader = rawHeader
    }

    public var isDownloadable: Bool {
        state == .notArchived || state == .ready
    }

    public func formatRemainingWindow(now: Date = Date()) -> String {
        guard state == .ready, let expiry = expiryDateUtc else {
            return ""
        }
        let remaining = expiry.timeIntervalSince(now)
        if remaining <= 0 {
            return "Expired"
        }
        let days = remaining / 86_400
        if days >= 1 {
            return "\(Int(ceil(days)))d"
        }
        let hours = remaining / 3_600
        if hours >= 1 {
            return "\(Int(ceil(hours)))h"
        }
        let minutes = max(1, Int(ceil(remaining / 60)))
        return "\(minutes)m"
    }
}

public enum RestoreHeaderParser {
    private static let ongoingPattern = try! NSRegularExpression(
        pattern: #"ongoing-request\s*=\s*"(true|false)""#,
        options: [.caseInsensitive]
    )

    private static let expiryPattern = try! NSRegularExpression(
        pattern: #"expiry-date\s*=\s*"([^"]+)""#,
        options: [.caseInsensitive]
    )

    /// Parses the S3 `HeadObject` / `GetObject` `Restore` header combined with the object's storage class.
    public static func parse(
        storageClass: S3StorageClass,
        restoreHeader: String?,
        now: Date = Date()
    ) -> RestoreInfo {
        guard storageClass.requiresRestore else {
            return RestoreInfo(state: .notArchived, expiryDateUtc: nil, rawHeader: restoreHeader)
        }

        guard let header = restoreHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !header.isEmpty else {
            return RestoreInfo(state: .frozen, expiryDateUtc: nil, rawHeader: nil)
        }

        let nsRange = NSRange(header.startIndex..<header.endIndex, in: header)
        guard let ongoingMatch = ongoingPattern.firstMatch(in: header, range: nsRange),
              let valRange = Range(ongoingMatch.range(at: 1), in: header) else {
            return RestoreInfo(state: .frozen, expiryDateUtc: nil, rawHeader: header)
        }

        let isOngoing = header[valRange].lowercased() == "true"
        if isOngoing {
            return RestoreInfo(state: .restoring, expiryDateUtc: nil, rawHeader: header)
        }

        var expiry: Date?
        if let expiryMatch = expiryPattern.firstMatch(in: header, range: nsRange),
           let dateRange = Range(expiryMatch.range(at: 1), in: header) {
            let rawDate = String(header[dateRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            expiry = parseHttpDate(rawDate)
        }

        if let expiry, expiry <= now {
            return RestoreInfo(state: .frozen, expiryDateUtc: expiry, rawHeader: header)
        }

        return RestoreInfo(state: .ready, expiryDateUtc: expiry, rawHeader: header)
    }

    public static func parseHttpDate(_ value: String) -> Date? {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let parsed = formatter.date(from: value) {
                return parsed
            }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = iso.date(from: value) {
            return parsed
        }
        let isoSimple = ISO8601DateFormatter()
        return isoSimple.date(from: value)
    }

    public static func formatHttpDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }
}
