import Foundation
import Security

public enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case encodingFailed
    case invalidPayload

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain 操作失败 (status=\(status))"
        case .encodingFailed:
            return "凭证编码失败"
        case .invalidPayload:
            return "Keychain 凭证格式无效"
        }
    }
}

public struct HuaweiLoginCredentials: Codable, Equatable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }

    public var isValid: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }
}

public enum KeychainStore {
    private static let wearBarHTCService = "WearBar.HTC"
    private static let wearBarHTCAccount = "local"
    private static let legacyHTCService = "HuaweiTrainingCampMCP"
    private static let legacyHTCAccount = "local"
    private static let huaweiLoginService = "WearBar.HuaweiLogin"
    private static let huaweiLoginAccount = "local"
    private static let cloudTokenService = "WearBar.CloudToken"
    private static let cloudTokenAccount = "default"
    private static let allowedHeaders: Set<String> = [
        "Authorization", "x-client-id", "x-version", "Cookie"
    ]

    // MARK: - Huawei HTC Credentials

    public static func saveHTCCredentials(_ credentials: HTCAuthCredentials) throws {
        let filtered = credentials.headers.filter {
            allowedHeaders.contains($0.key) && !$0.value.isEmpty
        }
        let sanitized = HTCAuthCredentials(headers: filtered, pageURL: credentials.pageURL)
        guard sanitized.isValid else {
            throw KeychainError.invalidPayload
        }
        let jsonData = try JSONEncoder().encode(sanitized)
        let base64String = jsonData.base64EncodedString()
        guard let encodedData = base64String.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try upsertGenericPassword(
            service: wearBarHTCService,
            account: wearBarHTCAccount,
            data: encodedData
        )
    }

    public static func loadHTCCredentials() -> HTCAuthCredentials? {
        guard let raw = readGenericPassword(service: wearBarHTCService, account: wearBarHTCAccount) else {
            return nil
        }
        return decodeBase64Credentials(raw)
    }

    public static func deleteHTCCredentials() {
        deleteGenericPassword(service: wearBarHTCService, account: wearBarHTCAccount)
    }

    /// Reads the existing Keychain item written by the reference HuaweiTrainingCampMCP project.
    public static func importFromHuaweiTrainingCampMCP() -> HTCAuthCredentials? {
        guard let raw = readGenericPassword(service: legacyHTCService, account: legacyHTCAccount) else {
            return nil
        }
        return decodeBase64Credentials(raw)
    }

    private static func decodeBase64Credentials(_ data: Data) -> HTCAuthCredentials? {
        // Reference project stores base64-encoded UTF-8 JSON inside the generic password field.
        let trimmed = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty,
              let jsonData = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]),
              let creds = try? JSONDecoder().decode(HTCAuthCredentials.self, from: jsonData),
              creds.isValid else {
            return nil
        }
        return creds
    }

    // MARK: - Huawei Account Login (Local Autofill Only)

    public static func saveHuaweiLogin(_ credentials: HuaweiLoginCredentials) throws {
        let trimmed = HuaweiLoginCredentials(
            username: credentials.username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: credentials.password
        )
        guard trimmed.isValid else {
            throw KeychainError.invalidPayload
        }
        let data = try JSONEncoder().encode(trimmed)
        try upsertGenericPassword(
            service: huaweiLoginService,
            account: huaweiLoginAccount,
            data: data
        )
    }

    public static func loadHuaweiLogin() -> HuaweiLoginCredentials? {
        guard let data = readGenericPassword(service: huaweiLoginService, account: huaweiLoginAccount),
              let creds = try? JSONDecoder().decode(HuaweiLoginCredentials.self, from: data),
              creds.isValid else {
            return nil
        }
        return creds
    }

    public static func deleteHuaweiLogin() {
        deleteGenericPassword(service: huaweiLoginService, account: huaweiLoginAccount)
    }

    // MARK: - Cloud Sync Token

    public static func saveCloudToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteGenericPassword(service: cloudTokenService, account: cloudTokenAccount)
            return
        }
        guard let data = trimmed.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try upsertGenericPassword(
            service: cloudTokenService,
            account: cloudTokenAccount,
            data: data
        )
    }

    public static func loadCloudToken() -> String {
        guard let data = readGenericPassword(service: cloudTokenService, account: cloudTokenAccount),
              let token = String(data: data, encoding: .utf8) else {
            return ""
        }
        return token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Low-level Security.framework helpers

    private static func upsertGenericPassword(service: String, account: String, data: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw KeychainError.unexpectedStatus(addStatus)
            }
            return
        }
        throw KeychainError.unexpectedStatus(updateStatus)
    }

    private static func readGenericPassword(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return data
    }

    private static func deleteGenericPassword(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
