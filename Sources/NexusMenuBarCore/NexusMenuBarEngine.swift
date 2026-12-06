import AppKit
import ApplicationServices
import Foundation
import Observation
import ServiceManagement

public enum NexusIPC {
    public static let reloadNotification = Notification.Name("dev.nexus.menubar.reloadFromDisk")
    public static let commandNotification = Notification.Name("dev.nexus.menubar.command")
}

@MainActor
@Observable
public final class NexusMenuBarEngine {
    public private(set) var items: [MenuBarItemViewModel] = []
    public var settings: NexusSettings
    public private(set) var health = EnvironmentHealthReport()
    public private(set) var isRevealingHidden = false
    public private(set) var isRevealingAlwaysHidden = false
    public private(set) var ephemeralRevealedItemIDs: [String: Date] = [:]
    /// True when an activated hidden item runs outside `/Applications/` (e.g. `~/Applications/DualSense Touch Mouse.app`)
    /// where macOS 27 `MBAssessmentModeAssertion` ignores per-bundle allowlisting and requires temporarily releasing the assertion.
    /// NEVER blanks out the user's Shown icons.
    public private(set) var ephemeralNeedsTemporaryRelease: Bool = false
    public private(set) var lastStatusMessage: String?
    public private(set) var lastErrorMessage: String?
    public private(set) var isSafePreviewMode: Bool

    private let store: MenuBarLayoutStore
    private let hasCustomStoreURL: Bool
    private let scanner = MenuBarScanner()
    private let controlCenter: ControlCenterBackend
    private let positionEditor: MenuBarPositionEditor
    private let assessment = AssessmentModeBackend()
    private let spacingController: MenuBarSpacingController
    private let istatController: IStatMenusPerModuleController
    private let spacerManager = MenuBarSpacerManager()
    private let snapshotCapturer = MenuBarSnapshotCapturer()
    private var appPathCache: [String: String?] = [:]
    private var liveAXItemCount = 0
    private var autoHideTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var workspaceDebounceTask: Task<Void, Never>?
    private var ephemeralExpiryTask: Task<Void, Never>?
    private var ephemeralActivateTask: Task<Void, Never>?
    private var lastAutomaticSnapshotCaptureAt: Date?
    private var workspaceObservers = [NSObjectProtocol]()
    private var ipcObservers = [NSObjectProtocol]()

    public var shownItems: [MenuBarItemViewModel] {
        items.filter { $0.record.section == .shown }.sorted { $0.record.orderIndex < $1.record.orderIndex }
    }
    public var activeShownItems: [MenuBarItemViewModel] {
        shownItems.filter { $0.isRunning || $0.record.isSpacer }
    }
    public var hiddenItems: [MenuBarItemViewModel] {
        items.filter { $0.record.section == .hidden }.sorted { $0.record.orderIndex < $1.record.orderIndex }
    }
    public var alwaysHiddenItems: [MenuBarItemViewModel] {
        items.filter { $0.record.section == .alwaysHidden }.sorted { $0.record.orderIndex < $1.record.orderIndex }
    }

    public init(safePreviewMode: Bool = false, storeURL: URL? = nil) {
        self.isSafePreviewMode = safePreviewMode
        self.hasCustomStoreURL = (storeURL != nil)
        self.store = MenuBarLayoutStore(storeURL: storeURL)
        self.settings = NexusSettings()
        self.controlCenter = ControlCenterBackend()
        self.positionEditor = MenuBarPositionEditor()
        self.spacingController = MenuBarSpacingController(safePreviewMode: safePreviewMode)
        self.istatController = IStatMenusPerModuleController(safePreviewMode: safePreviewMode)
    }

