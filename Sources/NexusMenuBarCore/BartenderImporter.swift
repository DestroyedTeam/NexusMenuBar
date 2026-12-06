import Foundation

public final class BartenderImporter {
    private static let ignoredBundles: Set<String> = [
        "com.surteesstudios.Bartender",
        "dev.nexus.menubar"
    ]

    public let bartenderURL: URL
    public let menuBarURL: URL
    public let controlCenter: ControlCenterBackend

    public init(
        bartenderURL: URL? = nil,
        menuBarURL: URL? = nil,
        controlCenterBackend: ControlCenterBackend? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.bartenderURL = bartenderURL ?? home.appendingPathComponent("Library/Preferences/com.surteesstudios.Bartender.plist")
        self.menuBarURL = menuBarURL ?? home.appendingPathComponent("Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")
        self.controlCenter = controlCenterBackend ?? ControlCenterBackend()
    }

    public func preview() -> BartenderImportPreview {
        guard let data = try? Data(contentsOf: bartenderURL),
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return BartenderImportPreview()
        }
        let hidden = (root["GoldenGateHiddenItemOrderKeys"] as? [String] ?? [])
            .map(CanonicalIdentity.normalizePlistKey)
        let always = (root["GoldenGateAlwaysHiddenItemOrderKeys"] as? [String] ?? [])
            .map(CanonicalIdentity.normalizePlistKey)
        let positions = MenuBarPositionEditor(plistURL: menuBarURL).readPositions()

        let rawKeys = Array(Set(hidden + always + positions.keys))
            .filter { key in
                let parsed = CanonicalIdentity.parseKey(key, adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap)
                if let b = parsed.bundleID, Self.ignoredBundles.contains(b) { return false }
                return true
            }
            .sorted()

        let resolved = CanonicalIdentity.resolveAdhocBinaryAliases(
            rawKeys,
            adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap
        )
        let aliases = resolved.aliases
        let allKeys = resolved.canonical

        let hiddenSet = Set(hidden.map {
            CanonicalIdentity.record(forKey: $0, adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap).id
        })
        let alwaysSet = Set(always.map {
            CanonicalIdentity.record(forKey: $0, adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap).id
        })

        var hiddenRecords = [MenuBarItemRecord]()
        var alwaysRecords = [MenuBarItemRecord]()
        var shownRecords = [MenuBarItemRecord]()

        for key in allKeys {
            let base = CanonicalIdentity.record(forKey: key, adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap)
            if let b = base.bundleIdentifier, Self.ignoredBundles.contains(b) { continue }
            let section: MenuBarSection = alwaysSet.contains(base.id)
                ? .alwaysHidden
                : hiddenSet.contains(base.id) ? .hidden : .shown
            var record = CanonicalIdentity.record(
                forKey: key,
                preferredPosition: positions[key],
                section: section,
                adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap
            )
            record.orderIndex = Int(positions[key] ?? 0)
            switch section {
            case .shown: shownRecords.append(record)
            case .hidden: hiddenRecords.append(record)
            case .alwaysHidden: alwaysRecords.append(record)
            }
        }

        // Normalize deterministic 0..N order within each bucket
        // MenuBarAgent uses larger values further left. The UI arrays are left-to-right.
        shownRecords.sort { ($0.lastKnownPreferredPosition ?? -1) > ($1.lastKnownPreferredPosition ?? -1) }
        hiddenRecords.sort { ($0.lastKnownPreferredPosition ?? -1) > ($1.lastKnownPreferredPosition ?? -1) }
        alwaysRecords.sort { ($0.lastKnownPreferredPosition ?? -1) > ($1.lastKnownPreferredPosition ?? -1) }
        for i in shownRecords.indices { shownRecords[i].orderIndex = i }
        for i in hiddenRecords.indices { hiddenRecords[i].orderIndex = i }
        for i in alwaysRecords.indices { alwaysRecords[i].orderIndex = i }

        let blocked = Set(controlCenter.blockedBundleIDs)
        let blockedRecords = (hiddenRecords + alwaysRecords + shownRecords).compactMap { record -> String? in
            guard let b = record.bundleIdentifier, blocked.contains(b) else { return nil }
            return b
        }

        var notes: [String] = []
        if !aliases.isEmpty {
            notes.append("Collapsed \(aliases.count) duplicate adhoc-binary alias key(s) into canonical bundle IDs.")
        }
        if !blockedRecords.isEmpty {
            notes.append("\(Set(blockedRecords).count) app(s) are currently blocked by macOS Control Center and can be unblocked with one click.")
        }

        return BartenderImportPreview(
            sourceExists: true,
            shownCount: shownRecords.count,
            hiddenItems: hiddenRecords,
            alwaysHiddenItems: alwaysRecords,
            shownItems: shownRecords,
            deduplicatedAliases: aliases,
            blockedByControlCenter: Array(Set(blockedRecords)).sorted(),
            notes: notes
        )
    }
}
