import CryptoKit
import Foundation
import Security

@main
struct ChatGPTChecks {
    static func main() async throws {
        try await authorization()
        try await accounts()
        try await deferredAccess()
        try identity()
        try responses()
        try webCitations()
        try comparisons()
        try codex()
        try await planning()
        try await dotQueue()
        try dotMessages()
        try await dotEvents()
        #if canImport(OpenlistMCP)
        try await dotTransport()
        #endif
        print("Passed ChatGPT handoff checks")
    }

    static func require(_ value: Bool, _ why: String) {
        if !value { fatalError(why) }
    }

    static func rejects(_ reason: ChatGPTError, _ action: () throws -> Void) {
        do { try action(); fatalError("Expected \(reason)") }
        catch { require(error as? ChatGPTError == reason, "Unexpected error \(error)") }
    }

    static func accounts() async throws {
        let suite = "OpenlistChatGPTChecks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [TestTransport.self]
        let api = ChatGPTAPI(session: URLSession(configuration: settings))
        defer { api.session.invalidateAndCancel() }
        let storage = MemoryAccounts()
        let connection = ChatGPTConnection(defaults: defaults, api: api, storage: storage)
        require(!connection.enabled && !connection.ready && storage.value == nil, "Beta did not start off")
        require(connection.offersTaskSignIn && storage.value == nil, "A new task can offer setup without opening the account")
        connection.setEnabled(true)
        let host = connection.accounts.host
        require(storage.value?.host == host && connection.ready && !connection.connected, "Failed to save host registration")
        let allowed = [ChatGPTAuthorization.permission, "resource.invoke"]
        func account(_ id: String, _ scopes: [String], _ expires: Date, _ access: String) -> ChatGPTAccounts.Account {
            .init(id: id, subject: "person", email: "someone@example.org",
                  tokens: .init(access: access, refresh: "refresh", idToken: "id", expires: expires, scopes: scopes))
        }
        var saved = ChatGPTAccounts()
        saved.host = host
        saved.update(account("work", ["resource.invoke"], .distantFuture, "no-consent"))
        saved.update(account("home", allowed, .distantPast, "old"))
        saved.update(account("other", allowed, .distantFuture, "unavailable"))
        saved.update(account("stale", allowed, .distantFuture, "stale"))
        saved.selected = "work"
        storage.value = saved
        connection.load()
        require(!connection.connected && !connection.send(work(.code)), "Signed in without plan access")
        do {
            _ = try await connection.access(for: "work")
            fatalError("Invoked an unapproved grant")
        } catch { require(error as? ChatGPTError == .permission, "Missing consent lost") }
        connection.select("home")
        require(connection.connected, "Lost an account's scope")
        async let first = connection.access(for: "home")
        async let second = connection.access(for: "home")
        let renewed = try await [first, second]
        require(renewed == ["renewed", "renewed"] && TestTransport.calls(to: "token") == 1, "Overlapping refresh")
        require(storage.value?.active?.tokens?.refresh == "rotated", "Dropped rotating refresh token")
        try await connection.loadModels()
        require(connection.models.map(\.id) == ["first", "selected-model"], "Model discovery included a hidden model")
        connection.chooseModel("selected-model")
        require(storage.value?.active?.model == "selected-model", "Failed to keep model choice per account")
        require(!connection.codexDraftsEnabled && !connection.send(work(.code, agent: .codex)) && connection.handoffs.isEmpty,
                "A disabled Codex draft route accepted an otherwise valid request")
        connection.codexDraftsEnabled = true
        require(ChatGPTConnection(defaults: defaults, api: api, storage: storage).codexDraftsEnabled,
                "Codex draft preference didn't persist on this Mac")
        connection.codexDraftsEnabled = false
        let request = work(.code)
        require(connection.send(request) && !connection.send(request), "Accepted overlapping requests")
        connection.discard(connection.handoffs[request.taskID]!)
        require(connection.handoffs.isEmpty, "A stopped handoff remained active")
        try await revisions(connection)
        connection.select("other")
        require(connection.models.isEmpty && connection.active?.model == nil, "Leaked another workspace's model")
        do {
            try await connection.loadModels()
            fatalError("Used models after service unavailable")
        } catch { require(error as? ChatGPTError == .unavailable && connection.connected, "Transient failure signed out") }
        connection.select("stale")
        do {
            try await connection.loadModels()
            fatalError("Used an invalid account")
        } catch { require(error as? ChatGPTError == .signedOut && !connection.connected, "Invalid grant still usable") }
        connection.select("home")
        storage.writable = false
        connection.setEnabled(false)
        while connection.signingOut { try await Task.sleep(for: .milliseconds(5)) }
        require(connection.notice != nil && !connection.connected && TestTransport.calls(to: "revoke") == 3,
                "Failed to close and revoke all saved grants")
        let restored = ChatGPTConnection(defaults: defaults, api: api, storage: storage)
        require(!connection.offersTaskSignIn && !restored.offersTaskSignIn, "Turning ChatGPT off hides task setup across launches")
        storage.writable = true
        restored.setEnabled(true)
        require(!restored.connected && storage.value?.saved.allSatisfy({ $0.tokens == nil }) == true,
                "Old credentials came back after a failed sign-out")
        require(storage.value?.host == host && restored.active?.id == "home", "Lost the registration after sign-out")
        while restored.signingOut { try await Task.sleep(for: .milliseconds(5)) }
    }

