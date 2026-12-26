//
//  ChatGPTAccounts.swift
//  openlist
//

import Foundation
import Security

/// Kept out of settings, exports, widgets, MCP and the synced library. Even
/// after sign-out a registration still identifies the same workspace.
nonisolated struct ChatGPTAccounts: Codable {
    struct Account: Codable, Identifiable {
        let id: String
        let subject: String
        let email: String?
        var tokens: ChatGPTAPI.Tokens?
        var introduced: Bool = false
        var model: String?
        var suggestHandoffs: Bool?
        var handoffAlerts: Bool?
        var workspaceKey: Data?
        var dotToken: String?
        var dotSubscription: Data?
    }

    var host = "urn:uuid:\(UUID().uuidString.lowercased())"
    var saved = [Account]()
    var selected: String?
    var active: Account? { saved.first { $0.id == selected } }

    mutating func update(_ account: Account) {
        if let index = saved.firstIndex(where: { $0.id == account.id }) { saved[index] = account }
        else { saved.append(account) }
    }

    /// Keep a stable discriminator even when two workspaces share one email.
    func label(_ account: Account) -> String {
        let name = account.email ?? "ChatGPT"
        if saved.count(where: { $0.email == account.email }) < 2 { return name }
        return "\(name) · \(account.id.suffix(6))"
    }
}

protocol ChatGPTAccountStorage {
    func read() throws -> ChatGPTAccounts?
    func write(_ value: ChatGPTAccounts) throws
}

struct ChatGPTKeychain: ChatGPTAccountStorage {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(Bundle.main.bundleIdentifier ?? "openlist").chatgpt",
            kSecAttrAccount as String: "registrations",
            kSecAttrSynchronizable as String: false,
        ]
    }

    func read() throws -> ChatGPTAccounts? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let value = try? JSONDecoder().decode(ChatGPTAccounts.self, from: data) else { throw ChatGPTError.keychain }
        return value
    }

    /// One atomic replacement keeps rotating tokens, identities, registration
    /// IDs and their selected workspace together across interruptions.
    func write(_ value: ChatGPTAccounts) throws {
        let payload = [kSecValueData as String: try JSONEncoder().encode(value)]
        var status = SecItemUpdate(query as CFDictionary, payload as CFDictionary)
        if status == errSecItemNotFound {
            var item = query.merging(payload) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            item[kSecAttrLabel as String] = "Openlist · ChatGPT"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ChatGPTError.keychain }
    }
}
