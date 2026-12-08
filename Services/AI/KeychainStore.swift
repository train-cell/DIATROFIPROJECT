import Foundation
#if canImport(Security)
import Security
#endif

/// Isolated Keychain account identifiers per AI provider to prevent API key cross-contamination.
public enum AIKeychainAccount: String, Sendable {
    case gemini = "gemini_llm_api_key"
    case cloud = "cloud_llm_api_key"
}

/// Thread-safe storage for AI API keys in the device Keychain with per-provider isolation and in-memory test fallback.
public final class KeychainStore: @unchecked Sendable {
    public static let shared = KeychainStore()

    private let service = "com.skyd3n.orchard.ai"
    private let legacyApiKeyAccount = "cloud_llm_api_key"

    private let inMemory: Bool
    private var inMemoryStorage: [String: String] = [:]
    private let lock = NSLock()

    public init(inMemory: Bool = false) {
        self.inMemory = inMemory
    }

    @discardableResult
    public func saveAPIKey(_ key: String, for account: AIKeychainAccount = .gemini) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let accountName = account.rawValue
        if inMemory {
            inMemoryStorage[accountName] = key
            return true
        }

        #if canImport(Security)
        return saveToKeychain(account: accountName, value: key)
        #else
        inMemoryStorage[accountName] = key
        return true
        #endif
    }

    public func getAPIKey(for account: AIKeychainAccount = .gemini) -> String? {
        lock.lock()
        defer { lock.unlock() }

        let accountName = account.rawValue
        let value: String?
        if inMemory {
            value = inMemoryStorage[accountName]
        } else {
            #if canImport(Security)
            value = loadFromKeychain(account: accountName)
            #else
            value = inMemoryStorage[accountName]
            #endif
        }

        if let value = value {
            // Defense-in-depth: never hand a Google Gemini key to a third-party Cloud endpoint
            if account == .cloud && value.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("AIza") {
                return nil
            }
            return value
        }

        // One-way legacy migration fallback for existing Gemini users stored under the old shared slot
        if account == .gemini {
            let legacyValue: String?
            if inMemory {
                legacyValue = inMemoryStorage[legacyApiKeyAccount]
            } else {
                #if canImport(Security)
                legacyValue = loadFromKeychain(account: legacyApiKeyAccount)
                #else
                legacyValue = inMemoryStorage[legacyApiKeyAccount]
                #endif
            }
            if let legacy = legacyValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !legacy.isEmpty,
               !legacy.hasPrefix("sk-") {
                return legacy
            }
        }

        return nil
    }

    public func deleteAPIKey(for account: AIKeychainAccount = .gemini) {
        lock.lock()
        defer { lock.unlock() }

        let accountName = account.rawValue
        if inMemory {
            inMemoryStorage.removeValue(forKey: accountName)
            return
        }

        #if canImport(Security)
        deleteFromKeychain(account: accountName)
        #else
        inMemoryStorage.removeValue(forKey: accountName)
        #endif
    }

    // MARK: - Keychain Security Wrapper

    #if canImport(Security)
    @discardableResult
    private func saveToKeychain(account: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        // Remove existing item before writing
        deleteFromKeychain(account: account)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        #if DEBUG
        if status != errSecSuccess {
            print("⚠️ KeychainStore save failed for '\(account)' with OSStatus: \(status)")
        }
        #endif
        return status == errSecSuccess
    }

    private func loadFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)

        guard status == errSecSuccess, let data = dataTypeRef as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    private func deleteFromKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)
    }
    #endif
}
