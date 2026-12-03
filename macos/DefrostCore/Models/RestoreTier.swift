import Foundation

public enum GlacierRestoreTier: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case expedited = "Expedited"
    case standard = "Standard"
    case bulk = "Bulk"

    public var id: String { rawValue }
    public var awsTierName: String { rawValue }
}

public struct RestoreTierOption: Sendable, Hashable, Identifiable {
    public let tier: GlacierRestoreTier
    public let title: String
    public let windowLabel: String
    public let description: String
    public let pricePerGbUsd: Decimal?
    public let isSupported: Bool

    public var id: GlacierRestoreTier { tier }

    public init(
        tier: GlacierRestoreTier,
        title: String,
        windowLabel: String,
        description: String,
        pricePerGbUsd: Decimal?,
        isSupported: Bool
    ) {
        self.tier = tier
        self.title = title
        self.windowLabel = windowLabel
        self.description = description
        self.pricePerGbUsd = pricePerGbUsd
        self.isSupported = isSupported
    }
}

public enum RestoreValidationError: LocalizedError, Equatable {
    case storageClassNotArchived(S3StorageClass)
    case unsupportedTier(GlacierRestoreTier, S3StorageClass)
    case invalidRetentionDays(Int)

    public var errorDescription: String? {
        switch self {
        case .storageClassNotArchived(let sc):
            return "Objects in \(sc.awsCode) are immediately readable and do not require Glacier restoration."
        case .unsupportedTier(let tier, let sc):
            return "Restore tier '\(tier.awsTierName)' is not supported for storage class \(sc.awsCode)."
        case .invalidRetentionDays(let days):
            return "Retention days (\(days)) must be between \(RestoreTierPolicy.minRetentionDays) and \(RestoreTierPolicy.maxRetentionDays)."
        }
    }
}

public enum RestoreTierPolicy {
    public static let minRetentionDays = 1
    public static let maxRetentionDays = 30

    public static func isTierAllowed(storageClass: S3StorageClass, tier: GlacierRestoreTier) -> Bool {
        switch storageClass {
        case .deepArchive:
            return tier == .standard || tier == .bulk
        case .glacier:
            return tier == .expedited || tier == .standard || tier == .bulk
        default:
            return false
        }
    }

    public static func tierOptions(for storageClass: S3StorageClass) -> [RestoreTierOption] {
        if storageClass == .deepArchive {
            return [
                RestoreTierOption(
                    tier: .standard,
                    title: "Standard (12 hours)",
                    windowLabel: "12h",
                    description: "Balanced retrieval window for Deep Archive",
                    pricePerGbUsd: Decimal(string: "0.02"),
                    isSupported: true
                ),
                RestoreTierOption(
                    tier: .bulk,
                    title: "Bulk (48 hours)",
                    windowLabel: "48h",
                    description: "Lowest-cost overnight or weekend batch restore",
                    pricePerGbUsd: Decimal(string: "0.0025"),
                    isSupported: true
                ),
                RestoreTierOption(
                    tier: .expedited,
                    title: "Expedited (1–5 minutes)",
                    windowLabel: "1–5m",
                    description: "Available for Glacier Flexible Retrieval only",
                    pricePerGbUsd: nil,
                    isSupported: false
                )
            ]
        }

        let isGlacier = storageClass == .glacier
        return [
            RestoreTierOption(
                tier: .standard,
                title: "Standard (3–5 hours)",
                windowLabel: "3–5h",
                description: "Balanced retrieval window for Glacier Flexible Retrieval",
                pricePerGbUsd: Decimal(string: "0.01"),
                isSupported: isGlacier
            ),
            RestoreTierOption(
                tier: .bulk,
                title: "Bulk (5–12 hours)",
                windowLabel: "5–12h",
                description: "Lowest-cost batch retrieval for Glacier Flexible Retrieval",
                pricePerGbUsd: Decimal(string: "0.0025"),
                isSupported: isGlacier
            ),
            RestoreTierOption(
                tier: .expedited,
                title: "Expedited (1–5 minutes)",
                windowLabel: "1–5m",
                description: "Urgent retrieval for Glacier Flexible Retrieval objects",
                pricePerGbUsd: Decimal(string: "0.03"),
                isSupported: isGlacier
            )
        ]
    }

    public static func validateRestoreRequest(
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier,
        retentionDays: Int
    ) throws {
        guard storageClass.requiresRestore else {
            throw RestoreValidationError.storageClassNotArchived(storageClass)
        }
        guard isTierAllowed(storageClass: storageClass, tier: tier) else {
            throw RestoreValidationError.unsupportedTier(tier, storageClass)
        }
        guard retentionDays >= minRetentionDays && retentionDays <= maxRetentionDays else {
            throw RestoreValidationError.invalidRetentionDays(retentionDays)
        }
    }

    public static func estimateRetrievalCostUsd(
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier,
        sizeBytes: Int64
    ) -> Decimal {
        guard sizeBytes > 0, isTierAllowed(storageClass: storageClass, tier: tier) else {
            return 0
        }

        let rate: Decimal
        switch (storageClass, tier) {
        case (.deepArchive, .standard):
            rate = Decimal(string: "0.02")!
        case (.deepArchive, .bulk):
            rate = Decimal(string: "0.0025")!
        case (.glacier, .expedited):
            rate = Decimal(string: "0.03")!
        case (.glacier, .standard):
            rate = Decimal(string: "0.01")!
        case (.glacier, .bulk):
            rate = Decimal(string: "0.0025")!
        default:
            return 0
        }

        let bytesPerGb = Decimal(1_073_741_824)
        let sizeGb = Decimal(sizeBytes) / bytesPerGb
        var product = sizeGb * rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &product, 4, .plain)
        return rounded
    }

    /// Upper-bound AWS retrieval SLA window for estimating when a restored copy becomes available.
    public static func estimateRestoreDuration(
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier
    ) -> TimeInterval {
        switch (storageClass, tier) {
        case (.deepArchive, .standard):
            return 12 * 3600
        case (.deepArchive, .bulk):
            return 48 * 3600
        case (.glacier, .expedited):
            return 5 * 60
        case (.glacier, .standard):
            return 5 * 3600
        case (.glacier, .bulk):
            return 12 * 3600
        default:
            return 12 * 3600
        }
    }
}
