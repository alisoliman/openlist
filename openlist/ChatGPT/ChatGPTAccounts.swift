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
        // A local draft can predate the first plan sign-in. Keep the journal's
        // original client discriminator when adding that plan on this device.
        var journalOwner: String?
        var journalClient: String { journalOwner ?? id }
        #if os(macOS)
        // A site can wake this private queue, never other workspaces. Older
        // tunnel registrations are ignored and dropped at the next save.
        struct Pickup: Codable, Equatable, Sendable {
            let origin: String
            let serviceToken: String
            let deviceKey: String
            var id = UUID()
            var ready = false
        }
        var dotSite: Pickup?
        var dotToken: String? {
            didSet { if oldValue != dotToken { dotSite = nil } }
        }
        #else
        var dotToken: String?
        #endif
    }

    var host = "urn:uuid:\(UUID().uuidString.lowercased())"
    var saved = [Account]()
    #if os(macOS)
    /// A private draft workspace with no OAuth registration. Never offered
    /// in the account menu or used to obtain an access token.
    var device: Account?
    #endif
    var selected: String?
    var active: Account? { saved.first { $0.id == selected } }

    mutating func update(_ account: Account) {
        #if os(macOS)
        if account.id == device?.id { device = account; return }
        #endif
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

/// Real Keychain access can wait on a system authorization prompt. Keep
/// initial reads and the first registration off the app’s main thread.
protocol ChatGPTDeferredStorage: ChatGPTAccountStorage {
    func open(orCreate initial: ChatGPTAccounts) async throws -> ChatGPTAccounts
}

nonisolated struct ChatGPTKeychain: ChatGPTDeferredStorage, Sendable {
    @concurrent func open(orCreate initial: ChatGPTAccounts) async throws -> ChatGPTAccounts {
        if let stored = try read() { return stored }
        try write(initial)
        return initial
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(Bundle.main.bundleIdentifier ?? "openlist").chatgpt",
            kSecAttrAccount as String: "registrations",
            kSecAttrSynchronizable as String: false,
        ]
    }

    nonisolated func read() throws -> ChatGPTAccounts? {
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
    nonisolated func write(_ value: ChatGPTAccounts) throws {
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
