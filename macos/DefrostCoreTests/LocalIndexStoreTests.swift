import XCTest
@testable import DefrostCore

final class LocalIndexStoreTests: XCTestCase {
    func testRoundTripAndExpiryReevaluation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("defrost-cache-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalIndexStoreService(cacheDirectory: tempDir)
        let config = AwsProfileConfig(activeProfileName: "prod", region: "us-west-2")
        let key = store.profileKey(for: config)

        let expiryDate = RestoreHeaderParser.parseHttpDate("Thu, 10 Dec 2026 12:00:00 GMT")!
        let restoreHeader = #"ongoing-request="false", expiry-date="Thu, 10 Dec 2026 12:00:00 GMT""#

        let state = LocalProfileCacheState(
            profileKey: key,
            lastIndexedAtUtc: Date(timeIntervalSince1970: 1_796_299_200),
            buckets: [S3BucketItem(name: "archive-bucket", region: "us-west-2")],
            indexedObjects: [
                S3ObjectItem(
                    bucketName: "archive-bucket",
                    key: "deep/file.tar.zst",
                    displayName: "file.tar.zst",
                    isPrefix: false,
                    sizeBytes: 5_000_000,
                    lastModified: nil,
                    storageClass: .deepArchive,
                    restoreInfo: RestoreInfo(state: .ready, expiryDateUtc: expiryDate, rawHeader: restoreHeader)
                )
            ],
            glacierRestores: [
                GlacierRestoreJob(
                    bucketName: "archive-bucket",
                    objectKey: "deep/file.tar.zst",
                    fileName: "file.tar.zst",
                    sizeBytes: 5_000_000,
                    storageClass: .deepArchive,
                    tier: .standard,
                    retentionDays: 7,
                    restoreInfo: RestoreInfo(state: .ready, expiryDateUtc: expiryDate, rawHeader: restoreHeader)
                )
            ]
        )

        try store.save(state)

        // Load before expiry -> Ready
        let beforeExpiry = expiryDate.addingTimeInterval(-3600)
        let loadedBefore = store.load(profileKey: key, now: beforeExpiry)
        XCTAssertEqual(loadedBefore.buckets.count, 1)
        XCTAssertEqual(loadedBefore.glacierRestores.first?.restoreInfo.state, .ready)
        XCTAssertEqual(loadedBefore.indexedObjects.first?.restoreInfo.state, .ready)

        // Load after expiry -> Frozen
        let afterExpiry = expiryDate.addingTimeInterval(3600)
        let loadedAfter = store.load(profileKey: key, now: afterExpiry)
        XCTAssertEqual(loadedAfter.glacierRestores.first?.restoreInfo.state, .frozen)
        XCTAssertEqual(loadedAfter.indexedObjects.first?.restoreInfo.state, .frozen)
    }
}
