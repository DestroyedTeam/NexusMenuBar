import Foundation

/// Provides true independent per-module visibility control for iStat Menus 7
/// (`com.bjango.istatmenus.status`) on macOS 27 by syncing `Profiles.Settings.<active>.<Module>.Menubar.Enabled`
/// in `com.bjango.istatmenus.menubar.7` with an atomic rollback journal, then posting
/// iStat Menus' native `platformupdate` DistributedNotifications so changes apply live in <0.5s
/// without affecting sibling iStat modules or restarting iStat Menus.
public final class IStatMenusPerModuleController: @unchecked Sendable {
    public static let bundleIdentifier = "com.bjango.istatmenus.status"
    public static let preferencesDomain = "com.bjango.istatmenus.menubar.7"

    public let plistURL: URL
    public let journalURL: URL
    private let safePreviewMode: Bool
    private var journal: [String: Int] = [:]

    private static let suffixToModuleKey: [String: String] = [
        "combined": "Combined",
        "sensors": "Sensors",
        "weather": "Weather",
        "cpu": "CPU",
        "network": "Network",
        "memory": "Memory",
        "disks": "Disks",
        "battery": "Battery",
        "power": "Battery",
        "time": "Time",
        "clock": "Time"
    ]

    public init(
        plistURL: URL? = nil,
        journalURL: URL? = nil,
        safePreviewMode: Bool = false
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.plistURL = plistURL ?? home.appendingPathComponent("Library/Preferences/com.bjango.istatmenus.menubar.7.plist")
        self.journalURL = journalURL ?? home.appendingPathComponent("Library/Application Support/Nexus Menu Bar/istat-journal.json")
        self.safePreviewMode = safePreviewMode
        loadJournal()
    }

    /// True if `record` is an iStat Menus 7 module whose visibility can be controlled independently.
    public static func moduleKey(for record: MenuBarItemRecord) -> String? {
        guard record.bundleIdentifier == bundleIdentifier else { return nil }
        let raw = (record.autosaveName ?? record.id).lowercased()
        let cleaned = raw
            .replacingOccurrences(of: "status:com.bjango.istatmenus.status::", with: "")
            .replacingOccurrences(of: "com.bjango.istatmenus.", with: "")
            .replacingOccurrences(of: "istatmenus.", with: "")
        if let direct = suffixToModuleKey[cleaned] {
            return direct
        }
        for (suffix, key) in suffixToModuleKey where cleaned.contains(suffix) {
            return key
        }
        return nil
    }

    public static func supports(_ record: MenuBarItemRecord) -> Bool {
        moduleKey(for: record) != nil
    }

    public var isInstalledAndReadable: Bool {
        FileManager.default.isReadableFile(atPath: plistURL.path)
    }

    /// Reads current `Enabled` flag (true = shown in iStat Menus) for every module in the active profile.
    public func readEnabledModules() -> [String: Bool] {
        guard let data = try? Data(contentsOf: plistURL),
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let profiles = root["Profiles"] as? [String: Any],
              let settingsMap = profiles["Settings"] as? [String: Any] else {
            return [:]
        }
        let activeID = (profiles["Available"] as? [String: Any])?["identifier"] as? String ?? "default"
        guard let profileSettings = settingsMap[activeID] as? [String: Any] else { return [:] }

        var result: [String: Bool] = [:]
        for (modName, rawValue) in profileSettings {
            if let modDict = rawValue as? [String: Any],
               let menubar = modDict["Menubar"] as? [String: Any],
               let enabledNum = menubar["Enabled"] as? NSNumber {
                result[modName] = enabledNum.intValue != 0
            }
        }
        return result
    }

    /// True if the module is either currently enabled in iStat Menus OR was enabled before Nexus hid it.
    public func isModuleActiveOrManaged(_ record: MenuBarItemRecord, enabledSnapshot: [String: Bool]? = nil) -> Bool {
        guard let key = Self.moduleKey(for: record) else { return false }
        if let original = journal[key], original != 0 {
            return true
        }
        let map = enabledSnapshot ?? readEnabledModules()
        return map[key] == true
    }

