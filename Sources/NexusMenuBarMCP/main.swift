import Foundation
import NexusMenuBarCore

@main
struct NexusMenuBarMCPMain {
    static func main() async {
        await MainActor.run {
            let handler = MCPServerHandler(startEngine: true)
            runStdio(handler)
        }
    }

    @MainActor
    private static func runStdio(_ handler: MCPServerHandler) {
        var contentLength: Int?
        var buffered = Data()

        func emit(_ response: Data?) {
            guard let response else { return }
            FileHandle.standardOutput.write(response)
            FileHandle.standardOutput.write(Data([0x0A]))
            try? FileHandle.standardOutput.synchronize()
        }

        while let line = readLine(strippingNewline: true) {
            let normalizedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if normalizedLine.lowercased().hasPrefix("content-length:") {
                contentLength = Int(normalizedLine.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) ?? "")
                continue
            }
            if normalizedLine.isEmpty, let length = contentLength {
                while buffered.count < length {
                    guard let chunk = readStdinBytes(length - buffered.count) else { break }
                    if chunk.isEmpty { break }
                    buffered.append(chunk)
                }
                if buffered.count >= length {
                    emit(handler.handle(buffered.prefix(length)))
                    buffered.removeFirst(length)
                }
                contentLength = nil
                continue
            }
            if line.first == "{" {
                emit(handler.handle(line)?.data(using: .utf8))
            }
        }
    }

    private static func readStdinBytes(_ count: Int) -> Data? {
        guard count > 0 else { return Data() }
        return FileHandle.standardInput.readData(ofLength: count)
    }
}
