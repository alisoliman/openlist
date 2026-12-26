import Foundation

// write-plugins <shared folder> <openlist-mcp> <name>: the plugins as the app
// writes them beside the folder it shares, for a helper and under a name of a check's own.
let arguments = CommandLine.arguments
let plugins = HandoffPlugins(shared: HandoffFolder(root: URL(fileURLWithPath: arguments[1], isDirectory: true)), helper: arguments[2], name: arguments[3])
do { try plugins.write() } catch { print(error); exit(1) }
