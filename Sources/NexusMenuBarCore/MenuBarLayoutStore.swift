import Foundation

public final class MenuBarLayoutStore {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Nexus Menu Bar/layout.json")
    }
    public let storeURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    public init(storeURL: URL? = nil) {
        self.storeURL = storeURL ?? Self.defaultURL
        encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    }
    public func load() -> PersistedLayoutDocument? {
        guard let data = try? Data(contentsOf: storeURL) else { return nil }
        return try? decoder.decode(PersistedLayoutDocument.self, from: data)
    }
    public func save(_ document: PersistedLayoutDocument) throws {
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder.encode(document)
        let tmp = storeURL.appendingPathExtension("tmp-\(UUID().uuidString)")
        try data.write(to: tmp, options: .atomic)
        if FileManager.default.fileExists(atPath: storeURL.path) { _ = try FileManager.default.replaceItemAt(storeURL, withItemAt: tmp) } else { try FileManager.default.moveItem(at: tmp, to: storeURL) }
    }
    public func delete() throws { try FileManager.default.removeItem(at: storeURL) }
}
