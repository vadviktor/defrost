import Foundation

public protocol AwsProfileDiscovering: Sendable {
    var credentialsFilePath: String { get }
    var configFilePath: String { get }
    func discoverProfiles() -> [AwsProfileEntry]
}

public final class AwsProfileDiscoveryService: AwsProfileDiscovering {
    public let credentialsFilePath: String
    public let configFilePath: String

    public init(awsDirectory: String? = nil) {
        let dir = awsDirectory ?? (NSHomeDirectory() as NSString).appendingPathComponent(".aws")
        self.credentialsFilePath = (dir as NSString).appendingPathComponent("credentials")
        self.configFilePath = (dir as NSString).appendingPathComponent("config")
    }

    public func discoverProfiles() -> [AwsProfileEntry] {
        var profiles: [String: [String: String]] = [:]
        var canonicalNames: [String: String] = [:]

        mergeIniFile(path: configFilePath, stripProfilePrefix: true, profiles: &profiles, canonicalNames: &canonicalNames)
        mergeIniFile(path: credentialsFilePath, stripProfilePrefix: false, profiles: &profiles, canonicalNames: &canonicalNames)

        return profiles.keys
            .compactMap { lowerKey -> AwsProfileEntry? in
                guard let name = canonicalNames[lowerKey], let values = profiles[lowerKey] else { return nil }
                let region = values["region"]
                let authKind = Self.determineAuthKind(values)
                return AwsProfileEntry(name: name, region: region, authKind: authKind)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func determineAuthKind(_ values: [String: String]) -> String {
        if values["sso_start_url"] != nil || values["sso_session"] != nil || values["sso_account_id"] != nil {
            return "SSO"
        }
        if values["role_arn"] != nil {
            return "Role"
        }
        if values["aws_access_key_id"] != nil {
            return "IAM"
        }
        return "Profile"
    }

    private func mergeIniFile(
        path: String,
        stripProfilePrefix: Bool,
        profiles: inout [String: [String: String]],
        canonicalNames: inout [String: String]
    ) {
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            return
        }

        var currentKey: String?
        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") {
                continue
            }

            if line.hasPrefix("[") && line.hasSuffix("]") {
                var section = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if stripProfilePrefix {
                    let lower = section.lowercased()
                    if lower.hasPrefix("sso-session ") {
                        currentKey = nil
                        continue
                    }
                    if lower.hasPrefix("profile ") {
                        section = String(section.dropFirst("profile ".count)).trimmingCharacters(in: .whitespaces)
                    }
                }
                guard !section.isEmpty else {
                    currentKey = nil
                    continue
                }
                let lowerKey = section.lowercased()
                currentKey = lowerKey
                if canonicalNames[lowerKey] == nil {
                    canonicalNames[lowerKey] = section
                }
                if profiles[lowerKey] == nil {
                    profiles[lowerKey] = [:]
                }
                continue
            }

            guard let sectionKey = currentKey, let eqIdx = line.firstIndex(of: "=") else {
                continue
            }

            let key = line[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                profiles[sectionKey]?[key] = value
            }
        }
    }
}
