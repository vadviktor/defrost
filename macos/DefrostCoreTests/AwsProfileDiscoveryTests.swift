import XCTest
@testable import DefrostCore

final class AwsProfileDiscoveryTests: XCTestCase {
    func testDiscoversProfilesAcrossConfigAndCredentials() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("defrost-aws-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let configIni = """
        [default]
        region = us-west-2

        [profile staging]
        region = eu-central-1
        sso_start_url = https://example.awsapps.com/start

        [sso-session corp]
        sso_region = eu-central-1

        [profile readonly]
        region = us-east-1
        role_arn = arn:aws:iam::123456789012:role/ReadOnly
        """
        let credsIni = """
        [default]
        aws_access_key_id = AKIAEXAMPLE000000001
        aws_secret_access_key = dummy-secret-value
        """

        try configIni.write(to: tempDir.appendingPathComponent("config"), atomically: true, encoding: .utf8)
        try credsIni.write(to: tempDir.appendingPathComponent("credentials"), atomically: true, encoding: .utf8)

        let service = AwsProfileDiscoveryService(awsDirectory: tempDir.path)
        let profiles = service.discoverProfiles()

        XCTAssertEqual(profiles.count, 3)
        let byName = Dictionary(uniqueKeysWithValues: profiles.map { ($0.name, $0) })
        XCTAssertEqual(byName["default"]?.authKind, "IAM")
        XCTAssertEqual(byName["default"]?.region, "us-west-2")
        XCTAssertEqual(byName["staging"]?.authKind, "SSO")
        XCTAssertEqual(byName["staging"]?.region, "eu-central-1")
        XCTAssertEqual(byName["readonly"]?.authKind, "Role")
        XCTAssertNil(byName["corp"])
    }
}
