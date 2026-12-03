import Foundation
import AWSS3
import AWSSTS
import AWSSDKIdentity
import Smithy
import SmithyIdentity

public protocol S3ClientServicing: Sendable {
    func testCredentials(config: AwsProfileConfig) async -> CredentialTestResult
    func listBuckets(config: AwsProfileConfig) async throws -> [S3BucketItem]
    func listObjects(
        config: AwsProfileConfig,
        bucketName: String,
        prefix: String,
        bucketRegion: String?
    ) async throws -> [S3ObjectItem]
    func listAllObjectsInBucket(
        config: AwsProfileConfig,
        bucketName: String,
        bucketRegion: String?,
        maxObjects: Int
    ) async throws -> [S3ObjectItem]
    func getRestoreStatus(
        config: AwsProfileConfig,
        bucketName: String,
        objectKey: String,
        bucketRegion: String?,
        storageClass: S3StorageClass
    ) async throws -> RestoreInfo
    func startRestore(
        config: AwsProfileConfig,
        bucketName: String,
        objectKey: String,
        bucketRegion: String?,
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier,
        retentionDays: Int
    ) async throws
    func uploadFile(
        config: AwsProfileConfig,
        job: TransferJob,
        bucketRegion: String?,
        onProgress: @escaping @Sendable (TransferJob) -> Void
    ) async
    func downloadFile(
        config: AwsProfileConfig,
        job: TransferJob,
        bucketRegion: String?,
        onProgress: @escaping @Sendable (TransferJob) -> Void
    ) async
}

public enum S3ClientServiceError: LocalizedError {
    case missingExplicitCredentials
    case localFileNotFound(String)
    case missingUploadId
    case missingBodyStream

    public var errorDescription: String? {
        switch self {
        case .missingExplicitCredentials:
            return "AWS Access Key ID and Secret Access Key are required when using Explicit Access Keys."
        case .localFileNotFound(let path):
            return "Local file not found: \(path)"
        case .missingUploadId:
            return "S3 did not return a multipart upload ID."
        case .missingBodyStream:
            return "S3 GetObject response did not contain a body stream."
        }
    }
}

public final class AwsS3ClientService: S3ClientServicing {
    private static let multipartThresholdBytes: Int64 = 16 * 1024 * 1024
    private static let largeFileThresholdBytes: Int64 = 2 * 1024 * 1024 * 1024

    public init() {}

    public func testCredentials(config: AwsProfileConfig) async -> CredentialTestResult {
        do {
            let resolver = try makeCredentialResolver(config: config)
            let region = normalizedRegion(config.region)
            let stsConfig = try await STSClient.STSClientConfig(
                awsCredentialIdentityResolver: resolver,
                region: region
            )
            let sts = STSClient(config: stsConfig)
            let output = try await sts.getCallerIdentity(input: GetCallerIdentityInput())
            return CredentialTestResult(
                isSuccess: true,
                accountId: output.account,
                arn: output.arn,
                errorMessage: nil
            )
        } catch {
            return CredentialTestResult(
                isSuccess: false,
                accountId: nil,
                arn: nil,
                errorMessage: SentryScrubber.scrub(error.localizedDescription)
            )
        }
    }

    public func listBuckets(config: AwsProfileConfig) async throws -> [S3BucketItem] {
        let client = try await makeS3Client(config: config, regionOverride: nil)
        let output = try await client.listBuckets(input: ListBucketsInput())
        let buckets = (output.buckets ?? [])
            .compactMap { bucket -> (name: String, date: Date?)? in
                guard let name = bucket.name else { return nil }
                return (name, bucket.creationDate)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let fallbackRegion = normalizedRegion(config.region)
        var results: [S3BucketItem] = []
        results.reserveCapacity(buckets.count)

        for bucket in buckets {
            try Task.checkCancellation()
            var region = fallbackRegion
            if config.customServiceUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                do {
                    let loc = try await client.getBucketLocation(
                        input: GetBucketLocationInput(bucket: bucket.name)
                    )
                    if let raw = loc.locationConstraint?.rawValue, !raw.isEmpty {
                        region = raw == "EU" ? "eu-west-1" : raw
                    } else {
                        region = "us-east-1"
                    }
                } catch {
                    // Keep fallback region if IAM denies s3:GetBucketLocation
                }
            }
            results.append(S3BucketItem(name: bucket.name, region: region, creationDate: bucket.date))
        }

        return results
    }

