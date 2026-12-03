import XCTest
@testable import DefrostCore

final class SentryScrubberTests: XCTestCase {
    func testScrubsAwsAccessKeyIds() {
        let input = "Failed with AKIAIOSFODNN7EXAMPLE and ASIA1234567890ABCDEF in request"
        let output = SentryScrubber.scrub(input)
        XCTAssertEqual(output, "Failed with [REDACTED_AWS_KEY] and [REDACTED_AWS_KEY] in request")
    }
}
