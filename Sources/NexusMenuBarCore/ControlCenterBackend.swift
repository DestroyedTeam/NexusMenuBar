import AppKit
import Foundation

public struct ControlCenterSnapshot: Sendable, Hashable {
    public var blockedBundleIDs: Set<String>
    public var adhocBinaryToBundleMap: [String: String]
    public var hasWriteAccess: Bool
    public init(blockedBundleIDs: Set<String> = [], adhocBinaryToBundleMap: [String: String] = [:], hasWriteAccess: Bool = false) {
        self.blockedBundleIDs = blockedBundleIDs; self.adhocBinaryToBundleMap = adhocBinaryToBundleMap; self.hasWriteAccess = hasWriteAccess
    }
}

public final class ControlCenterBackend {
    public let plistURL: URL
    public let journalURL: URL
    public private(set) var snapshot = ControlCenterSnapshot()

    public init(plistURL: URL? = nil, journalURL: URL? = nil) {
        self.plistURL = plistURL ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")
        self.journalURL = journalURL ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Nexus Menu Bar/controlcenter-journal.json")
        refresh()
    }

    public func refresh() {
        let canWrite = FileManager.default.isWritableFile(atPath: plistURL.path) || FileManager.default.isWritableFile(atPath: plistURL.deletingLastPathComponent().path)
        var blocked = Set<String>(); var aliases = [String: String]()
        if let data = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let encoded = plist["trackedApplications"] {
            let value: Any = (encoded as? Data).flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) } ?? encoded
            decodeTrackedApplications(value, blocked: &blocked, aliases: &aliases)
        }
        snapshot = ControlCenterSnapshot(blockedBundleIDs: blocked, adhocBinaryToBundleMap: aliases, hasWriteAccess: canWrite)
    }

    private func decodeTrackedApplications(_ value: Any, blocked: inout Set<String>, aliases: inout [String: String]) {
        guard let array = value as? [Any] else { return }
        var index = 0
        while index + 1 < array.count {
            guard let keyDict = array[index] as? [String: Any], let bundleDict = keyDict["bundle"] as? [String: Any],
                  let bundle = (bundleDict["_0"] as? String) ?? (bundleDict["value"] as? String),
                  let detail = array[index + 1] as? [String: Any] else { index += 2; continue }
            if let allowed = detail["isAllowed"] as? Bool, !allowed { blocked.insert(bundle) }
            if let binary = detail["adhocBinary"] as? String, !binary.isEmpty { aliases[binary] = bundle }
            if let binary = detail["binary"] as? String, !binary.isEmpty { aliases[binary] = bundle }
            index += 2
        }
    }

    public var blockedBundleIDs: Set<String> { snapshot.blockedBundleIDs }
    public var adhocBinaryToBundleMap: [String: String] { snapshot.adhocBinaryToBundleMap }
    public var hasWriteAccess: Bool { snapshot.hasWriteAccess }

    @discardableResult
    public func setAllowed(_ allowed: Bool, for bundleID: String) -> Bool {
        guard hasWriteAccess, let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else { return false }
        do {
            try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let entry = JournalEntry(bundleID: bundleID, originalPlist: data.base64EncodedString())
            let journalData = try JSONEncoder().encode([entry])
            try journalData.write(to: journalURL, options: .atomic)
            guard var root = plist as? [String: Any], let trackedData = root["trackedApplications"] as? Data,
                  let tracked = try PropertyListSerialization.propertyList(from: trackedData, options: [], format: nil) as? [Any] else { return false }
            var changed = false; var copy = tracked
            var i = 0
            while i + 1 < copy.count {
                if let key = copy[i] as? [String: Any], let b = key["bundle"] as? [String: Any], ((b["_0"] as? String) == bundleID),
                   var detail = copy[i + 1] as? [String: Any] { detail["isAllowed"] = allowed; copy[i + 1] = detail; changed = true }
                i += 2
            }
            guard changed else { return false }
            root["trackedApplications"] = try PropertyListSerialization.data(fromPropertyList: copy, format: .binary, options: 0)
            let newData = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
            try newData.write(to: plistURL, options: .atomic); refresh(); return true
        } catch { return false }
    }

    public func restoreJournaledEntries() {
        guard let data = try? Data(contentsOf: journalURL), let entries = try? JSONDecoder().decode([JournalEntry].self, from: data) else { return }
        for entry in entries { if let original = Data(base64Encoded: entry.originalPlist) { try? original.write(to: plistURL, options: .atomic) } }
        try? FileManager.default.removeItem(at: journalURL); refresh()
    }
}

private struct JournalEntry: Codable { let bundleID: String; let originalPlist: String }
