import AppKit
import Foundation

/// Stable identities used by every backend.  AX labels are deliberately not
/// part of this type: they are status text and change frequently.
public enum CanonicalIdentity {
    public static func normalizePlistKey(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("plist:") ? String(trimmed.dropFirst("plist:".count)) : trimmed
    }

    public static func parseKey(
        _ key: String,
        adhocBinaryToBundle: [String: String] = [:]
    ) -> (bundleID: String?, autosave: String?) {
        let normalized = normalizePlistKey(key)
        if normalized.hasPrefix("module:") { return (nil, nil) }
        let body = normalized.hasPrefix("status:") ? String(normalized.dropFirst("status:".count)) : normalized
        let parts = body.components(separatedBy: "::")
        guard let rawBundle = parts.first, !rawBundle.isEmpty else { return (nil, nil) }
        let bundle = adhocBinaryToBundle[rawBundle] ?? rawBundle
        let autosave = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : "Item-0"
        return (bundle, autosave)
    }

    public static func canonicalKey(bundleIdentifier: String?, autosaveName: String?,
                                    systemModule: SystemMenuBarModule? = nil) -> String {
        if let systemModule { return systemModule.plistKey }
        let bundle = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = autosaveName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bundle, !bundle.isEmpty, let suffix, !suffix.isEmpty {
            return "status:\(bundle)::\(suffix)"
        }
        if let bundle, !bundle.isEmpty { return "status:\(bundle)::Item-0" }
        return "status:unknown::Item-0"
    }

    public static func resolveAdhocBinaryAliases(_ keys: some Sequence<String>,
                                                   adhocBinaryToBundle: [String: String]) -> (canonical: [String], aliases: [String]) {
        var canonical = [String]()
        var aliases = [String]()
        for raw in keys {
            let key = normalizePlistKey(raw)
            guard key.hasPrefix("status:") else {
                if !canonical.contains(key) { canonical.append(key) }
                continue
            }
            let rest = String(key.dropFirst("status:".count))
            let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
            guard let binary = parts.first, let mapped = adhocBinaryToBundle[String(binary)] else {
                if !canonical.contains(key) { canonical.append(key) }
                continue
            }
            let replacement = "status:\(mapped)" + (parts.count > 1 ? ":" + parts.dropFirst().joined(separator: ":") : "")
            if replacement != key { aliases.append(key) }
            if !canonical.contains(replacement) { canonical.append(replacement) }
        }
        return (canonical, aliases)
    }

    public static func friendlyDisplayName(for record: MenuBarItemRecord) -> String {
        if let module = record.systemModule { return module.displayName }
        let bundleID = record.bundleIdentifier
        let base: String
        if let bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let name = Bundle(url: url)?.localizedInfoDictionary?["CFBundleDisplayName"] as? String ?? (Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String),
           !name.isEmpty {
            base = name
        } else if let bundleID, !bundleID.isEmpty {
            base = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        } else {
            base = record.displayName
        }
        guard let suffix = record.autosaveName, !suffix.isEmpty,
              suffix.caseInsensitiveCompare("Item-0") != .orderedSame,
              !suffix.lowercased().hasPrefix("item-") else { return friendlyAppName(base, bundleID: bundleID) }
        let cleanSuffix = suffix
            .replacingOccurrences(of: "com.bjango.istatmenus.", with: "")
            .replacingOccurrences(of: "istatmenus.", with: "")
            .split(separator: ".").map { $0.capitalized }.joined(separator: " ")
        guard !cleanSuffix.isEmpty else { return friendlyAppName(base, bundleID: bundleID) }
        if base.localizedCaseInsensitiveContains("istat") || bundleID?.contains("istatmenus") == true {
            return "iStat Menus · \(cleanSuffix)"
        }
        return "\(friendlyAppName(base, bundleID: bundleID)) · \(cleanSuffix)"
    }

    private static func friendlyAppName(_ raw: String, bundleID: String?) -> String {
        if let bundleID {
            switch bundleID {
            case "com.paragon-software.ntfs.FSMenuApp": return "Paragon NTFS"
            case "com.nektony.App-Cleaner-SIII-UIHelper": return "App Cleaner"
            case "com.parallels.desktop.console": return "Parallels"
            case "com.myconet.nightowl": return "NightOwl"
            case "com.shrek.rightmouse": return "MouseBoost Pro"
            case "cn.better365.iShotHelper": return "iShot"
            case "com.peetzweg.opensidecar.mac": return "OpenDisplay"
            case "io.nexusmemory.system.desktop": return "Nexus Memory"
            case "com.vincent.dualsense-touch-mouse": return "DualSense"
            case "com.NeatDownloadManager": return "NeatDownload"
            case "com.crystalidea.macsfancontrol": return "Macs Fan Control"
            default: break
            }
        }
        return raw
    }

    public static func record(forKey key: String, displayName: String? = nil,
                              preferredPosition: Double? = nil,
                              section: MenuBarSection = .shown,
                              lastSeenAt: Date = Date(),
                              adhocBinaryToBundle: [String: String] = [:]) -> MenuBarItemRecord {
        let normalized = normalizePlistKey(key)
        if let module = SystemMenuBarModule.from(plistKey: normalized) {
            return MenuBarItemRecord(id: module.plistKey, systemModule: module,
                                     displayName: displayName ?? module.displayName,
                                     section: section, lastKnownPreferredPosition: preferredPosition,
                                     lastSeenAt: lastSeenAt)
        }
        let body = normalized.hasPrefix("status:") ? String(normalized.dropFirst("status:".count)) : normalized
        let parts = body.components(separatedBy: "::")
        let originalBundle = parts.first ?? body
        let bundle = adhocBinaryToBundle[originalBundle] ?? originalBundle
        let autosave = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : "Item-0"
        var record = MenuBarItemRecord(id: canonicalKey(bundleIdentifier: bundle, autosaveName: autosave),
                                       bundleIdentifier: bundle, autosaveName: autosave,
                                       displayName: displayName ?? bundle,
                                       section: section, lastKnownPreferredPosition: preferredPosition,
                                       lastSeenAt: lastSeenAt)
        if record.id != normalized { record.aliasKeys = [normalized] }
        record.displayName = displayName ?? friendlyDisplayName(for: record)
        return record
    }
}
