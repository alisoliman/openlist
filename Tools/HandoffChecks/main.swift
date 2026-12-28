import AppKit
import SwiftData
import SwiftUI
@testable import OpenlistWorkbench

// Handing a task to a coding agent, from the key in the window to the result
// back on Today, with nothing real started.
//
// The first half checks the rules one by one. The second is end to end: the
// app's own window on a library of its own, real key events, the real
// `openlist-mcp`, and stand-ins for the agents. Claude Code's and Codex's
// play back events recorded from the real ones; T3 Code's is a small server
// that answers as T3 Code does (stand_in_t3.py).
//
//   handoff-checks <container> <run id> <openlist-mcp> <T3 port> <T3 log> <fixtures>
//   handoff-checks <container> <run id> live-t3 <a project's folder>     (LiveT3.swift)

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: @autoclosure () -> String, line: UInt = #line) {
    checks += 1
    guard value() else {
        print("FAIL (line \(line)): \(message())")
        exit(1)
    }
}

let arguments = CommandLine.arguments
let isLive = arguments.count > 3 && arguments[3] == "live-t3"
guard arguments.count == (isLive ? 5 : 7) else {
    print("Expected handoff check arguments. Use Tools/run-handoff-checks.sh for the offline suite.")
    exit(64)
}
let container = URL(fileURLWithPath: arguments[1])
let helper = arguments[3]
let t3Port = isLive ? 0 : Int(arguments[4]) ?? 0
guard isLive || (1...65535).contains(t3Port) else {
    print("Invalid port for the local T3 test server.")
    exit(64)
}
let fixtures = URL(fileURLWithPath: isLive ? "/" : arguments[6])
/// Pictures of the window at each step, for a person to look at.
let shots = ProcessInfo.processInfo.environment["OPENLIST_HANDOFF_SHOTS"].map { URL(fileURLWithPath: $0) }

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
if isLive {
    try runLiveT3(project: URL(fileURLWithPath: arguments[4]))
    exit(0)
}
runRules()
try runEndToEnd()
try runOnlyTask()
print("Handoff checks passed (\(checks))")
exit(0)
