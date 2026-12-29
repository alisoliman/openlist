//
//  Checks.swift
//  Openlist Dot Setup
//

#if DOT_SETUP_CHECKS
import Foundation

@MainActor @main
struct DotSetupChecks {
    static func main() async throws {
        let tunnel = Tunnel()
        let id = "tunnel_0123456789abcdef0123456789abcdef"
        let key = "sk-runtime-0123456789abcdef"
        let token = Data(repeating: 3, count: 32).base64EncodedString()
        guard let port = UInt16(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"] ?? "")
        else { fatalError("No loopback fixture") }
        let base = "http://127.0.0.1:\(port)"
        let local = base + "/mcp"
        func config(_ url: String, _ name: String = "openlist-handoffs", _ auth: String? = nil) throws -> String {
            let env = ["OPENLIST_MCP_URL": url, "OPENLIST_MCP_TOKEN": auth ?? token]
            let data = try JSONSerialization.data(withJSONObject: ["mcpServers": [name: ["env": env]]])
            return String(decoding: data, as: UTF8.self)
        }
        let unsafe = try [
            config("https://example.org/mcp"), config(local + "?port=100"), config(base + "/other"),
            config(local, "openlist"), config(local, "openlist-handoffs", "short"),
            config("http://127.0.0.1:45875@localhost/mcp"),
        ]
        for value in unsafe {
            let accepted = await tunnel.configure(value)
            precondition(!accepted && tunnel.queue == nil)
        }
        precondition(!Tunnel.valid(id: id, key: "sk-admin-0123456789abcdef"))
        precondition(!Tunnel.valid(id: id + " ", key: key))
        precondition(!Tunnel.valid(id: "tunnel_x", key: key))
        let settings = try config(local)
        // The first loopback reply advertises a general library tool.
        let rejected = await tunnel.configure(settings)
        precondition(!rejected && tunnel.queue == nil && tunnel.notice != nil)
        let accepted = await tunnel.configure(settings)
        precondition(accepted && tunnel.queue != nil && tunnel.notice == nil)
        tunnel.connect(id: id, key: key)
        func wait(for phase: Tunnel.Phase) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(30))
            while tunnel.phase != phase && ContinuousClock.now < deadline {
                if let message = tunnel.notice { fatalError(message) }
                try await Task.sleep(for: .milliseconds(100))
            }
            precondition(tunnel.phase == phase)
        }
        @discardableResult
        func activity(_ fields: [String: Bool] = [:]) async throws -> Int {
            var request = URLRequest(url: URL(string: base + "/check")!)
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(fields)
            let body = try await LocalQueue.fetch(request)
            return try JSONDecoder().decode([String: Int].self, from: body)["requests"]!
        }
        try await wait(for: .listening)
        let replaced = await tunnel.configure(settings)
        precondition(!replaced)
        try await activity(["subscribed": true])
        try await wait(for: .standby)
        try await Task.sleep(for: .seconds(1))
        let paused = try await activity()
        try await Task.sleep(for: .seconds(3))
        let idle = try await activity()
        precondition(paused == idle, "The helper made a request while idle")
        try await activity(["running": true])
        try await wait(for: .listening)
        let active = try await activity()
        precondition(active > paused, "Handoff did not wake the tunnel")
        try await activity(["running": false])
        try await wait(for: .standby)
        tunnel.openForSetup()
        try await wait(for: .listening)
        tunnel.close()
        precondition(!tunnel.running && tunnel.queue == nil)
        print("Private stream, doctor, zero idle requests, handoff wake, manual setup and disconnect passed")
    }
}
#endif
