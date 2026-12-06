import AppKit
import Foundation

public final class MenuBarPositionEditor {
    public static let triggerPlistKey = "status:dev.nexus.menubar::NexusMenuBarTrigger"
    public private(set) var plistURL: URL

    public init(plistURL: URL? = nil) {
        if let plistURL {
            self.plistURL = plistURL
            return
        }
        if let bookmark = UserDefaults.standard.data(forKey: "NexusMenuBarPlistBookmark") {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                self.plistURL = url
                _ = url.startAccessingSecurityScopedResource()
                return
            }
        }
        self.plistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")
    }

    @MainActor
    @discardableResult
    public func promptForSecurityScopedBookmark() -> Bool {
        let panel = NSOpenPanel()
        panel.title = "Select macOS Menu Bar Layout File"
        panel.message = "Select com.apple.MenuBar.plist to allow Nexus Menu Bar to save exact icon order."
        panel.prompt = "Grant Access"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = plistURL.deletingLastPathComponent()
        panel.nameFieldStringValue = plistURL.lastPathComponent
        guard panel.runModal() == .OK, let selected = panel.url else { return false }
        if let bookmark = try? selected.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(bookmark, forKey: "NexusMenuBarPlistBookmark")
            self.plistURL = selected
            _ = selected.startAccessingSecurityScopedResource()
            return true
        }
        return false
    }

    public func readPositions() -> [String: Double] {
        guard let data = try? Data(contentsOf: plistURL),
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let raw = root["TrailingItemPreferredPositions"] as? [String: Any] else {
            return [:]
        }
        return raw.reduce(into: [String: Double]()) { result, pair in
            if let number = pair.value as? NSNumber {
                result[CanonicalIdentity.normalizePlistKey(pair.key)] = number.doubleValue
            }
        }
    }

    public func writePositions(_ positions: [String: Double]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: plistURL),
           let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dict = value as? [String: Any] {
            root = dict
        }
        root["TrailingItemPreferredPositions"] = positions.reduce(into: [String: Double]()) {
            $0[CanonicalIdentity.normalizePlistKey($1.key)] = max(0, floor($1.value))
        }
        let normalized = root["TrailingItemPreferredPositions"] as? [String: Double] ?? [:]
        // Keep both CoreFoundation's in-memory cache and the on-disk plist in sync.
        // cfprefsd can otherwise restore its stale dictionary after an atomic replace.
        CFPreferencesSetValue(
            "TrailingItemPreferredPositions" as CFString,
            normalized as CFPropertyList,
            "com.apple.MenuBar" as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesAppSynchronize("com.apple.MenuBar" as CFString)
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        let tmp = plistURL.appendingPathExtension("tmp-\(UUID().uuidString)")
        try data.write(to: tmp, options: .atomic)
        if fm.fileExists(atPath: plistURL.path) {
            _ = try fm.replaceItemAt(plistURL, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: plistURL)
        }
        // Also issue the same update through defaults(1), which asks cfprefsd to
        // invalidate/update the domain when the host has a live preferences cache.
        let defaults = Process()
        defaults.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        defaults.arguments = ["write", "com.apple.MenuBar", "TrailingItemPreferredPositions", "-dict"]
            + normalized.keys.sorted().flatMap { key in
                [key, String(Int(normalized[key] ?? 0))]
            }
        try? defaults.run()
        defaults.waitUntilExit()
        CFPreferencesSetValue(
            "TrailingItemPreferredPositions" as CFString,
            normalized as CFPropertyList,
            "com.apple.MenuBar" as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesAppSynchronize("com.apple.MenuBar" as CFString)
    }

    public func save(
        orderedShownIDs: [String],
        orderedHiddenIDs: [String],
        orderedAlwaysHiddenIDs: [String]
    ) throws {
        try writePositions(
            Self.computePreferredPositions(
                orderedShownIDs: orderedShownIDs,
                orderedHiddenIDs: orderedHiddenIDs,
                orderedAlwaysHiddenIDs: orderedAlwaysHiddenIDs,
                existingPositions: readPositions()
            )
        )
    }

    public func ensureTriggerPinnedFarRight() throws {
        var positions = readPositions()
        let pinned: [String: Double] = [
            SystemMenuBarModule.clock.plistKey: 0,
            SystemMenuBarModule.controlCenter.plistKey: 10,
            Self.triggerPlistKey: 15
        ]
        var changed = false
        for (key, value) in pinned where positions[key] != value {
            positions[key] = value
            changed = true
        }
        if changed { try writePositions(positions) }
    }

    public static func computePreferredPositions(
        orderedShownIDs: [String],
        orderedHiddenIDs: [String],
        orderedAlwaysHiddenIDs: [String],
        existingPositions: [String: Double]
    ) -> [String: Double] {
        var result = existingPositions.reduce(into: [String: Double]()) {
            $0[CanonicalIdentity.normalizePlistKey($1.key)] = max(0, floor($1.value))
        }
        result[SystemMenuBarModule.clock.plistKey] = 0
        result[SystemMenuBarModule.controlCenter.plistKey] = 10
        // Always pin Nexus Menu Bar's own trigger icon at the far right (next to Control Center & Clock)
        // so macOS 27's native << overflow chevron can NEVER swallow our trigger icon.
        result[Self.triggerPlistKey] = 15

        var position = 25.0
        for id in orderedShownIDs.reversed().map(CanonicalIdentity.normalizePlistKey)
            where id != SystemMenuBarModule.clock.plistKey
            && id != SystemMenuBarModule.controlCenter.plistKey
            && id != Self.triggerPlistKey {
            result[id] = position
            position += 10
        }
        for id in orderedHiddenIDs.reversed().map(CanonicalIdentity.normalizePlistKey)
            where id != SystemMenuBarModule.clock.plistKey
            && id != SystemMenuBarModule.controlCenter.plistKey
            && id != Self.triggerPlistKey {
            result[id] = position
            position += 10
        }
        for id in orderedAlwaysHiddenIDs.reversed().map(CanonicalIdentity.normalizePlistKey)
            where id != SystemMenuBarModule.clock.plistKey
            && id != SystemMenuBarModule.controlCenter.plistKey
            && id != Self.triggerPlistKey {
            result[id] = position
            position += 10
        }
        return result
    }
}