    /// Applies desired per-module visibility for managed/active iStat Menus modules.
    /// Modules originally disabled (`Enabled == 0`) by the user inside iStat Menus are left untouched
    /// unless explicitly requested visible by moving them to Shown.
    @discardableResult
    public func applyModuleVisibility(_ desiredVisibleByModule: [String: Bool]) -> Bool {
        guard !safePreviewMode, !desiredVisibleByModule.isEmpty else { return false }
        guard let data = try? Data(contentsOf: plistURL),
              var root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              var profiles = root["Profiles"] as? [String: Any],
              var settingsMap = profiles["Settings"] as? [String: Any] else {
            return false
        }
        let activeID = (profiles["Available"] as? [String: Any])?["identifier"] as? String ?? "default"
        guard var profileSettings = settingsMap[activeID] as? [String: Any] else { return false }

        var didMutate = false
        for (moduleKey, shouldShow) in desiredVisibleByModule {
            var modDict = profileSettings[moduleKey] as? [String: Any] ?? [:]
            var menubar = modDict["Menubar"] as? [String: Any] ?? [:]
            let currentVal = (menubar["Enabled"] as? NSNumber)?.intValue ?? 0
            let targetVal = shouldShow ? 1 : 0

            // Skip modules that the user already turned off inside iStat Menus itself when target is also 0.
            if currentVal == 0 && targetVal == 0 && journal[moduleKey] == nil {
                continue
            }
            if currentVal == targetVal {
                continue
            }

            if journal[moduleKey] == nil {
                journal[moduleKey] = currentVal
            }
            menubar["Enabled"] = targetVal
            modDict["Menubar"] = menubar
            profileSettings[moduleKey] = modDict
            didMutate = true
        }

        guard didMutate else { return true }
        saveJournal()

        settingsMap[activeID] = profileSettings
        profiles["Settings"] = settingsMap
        root["Profiles"] = profiles
        return writeAndNotify(root: root)
    }

    /// Restores every module modified by Nexus back to its original pre-Nexus Enabled state (fail-open).
    @discardableResult
    public func restoreJournaledModules() -> Bool {
        guard !safePreviewMode, !journal.isEmpty else { return false }
        guard let data = try? Data(contentsOf: plistURL),
              var root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              var profiles = root["Profiles"] as? [String: Any],
              var settingsMap = profiles["Settings"] as? [String: Any] else {
            return false
        }
        let activeID = (profiles["Available"] as? [String: Any])?["identifier"] as? String ?? "default"
        guard var profileSettings = settingsMap[activeID] as? [String: Any] else { return false }

        var didMutate = false
        for (moduleKey, origVal) in journal {
            var modDict = profileSettings[moduleKey] as? [String: Any] ?? [:]
            var menubar = modDict["Menubar"] as? [String: Any] ?? [:]
            let currentVal = (menubar["Enabled"] as? NSNumber)?.intValue ?? 0
            if currentVal != origVal {
                menubar["Enabled"] = origVal
                modDict["Menubar"] = menubar
                profileSettings[moduleKey] = modDict
                didMutate = true
            }
        }

        journal.removeAll()
        try? FileManager.default.removeItem(at: journalURL)

        guard didMutate else { return true }
        settingsMap[activeID] = profileSettings
        profiles["Settings"] = settingsMap
        root["Profiles"] = profiles
        return writeAndNotify(root: root)
    }

    // MARK: - Private Helpers

    private func writeAndNotify(root: [String: Any]) -> Bool {
        do {
            let binaryData = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
            let tmp = plistURL.appendingPathExtension("nexus-tmp-\(UUID().uuidString)")
            try binaryData.write(to: tmp, options: .atomic)
            defer { try? FileManager.default.removeItem(at: tmp) }

            // Import through `defaults import` so cfprefsd updates its live in-memory cache atomically.
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            process.arguments = ["import", Self.preferencesDomain, tmp.path]
            try process.run()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let fm = FileManager.default
                if fm.fileExists(atPath: plistURL.path) {
                    _ = try fm.replaceItemAt(plistURL, withItemAt: tmp)
                } else {
                    try fm.moveItem(at: tmp, to: plistURL)
                }
            }
            CFPreferencesAppSynchronize(Self.preferencesDomain as CFString)
            postPlatformUpdateNotifications()
            return true
        } catch {
            return false
        }
    }

    private func postPlatformUpdateNotifications() {
        let nc = DistributedNotificationCenter.default()
        for name in [
            "com.bjango.istatmenus.settings.platformupdate",
            "com.bjango.istatmenus.settings.globalplatformupdate",
            "com.bjango.istatmenus.menubar.platformupdate",
            "com.bjango.istatmenus.menubar.globalplatformupdate"
        ] {
            nc.postNotificationName(
                Notification.Name(name),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    private func loadJournal() {
        guard let data = try? Data(contentsOf: journalURL),
              let decoded = try? JSONDecoder().decode([String: Int].self, from: data) else {
            return
        }
        journal = decoded
    }

    private func saveJournal() {
        do {
            try FileManager.default.createDirectory(
                at: journalURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(journal)
            let tmp = journalURL.appendingPathExtension("tmp-\(UUID().uuidString)")
            try data.write(to: tmp, options: .atomic)
            if FileManager.default.fileExists(atPath: journalURL.path) {
                _ = try FileManager.default.replaceItemAt(journalURL, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: journalURL)
            }
        } catch {
            // Non-fatal
        }
    }
}
