import Foundation

public struct S3BucketItem: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let region: String
    public let creationDate: Date?

    public var id: String { name }

    public init(name: String, region: String, creationDate: Date? = nil) {
        self.name = name
        self.region = region
        self.creationDate = creationDate
    }
}

public struct S3ObjectItem: Codable, Sendable, Hashable, Identifiable {
    public let bucketName: String
    public let key: String
    public let displayName: String
    public let isPrefix: Bool
    public let sizeBytes: Int64
    public let lastModified: Date?
    public let storageClass: S3StorageClass
    public let restoreInfo: RestoreInfo
    public let eTag: String?

    public var id: String { "\(bucketName)/\(key)" }
    public var s3Uri: String { "s3://\(bucketName)/\(key)" }
    public var canDownloadDirectly: Bool { !isPrefix && restoreInfo.isDownloadable }
    public var canStartRestore: Bool {
        !isPrefix && storageClass.requiresRestore && restoreInfo.state == .frozen
    }

    public init(
        bucketName: String,
        key: String,
        displayName: String,
        isPrefix: Bool,
        sizeBytes: Int64,
        lastModified: Date?,
        storageClass: S3StorageClass,
        restoreInfo: RestoreInfo,
        eTag: String? = nil
    ) {
        self.bucketName = bucketName
        self.key = key
        self.displayName = displayName
        self.isPrefix = isPrefix
        self.sizeBytes = sizeBytes
        self.lastModified = lastModified
        self.storageClass = storageClass
        self.restoreInfo = restoreInfo
        self.eTag = eTag
    }

    public func withRestoreInfo(_ updated: RestoreInfo) -> S3ObjectItem {
        S3ObjectItem(
            bucketName: bucketName,
            key: key,
            displayName: displayName,
            isPrefix: isPrefix,
            sizeBytes: sizeBytes,
            lastModified: lastModified,
            storageClass: storageClass,
            restoreInfo: updated,
            eTag: eTag
        )
    }
}

public struct LocalFileItem: Sendable, Hashable, Identifiable {
    public let fullPath: String
    public let name: String
    public let isDirectory: Bool
    public let sizeBytes: Int64
    public let lastModified: Date

    public var id: String { fullPath }

    public init(
        fullPath: String,
        name: String,
        isDirectory: Bool,
        sizeBytes: Int64,
        lastModified: Date
    ) {
        self.fullPath = fullPath
        self.name = name
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
        self.lastModified = lastModified
    }
}

public enum TransferDirection: String, Codable, Sendable {
    case upload
    case download
}

public enum TransferState: String, Codable, Sendable {
    case queued
    case inProgress
    case completed
    case failed
    case cancelled
}

public struct TransferJob: Sendable, Identifiable, Hashable {
    public let id: UUID
    public let direction: TransferDirection
    public let fileName: String
    public let localPath: String
    public let bucketName: String
    public let objectKey: String
    public var totalBytes: Int64
    public var transferredBytes: Int64
    public var speedBytesPerSecond: Double
    public let multipartPartSizeMb: Int?
    public var state: TransferState
    public var errorMessage: String?
    public let startedAtUtc: Date
    public var completedAtUtc: Date?

    public var isActive: Bool {
        state == .queued || state == .inProgress
    }

    public var progressFraction: Double {
        if totalBytes <= 0 {
            return state == .completed ? 1.0 : 0.0
        }
        return min(1.0, max(0.0, Double(transferredBytes) / Double(totalBytes)))
    }

    public var progressPercent: Int {
        Int((progressFraction * 100.0).rounded())
    }

    public var s3Uri: String {
        "s3://\(bucketName)/\(objectKey)"
    }

    public init(
        id: UUID = UUID(),
        direction: TransferDirection,
        fileName: String,
        localPath: String,
        bucketName: String,
        objectKey: String,
        totalBytes: Int64,
        transferredBytes: Int64 = 0,
        speedBytesPerSecond: Double = 0,
        multipartPartSizeMb: Int? = nil,
        state: TransferState = .queued,
        errorMessage: String? = nil,
        startedAtUtc: Date = Date(),
        completedAtUtc: Date? = nil
    ) {
        self.id = id
        self.direction = direction
        self.fileName = fileName
        self.localPath = localPath
        self.bucketName = bucketName
        self.objectKey = objectKey
        self.totalBytes = totalBytes
        self.transferredBytes = transferredBytes
        self.speedBytesPerSecond = speedBytesPerSecond
        self.multipartPartSizeMb = multipartPartSizeMb
        self.state = state
        self.errorMessage = errorMessage
        self.startedAtUtc = startedAtUtc
        self.completedAtUtc = completedAtUtc
    }
}

