import Foundation

public enum SentryScrubber {
    private static let awsKeyRegex = try! NSRegularExpression(
        pattern: #"\b(AKIA|ASIA)[0-9A-Z]{16}\b"#,
        options: []
    )

    public static func scrub(_ text: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return awsKeyRegex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: "[REDACTED_AWS_KEY]"
        )
    }
}