    public func start() {
        if let document = store.load() {
            settings = document.settings
            let cleaned = document.items.map { rec -> MenuBarItemRecord in
                var copy = rec
                if !copy.isSpacer && (copy.displayName.isEmpty || copy.displayName.lowercased().hasPrefix("item-") || copy.displayName == "FSMenuApp" || copy.displayName.contains("· Item-")) {
                    copy.displayName = CanonicalIdentity.friendlyDisplayName(for: copy)
                }
                return copy
            }
            items = cleaned.map { makeViewModel($0, allRecords: cleaned) }
        }
        syncSpacers()
        refreshNow()
        if !isSafePreviewMode {
            try? positionEditor.ensureTriggerPinnedFarRight()
        }
        assessment.start(safePreviewMode: isSafePreviewMode)
        applyBackendPolicy()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(
                wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.scheduleWorkspaceRefresh() }
                }
            )
        }

        let distributed = DistributedNotificationCenter.default()
        ipcObservers.append(
            distributed.addObserver(forName: NexusIPC.reloadNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reloadFromDiskAndReapply() }
            }
        )
        ipcObservers.append(
            distributed.addObserver(forName: NexusIPC.commandNotification, object: nil, queue: .main) { [weak self] note in
                guard let command = note.userInfo?["command"] as? String else { return }
                let itemID = note.userInfo?["itemID"] as? String
                Task { @MainActor in self?.handleIPCCommand(command, itemID: itemID) }
            }
        )
    }

    public func stop() {
        autoHideTask?.cancel()
        autoHideTask = nil
        ephemeralExpiryTask?.cancel()
        ephemeralExpiryTask = nil
        ephemeralActivateTask?.cancel()
        ephemeralActivateTask = nil
        ephemeralRevealedItemIDs.removeAll()
        ephemeralNeedsTemporaryRelease = false
        refreshTask?.cancel()
        refreshTask = nil
        workspaceDebounceTask?.cancel()
        workspaceDebounceTask = nil
        assessment.stop()
        spacerManager.tearDown()
        if !isSafePreviewMode {
            istatController.restoreJournaledModules()
            if settings.engineMode == .nativeControlCenter {
                controlCenter.restoreJournaledEntries()
            }
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { wsCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        let distributed = DistributedNotificationCenter.default()
        for observer in ipcObservers { distributed.removeObserver(observer) }
        ipcObservers.removeAll()
        saveSettings()
    }

    public func refreshNow() {
        controlCenter.refresh()
        let positions = positionEditor.readPositions()
        let live = scanner.scan(
            knownPositions: positions,
            adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap
        )
        applyRefresh(live: live, positions: positions)
        scheduleAutomaticSnapshotCapture()
    }

    /// Coalesces launch/terminate bursts and performs the expensive AX traversal off the main actor.
    public func refreshAsync() {
        controlCenter.refresh()
        let positions = positionEditor.readPositions()
        let aliases = controlCenter.adhocBinaryToBundleMap
        let scanner = self.scanner
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            let live = await Task.detached(priority: .utility) {
                scanner.scan(knownPositions: positions, adhocBinaryToBundle: aliases)
            }.value
            guard !Task.isCancelled else { return }
            self?.applyRefresh(live: live, positions: positions)
        }
    }

    private func scheduleWorkspaceRefresh() {
        workspaceDebounceTask?.cancel()
        workspaceDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.refreshAsync()
        }
    }

    private func applyRefresh(live: [LiveMenuBarItem], positions: [String: Double]) {
        var byID = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })
        var records = items.map(\.record)

        // On first launch with empty store, seed from live items AND MenuBar.plist
        // so apps currently concealed by Bartender or running without AX labels still appear.
        if records.isEmpty {
            for observation in live {
                records.append(liveRecord(observation, preferredPosition: positions[observation.id]))
            }
            let existingIDs = Set(records.map(\.id))
            let resolvedPlist = CanonicalIdentity.resolveAdhocBinaryAliases(
                Array(positions.keys),
                adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap
            )
            for key in resolvedPlist.canonical where !existingIDs.contains(key) {
                let parsed = CanonicalIdentity.parseKey(key, adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap)
                if let b = parsed.bundleID, (b == "com.surteesstudios.Bartender" || b == "dev.nexus.menubar") {
                    continue
                }
                let rec = CanonicalIdentity.record(
                    forKey: key,
                    preferredPosition: positions[key],
                    section: .shown,
                    adhocBinaryToBundle: controlCenter.adhocBinaryToBundleMap
                )
                let isLiveProcess = rec.systemModule != nil
                    || (rec.bundleIdentifier.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false)
                if isLiveProcess {
                    records.append(rec)
                }
            }
            reindexAllSections(&records)
        } else {
            for observation in live {
                if let i = records.firstIndex(where: { $0.id == observation.id || $0.aliasKeys.contains(observation.id) }) {
                    records[i].lastSeenAt = Date()
                    if let pos = positions[observation.id] { records[i].lastKnownPreferredPosition = pos }
                    if records[i].displayName.isEmpty {
                        records[i].displayName = observation.displayName
                    }
                } else {
                    var rec = liveRecord(observation, preferredPosition: positions[observation.id])
                    rec.section = settings.newItemsDefaultSection
                    rec.orderIndex = records.filter { $0.section == rec.section }.count
                    records.append(rec)
                }
            }
        }

        items = records.map { record in
            let liveItem = byID.removeValue(forKey: record.id)
            return makeViewModel(record, live: liveItem, allRecords: records)
        }

        assessment.updateCachedClockFrame(live.first(where: { $0.systemModule == .clock })?.frame)
        liveAXItemCount = live.count
        updateHealthSnapshot()
        saveSettings()
    }

    public func toggleRevealHidden() {
        if isRevealingHidden || isRevealingAlwaysHidden {
            collapseRevealedItems()
            return
        }
        isRevealingHidden = true
        applyBackendPolicy()
        scheduleAutoHideIfNeeded()
    }

    public func toggleRevealAlwaysHidden() {
        if isRevealingAlwaysHidden {
            collapseRevealedItems()
            return
        }
        isRevealingAlwaysHidden = true
        isRevealingHidden = true
        assessment.temporarilyRevealAll()
        applyBackendPolicy()
        scheduleAutoHideIfNeeded()
    }

    public func collapseRevealedItems() {
        isRevealingHidden = false
        isRevealingAlwaysHidden = false
        autoHideTask?.cancel()
        autoHideTask = nil
        applyBackendPolicy()
    }

    public func setSection(_ section: MenuBarSection, for itemID: String) {
        let targetCount = items.filter { $0.record.section == section }.count
        moveItem(itemID: itemID, toSection: section, atIndex: targetCount)
    }

    public func moveItem(itemID: String, toSection: MenuBarSection, atIndex: Int) {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return }
        if items[index].isForceVisibleSystemItem && toSection != .shown {
            lastErrorMessage = "\(items[index].record.displayName) is pinned visible by macOS 27 and cannot be hidden."
            return
        }
        lastErrorMessage = nil
        let oldSection = items[index].record.section
        let bundle = items[index].record.bundleIdentifier

        var records = items.map(\.record)
        let movingRecord = records.remove(at: index)
        var updatedMoving = movingRecord
        updatedMoving.section = toSection

        var sectionRecords = records.filter { $0.section == toSection }.sorted { $0.orderIndex < $1.orderIndex }
        let clampedIndex = max(0, min(atIndex, sectionRecords.count))
        sectionRecords.insert(updatedMoving, at: clampedIndex)
        for i in sectionRecords.indices { sectionRecords[i].orderIndex = i }

        var otherRecords = records.filter { $0.section != toSection }
        let isIndependentIStat = IStatMenusPerModuleController.supports(updatedMoving) && istatController.isInstalledAndReadable
        if settings.engineMode == .standardAssessment,
           oldSection != toSection,
           !isIndependentIStat,
           let bundle,
           (sectionRecords + otherRecords).filter({ $0.bundleIdentifier == bundle }).count > 1 {
            for i in otherRecords.indices where otherRecords[i].bundleIdentifier == bundle {
                otherRecords[i].section = toSection
            }
            lastStatusMessage = "macOS 27 hides all icons of \(updatedMoving.displayName.components(separatedBy: " · ").first ?? bundle) together in Standard Mode; per-icon order remains independent."
        } else if oldSection != toSection {
            if isIndependentIStat {
                lastStatusMessage = "Moved \(updatedMoving.displayName) to \(toSection.displayTitle) (per-module control)."
            } else {
                lastStatusMessage = "Moved \(updatedMoving.displayName) to \(toSection.displayTitle)."
            }
        } else {
            lastStatusMessage = "Updated order for \(updatedMoving.displayName)."
        }

        var merged = sectionRecords + otherRecords
        reindexAllSections(&merged)
        items = merged.map { record in
            let previous = items.first(where: { $0.id == record.id })
            return makeViewModel(
                record,
                live: previous.flatMap { vm in
                    vm.isCurrentlyVisibleInMenuBar
                        ? LiveMenuBarItem(
                            id: vm.id,
                            bundleIdentifier: vm.record.bundleIdentifier,
                            autosaveName: vm.record.autosaveName,
                            axIdentifier: vm.record.axIdentifier,
                            systemModule: vm.record.systemModule,
                            displayName: vm.record.displayName,
                            frame: vm.liveFrame,
                            pid: vm.pid
                        )
                        : nil
                },
                allRecords: merged
            )
        }

        saveSettings()
        syncSpacers()
        applyPositionsAndBackend()
    }

    public func addSpacer(style: SpacerVisualStyle, width: Double, in section: MenuBarSection, atIndex: Int?) {
        let shortID = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12))
        let autosave = "NexusSpacer-\(shortID)"
        let id = CanonicalIdentity.canonicalKey(bundleIdentifier: "dev.nexus.menubar", autosaveName: autosave)
        let clampedWidth = min(64, max(8, width.isFinite ? width : 18))
        var record = MenuBarItemRecord(
            id: id,
            bundleIdentifier: "dev.nexus.menubar",
            autosaveName: autosave,
            displayName: style == .divider ? "Divider" : style == .dot ? "Dot Spacer" : "Blank Spacer",
            section: section,
            isSpacer: true,
            spacerWidth: clampedWidth,
            spacerStyle: style
        )
        var records = items.map(\.record)
        let sectionCount = records.filter { $0.section == section }.count
        record.orderIndex = max(0, min(atIndex ?? sectionCount, sectionCount))
        records.append(record)
        reindexAllSections(&records)
        items = records.map { makeViewModel($0, allRecords: records) }
        syncSpacers()
        saveSettings()
        applyPositionsAndBackend()
    }

    public func updateSpacer(itemID: String, style: SpacerVisualStyle, width: Double) {
        guard let index = items.firstIndex(where: { $0.id == itemID && $0.record.isSpacer }) else { return }
        var record = items[index].record
        record.spacerStyle = style
        record.spacerWidth = min(64, max(8, width.isFinite ? width : 18))
        record.displayName = style == .divider ? "Divider" : style == .dot ? "Dot Spacer" : "Blank Spacer"
        items[index] = makeViewModel(record, allRecords: items.map(\.record))
        syncSpacers()
        saveSettings()
        applyPositionsAndBackend()
    }

    public func removeSpacer(itemID: String) {
        guard items.contains(where: { $0.id == itemID && $0.record.isSpacer }) else { return }
        items.removeAll { $0.id == itemID && $0.record.isSpacer }
        var records = items.map(\.record)
        reindexAllSections(&records)
        items = records.map { makeViewModel($0, allRecords: records) }
        syncSpacers()
        saveSettings()
        applyPositionsAndBackend()
    }

    public func captureLiveSnapshots() {
        guard CGPreflightScreenCaptureAccess() else {
            updateHealthSnapshot()
            return
        }
        let inputs = liveSnapshotInputs()
        Task { [weak self, snapshotCapturer] in
            let captured = await snapshotCapturer.captureLiveItems(inputs)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.applyCapturedSnapshots(captured) }
        }
    }

    public func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
        updateHealthSnapshot()
    }

    public func applyOrderToLiveMenuBar(refreshAgent: Bool) {
        guard !isSafePreviewMode else { return }
        do {
            try positionEditor.save(
                orderedShownIDs: shownItems.map(\.id),
                orderedHiddenIDs: hiddenItems.map(\.id),
                orderedAlwaysHiddenIDs: alwaysHiddenItems.map(\.id)
            )
            if refreshAgent {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
                process.arguments = ["MenuBarAgent"]
                try? process.run()
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(800))
                    guard !Task.isCancelled else { return }
                    await MainActor.run { self?.applyBackendPolicy() }
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func removeOfflineItem(itemID: String) {
        items.removeAll { $0.id == itemID && !$0.isRunning }
        var records = items.map(\.record)
        reindexAllSections(&records)
        items = records.map { makeViewModel($0, allRecords: records) }
        saveSettings()
    }

    public func activateItem(itemID: String, rightClick: Bool = false) {
        guard let item = items.first(where: { $0.id == itemID }) else { return }

        // If the app is currently offline/stopped, launch it cleanly.
        if !item.isRunning, item.record.systemModule == nil, !item.record.isSpacer {
            let appURL: URL? = item.record.appBundlePath.map(URL.init(fileURLWithPath:))
                ?? item.record.bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            if let appURL {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                lastStatusMessage = settings.language.resolvesToChinese
                    ? "正在启动 \(item.record.displayName)…"
                    : "Launching \(item.record.displayName)…"
                return
            }
        }

        let duration = max(10.0, min(300.0, settings.ephemeralRevealDurationSeconds))
        let isAlreadyShown = (item.record.section == .shown)

        if !isAlreadyShown {
            // Temporarily promote ONLY this single item into the real top menu bar for `ephemeralRevealDurationSeconds`
            // WITHOUT mutating its persisted Hidden / Always Hidden section in layout.json.
            let expiry = Date().addingTimeInterval(duration)
            ephemeralRevealedItemIDs[item.id] = expiry
            // Apps installed outside `/Applications/` (e.g. `~/Applications/DualSense Touch Mouse.app`) cannot be
            // individually allowlisted by macOS 27's MBAssessmentModeAssertion; release the assertion temporarily
            // (never blanking the user's Shown bar) so they appear reliably and stay clickable.
            ephemeralNeedsTemporaryRelease = item.runsOutsideApplications
            applyBackendPolicy()
            scheduleNextEphemeralExpiryCheck()
        }

        let secs = Int(round(duration))
        let originTitle = settings.language.resolvesToChinese ? item.record.section.chineseTitle : item.record.section.displayTitle
        lastStatusMessage = isAlreadyShown
            ? (settings.language.resolvesToChinese
                ? "正在顶栏打开 \(item.record.displayName) 菜单…"
                : "Opening \(item.record.displayName) menu in the menu bar…")
            : (settings.language.resolvesToChinese
                ? "已将 \(item.record.displayName) 移至顶栏并打开菜单（\(secs) 秒后自动收回至\(originTitle)）"
                : "Showing \(item.record.displayName) in menu bar & opening menu (auto-returns to \(originTitle) in \(secs)s).")

        guard !isSafePreviewMode else { return }

        // Poll MenuBarAgent AX until the promoted icon is live, then warp cursor + click
        // to open its real native dropdown menu / popover directly in the top bar.
        ephemeralActivateTask?.cancel()
        let targetRecord = item.record
        let targetRunsOutsideApps = item.runsOutsideApplications
        ephemeralActivateTask = Task { [weak self] in
            guard let self else { return }
            let positions = self.positionEditor.readPositions()
            let aliases = self.controlCenter.adhocBinaryToBundleMap

            // Phase 1: Locate the icon cleanly alongside existing Shown items (up to ~330ms).
            var foundFrame = await self.pollForLiveMenuBarFrame(
                record: targetRecord,
                knownPositions: positions,
                aliases: aliases,
                attempts: 6,
                intervalMs: 55
            )

            // Phase 2: If MBAssessmentModeAssertion refused to surface this bundle individually
            // (e.g. ad-hoc / helper app outside /Applications), fail-open temporarily instead of hiding Shown icons!
            if foundFrame == nil && !isAlreadyShown && !targetRunsOutsideApps && !Task.isCancelled {
                await MainActor.run {
                    self.ephemeralNeedsTemporaryRelease = true
                    self.applyBackendPolicy()
                }
                foundFrame = await self.pollForLiveMenuBarFrame(
                    record: targetRecord,
                    knownPositions: positions,
                    aliases: aliases,
                    attempts: 6,
                    intervalMs: 60
                )
            }

            guard !Task.isCancelled else { return }
            if let frame = foundFrame {
                let isAutoHide = ClockClickBridge.isSystemMenuBarAutoHideEnabled()
                if isAutoHide {
                    // Immediately push pointer to the top edge above the target icon so macOS begins
                    // sliding down the auto-hidden menu bar in parallel with MenuBarAgent's fade-in.
                    let topEdgeY = max(0, frame.minY)
                    let targetX = frame.midX
                    await Task.detached(priority: .userInitiated) {
                        ClockClickBridge.wakeAutoHiddenMenuBar(atX: targetX, topY: topEdgeY)
                    }.value
                    try? await Task.sleep(for: .milliseconds(420))
                    guard !Task.isCancelled else { return }
                } else if !isAlreadyShown {
                    // Allow MenuBarAgent to finish its fade-in transition before posting the hardware click.
                    try? await Task.sleep(for: .milliseconds(240))
                    guard !Task.isCancelled else { return }
                }

                // Re-read the settled slot frame right after the menu bar finishes sliding down / fading in.
                let settledFrame = await self.pollForLiveMenuBarFrame(
                    record: targetRecord,
                    knownPositions: positions,
                    aliases: aliases,
                    attempts: 2,
                    intervalMs: 40
                ) ?? frame
                let clickCenter = CGPoint(x: settledFrame.midX, y: settledFrame.midY)
                await Task.detached(priority: .userInitiated) {
                    // When auto-hide is on, we already woke the menu bar & waited 420ms above;
                    // hover cleanly on the settled icon for 180ms more before firing the click.
                    ClockClickBridge.postStatusItemClick(
                        at: clickCenter,
                        rightClick: rightClick,
                        autoHideDelayMs: isAutoHide ? 160 : nil,
                        alreadyWokeAutoHide: isAutoHide
                    )
                }.value
            } else {
                await MainActor.run {
                    self.lastStatusMessage = self.settings.language.resolvesToChinese
                        ? "已将 \(targetRecord.displayName) 临时移至顶栏（请在顶栏点击图标）"
                        : "Showing \(targetRecord.displayName) in the top menu bar."
                }
            }
        }
    }

    private func pollForLiveMenuBarFrame(
        record: MenuBarItemRecord,
        knownPositions: [String: Double],
        aliases: [String: String],
        attempts: Int,
        intervalMs: Int
    ) async -> CGRect? {
        let scanner = self.scanner
        for attempt in 0..<attempts {
            if attempt > 0 {
                try? await Task.sleep(for: .milliseconds(intervalMs))
            }
            guard !Task.isCancelled else { return nil }
            if let directFrame = await Task.detached(priority: .userInitiated, operation: {
                scanner.findLiveSlotFrame(for: record, adhocBinaryToBundle: aliases)
            }).value {
                return directFrame
            }
            let live = await Task.detached(priority: .userInitiated) {
                scanner.scan(knownPositions: knownPositions, adhocBinaryToBundle: aliases)
            }.value
            if let match = Self.matchLiveItem(for: record, in: live), let frame = match.frame, frame.width >= 6 {
                return frame
            }
        }
        return nil
    }

    private static func matchLiveItem(for record: MenuBarItemRecord, in live: [LiveMenuBarItem]) -> LiveMenuBarItem? {
        if let exact = live.first(where: { $0.id == record.id || record.aliasKeys.contains($0.id) }) {
            return exact
        }
        if let mod = record.systemModule, let byMod = live.first(where: { $0.systemModule == mod }) {
            return byMod
        }
        if let axID = record.axIdentifier, !axID.isEmpty,
           let byAX = live.first(where: { $0.axIdentifier == axID }) {
            return byAX
        }
        if let autosave = record.autosaveName, !autosave.isEmpty, let bundle = record.bundleIdentifier,
           let byBundleAutosave = live.first(where: { $0.bundleIdentifier == bundle && $0.autosaveName == autosave }) {
            return byBundleAutosave
        }
        if let bundle = record.bundleIdentifier {
            return live.first(where: { $0.bundleIdentifier == bundle })
        }
        return nil
    }

    private static func notchSafeMinXOnPrimaryScreen() -> CGFloat {
        guard let screen = NSScreen.screens.first else { return 960 }
        // On notched MacBooks, the camera housing occupies ~210pt centered at screen.frame.midX.
        return screen.frame.minX + (screen.frame.width * 0.5) + 115
    }

    public func returnEphemeralItemsNow() {
        guard !ephemeralRevealedItemIDs.isEmpty || ephemeralNeedsTemporaryRelease else { return }
        ephemeralExpiryTask?.cancel()
        ephemeralExpiryTask = nil
        ephemeralActivateTask?.cancel()
        ephemeralActivateTask = nil
        ephemeralRevealedItemIDs.removeAll()
        ephemeralNeedsTemporaryRelease = false
        applyBackendPolicy()
        lastStatusMessage = settings.language.resolvesToChinese
            ? "已将临时展示的图标收回原分区"
            : "Returned temporarily shown items to their saved sections."
    }

    public func returnEphemeralItem(itemID: String) {
        let removed = ephemeralRevealedItemIDs.removeValue(forKey: itemID) != nil
        if ephemeralRevealedItemIDs.isEmpty {
            ephemeralNeedsTemporaryRelease = false
        }
        guard removed else { return }
        applyBackendPolicy()
        scheduleNextEphemeralExpiryCheck()
    }

    public func setLanguage(_ mode: AppLanguageMode) {
        settings.language = mode
        saveSettings()
    }

    public func setEphemeralRevealDuration(_ seconds: Double) {
        settings.ephemeralRevealDurationSeconds = max(10.0, min(300.0, round(seconds)))
        saveSettings()
    }

    private func scheduleNextEphemeralExpiryCheck() {
        ephemeralExpiryTask?.cancel()
        ephemeralExpiryTask = nil
        let now = Date()
        // Prune already-expired entries immediately
        let expiredKeys = ephemeralRevealedItemIDs.compactMap { $0.value <= now ? $0.key : nil }
        for key in expiredKeys { ephemeralRevealedItemIDs.removeValue(forKey: key) }
        guard let nextExpiry = ephemeralRevealedItemIDs.values.min() else { return }
        let waitSeconds = max(0.25, nextExpiry.timeIntervalSince(now))
        ephemeralExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(waitSeconds))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                let cutoff = Date().addingTimeInterval(0.05)
                let due = self.ephemeralRevealedItemIDs.compactMap { $0.value <= cutoff ? $0.key : nil }
                if !due.isEmpty {
                    for key in due {
                        self.ephemeralRevealedItemIDs.removeValue(forKey: key)
                    }
                    if self.ephemeralRevealedItemIDs.isEmpty {
                        self.ephemeralNeedsTemporaryRelease = false
                    }
                    self.applyBackendPolicy()
                }
                self.scheduleNextEphemeralExpiryCheck()
            }
        }
    }

    public func setHidingPaused(_ paused: Bool) {
        settings.isHidingPaused = paused
        if paused {
            assessment.setPaused(true)
            if !isSafePreviewMode {
                istatController.restoreJournaledModules()
                if settings.engineMode == .nativeControlCenter {
                    controlCenter.restoreJournaledEntries()
                }
            }
            lastStatusMessage = "Hiding paused — all macOS menu bar items are fail-open."
        } else {
            assessment.setPaused(false)
            applyBackendPolicy()
            lastStatusMessage = "Hiding resumed."
        }
        updateHealthSnapshot()
        saveSettings()
    }

    public func setEngineMode(_ mode: HidingEngineMode) {
        let previous = settings.engineMode
        settings.engineMode = mode
        if !isSafePreviewMode && previous == .nativeControlCenter && mode == .standardAssessment {
            controlCenter.restoreJournaledEntries()
        }
        if mode == .nativeControlCenter {
            assessment.setPaused(true)
        } else {
            assessment.setPaused(settings.isHidingPaused)
        }
        applyBackendPolicy()
        updateHealthSnapshot()
        saveSettings()
    }

    public func setRevealMode(_ mode: RevealPresentationMode) {
        settings.revealMode = mode
        saveSettings()
    }

    public func setAppearance(_ mode: AppAppearanceMode) {
        settings.appearance = mode
        saveSettings()
    }

    public func setTriggerIconStyle(_ style: TriggerIconStyle) {
        settings.triggerIconStyle = style
        saveSettings()
    }

    public func setFloatingBarDensity(_ density: FloatingBarDensity) {
        settings.floatingBarDensity = density
        saveSettings()
    }

    public func setCollapseOnOutsideClick(_ enabled: Bool) {
        settings.collapseOnOutsideClick = enabled
        saveSettings()
    }

    public func setPreferVisualBoard(_ prefer: Bool) {
        settings.preferVisualBoard = prefer
        saveSettings()
    }

    public func applyMenuBarSpacing(spacing: Int?, selectionPadding: Int?, restartMenuBarAgent: Bool) {
        do {
            try spacingController.apply(
                spacing: spacing,
                selectionPadding: selectionPadding,
                restartMenuBarAgent: restartMenuBarAgent
            )
            settings.itemSpacing = spacing.map(MenuBarSpacingController.clamp)
            settings.selectionPadding = selectionPadding.map(MenuBarSpacingController.clamp)
            lastErrorMessage = nil
            saveSettings()
            updateHealthSnapshot()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func resetMenuBarSpacing(restartMenuBarAgent: Bool) {
        do {
            try spacingController.reset(restartMenuBarAgent: restartMenuBarAgent)
            settings.itemSpacing = nil
            settings.selectionPadding = nil
            lastErrorMessage = nil
            saveSettings()
            updateHealthSnapshot()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openAccessibilityOverrideSettings() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openMacOSMenuBarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension*menubar") {
            NSWorkspace.shared.open(url)
        }
    }

    public func reorderSection(_ section: MenuBarSection, orderedIDs: [String]) {
        var records = items.map(\.record)
        let requested = orderedIDs.compactMap { id in records.first(where: { $0.id == id && $0.section == section }) }
        let requestedIDs = Set(requested.map(\.id))
        let remainder = records
            .filter { $0.section == section && !requestedIDs.contains($0.id) }
            .sorted { $0.orderIndex < $1.orderIndex }
        let ordered = requested + remainder
        for (index, record) in ordered.enumerated() {
            if let position = records.firstIndex(where: { $0.id == record.id }) {
                records[position].orderIndex = index
            }
        }
        reindexAllSections(&records)
        items = records.map { makeViewModel($0, allRecords: records) }
        saveSettings()
        syncSpacers()
        applyPositionsAndBackend()
    }

    public func reloadFromDiskAndReapply() {
        if let document = store.load() {
            settings = document.settings
            let cleaned = document.items.map { rec -> MenuBarItemRecord in
                var copy = rec
                if !copy.isSpacer && (copy.displayName.isEmpty || copy.displayName.lowercased().hasPrefix("item-") || copy.displayName == "FSMenuApp" || copy.displayName.contains("· Item-")) {
                    copy.displayName = CanonicalIdentity.friendlyDisplayName(for: copy)
                }
                return copy
            }
            items = cleaned.map { makeViewModel($0, allRecords: cleaned) }
        }
        syncSpacers()
        refreshNow()
        applyBackendPolicy()
    }

    /// Fast non-AX reload for headless MCP CLI startup (sub-10ms, zero Mach IPC stall).
    public func reloadFromDiskOnly() {
        controlCenter.refresh()
        if let document = store.load() {
            settings = document.settings
            let cleaned = document.items.map { rec -> MenuBarItemRecord in
                var copy = rec
                if !copy.isSpacer && (copy.displayName.isEmpty || copy.displayName.lowercased().hasPrefix("item-") || copy.displayName == "FSMenuApp" || copy.displayName.contains("· Item-")) {
                    copy.displayName = CanonicalIdentity.friendlyDisplayName(for: copy)
                }
                return copy
            }
            items = cleaned.map { makeViewModel($0, allRecords: cleaned) }
        }
        updateHealthSnapshot()
    }

    public func pauseAutoHideTimer() {
        autoHideTask?.cancel()
        autoHideTask = nil
    }

    public func resumeAutoHideTimer() {
        scheduleAutoHideIfNeeded()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        if enabled {
            try? SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
        saveSettings()
    }

    public func saveSettings() {
        // In safePreviewMode against the real user store, stay strictly read-only.
        guard !isSafePreviewMode || hasCustomStoreURL else { return }
        try? store.save(PersistedLayoutDocument(settings: settings, items: items.map(\.record)))
    }

    public func requestAccessibilityPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        updateHealthSnapshot()
    }

    public func requestMenuBarPlistAccess() {
        let granted = positionEditor.promptForSecurityScopedBookmark()
        if granted {
            lastStatusMessage = "Granted access to com.apple.MenuBar.plist."
        }
        updateHealthSnapshot()
    }

    public func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    public func unblockInControlCenter(bundleID: String) {
        if controlCenter.setAllowed(true, for: bundleID) {
            lastStatusMessage = "Unblocked \(bundleID) in macOS Control Center."
            lastErrorMessage = nil
        } else {
            lastErrorMessage = "Grant Full Disk Access to unblock \(bundleID) automatically, or enable it in System Settings -> Menu Bar."
        }
        refreshNow()
    }

    public func previewBartenderImport() -> BartenderImportPreview {
        controlCenter.refresh()
        return BartenderImporter(controlCenterBackend: controlCenter).preview()
    }

    public func applyBartenderImport(preview: BartenderImportPreview) {
        var imported = preview.shownItems + preview.hiddenItems + preview.alwaysHiddenItems
        reindexAllSections(&imported)
        items = imported.map { makeViewModel($0, allRecords: imported) }
        lastStatusMessage = "Imported \(preview.shownItems.count) Shown, \(preview.hiddenItems.count) Hidden, and \(preview.alwaysHiddenItems.count) Always Hidden items from Bartender 7."
        saveSettings()
        applyPositionsAndBackend()
        updateHealthSnapshot()
    }

    public func exportLayoutJSON() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(PersistedLayoutDocument(settings: settings, items: items.map(\.record)))
    }

    public func importLayoutJSON(_ data: Data) throws {
        let document = try JSONDecoder().decode(PersistedLayoutDocument.self, from: data)
        settings = document.settings
        items = document.items.map { makeViewModel($0, allRecords: document.items) }
        lastStatusMessage = "Imported \(document.items.count) items from JSON backup."
        saveSettings()
        applyPositionsAndBackend()
        updateHealthSnapshot()
    }

    public func quitBartenderIfRunning() {
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == "com.surteesstudios.Bartender" {
            app.terminate()
        }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            await MainActor.run {
                self?.updateHealthSnapshot()
                self?.lastStatusMessage = "Requested Bartender 7 to quit."
            }
        }
    }

    // MARK: - Private Helpers

    private func liveRecord(_ live: LiveMenuBarItem, preferredPosition: Double? = nil) -> MenuBarItemRecord {
        var r = MenuBarItemRecord(
            id: live.id,
            bundleIdentifier: live.bundleIdentifier,
            autosaveName: live.autosaveName,
            axIdentifier: live.axIdentifier,
            systemModule: live.systemModule,
            displayName: live.displayName,
            lastKnownPreferredPosition: preferredPosition
        )
        r.displayName = CanonicalIdentity.friendlyDisplayName(for: r)
        return r
    }

    private func makeViewModel(
        _ record: MenuBarItemRecord,
        live: LiveMenuBarItem? = nil,
        allRecords: [MenuBarItemRecord]? = nil
    ) -> MenuBarItemViewModel {
        let source = allRecords ?? items.map(\.record)
        let isIndependentIStat = IStatMenusPerModuleController.supports(record) && istatController.isInstalledAndReadable
        let sibling = record.bundleIdentifier.map { bundle in
            source.filter { $0.bundleIdentifier == bundle && !$0.isSpacer }.count
        } ?? 1
        let processRunning = record.systemModule != nil
            || record.bundleIdentifier.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false
        let running: Bool = {
            if record.isSpacer { return true }
            if isIndependentIStat {
                return processRunning && istatController.isModuleActiveOrManaged(record)
            }
            return processRunning
        }()
        let path: String? = {
            if let existing = record.appBundlePath { return existing }
            guard let bundle = record.bundleIdentifier else { return nil }
            if appPathCache.keys.contains(bundle) { return appPathCache[bundle] ?? nil }
            let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.path
            // Empty string is the cached representation of a missing LaunchServices result.
            appPathCache[bundle] = resolved ?? ""
            return resolved
        }()
        let outside = path.map { !$0.hasPrefix("/Applications/") && !$0.hasPrefix("/System/") } ?? false
        return MenuBarItemViewModel(
            record: record,
            isRunning: running || live != nil,
            isCurrentlyVisibleInMenuBar: live != nil,
            isBlockedByControlCenter: record.bundleIdentifier.map { controlCenter.blockedBundleIDs.contains($0) } ?? false,
            isPartOfMultiItemBundle: !isIndependentIStat && sibling > 1,
            bundleSiblingCount: sibling,
            isForceVisibleSystemItem: record.systemModule?.isForceVisible ?? false,
            runsOutsideApplications: outside,
            liveFrame: live?.frame,
            pid: live?.pid,
            snapshotImagePath: snapshotCapturer.cachedSnapshotPath(for: record.id),
            liveWidth: live?.frame.map { Double($0.width) } ?? (record.isSpacer ? record.spacerWidth : nil)
        )
    }

    private func reindexAllSections(_ records: inout [MenuBarItemRecord]) {
        for section in MenuBarSection.allCases {
            let matchingIndices = records.indices
                .filter { records[$0].section == section }
                .sorted { records[$0].orderIndex < records[$1].orderIndex }
            for (newOrder, idx) in matchingIndices.enumerated() {
                records[idx].orderIndex = newOrder
            }
        }
    }

    private func updateHealthSnapshot() {
        let runningManagers: [(String, String)] = [
            ("com.surteesstudios.Bartender", "Bartender 7"),
            ("com.jordanbaird.Ice", "Ice"),
            ("com.thaw.Thaw", "Thaw"),
            ("com.dwarvesv.minimalbar", "Hidden Bar")
        ]
        var conflicts: [String] = []
        var bartenderRunning = false
        for (bid, name) in runningManagers {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: bid).isEmpty {
                conflicts.append(name)
                if bid == "com.surteesstudios.Bartender" { bartenderRunning = true }
            }
        }

        health.hasAccessibilityPermission = AXIsProcessTrusted()
        health.hasScreenRecordingPermission = CGPreflightScreenCaptureAccess()
        health.capturedSnapshotCount = items.compactMap(\.snapshotImagePath).count
        health.hasMenuBarPlistAccess = FileManager.default.isWritableFile(atPath: positionEditor.plistURL.path)
            || FileManager.default.isReadableFile(atPath: positionEditor.plistURL.path)
        health.hasControlCenterAccess = controlCenter.hasWriteAccess
        health.isInstalledInApplications = Bundle.main.bundlePath.hasPrefix("/Applications/")
        health.isMenuBarClientCoreAvailable = assessment.bridge.isAvailable
        health.isBartenderRunning = bartenderRunning
        health.conflictingManagers = conflicts
        health.blockedBundleIDs = Array(controlCenter.blockedBundleIDs).sorted()
        health.liveAXItemCount = liveAXItemCount
        health.needsMacOS27AppControlOverride = !health.hasAccessibilityPermission
            || (health.liveAXItemCount == 0 && scanner.menuBarAgentPID() != nil)
        let spacing = spacingController.readSpacing()
        health.currentItemSpacing = spacing.spacing
        health.currentSelectionPadding = spacing.selectionPadding
        let candidates = [
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/nexus-menubar-mcp").path,
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/nexus-menubar-mcp").path
        ]
        health.mcpBinaryPath = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })

        if isSafePreviewMode {
            health.activeAssertionSummary = "Safe Preview (Inactive)"
        } else if settings.isHidingPaused {
            health.activeAssertionSummary = "Paused (Fail-Open)"
        } else if settings.engineMode == .nativeControlCenter {
            health.activeAssertionSummary = "Native Control Center"
        } else if isRevealingAlwaysHidden {
            health.activeAssertionSummary = "Revealing All"
        } else if isRevealingHidden {
            health.activeAssertionSummary = "Revealing Hidden"
        } else if assessment.active {
            health.activeAssertionSummary = "Active (Assessment Mode)"
        } else {
            health.activeAssertionSummary = "Ready"
        }
    }

    private func scheduleAutoHideIfNeeded() {
        autoHideTask?.cancel()
        guard settings.autoHideEnabled, (isRevealingHidden || isRevealingAlwaysHidden) else { return }
        let delay = max(1.0, settings.autoHideDelaySeconds)
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            let pointer = NSEvent.mouseLocation
            let inMenuBar = NSScreen.screens.contains { screen in
                let frame = screen.frame
                return pointer.x >= frame.minX && pointer.x <= frame.maxX
                    && pointer.y >= frame.maxY - 56 && pointer.y <= frame.maxY + 4
            }
            if inMenuBar {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
            }
            self.collapseRevealedItems()
        }
    }

    private func applyPositionsAndBackend() {
        applyOrderToLiveMenuBar(refreshAgent: false)
        applyBackendPolicy()
    }

    private func syncSpacers() {
        spacerManager.sync(spacers: items.map(\.record), safePreviewMode: isSafePreviewMode)
    }

    private func liveSnapshotInputs() -> [LiveMenuBarItem] {
        items.compactMap { item in
            guard item.isCurrentlyVisibleInMenuBar else { return nil }
            return LiveMenuBarItem(
                id: item.id,
                bundleIdentifier: item.record.bundleIdentifier,
                autosaveName: item.record.autosaveName,
                axIdentifier: item.record.axIdentifier,
                systemModule: item.record.systemModule,
                displayName: item.record.displayName,
                frame: item.liveFrame,
                pid: item.pid
            )
        }
    }

    private func scheduleAutomaticSnapshotCapture() {
        guard !isSafePreviewMode, CGPreflightScreenCaptureAccess() else { return }
        let now = Date()
        guard lastAutomaticSnapshotCaptureAt.map({ now.timeIntervalSince($0) >= 30 }) ?? true else { return }
        lastAutomaticSnapshotCaptureAt = now
        captureLiveSnapshots()
    }

    private func applyCapturedSnapshots(_ paths: [String: String]) {
        for index in items.indices {
            if let path = paths[items[index].id] {
                items[index].snapshotImagePath = path
            }
            if let frame = items[index].liveFrame {
                items[index].liveWidth = Double(frame.width)
            }
        }
        updateHealthSnapshot()
    }

    private func applyBackendPolicy() {
        guard !isSafePreviewMode else {
            updateHealthSnapshot()
            return
        }
        if settings.isHidingPaused {
            assessment.setPaused(true)
            updateHealthSnapshot()
            return
        }

        let visibleSections: Set<MenuBarSection> = {
            if isRevealingAlwaysHidden { return [.shown, .hidden, .alwaysHidden] }
            if isRevealingHidden { return [.shown, .hidden] }
            return [.shown]
        }()

        let activeEphemeralIDs = Set(ephemeralRevealedItemIDs.keys)
        let activeEphemeralBundles = Set(
            items
                .filter { activeEphemeralIDs.contains($0.id) }
                .compactMap { $0.record.bundleIdentifier }
        )
        let activeEphemeralSystemModules = Set(
            items
                .filter { activeEphemeralIDs.contains($0.id) }
                .compactMap { $0.record.systemModule }
        )

        // Sync true per-module visibility for iStat Menus 7 so hiding Sensors never drags Combined or Weather.
        if istatController.isInstalledAndReadable {
            let enabledMap = istatController.readEnabledModules()
            var desiredIStat: [String: Bool] = [:]
            for item in items {
                guard let modKey = IStatMenusPerModuleController.moduleKey(for: item.record) else { continue }
                let isManagedOrEnabled = istatController.isModuleActiveOrManaged(item.record, enabledSnapshot: enabledMap)
                let shouldShow = visibleSections.contains(item.record.section) || activeEphemeralIDs.contains(item.id)
                if isManagedOrEnabled {
                    desiredIStat[modKey] = shouldShow
                }
            }
            if !desiredIStat.isEmpty {
                istatController.applyModuleVisibility(desiredIStat)
            }
        }

        switch settings.engineMode {
        case .standardAssessment:
            if isRevealingAlwaysHidden || (ephemeralNeedsTemporaryRelease && !activeEphemeralIDs.isEmpty) {
                assessment.temporarilyRevealAll()
                break
            }
            var hiddenModules = Set<SystemMenuBarModule>()
            if settings.allowSystemItemHiding {
                hiddenModules = Set(
                    items
                        .filter { !visibleSections.contains($0.record.section) && !activeEphemeralIDs.contains($0.id) }
                        .compactMap { $0.record.systemModule }
                ).subtracting(activeEphemeralSystemModules)
            }
            var allowedBundles = Set(
                items
                    .filter { visibleSections.contains($0.record.section) || activeEphemeralIDs.contains($0.id) }
                    .compactMap { $0.record.bundleIdentifier }
            )
            allowedBundles.formUnion(activeEphemeralBundles)
            assessment.reassert(hiding: hiddenModules, allowedBundleIdentifiers: allowedBundles)

        case .nativeControlCenter:
            assessment.setPaused(true)
            guard controlCenter.hasWriteAccess else {
                lastErrorMessage = "Native Control Center mode requires Full Disk Access."
                updateHealthSnapshot()
                return
            }
            for item in items {
                guard let bundle = item.record.bundleIdentifier,
                      bundle != "dev.nexus.menubar" else { continue }
                let shouldShow = visibleSections.contains(item.record.section)
                    || activeEphemeralBundles.contains(bundle)
                _ = controlCenter.setAllowed(shouldShow, for: bundle)
            }
        }
        updateHealthSnapshot()
    }

    private func handleIPCCommand(_ command: String, itemID: String?) {
        switch command {
        case "showHidden":
            if !isRevealingHidden { toggleRevealHidden() }
        case "showAlwaysHidden":
            if !isRevealingAlwaysHidden { toggleRevealAlwaysHidden() }
        case "toggleHidden":
            toggleRevealHidden()
        case "collapse":
            collapseRevealedItems()
        case "activate":
            if let itemID { activateItem(itemID: itemID) }
        case "returnTemp":
            if let itemID {
                returnEphemeralItem(itemID: itemID)
            } else {
                returnEphemeralItemsNow()
            }
        case "applyOrder":
            applyOrderToLiveMenuBar(refreshAgent: true)
        default:
            break
        }
    }
}