public struct GlacierRestoreJob: Codable, Sendable, Identifiable, Hashable {
    public let bucketName: String
    public let objectKey: String
    public let fileName: String
    public let sizeBytes: Int64
    public let storageClass: S3StorageClass
    public let tier: GlacierRestoreTier
    public let retentionDays: Int
    public var restoreInfo: RestoreInfo
    public let requestedAtUtc: Date
    public var expectedReadyAtUtc: Date?
    public var lastPolledAtUtc: Date?
    public var isTierEstimated: Bool

    public var id: String { "\(bucketName)/\(objectKey)" }
    public var s3Uri: String { "s3://\(bucketName)/\(objectKey)" }
    public var isRestoring: Bool { restoreInfo.state == .restoring }
    public var isReady: Bool { restoreInfo.state == .ready }

    public var effectiveExpectedReadyUtc: Date {
        expectedReadyAtUtc ?? requestedAtUtc.addingTimeInterval(
            RestoreTierPolicy.estimateRestoreDuration(storageClass: storageClass, tier: tier)
        )
    }

    public init(
        bucketName: String,
        objectKey: String,
        fileName: String,
        sizeBytes: Int64,
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier,
        retentionDays: Int,
        restoreInfo: RestoreInfo = RestoreInfo(state: .restoring),
        requestedAtUtc: Date = Date(),
        expectedReadyAtUtc: Date? = nil,
        lastPolledAtUtc: Date? = nil,
        isTierEstimated: Bool = false
    ) {
        self.bucketName = bucketName
        self.objectKey = objectKey
        self.fileName = fileName
        self.sizeBytes = sizeBytes
        self.storageClass = storageClass
        self.tier = tier
        self.retentionDays = retentionDays
        self.restoreInfo = restoreInfo
        self.requestedAtUtc = requestedAtUtc
        self.expectedReadyAtUtc = expectedReadyAtUtc
        self.lastPolledAtUtc = lastPolledAtUtc
        self.isTierEstimated = isTierEstimated
    }
}

public enum AwsAuthSource: String, Codable, Sendable, Hashable {
    case profile
    case explicitKeys
}

public enum AppAppearancePreference: String, Codable, Sendable, Hashable, CaseIterable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public struct AwsProfileEntry: Codable, Sendable, Hashable, Identifiable {
    public let name: String
    public let region: String?
    public let authKind: String

    public var id: String { name }

    public var displayLabel: String {
        if let region, !region.isEmpty {
            return "\(name) (\(region) · \(authKind))"
        }
        return "\(name) (\(authKind))"
    }

    public init(name: String, region: String?, authKind: String) {
        self.name = name
        self.region = region
        self.authKind = authKind
    }
}

public struct AwsProfileConfig: Codable, Sendable, Hashable {
    public var authSource: AwsAuthSource
    public var activeProfileName: String
    public var region: String
    public var accessKeyId: String
    public var secretAccessKey: String
    public var sessionToken: String
    public var customServiceUrl: String
    public var appearance: AppAppearancePreference
    public var defaultGlacierTier: GlacierRestoreTier
    public var defaultRetentionDays: Int
    public var maxConcurrentTransfers: Int
    public var multipartPartSizeMb: Int

    public init(
        authSource: AwsAuthSource = .profile,
        activeProfileName: String = "default",
        region: String = "us-west-2",
        accessKeyId: String = "",
        secretAccessKey: String = "",
        sessionToken: String = "",
        customServiceUrl: String = "",
        appearance: AppAppearancePreference = .system,
        defaultGlacierTier: GlacierRestoreTier = .standard,
        defaultRetentionDays: Int = 7,
        maxConcurrentTransfers: Int = 4,
        multipartPartSizeMb: Int = 16
    ) {
        self.authSource = authSource
        self.activeProfileName = activeProfileName
        self.region = region
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
        self.sessionToken = sessionToken
        self.customServiceUrl = customServiceUrl
        self.appearance = appearance
        self.defaultGlacierTier = defaultGlacierTier
        self.defaultRetentionDays = defaultRetentionDays
        self.maxConcurrentTransfers = maxConcurrentTransfers
        self.multipartPartSizeMb = multipartPartSizeMb
    }
}

public struct CredentialTestResult: Sendable, Hashable {
    public let isSuccess: Bool
    public let accountId: String?
    public let arn: String?
    public let errorMessage: String?

    public init(isSuccess: Bool, accountId: String? = nil, arn: String? = nil, errorMessage: String? = nil) {
        self.isSuccess = isSuccess
        self.accountId = accountId
        self.arn = arn
        self.errorMessage = errorMessage
    }
}

public struct BreadcrumbSegment: Sendable, Hashable, Identifiable {
    public let label: String
    public let targetPath: String

    public var id: String { "\(label)::\(targetPath)" }

    public init(label: String, targetPath: String) {
        self.label = label
        self.targetPath = targetPath
    }
}
