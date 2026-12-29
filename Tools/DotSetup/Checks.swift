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
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while tunnel.phase != .listening && ContinuousClock.now < deadline {
            if let message = tunnel.notice { fatalError(message) }
            try await Task.sleep(for: .milliseconds(100))
        }
        precondition(tunnel.phase == .listening)
        let replaced = await tunnel.configure(settings)
        precondition(!replaced)
        tunnel.close()
        precondition(!tunnel.running && tunnel.queue == nil)
        print("Private queue, doctor, authenticated polling and disconnect passed")
    }
}
#endif