    static func deferredAccess() async throws {
        final class LockedStorage: ChatGPTDeferredStorage {
            var pending: CheckedContinuation<ChatGPTAccounts, any Error>?
            var saved = ChatGPTAccounts()
            func open(orCreate initial: ChatGPTAccounts) async throws -> ChatGPTAccounts {
                try await withCheckedThrowingContinuation { pending = $0 }
            }
            func read() throws -> ChatGPTAccounts? { fatalError("Synchronous Keychain read") }
            func write(_ value: ChatGPTAccounts) throws { saved = value }
        }
        let suite = "OpenlistDeferred-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let storage = LockedStorage()
        storage.saved.update(.init(id: "home", subject: "person", email: nil,
                                   tokens: .init(access: "token", refresh: nil, idToken: "id", expires: .distantFuture,
                                                 scopes: [ChatGPTAuthorization.permission])))
        storage.saved.selected = "home"
        defaults.set(true, forKey: ChatGPTConnection.setting)
        let connection = ChatGPTConnection(defaults: defaults, storage: storage)
        require(connection.opening && !connection.ready && !connection.connected, "Launch waited for credentials")
        var opened = 0
        connection.whenOpened = { opened += 1 }
        while storage.pending == nil { await Task.yield() }
        connection.setEnabled(false)
        storage.pending?.resume(returning: storage.saved)
        while connection.opening { await Task.yield() }
        require(opened == 1 && !connection.connected && !connection.enabled && storage.saved.active?.tokens == nil,
                "Late Keychain approval re-enabled a disabled account")
        storage.pending = nil
        connection.connect()
        connection.connect()
        require(connection.enabled && connection.opening && !connection.signingIn, "Started OAuth before reading saved accounts")
        while storage.pending == nil { await Task.yield() }
        storage.pending?.resume(throwing: ChatGPTError.keychain)
        while connection.opening { await Task.yield() }
        require(!connection.connected && !connection.ready && !connection.signingIn && connection.notice != nil && opened == 1,
                "Denied credential access was treated as a fresh registration")
    }

