import XCTest
@testable import DefrostCore

final class RestoreTierPolicyTests: XCTestCase {
    func testDeepArchiveNeverAllowsExpedited() {
        XCTAssertFalse(RestoreTierPolicy.isTierAllowed(storageClass: .deepArchive, tier: .expedited))
        XCTAssertTrue(RestoreTierPolicy.isTierAllowed(storageClass: .deepArchive, tier: .standard))
        XCTAssertTrue(RestoreTierPolicy.isTierAllowed(storageClass: .deepArchive, tier: .bulk))

        XCTAssertThrowsError(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .deepArchive,
                tier: .expedited,
                retentionDays: 7
            )
        ) { error in
            XCTAssertEqual(error as? RestoreValidationError, .unsupportedTier(.expedited, .deepArchive))
        }
    }

    func testGlacierFlexibleAllowsAllThreeTiers() {
        XCTAssertTrue(RestoreTierPolicy.isTierAllowed(storageClass: .glacier, tier: .expedited))
        XCTAssertTrue(RestoreTierPolicy.isTierAllowed(storageClass: .glacier, tier: .standard))
        XCTAssertTrue(RestoreTierPolicy.isTierAllowed(storageClass: .glacier, tier: .bulk))
        XCTAssertNoThrow(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .glacier,
                tier: .expedited,
                retentionDays: 3
            )
        )
    }

    func testGlacierInstantRetrievalDoesNotRequireRestore() {
        XCTAssertFalse(S3StorageClass.glacierIr.requiresRestore)
        XCTAssertFalse(S3StorageClass.standard.requiresRestore)
        XCTAssertTrue(S3StorageClass.glacier.requiresRestore)
        XCTAssertTrue(S3StorageClass.deepArchive.requiresRestore)

        XCTAssertThrowsError(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .glacierIr,
                tier: .standard,
                retentionDays: 5
            )
        ) { error in
            XCTAssertEqual(error as? RestoreValidationError, .storageClassNotArchived(.glacierIr))
        }
    }

    func testRetentionDaysValidation() {
        XCTAssertThrowsError(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .deepArchive,
                tier: .standard,
                retentionDays: 0
            )
        )
        XCTAssertThrowsError(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .deepArchive,
                tier: .standard,
                retentionDays: 31
            )
        )
        XCTAssertNoThrow(
            try RestoreTierPolicy.validateRestoreRequest(
                storageClass: .deepArchive,
                tier: .bulk,
                retentionDays: 30
            )
        )
    }

    func testCostEstimation() {
        let tenGb: Int64 = 10 * 1_073_741_824
        XCTAssertEqual(
            RestoreTierPolicy.estimateRetrievalCostUsd(storageClass: .deepArchive, tier: .standard, sizeBytes: tenGb),
            Decimal(string: "0.2")
        )
        XCTAssertEqual(
            RestoreTierPolicy.estimateRetrievalCostUsd(storageClass: .deepArchive, tier: .bulk, sizeBytes: tenGb),
            Decimal(string: "0.025")
        )
        XCTAssertEqual(
            RestoreTierPolicy.estimateRetrievalCostUsd(storageClass: .deepArchive, tier: .expedited, sizeBytes: tenGb),
            0
        )
    }
}
