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

let container = URL(fileURLWithPath: CommandLine.arguments[1])
let helper = CommandLine.arguments[3], isLive = helper == "live-t3"
let t3Port = isLive ? 0 : Int(CommandLine.arguments[4])!
let fixtures = URL(fileURLWithPath: isLive ? "/" : CommandLine.arguments[6])
/// Pictures of the window at each step, for a person to look at.
let shots = ProcessInfo.processInfo.environment["OPENLIST_HANDOFF_SHOTS"].map { URL(fileURLWithPath: $0) }

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
if isLive {
    try runLiveT3(project: URL(fileURLWithPath: CommandLine.arguments[4]))
    exit(0)
}
runRules()
try runEndToEnd()
print("Handoff checks passed (\(checks))")
exit(0)
