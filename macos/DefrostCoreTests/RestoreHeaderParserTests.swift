import XCTest
@testable import DefrostCore

final class RestoreHeaderParserTests: XCTestCase {
    func testNonArchivedIsAlwaysNotArchivedAndDownloadable() {
        let info = RestoreHeaderParser.parse(storageClass: .glacierIr, restoreHeader: nil)
        XCTAssertEqual(info.state, .notArchived)
        XCTAssertTrue(info.isDownloadable)
    }

    func testAbsentHeaderOnDeepArchiveIsFrozen() {
        let info = RestoreHeaderParser.parse(storageClass: .deepArchive, restoreHeader: nil)
        XCTAssertEqual(info.state, .frozen)
        XCTAssertFalse(info.isDownloadable)
    }

    func testOngoingRequestTrueIsRestoring() {
        let info = RestoreHeaderParser.parse(
            storageClass: .deepArchive,
            restoreHeader: #"ongoing-request="true""#
        )
        XCTAssertEqual(info.state, .restoring)
        XCTAssertFalse(info.isDownloadable)
    }

    func testCompletedRestoreWithFutureExpiryIsReady() {
        let now = RestoreHeaderParser.parseHttpDate("Thu, 03 Dec 2026 12:00:00 GMT")!
        let info = RestoreHeaderParser.parse(
            storageClass: .deepArchive,
            restoreHeader: #"ongoing-request="false", expiry-date="Thu, 10 Dec 2026 12:00:00 GMT""#,
            now: now
        )
        XCTAssertEqual(info.state, .ready)
        XCTAssertTrue(info.isDownloadable)
        XCTAssertEqual(info.formatRemainingWindow(now: now), "7d")
    }

    func testExpiredRestoreTransitionsBackToFrozen() {
        let now = RestoreHeaderParser.parseHttpDate("Fri, 11 Dec 2026 12:00:00 GMT")!
        let info = RestoreHeaderParser.parse(
            storageClass: .glacier,
            restoreHeader: #"ongoing-request="false", expiry-date="Thu, 10 Dec 2026 12:00:00 GMT""#,
            now: now
        )
        XCTAssertEqual(info.state, .frozen)
        XCTAssertFalse(info.isDownloadable)
    }
}
