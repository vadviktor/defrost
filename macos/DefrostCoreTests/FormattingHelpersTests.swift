import XCTest
@testable import DefrostCore

final class FormattingHelpersTests: XCTestCase {
    func testFormatBytes() {
        XCTAssertEqual(FormattingHelpers.formatBytes(-1), "—")
        XCTAssertEqual(FormattingHelpers.formatBytes(512), "512 B")
        XCTAssertEqual(FormattingHelpers.formatBytes(1024), "1 KB")
        XCTAssertEqual(FormattingHelpers.formatBytes(1_073_741_824), "1 GB")
    }

    func testFormatSpeed() {
        XCTAssertEqual(FormattingHelpers.formatSpeed(0), "0 MB/s")
        XCTAssertEqual(FormattingHelpers.formatSpeed(42.5 * 1024 * 1024), "42.5 MB/s")
        XCTAssertEqual(FormattingHelpers.formatSpeed(512 * 1024), "512.0 KB/s")
    }

    func testFormatUsdEstimate() {
        XCTAssertEqual(FormattingHelpers.formatUsdEstimate(0), "Est. $0.00")
        XCTAssertEqual(FormattingHelpers.formatUsdEstimate(Decimal(string: "0.0025")!), "Est. $0.0025")
        XCTAssertEqual(FormattingHelpers.formatUsdEstimate(Decimal(string: "0.12")!), "Est. $0.12")
    }
}
