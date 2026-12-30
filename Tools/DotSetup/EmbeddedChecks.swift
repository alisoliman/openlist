//
// A disposable, sandboxed Mac app. Uses only loopback and invented keys.
//
import Foundation

@main @MainActor
struct EmbeddedChecks {
    static func main() async throws {
        let client = DotPickupTunnel()
        let id = "tunnel_0123456789abcdef0123456789abcdef"
        let key = "sk-runtime-0123456789abcdef"
        let token = Data(repeating: 3, count: 32).base64EncodedString()
        let port = UInt16(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"]!)!
        let base = "http://127.0.0.1:\(port)"
        let local = base + "/mcp"
        precondition(!DotPickupTunnel.valid(id: id, key: "sk-admin-0123456789abcdef"))
        precondition(!DotPickupTunnel.valid(id: id + " ", key: key))
        precondition(DotPickupTunnel.valid(id: "tunnel_org1_0123456789abcdef0123456789abcdef", key: key))
        for url in ["http://127.0.0.1:45873/mcp", local + "?port=1", base + "/other"] where url != local {
            client.configure(id: id, key: key, token: token, endpoint: url, verified: { fatalError("Wrong queue") })
            precondition(!client.configured && client.phase == .failed)
        }
        func wait(_ phase: DotPickupTunnel.Phase) async throws {
            let limit = ContinuousClock.now.advanced(by: .seconds(40))
            while client.phase != phase && ContinuousClock.now < limit {
                if let message = client.notice { fatalError(message) }
                try await Task.sleep(for: .milliseconds(50))
            }
            precondition(client.phase == phase)
        }
        func mark(_ name: String) async throws {
            let status = try await DotTunnelHealth.fetch(URLRequest(url: URL(string: base + "/test/" + name)!))
            precondition(String(decoding: status, as: UTF8.self) == "true")
        }
        client.configure(id: id, key: key, token: token, endpoint: local)
        client.update(running: false, subscribed: true)
        try await Task.sleep(for: .milliseconds(500))
        precondition(client.phase == .standby)
        try await mark("restored")
        var saved = 0
        client.configure(id: id, key: key, token: token, endpoint: local) { saved += 1; return true }
        precondition(saved == 0 && client.connectingNewKey)
        let ready = await client.readyForDelivery()
        precondition(ready && client.phase == .connected && !client.connectingNewKey)
        precondition(saved == 1 && client.setupEnds != nil)
        try await mark("opened")
        client.update(running: false, subscribed: true)
        try await wait(.standby)
        precondition(client.setupEnds == nil)
        try await Task.sleep(for: .milliseconds(700))
        try await mark("paused")
        try await Task.sleep(for: .seconds(2))
        try await mark("idle")
        client.update(running: true, subscribed: true)
        let resumed = await client.readyForDelivery()
        precondition(resumed && !client.connectingNewKey)
        try await mark("handoff")
        client.update(running: false, subscribed: true)
        try await wait(.standby)
        client.openForSetup()
        try await wait(.connected)
        client.setupDuration = 0.2
        client.openForSetup()
        try await wait(.standby)
        precondition(client.setupEnds == nil)
        client.setupDuration = 300
        client.openForSetup()
        try await wait(.connected)
        client.close()
        precondition(saved == 1 && !client.configured && client.phase == .off)
        try await Task.sleep(for: .milliseconds(700))
        try await mark("closed")
        try await Task.sleep(for: .seconds(1))
        try await mark("disconnected")
        client.configure(id: id, key: key, token: token, endpoint: local) { false }
        let failedSave = await client.readyForDelivery()
        precondition(!failedSave && !client.configured && client.phase == .failed)
        // Abrupt parent exit. The guardian must tear down the last runtime
        // even though no shutdown callback can run.
        client.configure(id: id, key: key, token: token, endpoint: local) { true }
        try await wait(.connected)
        try await mark("quit")
        _exit(0)
    }
}
