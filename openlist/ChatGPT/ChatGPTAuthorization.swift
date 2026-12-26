//
//  ChatGPTAuthorization.swift
//  openlist
//

import CryptoKit
import Foundation
import Security

/// Each browser attempt gets a new verifier, state and nonce. The host belongs to
/// this installation. The issued client belongs to one account and workspace.
nonisolated struct ChatGPTAuthorization {
    static let registration = "dynamic_agent_client"
    static let resource = "https://api.openai.com/v1"
    static let permission = "chatgpt.tokens.use.direct"
    static let scopes = "openid profile email offline_access resource.invoke \(permission)"

    let host: String
    let client: String?
    let state: String
    let nonce: String
    private let verifier: String

    init(host: String, client: String?) throws {
        self.host = host
        self.client = client
        state = try Self.random()
        nonce = try Self.random()
        verifier = try Self.random()
    }

    private static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw ChatGPTError.signIn
        }
        return Data(bytes).base64URL
    }

    static func redirect(port: UInt16) -> String { "http://127.0.0.1:\(port)/auth/callback" }

    func browserURL(port: UInt16, hint: String?, consent: Bool) throws -> URL {
        var fields = [
            "client_id": client ?? Self.registration, "ext_agent_host_id": host,
            "redirect_uri": Self.redirect(port: port), "response_type": "code",
            "scope": Self.scopes, "resource": Self.resource, "state": state, "nonce": nonce,
            "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL,
        ]
        if client == nil { fields["agent_name_hint"] = "Openlist" }
        else {
            fields["id_token_hint"] = hint
            if consent { fields["prompt"] = "consent" }
        }
        guard let url = URL(string: "https://auth.openai.com/api/accounts/authorize?" + Self.form(fields)) else {
            throw ChatGPTError.signIn
        }
        return url
    }

    static func form(_ fields: [String: String]) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return fields.map { key, value in "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
            .joined(separator: "&")
    }

    struct Grant {
        let client: String
        let fields: [String: String]
    }

    /// Ignore unrelated local requests. Never accept a browser-supplied scope
    /// as proof of consent or replace a returning account's client ID.
    func callback(target: String, port: UInt16) throws -> Grant? {
        guard target.hasPrefix("/auth/callback?"),
              let url = URLComponents(string: target), url.fragment == nil,
              let items = url.queryItems else { return nil }
        func unique(_ key: String) -> String? {
            let values = items.filter { $0.name == key }
            return values.count == 1 ? values[0].value : nil
        }
        guard unique("state") == state else { return nil }
        if items.contains(where: { $0.name == "error" }) {
            throw unique("error") == "access_denied" ? ChatGPTError.declined : ChatGPTError.signIn
        }
        let returned = unique("client_id")
        guard let issued = client ?? returned, !issued.isEmpty, issued != Self.registration,
              !items.contains(where: { $0.name == "client_id" }) || returned == issued,
              let code = unique("code"), !code.isEmpty else { throw ChatGPTError.signIn }
        return Grant(client: issued, fields: [
            "grant_type": "authorization_code", "client_id": issued, "code": code,
            "redirect_uri": Self.redirect(port: port), "resource": Self.resource, "code_verifier": verifier,
        ])
    }
}

private extension Data {
    nonisolated var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    nonisolated init(base64URL: String) throws {
        let value = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard !value.isEmpty, let data = Data(base64Encoded: value + String(repeating: "=", count: (4 - value.count % 4) % 4))
        else { throw ChatGPTError.identity }
        self = data
    }
}

/// OpenAI's OIDC signing keys. The token can select a key ID, never a URL,
/// issuer or verification algorithm. Security verifies the RS256 signature.
nonisolated struct ChatGPTSigningKeys: Decodable {
    struct Key: Decodable {
        let kid, kty: String
        let alg, use, n, e: String?

        func publicKey() throws -> SecKey {
            guard kty == "RSA", alg == nil || alg == "RS256", use == nil || use == "sig",
                  let n, let e else { throw ChatGPTError.identity }
            // SecKey accepts a PKCS#1 RSAPublicKey (two positive DER INTEGERs).
            func field(_ tag: UInt8, _ bytes: Data) -> Data {
                let length = bytes.count
                if length < 128 { return Data([tag, UInt8(length)]) + bytes }
                if length < 256 { return Data([tag, 0x81, UInt8(length)]) + bytes }
                return Data([tag, 0x82, UInt8(length >> 8), UInt8(length & 255)]) + bytes
            }
            func integer(_ value: String) throws -> Data {
                let bytes = try Data(base64URL: value)
                guard let first = bytes.first, bytes.count <= 1024 else { throw ChatGPTError.identity }
                return field(0x02, first >= 128 ? Data([0]) + bytes : bytes)
            }
            let der = try field(0x30, integer(n) + integer(e))
            let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
            guard let key = SecKeyCreateWithData(der as CFData, attributes, nil) else { throw ChatGPTError.identity }
            return key
        }
    }

    let keys: [Key]

    struct Identity: Decodable {
        let sub, iss, nonce: String
        let email, azp: String?
        let exp: TimeInterval
        let aud: Audience

        struct Audience: Decodable {
            let clients: [String]
            init(from decoder: Decoder) throws {
                let field = try decoder.singleValueContainer()
                if let single = try? field.decode(String.self) { clients = [single] }
                else { clients = try field.decode([String].self) }
            }
        }
    }

    func verify(_ token: String, client: String, nonce: String, subject: String?, now: Date = .now) throws -> Identity {
        struct Header: Decodable { let kid, alg: String }
        let parts = token.components(separatedBy: ".")
        guard parts.count == 3,
              let header = try? JSONDecoder().decode(Header.self, from: Data(base64URL: parts[0])),
              header.alg == "RS256", let key = keys.first(where: { $0.kid == header.kid }),
              SecKeyVerifySignature(try key.publicKey(), .rsaSignatureMessagePKCS1v15SHA256,
                                    Data("\(parts[0]).\(parts[1])".utf8) as CFData, try Data(base64URL: parts[2]) as CFData, nil),
              let claims = try? JSONDecoder().decode(Identity.self, from: Data(base64URL: parts[1])),
              claims.iss == "https://auth.openai.com", claims.aud.clients.contains(client),
              (claims.azp == nil && claims.aud.clients.count == 1) || claims.azp == client,
              claims.exp > now.timeIntervalSince1970, claims.nonce == nonce,
              !claims.sub.isEmpty, subject == nil || subject == claims.sub else { throw ChatGPTError.identity }
        return claims
    }
}
