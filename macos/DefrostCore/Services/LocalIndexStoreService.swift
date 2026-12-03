import Foundation

public struct LocalProfileCacheState: Codable, Sendable {
    public var profileKey: String
    public var lastIndexedAtUtc: Date?
    public var buckets: [S3BucketItem]
    public var indexedObjects: [S3ObjectItem]
    public var glacierRestores: [GlacierRestoreJob]

    public init(
        profileKey: String,
        lastIndexedAtUtc: Date? = nil,
        buckets: [S3BucketItem] = [],
        indexedObjects: [S3ObjectItem] = [],
        glacierRestores: [GlacierRestoreJob] = []
    ) {
        self.profileKey = profileKey
        self.lastIndexedAtUtc = lastIndexedAtUtc
        self.buckets = buckets
        self.indexedObjects = indexedObjects
        self.glacierRestores = glacierRestores
    }
}

public protocol LocalIndexStoring: Sendable {
    func profileKey(for config: AwsProfileConfig) -> String
    func load(profileKey: String, now: Date) -> LocalProfileCacheState
    func save(_ state: LocalProfileCacheState) throws
}

public extension LocalIndexStoring {
    func load(profileKey: String) -> LocalProfileCacheState {
        load(profileKey: profileKey, now: Date())
    }
}

/// Persists per-profile S3 bucket/object indexes and active/ready Glacier restore jobs
/// under `~/Library/Application Support/Defrost/cache` so restarts immediately display
/// index age and ongoing restorations without reindexing all buckets on launch.
public final class LocalIndexStoreService: LocalIndexStoring {
    private let cacheDirectory: URL

    public init(cacheDirectory: URL? = nil) {
        self.cacheDirectory = cacheDirectory ?? KeychainCredentialVaultService.defaultConfigDirectory()
            .appendingPathComponent("cache", isDirectory: true)
    }

    public func profileKey(for config: AwsProfileConfig) -> String {
        let raw = config.authSource == .explicitKeys
            ? "explicit_\(config.region)_\(config.customServiceUrl)"
            : "profile_\(config.activeProfileName)_\(config.region)"
        let sanitized = sanitizeKey(raw)
        return sanitized.isEmpty ? "default" : sanitized.lowercased()
    }

    public func load(profileKey: String, now: Date = Date()) -> LocalProfileCacheState {
        let url = stateFileUrl(for: profileKey)
        guard let data = try? Data(contentsOf: url) else {
            return LocalProfileCacheState(profileKey: profileKey)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var decoded = try? decoder.decode(LocalProfileCacheState.self, from: data) else {
            return LocalProfileCacheState(profileKey: profileKey)
        }

        // Re-evaluate expiry against current clock so expired copies are not shown as Ready
        decoded.glacierRestores = decoded.glacierRestores.map { job in
            var copy = job
            var refreshed = RestoreHeaderParser.parse(
                storageClass: job.storageClass,
                restoreHeader: job.restoreInfo.rawHeader,
                now: now
            )
            if refreshed.state == .frozen && job.restoreInfo.state == .restoring {
                refreshed = RestoreInfo(state: .restoring, expiryDateUtc: nil, rawHeader: job.restoreInfo.rawHeader)
            } else if refreshed.state == .frozen,
                      job.restoreInfo.state == .ready,
                      let exp = job.restoreInfo.expiryDateUtc,
                      exp > now {
                refreshed = RestoreInfo(state: .ready, expiryDateUtc: exp, rawHeader: job.restoreInfo.rawHeader)
            }
            copy.restoreInfo = refreshed
            return copy
        }

        decoded.indexedObjects = decoded.indexedObjects.map { obj in
            switch obj.restoreInfo.state {
            case .ready:
                if let exp = obj.restoreInfo.expiryDateUtc, exp <= now {
                    return obj.withRestoreInfo(
                        RestoreInfo(state: .frozen, expiryDateUtc: exp, rawHeader: obj.restoreInfo.rawHeader)
                    )
                }
                return obj
            default:
                return obj
            }
        }

        return decoded
    }

    public func save(_ state: LocalProfileCacheState) throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        var sanitizedState = state
        sanitizedState.indexedObjects = state.indexedObjects.filter { !$0.isPrefix }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(sanitizedState)
        let url = stateFileUrl(for: state.profileKey)
        try data.write(to: url, options: [.atomic])
    }

    private func stateFileUrl(for profileKey: String) -> URL {
        let safe = sanitizeKey(profileKey)
        return cacheDirectory.appendingPathComponent("state-\(safe.isEmpty ? "default" : safe).json")
    }

    private func sanitizeKey(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        var out = ""
        var prevUnderscore = false
        for scalar in trimmed.unicodeScalars {
            if allowed.contains(scalar) {
                out.unicodeScalars.append(scalar)
                prevUnderscore = false
            } else if !prevUnderscore {
                out.append("_")
                prevUnderscore = true
            }
        }
        return out
    }
}
