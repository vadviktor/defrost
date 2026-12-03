import Foundation
import Security

public protocol CredentialVaultStoring: Sendable {
    func load() -> AwsProfileConfig
    func save(_ config: AwsProfileConfig) throws
}

/// Persists non-secret Defrost preferences in Application Support and stores explicit
/// AWS secret keys & session tokens exclusively in the macOS Keychain.
public final class KeychainCredentialVaultService: CredentialVaultStoring {
    private struct NonSecretConfig: Codable {
        var authSource: AwsAuthSource
        var activeProfileName: String
        var region: String
        var accessKeyId: String
        var customServiceUrl: String
        var appearance: AppAppearancePreference
        var defaultGlacierTier: GlacierRestoreTier
        var defaultRetentionDays: Int
        var maxConcurrentTransfers: Int
        var multipartPartSizeMb: Int
    }

    private struct KeychainSecretPayload: Codable {
        var secretAccessKey: String
        var sessionToken: String
    }

    private let configFileUrl: URL
    private let keychainService: String
    private let keychainAccount: String

    public init(
        configDirectory: URL? = nil,
        keychainService: String = "com.defrost.macos.aws-credentials",
        keychainAccount: String = "explicit-iam-keys"
    ) {
        let baseDir = configDirectory ?? Self.defaultConfigDirectory()
        self.configFileUrl = baseDir.appendingPathComponent("config.json")
        self.keychainService = keychainService
        self.keychainAccount = keychainAccount
    }

    public static func defaultConfigDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Defrost", isDirectory: true)
    }

    public func load() -> AwsProfileConfig {
        var result = AwsProfileConfig()

        if let data = try? Data(contentsOf: configFileUrl),
           let decoded = try? JSONDecoder().decode(NonSecretConfig.self, from: data) {
            result.authSource = decoded.authSource
            result.activeProfileName = decoded.activeProfileName
            result.region = decoded.region
            result.accessKeyId = decoded.accessKeyId
            result.customServiceUrl = decoded.customServiceUrl
            result.appearance = decoded.appearance
            result.defaultGlacierTier = decoded.defaultGlacierTier
            result.defaultRetentionDays = decoded.defaultRetentionDays
            result.maxConcurrentTransfers = decoded.maxConcurrentTransfers
            result.multipartPartSizeMb = decoded.multipartPartSizeMb
        }

        if let secrets = readSecretsFromKeychain() {
            result.secretAccessKey = secrets.secretAccessKey
            result.sessionToken = secrets.sessionToken
        }

        return result
    }

    public func save(_ config: AwsProfileConfig) throws {
        let dir = configFileUrl.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let nonSecret = NonSecretConfig(
            authSource: config.authSource,
            activeProfileName: config.activeProfileName,
            region: config.region,
            accessKeyId: config.accessKeyId,
            customServiceUrl: config.customServiceUrl,
            appearance: config.appearance,
            defaultGlacierTier: config.defaultGlacierTier,
            defaultRetentionDays: config.defaultRetentionDays,
            maxConcurrentTransfers: config.maxConcurrentTransfers,
            multipartPartSizeMb: config.multipartPartSizeMb
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(nonSecret)
        try data.write(to: configFileUrl, options: [.atomic])

        if config.secretAccessKey.isEmpty && config.sessionToken.isEmpty {
            deleteSecretsFromKeychain()
        } else {
            let payload = KeychainSecretPayload(
                secretAccessKey: config.secretAccessKey,
                sessionToken: config.sessionToken
            )
            try writeSecretsToKeychain(payload)
        }
    }

    private func readSecretsFromKeychain() -> KeychainSecretPayload? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(KeychainSecretPayload.self, from: data)
    }

    private func writeSecretsToKeychain(_ payload: KeychainSecretPayload) throws {
        let data = try JSONEncoder().encode(payload)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw NSError(
                    domain: NSOSStatusErrorDomain,
                    code: Int(addStatus),
                    userInfo: [NSLocalizedDescriptionKey: "Failed to save credentials to macOS Keychain (OSStatus \(addStatus))."]
                )
            }
        } else if updateStatus != errSecSuccess {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(updateStatus),
                userInfo: [NSLocalizedDescriptionKey: "Failed to update credentials in macOS Keychain (OSStatus \(updateStatus))."]
            )
        }
    }

    private func deleteSecretsFromKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}
