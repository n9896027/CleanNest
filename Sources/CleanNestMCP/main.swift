import Darwin
import Foundation
import CleanNestCore

@main
struct CleanNestMCPMain {
    static func main() async {
        let server = ReadOnlyMCPServer(
            proBrokerClient: UnixSocketProAutopilotBrokerClient()
        )
        var buffer = MCPBoundedLineBuffer()
        var bytes = [UInt8](repeating: 0, count: 65_536)
        signal(SIGPIPE, SIG_IGN)

        // FileHandle.read(upToCount:) can wait for the entire count on a pipe.
        // A stdio client waits for our reply before writing its next request.
        do {
            while true {
                let count = Darwin.read(STDIN_FILENO, &bytes, bytes.count)
                if count < 0 {
                    if errno == EINTR { continue }
                    return
                }
                if count == 0 { break }
                buffer.append(Data(bytes.prefix(count)))
                try await processBufferedLines(from: &buffer, using: server)
            }
            buffer.finish()
            try await processBufferedLines(from: &buffer, using: server)
        } catch {
            // The client has closed its response pipe.
            return
        }
    }

    private static func processBufferedLines(
        from buffer: inout MCPBoundedLineBuffer,
        using server: ReadOnlyMCPServer
    ) async throws {
        while let line = buffer.nextLine() {
            if var response = await server.response(to: line) {
                response.append(0x0A)
                try FileHandle.standardOutput.write(contentsOf: response)
            }
        }
    }
}