    static func identity() throws {
        // Generate a disposable signing key. Neither tests nor the app need a private key on disk.
        let parameters = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048] as CFDictionary
        let signing = SecKeyCreateRandomKey(parameters, nil)!
        let der = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(signing)!, nil)! as Data
        func encode(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        // Security exports this 2048-bit RSA public key as PKCS#1.
        require(der.count == 270 && der.suffix(5) == Data([2, 3, 1, 0, 1]), "Unexpected key fixture")
        let key = ChatGPTSigningKeys.Key(kid: "test", kty: "RSA", alg: "RS256", use: "sig",
                                         n: encode(der.dropFirst(9).prefix(256)), e: "AQAB")
        let keys = ChatGPTSigningKeys(keys: [key])
        func token(_ change: [String: Any] = [:]) throws -> String {
            let claims: [String: Any] = ["sub": "person", "iss": "https://auth.openai.com", "aud": "app",
                                         "exp": Date.now.timeIntervalSince1970 + 300, "nonce": "request"]
            let body = try JSONSerialization.data(withJSONObject: claims.merging(change) { _, new in new })
            let header = encode(Data(#"{"kid":"test","alg":"RS256"}"#.utf8))
            let input = header + "." + encode(body)
            let signature = SecKeyCreateSignature(signing, .rsaSignatureMessagePKCS1v15SHA256, Data(input.utf8) as CFData, nil)!
            return input + "." + encode(signature as Data)
        }
        func verify(_ jwt: String) throws -> String {
            try keys.verify(jwt, client: "app", nonce: "request", subject: "person").sub
        }
        let valid = try token()
        require(try verify(valid) == "person", "Valid OpenID signature")
        for change: [String: Any] in [["sub": "someone else"], ["nonce": "other"], ["exp": 0],
                                       ["aud": "other"], ["iss": "https://example.org"], ["azp": "other"]] {
            rejects(.identity) { _ = try verify(token(change)) }
        }
        rejects(.identity) { _ = try verify(valid + "bad") }
    }

    static func work(_ action: TaskHandoff.Action, agent: TaskHandoff.Agent = .chatGPT) -> TaskHandoff {
        TaskHandoff(taskID: UUID(), listID: UUID(), title: "Test a map", note: nil, instructions: "Keep it short",
                    action: action, agent: agent, model: "selected-model")
    }

    static func responses() throws {
        for action in TaskHandoff.Action.allCases {
            let work = work(action)
            let request = try work.request(bearer: "synthetic")
            require(request.url?.absoluteString == "https://api.openai.com/v1/responses" && request.httpMethod == "POST", "Wrong endpoint")
            require(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic", "Missing OAuth credential")
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            require(body["stream"] as? Bool == true && body["store"] as? Bool == false, "Invalid plan request")
            require(body["model"] as? String == work.model && (body["tools"] != nil) == (action == .research), "Model or tools")
            let input = (body["input"] as! [[String: String]])[0]["content"]!
            let sent = try JSONDecoder().decode([String: String].self, from: Data(input.utf8))
            require(sent == ["title": work.title, "instructions": work.instructions], "Sent more than the preview")
        }
        var stream = HandoffStream()
        let partial = #"data: {"type":"response.output_text.delta","delta":"incomplete"}"#
        require(try stream.receive(line: partial, for: .code) == nil, "Partial output treated as a result")
        rejects(.limit) {
            _ = try stream.receive(line: #"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#, for: .code)
        }
        rejects(.interrupted) { _ = try stream.receive(line: #"data: {"type":"response.incomplete"}"#, for: .code) }
        rejects(.noSources) { _ = try HandoffDraft(text: "Unverified", action: .research, searched: true) }
        let research = #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"web_search_call","status":"completed"},{"type":"message","content":[{"type":"output_text","text":"A fact","annotations":[{"type":"url_citation","url":"https://example.org/fact","title":"Test","end_index":6},{"type":"url_citation","url":"openlist://other"}]}]}]}}"#
        let fact = try stream.receive(line: research, for: .research)
        require(fact?.noteToAppend == "A fact [1]\n\n[1] Test\nhttps://example.org/fact" && fact?.sources.count == 1, "Citations or unsafe links")
        let link = "https://www.swift.org/?utm_source=openai"
        let citation = HandoffDraft.Source(link, title: "Swift", end: nil)!
        let answer = try HandoffDraft(
            text: "**Homepage**: [swift.org](https://www.swift.org/) ([swift.org](\(link)))",
            action: .research, sources: [citation, citation], searched: true)
        require(answer.note == "Homepage: swift.org [1]" && answer.noteToAppend == "Homepage: swift.org [1]\n\n[1] Swift\n\(link)",
                "Research Markdown or duplicated citations leaked into a note")
        let code = "let a = [1]\nprint(a[0])"
        require(try HandoffDraft(text: code, action: .code).noteToAppend == code, "Code altered as a citation")
        let tasks = try HandoffDraft(text: #"{"tasks":[" Check legend ", "check legend","Read scale"]}"#, action: .checklist)
        require(tasks.tasks == ["Check legend", "Read scale"], "Duplicate task titles")
        rejects(.invalidReply) { _ = try HandoffDraft(text: #"{"tasks":["first\nsecond"]}"#, action: .checklist) }
        rejects(.invalidReply) { _ = try HandoffDraft(text: #"{"tasks":[]}"#, action: .checklist) }
        require(ChatGPTError.service(status: 403, code: nil) == .policy, "Policy failure")
        require(ChatGPTError.service(status: 503, code: nil) == .unavailable, "Availability failure")
    }

    static func webCitations() throws {
        let request = try work(.research).request(bearer: "sample")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any]
        require(body?["include"] as? [String] == ["web_search_call.action.sources"], "Search source metadata missing")
        var stream = HandoffStream()
        func read(_ row: String) throws -> HandoffDraft? {
            try stream.receive(line: "data: " + row, for: .research)
        }
        let search = #"{"type":"response.web_search_call.completed","item_id":"s1"}"#
        _ = try read(#"{"type":"response.web_search_call.searching","item_id":"s1"}"#)
        require(stream.stage == .searching, "Lost search progress")
        _ = try read(search)
        _ = try read(#"{"type":"response.output_item.added","item":{"type":"message","phase":"final_answer","id":"m1"}}"#)
        require(stream.stage == .drafting, "Lost draft progress")
        _ = try read(#"{"type":"response.output_text.annotation.added","item_id":"m1","content_index":0,"annotation":{"type":"url_citation","url":"https://example.org/stays","title":"Stays","end_index":8}}"#)
        _ = try read(#"{"type":"response.content_part.done","item_id":"m1","content_index":0,"part":{"type":"output_text","annotations":[{"type":"url_citation","url":"https://example.org/stays"}]}}"#)
        let final = #"{"type":"response.completed","response":{"status":"completed","output":[{"type":"message","id":"m1","content":[{"type":"output_text","text":"🇳🇿 Stays by the sea."}]}]}}"#
        let one = try read(final)
        require(one?.note == "🇳🇿 Stays [1] by the sea." && one?.sources.count == 1, "Streamed citation or Unicode offset lost")
        stream = HandoffStream()
        _ = try read(search)
        _ = try read(#"{"type":"response.output_item.done","item":{"id":"m1","type":"message","content":[{"type":"output_text","text":"🇳🇿 Stays by the sea.","annotations":[{"type":"url_citation","url":"https://example.org/page","end_index":8}]}]}}"#)
        require(try read(final)?.sources.first?.url.absoluteString == "https://example.org/page", "Earlier item citations lost")
        stream = HandoffStream()
        _ = try read(search)
        let repeated = #"{"type":"response.completed","response":{"status":"completed","output":[{"type":"message","id":"m1","content":[{"type":"output_text","text":"One. Two.","annotations":[{"type":"url_citation","url":"https://example.org/a","end_index":4},{"type":"url_citation","url":"https://example.org/a","end_index":9},{"type":"url_citation","url":"https://example.org/a","end_index":9}]}]}]}}"#
        let twice = try read(repeated)
        require(twice?.note == "One. [1] Two. [1]" && twice?.sources.count == 1, "Keep repeated citations without duplicating sources")
        stream = HandoffStream()
        let consulted = #"{"type":"response.output_item.done","item":{"type":"web_search_call","status":"completed","action":{"sources":[{"type":"url","url":"https://example.org/a"},{"type":"url","url":"https://example.org/other"}]}}}"#
        _ = try read(consulted)
        let link = #"{"type":"response.completed","response":{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"[Hotel A](https://example.org/a) or [a guess](https://example.org/unseen)"}]}]}}"#
        let matched = try read(link)
        require(matched?.sources.count == 1 && matched?.note == "Hotel A [1] or a guess", "Uncited search hit or invented link promoted")
        stream = HandoffStream()
        _ = try read(consulted)
        _ = try read(#"{"type":"response.output_text.annotation.added","item_id":"commentary","content_index":0,"annotation":{"type":"url_citation","url":"https://example.org/a"}}"#)
        rejects(.noSources) { _ = try read(final) }
        stream = HandoffStream()
        rejects(.noSources) { _ = try read(link) }
    }

    static func codex() throws {
        var turn = CodexTurn(work: work(.code, agent: .codex), folder: "/synthetic")
        var sent = [[String: Any]]()
        func receive(_ value: [String: Any]) throws -> HandoffDraft? {
            try turn.receive(value) { sent.append($0) }
        }
        _ = try receive(["id": 1, "result": [:]])
        require(sent.map { $0["method"] as? String } == ["initialized", "thread/start"], "Handshake order")
        let params = sent[1]["params"] as! [String: Any]
        require(params["ephemeral"] as? Bool == true && params["sandbox"] as? String == "read-only", "Codex isolation")
        _ = try receive(["id": 2, "result": ["thread": ["id": "thread"], "modelProvider": "openai_chatgpt_plan",
                                              "sandbox": ["type": "readOnly"]]])
        require(sent.last?["method"] as? String == "turn/start", "Missing Codex turn")
        _ = try receive(["id": 3, "result": ["turn": ["id": "turn"]]])
        let message = ["type": "agentMessage", "text": "Code", "phase": "final_answer"]
        let item: [String: Any] = ["threadId": "thread", "turnId": "turn", "item": message]
        require(try receive(["method": "item/completed", "params": item]) == nil, "Premature Codex completion")
        func done(_ status: String) throws -> HandoffDraft? {
            try receive(["method": "turn/completed", "params": ["threadId": "thread", "turn": ["id": "turn", "status": status]]])
        }
        rejects(.interrupted) { _ = try done("failed") }
        rejects(.interrupted) { _ = try done("interrupted") }
        require(try done("completed")?.note == "Code", "Lost agent message")
    }

    static func authorization() async throws {
        let host = ChatGPTAccounts().host
        let first = try ChatGPTAuthorization(host: host, client: nil)
        let other = try ChatGPTAuthorization(host: host, client: "issued")
        require(first.state != other.state && first.nonce != other.nonce, "Reused OAuth values")
        let path = "/auth/callback?state=\(first.state)"
        require(try first.callback(target: "/auth/callback?state=wrong&code=x&client_id=y", port: 54321) == nil,
                "Accepted another login's callback")
        require(try first.callback(target: path + "&state=wrong&code=x&client_id=y", port: 54321) == nil, "Duplicate state")
        for suffix in ["&code=abc", "&code=abc&client_id=dynamic_agent_client", "&code=abc&client_id=a&client_id=b"] {
            rejects(.signIn) { _ = try first.callback(target: path + suffix, port: 54321) }
        }
        rejects(.declined) { _ = try first.callback(target: path + "&error=access_denied&code=x&client_id=y", port: 54321) }
        let returning = "/auth/callback?state=\(other.state)&code=a%2Bb%3D"
        rejects(.signIn) { _ = try other.callback(target: returning + "&client_id=changed", port: 54321) }
        let issued = try other.callback(target: returning, port: 54321)!
        require(issued.client == "issued" && issued.fields["code"] == "a+b=", "Returning account or code changed")
        let consent = try other.browserURL(port: 54321, hint: "hint", consent: true).absoluteString
        require(!consent.contains("agent_name_hint") && consent.contains("prompt=consent") && consent.contains("id_token_hint=hint"),
                "Reauthorization registered another client")
        require(ChatGPTAuthorization.form(["code": "a+b="]) == "code=a%2Bb%3D", "Incorrect form encoding")

        // Exercise the real loopback socket and code exchange inputs without
        // a browser, a credential or any connection to OpenAI.
        let grant = try await ChatGPTBrowser(first).signIn(hint: nil, consent: false) { url in
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            func value(_ key: String) -> String? { query.first { $0.name == key }?.value }
            require(value("client_id") == "dynamic_agent_client" && value("agent_name_hint") == "Openlist", "Registration")
            require(value("ext_agent_host_id") == host && value("scope") == ChatGPTAuthorization.scopes, "Host or scope")
            let redirect = value("redirect_uri")!
            require(redirect.hasPrefix("http://127.0.0.1:") && redirect.hasSuffix("/auth/callback"), "Non-loopback callback")
            Task {
                let callback = URL(string: "\(redirect)?code=synthetic&state=\(first.state)&client_id=issued")!
                do { _ = try await URLSession.shared.data(from: callback) }
                catch { fatalError("Loopback failed: \(error)") }
            }
            return true
        }
        let verifier = grant.fields["code_verifier"]!
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let url = try first.browserURL(port: 54321, hint: nil, consent: false)
        require(url.absoluteString.contains("code_challenge=\(challenge)") && verifier.count >= 43, "PKCE mismatch")
        require(grant.fields["client_id"] == "issued" && grant.fields["code"] == "synthetic", "Code exchange inputs")
        let pending = Task { try await ChatGPTBrowser(first).signIn(hint: nil, consent: false) { _ in true } }
        pending.cancel()
        do { _ = try await pending.value; fatalError("Cancelled sign-in completed") } catch is CancellationError {}
    }
}

final class MemoryAccounts: ChatGPTAccountStorage {
    var value: ChatGPTAccounts?
    var writable = true
    func read() -> ChatGPTAccounts? { value }
    func write(_ value: ChatGPTAccounts) throws {
        if !writable { throw ChatGPTError.keychain }
        self.value = value
    }
}

nonisolated private final class TestTransport: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var counts = [String: Int]()
    static func calls(to route: String) -> Int { lock.withLock { counts[route, default: 0] } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let route = url.lastPathComponent
        Self.lock.withLock { Self.counts[route, default: 0] += 1 }
        let status: Int, reply: String
        switch route {
        case "token":
            status = 200
            reply = #"{"access_token":"renewed","refresh_token":"rotated","expires_in":3600,"token_type":"bearer"}"#
        case "models":
            switch request.value(forHTTPHeaderField: "Authorization") {
            case "Bearer unavailable": status = 503; reply = "{}"
            case "Bearer stale": status = 401; reply = "{}"
            case "Bearer renewed":
                status = 200
                reply = """
                {"models":[{"slug":"first","display_name":"First","visibility":"list"},
                           {"slug":"hidden","display_name":"Hidden","visibility":"hide"},
                           {"slug":"selected-model","display_name":"Test","visibility":"list"}]}
                """
            default: fatalError("Used a grant outside its workspace")
            }
        case "responses":
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer renewed" else {
                fatalError("Changed account on follow-up")
            }
            status = 200
            reply = #"data: {"type":"response.completed","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"Second version"}]}]}}"# + "\n\n"
        case "revoke": status = 200; reply = "{}"
        default: fatalError("Unexpected network request")
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
