// inglenook-mcp: the command Claude Desktop (or any MCP client) launches to use Inglenook.
//
// It passes MCP messages between the client's standard input and output and the Inglenook Mac
// app's socket. It holds no data and makes no network connections. If the app isn't open and
// unlocked, it answers by itself with a message saying so, and reaches the app again once it is.
//
// Usage: inglenook-mcp [--socket PATH]
// Default socket: ~/Library/Containers/com.thisnamespace.inglenook.mac/Data/hb.sock

import Foundation
import InglenookCore
import InglenookSocket
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

signal(SIGPIPE, SIG_IGN)

let arguments = CommandLine.arguments
let socketPath: String = {
    if let index = arguments.firstIndex(of: "--socket"), index + 1 < arguments.count { return arguments[index + 1] }
    if let fromEnvironment = ProcessInfo.processInfo.environment["INGLENOOK_SOCKET"] { return fromEnvironment }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return home + "/Library/Containers/com.thisnamespace.inglenook.mac/Data/hb.sock"
}()

func writeOut(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

// One line at a time: the app answers a connection's lines in order anyway. Each request goes to
// the app if it is listening, reconnecting after a lock; if it isn't, the helper answers by itself
// with a message saying so, and tries the app again on the next request.
let relay = LineRelay(path: socketPath)
let local = MCPHandler(source: nil)
let input = LineReader(fd: STDIN_FILENO)
while let line = input.next() {
    if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
    switch relay.send(line, wantsReply: MCPHandler.expectsReply(line)) {
    case .reply(let reply):
        writeOut(reply)
    case .sent:
        break
    case .unavailable:
        if let reply = await local.handle(line) { writeOut(reply) }
    }
}
exit(0)
