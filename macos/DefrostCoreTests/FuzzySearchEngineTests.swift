import XCTest
@testable import DefrostCore

final class FuzzySearchEngineTests: XCTestCase {
    private let engine = FuzzySearchEngine()

    private func makeObject(
        bucket: String = "prod-media",
        key: String,
        storageClass: S3StorageClass = .standard,
        restoreState: RestoreState = .notArchived
    ) -> S3ObjectItem {
        let display = key.split(separator: "/").last.map(String.init) ?? key
        return S3ObjectItem(
            bucketName: bucket,
            key: key,
            displayName: display,
            isPrefix: false,
            sizeBytes: 1024,
            lastModified: Date(),
            storageClass: storageClass,
            restoreInfo: RestoreInfo(state: restoreState)
        )
    }

    func testSubstringRankedHigherThanScatteredSubsequence() {
        let items = [
            makeObject(key: "2026/c-archive-manual-report.mov"),
            makeObject(key: "2026/cam-a-raw-0042.mov")
        ]
        let matches = engine.search(candidates: items, query: "cam")
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches[0].item.key, "2026/cam-a-raw-0042.mov")
        XCTAssertEqual(matches[0].keyMatchIndices, [5, 6, 7])
    }

    func testStorageClassAndBucketFilters() {
        let items = [
            makeObject(bucket: "b1", key: "a.mov", storageClass: .standard, restoreState: .notArchived),
            makeObject(bucket: "b1", key: "b.mov", storageClass: .deepArchive, restoreState: .frozen),
            makeObject(bucket: "b2", key: "c.mov", storageClass: .deepArchive, restoreState: .ready)
        ]

        XCTAssertEqual(engine.search(candidates: items, query: "", filter: .deepArchive).count, 2)
        XCTAssertEqual(engine.search(candidates: items, query: "", filter: .restoredReady).count, 1)
        XCTAssertEqual(engine.search(candidates: items, query: "", filter: .standard).count, 1)
        XCTAssertEqual(engine.search(candidates: items, query: "", filter: .all, bucketScope: "b2").count, 1)
    }
}
