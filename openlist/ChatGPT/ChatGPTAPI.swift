//
//  ChatGPTAPI.swift
//  openlist
//

import Foundation

nonisolated enum ChatGPTError: String, LocalizedError, Equatable, Codable, Sendable {
    case browser, timedOut, declined, signIn, identity, keychain, signedOut, permission, policy, limit
    case unavailable, unsupported, interrupted, noSources, invalidReply, noModel, codex, review

    var errorDescription: String? {
        switch self {
        case .browser: "Couldn’t open sign-in. Check your browser and try again."
        case .timedOut: "Sign-in timed out. Start again in Settings."
        case .declined: "Access wasn’t granted. Continue with ChatGPT when you’re ready."
        case .signIn: "Couldn’t finish signing in. Check your connection and start again."
        case .identity: "Couldn’t verify this ChatGPT account. Sign in again with the same account."
        case .keychain: "Openlist couldn’t access Keychain. Unlock this device and try again."
        case .signedOut: "Sign in again in Settings to use your ChatGPT plan."
        case .permission: "Allow Openlist to use your ChatGPT plan in Settings first."
        case .policy: "This account or workspace doesn’t allow this request. Check your ChatGPT settings."
        case .limit: "You’ve reached a ChatGPT or app usage limit. Check your limits before trying again."
        case .unavailable: "Couldn’t reach ChatGPT. Check your connection and try again later."
        case .unsupported: "This model or account doesn’t support that action. Try a different model or task."
        case .interrupted: "The agent didn’t finish. Nothing was added. Try again later."
        case .noSources: "The reply had no usable web citations. Your request is saved. Edit it or try a different model."
        case .invalidReply: "The agent didn’t return a usable result. Try more specific instructions."
        case .noModel: "No models are available. Check your ChatGPT plan or choose another account."
        case .codex: "Couldn’t run Codex. Check that the ChatGPT desktop app is up to date, or choose ChatGPT."
        case .review: "Sign-in is off for sample libraries."
        }
    }

    static func service(status: Int?, code: String?) -> Self {
        switch code {
        case "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
             "refresh_token_invalidated", "refresh_token_reused", "subscription_sharing_invalid_user":
            return .signedOut
        case "subscription_sharing_usage_limit_exceeded": return .limit
        case "subscription_sharing_user_not_eligible", "chatpass_v2_scope_not_authorized",
             "chatpass_v2_invalid_authorization_context": return .policy
        case "subscription_sharing_unsupported_capability", "subscription_sharing_route_not_supported": return .unsupported
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable": return .unavailable
        default:
            switch status {
            case 401: return .signedOut
            case 403: return .policy
            case 429: return .limit
            case 400, 404: return .unsupported
            case nil: return .interrupted
            default: return .unavailable
            }
        }
    }
}

/// No cookies, disk caches or redirection of credentials or task text.
nonisolated final class ChatGPTTransport: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: ChatGPTTransport(), delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated struct ChatGPTAPI {
    static let usage = URL(string: "https://chatgpt.com/settings/usage")!
    private static let issuer = "https://auth.openai.com"
    let session: URLSession

    init(session: URLSession = ChatGPTTransport.session) { self.session = session }

    private static func post(_ url: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(ChatGPTAuthorization.form(fields).utf8)
        return request
    }

    static func request(_ path: String, bearer: String) -> URLRequest {
        var request = URLRequest(url: URL(string: ChatGPTAuthorization.resource + path)!)
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func check(_ response: URLResponse, data: Data) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ChatGPTError.unavailable }
        guard status != 200 else { return }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let code = (object?["error"] as? [String: Any])?["code"] as? String ?? object?["error"] as? String
        throw ChatGPTError.service(status: status, code: code)
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        try Self.check(response, data: data)
        return data
    }

    struct Tokens: Codable {
        let access: String
        let refresh: String?
        let idToken: String
        let expires: Date
        let scopes: [String]

        var allowed: Bool {
            scopes.contains(ChatGPTAuthorization.permission) && scopes.contains("resource.invoke")
        }
    }

    func exchange(_ fields: [String: String], replacing previous: Tokens? = nil) async throws -> Tokens {
        struct Reply: Decodable {
            let access_token, token_type: String
            let scope, refresh_token, id_token: String?
            let expires_in: TimeInterval
        }
        let data = try await load(Self.post(Self.issuer + "/api/accounts/oauth/token", fields))
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.token_type.lowercased() == "bearer", !reply.access_token.isEmpty, reply.expires_in > 0,
              let idToken = previous?.idToken ?? reply.id_token, !idToken.isEmpty else { throw ChatGPTError.signIn }
        let scopes = reply.scope?.split(separator: " ").map(String.init) ?? previous?.scopes ?? []
        // A refresh rotates the credential. Never pair a replacement access
        // token with an old refresh token.
        guard previous == nil || reply.refresh_token?.isEmpty == false else { throw ChatGPTError.signedOut }
        return Tokens(access: reply.access_token, refresh: reply.refresh_token, idToken: idToken,
                      expires: Date().addingTimeInterval(reply.expires_in), scopes: scopes)
    }

    func identity(tokens: Tokens, client: String, nonce: String, subject: String?) async throws -> ChatGPTSigningKeys.Identity {
        let request = URLRequest(url: URL(string: Self.issuer + "/.well-known/jwks.json")!)
        let data = try await load(request)
        return try JSONDecoder().decode(ChatGPTSigningKeys.self, from: data)
            .verify(tokens.idToken, client: client, nonce: nonce, subject: subject)
    }

    func refresh(client: String, tokens: Tokens) async throws -> Tokens {
        guard let refresh = tokens.refresh else { throw ChatGPTError.signedOut }
        return try await exchange(["grant_type": "refresh_token", "refresh_token": refresh,
                                   "client_id": client, "resource": ChatGPTAuthorization.resource], replacing: tokens)
    }

    func revoke(client: String, refresh: String) async -> Bool {
        // OpenAI's published revocation_endpoint, pinned to the same issuer as the exchange.
        var request = Self.post(Self.issuer + "/api/accounts/oauth/revoke",
                                ["token": refresh, "token_type_hint": "refresh_token", "client_id": client])
        request.timeoutInterval = 8
        for attempt in 0...1 {
            do {
                let (_, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status < 500 { return status == 200 }
            } catch {}
            if attempt == 0 { try? await Task.sleep(for: .seconds(1)) }
        }
        return false
    }

    struct Model: Decodable, Identifiable, Hashable {
        let slug, display_name, visibility: String
        var id: String { slug }
    }

    func models(bearer: String) async throws -> [Model] {
        struct Catalog: Decodable { let models: [Model] }
        let data = try await load(Self.request("/models", bearer: bearer))
        let models = try JSONDecoder().decode(Catalog.self, from: data).models
            .filter { $0.visibility == "list" && !$0.slug.isEmpty }
        guard !models.isEmpty else { throw ChatGPTError.noModel }
        return models
    }
}
