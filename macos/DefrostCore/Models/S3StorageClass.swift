import Foundation

public enum S3StorageClass: String, Codable, CaseIterable, Sendable, Hashable {
    case standard = "STANDARD"
    case standardIa = "STANDARD_IA"
    case oneZoneIa = "ONEZONE_IA"
    case intelligentTiering = "INTELLIGENT_TIERING"
    case glacierIr = "GLACIER_IR"
    case glacier = "GLACIER"
    case deepArchive = "DEEP_ARCHIVE"
    case reducedRedundancy = "REDUCED_REDUNDANCY"
    case unknown = "UNKNOWN"

    public static func parse(_ code: String?) -> S3StorageClass {
        guard let trimmed = code?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return .standard
        }
        return S3StorageClass(rawValue: trimmed.uppercased()) ?? .unknown
    }

    public var awsCode: String {
        rawValue
    }

    /// Objects in `GLACIER` (Flexible Retrieval) and `DEEP_ARCHIVE` require `RestoreObject` before `GetObject`.
    /// Objects in `GLACIER_IR` (Instant Retrieval) are immediately readable and do NOT require restore.
    public var requiresRestore: Bool {
        self == .glacier || self == .deepArchive
    }
}