    public func listObjects(
        config: AwsProfileConfig,
        bucketName: String,
        prefix: String,
        bucketRegion: String?
    ) async throws -> [S3ObjectItem] {
        let client = try await makeS3Client(config: config, regionOverride: bucketRegion)
        let normalizedPrefix = Self.normalizePrefix(prefix)

        var items: [S3ObjectItem] = []
        var continuationToken: String?

        repeat {
            try Task.checkCancellation()
            let output = try await client.listObjectsV2(
                input: ListObjectsV2Input(
                    bucket: bucketName,
                    continuationToken: continuationToken,
                    delimiter: "/",
                    maxKeys: 1000,
                    prefix: normalizedPrefix.isEmpty ? nil : normalizedPrefix
                )
            )

            for commonPrefix in output.commonPrefixes ?? [] {
                guard let rawPrefix = commonPrefix.prefix else { continue }
                let displayName = Self.trimPrefix(rawPrefix, prefix: normalizedPrefix)
                guard !displayName.isEmpty else { continue }
                items.append(
                    S3ObjectItem(
                        bucketName: bucketName,
                        key: rawPrefix,
                        displayName: displayName,
                        isPrefix: true,
                        sizeBytes: 0,
                        lastModified: nil,
                        storageClass: .standard,
                        restoreInfo: RestoreInfo(state: .notArchived)
                    )
                )
            }

            for obj in output.contents ?? [] {
                guard let key = obj.key, key != normalizedPrefix else { continue }
                let displayName = Self.trimPrefix(key, prefix: normalizedPrefix)
                guard !displayName.isEmpty else { continue }
                let storageClass = S3StorageClass.parse(obj.storageClass?.rawValue)
                let restoreInfo = storageClass.requiresRestore
                    ? RestoreInfo(state: .frozen)
                    : RestoreInfo(state: .notArchived)
                items.append(
                    S3ObjectItem(
                        bucketName: bucketName,
                        key: key,
                        displayName: displayName,
                        isPrefix: false,
                        sizeBytes: Int64(obj.size ?? 0),
                        lastModified: obj.lastModified,
                        storageClass: storageClass,
                        restoreInfo: restoreInfo,
                        eTag: obj.eTag
                    )
                )
            }

            continuationToken = (output.isTruncated == true) ? output.nextContinuationToken : nil
        } while continuationToken != nil && items.count < 2000

        // Enrich archived objects with HeadObject Restore status (bounded concurrency)
        items = await enrichArchivedObjects(client: client, bucketName: bucketName, items: items, limit: 50, maxConcurrent: 6)

        return items.sorted { lhs, rhs in
            if lhs.isPrefix != rhs.isPrefix {
                return lhs.isPrefix && !rhs.isPrefix
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    public func listAllObjectsInBucket(
        config: AwsProfileConfig,
        bucketName: String,
        bucketRegion: String?,
        maxObjects: Int = 2000
    ) async throws -> [S3ObjectItem] {
        let client = try await makeS3Client(config: config, regionOverride: bucketRegion)
        var results: [S3ObjectItem] = []
        var continuationToken: String?

        repeat {
            try Task.checkCancellation()
            let output = try await client.listObjectsV2(
                input: ListObjectsV2Input(
                    bucket: bucketName,
                    continuationToken: continuationToken,
                    maxKeys: min(1000, maxObjects)
                )
            )

            for obj in output.contents ?? [] {
                guard let key = obj.key, !key.hasSuffix("/") else { continue }
                let storageClass = S3StorageClass.parse(obj.storageClass?.rawValue)
                let displayName: String
                if let lastSlash = key.lastIndex(of: "/") {
                    displayName = String(key[key.index(after: lastSlash)...])
                } else {
                    displayName = key
                }
                results.append(
                    S3ObjectItem(
                        bucketName: bucketName,
                        key: key,
                        displayName: displayName,
                        isPrefix: false,
                        sizeBytes: Int64(obj.size ?? 0),
                        lastModified: obj.lastModified,
                        storageClass: storageClass,
                        restoreInfo: storageClass.requiresRestore
                            ? RestoreInfo(state: .frozen)
                            : RestoreInfo(state: .notArchived),
                        eTag: obj.eTag
                    )
                )
                if results.count >= maxObjects { break }
            }

            continuationToken = (output.isTruncated == true && results.count < maxObjects)
                ? output.nextContinuationToken
                : nil
        } while continuationToken != nil

        return await enrichArchivedObjects(client: client, bucketName: bucketName, items: results, limit: 200, maxConcurrent: 8)
    }

    public func getRestoreStatus(
        config: AwsProfileConfig,
        bucketName: String,
        objectKey: String,
        bucketRegion: String?,
        storageClass: S3StorageClass
    ) async throws -> RestoreInfo {
        let client = try await makeS3Client(config: config, regionOverride: bucketRegion)
        let head = try await client.headObject(
            input: HeadObjectInput(bucket: bucketName, key: objectKey)
        )
        return RestoreHeaderParser.parse(storageClass: storageClass, restoreHeader: head.restore)
    }

    public func startRestore(
        config: AwsProfileConfig,
        bucketName: String,
        objectKey: String,
        bucketRegion: String?,
        storageClass: S3StorageClass,
        tier: GlacierRestoreTier,
        retentionDays: Int
    ) async throws {
        try RestoreTierPolicy.validateRestoreRequest(
            storageClass: storageClass,
            tier: tier,
            retentionDays: retentionDays
        )

        let client = try await makeS3Client(config: config, regionOverride: bucketRegion)
        let s3Tier: S3ClientTypes.Tier
        switch tier {
        case .expedited: s3Tier = .expedited
        case .standard: s3Tier = .standard
        case .bulk: s3Tier = .bulk
        }

        let restoreRequest = S3ClientTypes.RestoreRequest(
            days: retentionDays,
            glacierJobParameters: S3ClientTypes.GlacierJobParameters(tier: s3Tier)
        )

        _ = try await client.restoreObject(
            input: RestoreObjectInput(
                bucket: bucketName,
                key: objectKey,
                restoreRequest: restoreRequest
            )
        )
    }

    public func uploadFile(
        config: AwsProfileConfig,
        job: TransferJob,
        bucketRegion: String?,
        onProgress: @escaping @Sendable (TransferJob) -> Void
    ) async {
        var mutableJob = job
        let fileUrl = URL(fileURLWithPath: job.localPath)
        guard FileManager.default.fileExists(atPath: job.localPath),
              let attrs = try? FileManager.default.attributesOfItem(atPath: job.localPath),
              let fileSize = (attrs[.size] as? NSNumber)?.int64Value else {
            mutableJob.state = .failed
            mutableJob.errorMessage = S3ClientServiceError.localFileNotFound(job.localPath).localizedDescription
            onProgress(mutableJob)
            return
        }

        mutableJob.totalBytes = fileSize
        mutableJob.state = .inProgress
        onProgress(mutableJob)

        let startTime = Date()
        do {
            let client = try await makeS3Client(config: config, regionOverride: bucketRegion)

            if fileSize < Self.multipartThresholdBytes {
                try Task.checkCancellation()
                let data = try Data(contentsOf: fileUrl)
                _ = try await client.putObject(
                    input: PutObjectInput(
                        body: .data(data),
                        bucket: job.bucketName,
                        contentLength: Int(fileSize),
                        key: job.objectKey
                    )
                )
                mutableJob.transferredBytes = fileSize
                let elapsed = max(0.1, Date().timeIntervalSince(startTime))
                mutableJob.speedBytesPerSecond = Double(fileSize) / elapsed
                mutableJob.state = .completed
                mutableJob.completedAtUtc = Date()
                onProgress(mutableJob)
                return
            }

            // Multipart upload for large files
            let configuredPartBytes = Int64(max(5, config.multipartPartSizeMb)) * 1024 * 1024
            let partSize: Int64 = fileSize >= Self.largeFileThresholdBytes
                ? max(64 * 1024 * 1024, configuredPartBytes)
                : configuredPartBytes

            let createOut = try await client.createMultipartUpload(
                input: CreateMultipartUploadInput(bucket: job.bucketName, key: job.objectKey)
            )
            guard let uploadId = createOut.uploadId else {
                throw S3ClientServiceError.missingUploadId
            }

            let handle = try FileHandle(forReadingFrom: fileUrl)
            defer { try? handle.close() }

            var completedParts: [S3ClientTypes.CompletedPart] = []
            var partNumber = 1
            var uploadedBytes: Int64 = 0

            do {
                while uploadedBytes < fileSize {
                    try Task.checkCancellation()
                    let remaining = fileSize - uploadedBytes
                    let chunkSize = Int(min(partSize, remaining))
                    guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                        break
                    }

                    let partOut = try await client.uploadPart(
                        input: UploadPartInput(
                            body: .data(chunk),
                            bucket: job.bucketName,
                            contentLength: chunk.count,
                            key: job.objectKey,
                            partNumber: partNumber,
                            uploadId: uploadId
                        )
                    )

                    completedParts.append(
                        S3ClientTypes.CompletedPart(eTag: partOut.eTag, partNumber: partNumber)
                    )
                    uploadedBytes += Int64(chunk.count)
                    partNumber += 1

                    let elapsed = max(0.2, Date().timeIntervalSince(startTime))
                    mutableJob.transferredBytes = uploadedBytes
                    mutableJob.speedBytesPerSecond = Double(uploadedBytes) / elapsed
                    onProgress(mutableJob)
                }

                try Task.checkCancellation()
                _ = try await client.completeMultipartUpload(
                    input: CompleteMultipartUploadInput(
                        bucket: job.bucketName,
                        key: job.objectKey,
                        multipartUpload: S3ClientTypes.CompletedMultipartUpload(parts: completedParts),
                        uploadId: uploadId
                    )
                )

                mutableJob.transferredBytes = fileSize
                mutableJob.state = .completed
                mutableJob.completedAtUtc = Date()
                onProgress(mutableJob)
            } catch {
                // Clean up incomplete multipart upload on cancel or error
                _ = try? await client.abortMultipartUpload(
                    input: AbortMultipartUploadInput(
                        bucket: job.bucketName,
                        key: job.objectKey,
                        uploadId: uploadId
                    )
                )
                throw error
            }
        } catch is CancellationError {
            mutableJob.state = .cancelled
            onProgress(mutableJob)
        } catch {
            mutableJob.state = .failed
            mutableJob.errorMessage = SentryScrubber.scrub(error.localizedDescription)
            onProgress(mutableJob)
        }
    }

    public func downloadFile(
        config: AwsProfileConfig,
        job: TransferJob,
        bucketRegion: String?,
        onProgress: @escaping @Sendable (TransferJob) -> Void
    ) async {
        var mutableJob = job
        mutableJob.state = .inProgress
        onProgress(mutableJob)

        let startTime = Date()
        let destUrl = URL(fileURLWithPath: job.localPath)
        let tempUrl = destUrl.appendingPathExtension("defrost-part")

        do {
            try FileManager.default.createDirectory(
                at: destUrl.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let client = try await makeS3Client(config: config, regionOverride: bucketRegion)
            let output = try await client.getObject(
                input: GetObjectInput(bucket: job.bucketName, key: job.objectKey)
            )
            if let contentLength = output.contentLength, contentLength > 0 {
                mutableJob.totalBytes = Int64(contentLength)
            }

            guard let body = output.body else {
                throw S3ClientServiceError.missingBodyStream
            }

            if FileManager.default.fileExists(atPath: tempUrl.path) {
                try FileManager.default.removeItem(at: tempUrl)
            }
            FileManager.default.createFile(atPath: tempUrl.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempUrl)

            var downloadedBytes: Int64 = 0
            var lastReport = Date.distantPast

            do {
                switch body {
                case .data(let data):
                    if let data {
                        try handle.write(contentsOf: data)
                        downloadedBytes = Int64(data.count)
                    }
                case .stream(let stream):
                    while let chunk = try await stream.readAsync(upToCount: 256 * 1024), !chunk.isEmpty {
                        try Task.checkCancellation()
                        try handle.write(contentsOf: chunk)
                        downloadedBytes += Int64(chunk.count)
                        let now = Date()
                        if now.timeIntervalSince(lastReport) >= 0.15 {
                            lastReport = now
                            let elapsed = max(0.2, now.timeIntervalSince(startTime))
                            mutableJob.transferredBytes = downloadedBytes
                            mutableJob.speedBytesPerSecond = Double(downloadedBytes) / elapsed
                            onProgress(mutableJob)
                        }
                    }
                case .noStream:
                    break
                }
                try handle.close()
            } catch {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempUrl)
                throw error
            }

            if FileManager.default.fileExists(atPath: destUrl.path) {
                try FileManager.default.removeItem(at: destUrl)
            }
            try FileManager.default.moveItem(at: tempUrl, to: destUrl)

            let elapsed = max(0.1, Date().timeIntervalSince(startTime))
            mutableJob.transferredBytes = max(downloadedBytes, mutableJob.totalBytes)
            mutableJob.totalBytes = max(downloadedBytes, mutableJob.totalBytes)
            mutableJob.speedBytesPerSecond = Double(downloadedBytes) / elapsed
            mutableJob.state = .completed
            mutableJob.completedAtUtc = Date()
            onProgress(mutableJob)
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: tempUrl)
            mutableJob.state = .cancelled
            onProgress(mutableJob)
        } catch {
            try? FileManager.default.removeItem(at: tempUrl)
            mutableJob.state = .failed
            mutableJob.errorMessage = SentryScrubber.scrub(error.localizedDescription)
            onProgress(mutableJob)
        }
    }

    // MARK: - Private helpers

    private func enrichArchivedObjects(
        client: S3Client,
        bucketName: String,
        items: [S3ObjectItem],
        limit: Int,
        maxConcurrent: Int
    ) async -> [S3ObjectItem] {
        let archivedIndices = items.indices.filter { !items[$0].isPrefix && items[$0].storageClass.requiresRestore }
        guard !archivedIndices.isEmpty else { return items }

        let targetIndices = Array(archivedIndices.prefix(limit))
        var updated = items

        await withTaskGroup(of: (Int, RestoreInfo?).self) { group in
            var active = 0
            var cursor = 0

            while cursor < targetIndices.count || active > 0 {
                while active < maxConcurrent && cursor < targetIndices.count {
                    let idx = targetIndices[cursor]
                    let item = items[idx]
                    cursor += 1
                    active += 1
                    group.addTask {
                        do {
                            let head = try await client.headObject(
                                input: HeadObjectInput(bucket: bucketName, key: item.key)
                            )
                            let parsed = RestoreHeaderParser.parse(
                                storageClass: item.storageClass,
                                restoreHeader: head.restore
                            )
                            return (idx, parsed)
                        } catch {
                            return (idx, nil)
                        }
                    }
                }

                if let (idx, parsed) = await group.next() {
                    active -= 1
                    if let parsed {
                        updated[idx] = updated[idx].withRestoreInfo(parsed)
                    }
                }
            }
        }

        return updated
    }

    private func makeS3Client(config: AwsProfileConfig, regionOverride: String?) async throws -> S3Client {
        let resolver = try makeCredentialResolver(config: config)
        let region = normalizedRegion(regionOverride ?? config.region)
        let customEndpoint = config.customServiceUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        let s3Config = try await S3Client.S3ClientConfig(
            awsCredentialIdentityResolver: resolver,
            region: region,
            forcePathStyle: !customEndpoint.isEmpty,
            endpoint: customEndpoint.isEmpty ? nil : customEndpoint
        )
        return S3Client(config: s3Config)
    }

    private func makeCredentialResolver(config: AwsProfileConfig) throws -> any AWSCredentialIdentityResolver {
        switch config.authSource {
        case .explicitKeys:
            let keyId = config.accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines)
            let secret = config.secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let token = config.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyId.isEmpty, !secret.isEmpty else {
                throw S3ClientServiceError.missingExplicitCredentials
            }
            let identity = AWSCredentialIdentity(
                accessKey: keyId,
                secret: secret,
                sessionToken: token.isEmpty ? nil : token
            )
            return StaticAWSCredentialIdentityResolver(identity)

        case .profile:
            let profileName = config.activeProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
            return ProfileAWSCredentialIdentityResolver(
                profileName: profileName.isEmpty ? "default" : profileName
            )
        }
    }

    private func normalizedRegion(_ region: String?) -> String {
        let trimmed = region?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "us-west-2" : trimmed
    }

    public static func normalizePrefix(_ prefix: String) -> String {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let noLeading = trimmed.drop(while: { $0 == "/" })
        let str = String(noLeading)
        return str.hasSuffix("/") ? str : str + "/"
    }

    public static func trimPrefix(_ key: String, prefix: String) -> String {
        if !prefix.isEmpty && key.hasPrefix(prefix) {
            return String(key.dropFirst(prefix.count))
        }
        return key
    }
}
