import XCTest
import CoreGraphics
@testable import NexusMenuBarCore

final class NexusMenuBarCoreTests: XCTestCase {
    func testCanonicalNormalizationAndAdhocAliasDeduplication() {
        XCTAssertEqual(CanonicalIdentity.normalizePlistKey("plist:status:foo::Item-0"), "status:foo::Item-0")
        let resolved = CanonicalIdentity.resolveAdhocBinaryAliases([
            "plist:status:DualSenseTouchMouse::Item-0",
            "status:com.vincent.dualsense-touch-mouse::Item-0"
        ], adhocBinaryToBundle: ["DualSenseTouchMouse": "com.vincent.dualsense-touch-mouse"])
        XCTAssertEqual(resolved.canonical, ["status:com.vincent.dualsense-touch-mouse::Item-0"])
        XCTAssertEqual(resolved.aliases, ["status:DualSenseTouchMouse::Item-0"])
    }

    func testIStatMultiItemFriendlyNames() {
        let first = CanonicalIdentity.record(forKey: "status:com.bjango.istatmenus.status::com.bjango.istatmenus.sensors")
        let second = CanonicalIdentity.record(forKey: "status:com.bjango.istatmenus.status::com.bjango.istatmenus.cpu")
        XCTAssertEqual(first.bundleIdentifier, "com.bjango.istatmenus.status")
        XCTAssertEqual(second.bundleIdentifier, first.bundleIdentifier)
        XCTAssertTrue(first.displayName.contains("iStat Menus"))
        XCTAssertTrue(first.displayName.localizedCaseInsensitiveContains("Sensors"))
    }

    func testPreferredPositionsAreDeterministicAndClockIsRightmost() {
        let shown = ["status:one::Item-0", "module:WiFi"]
        let hidden = ["status:two::Item-0"]
        let always = ["status:three::Item-0"]
        let a = MenuBarPositionEditor.computePreferredPositions(orderedShownIDs: shown, orderedHiddenIDs: hidden, orderedAlwaysHiddenIDs: always, existingPositions: ["status:old::Item-0": -4])
        let b = MenuBarPositionEditor.computePreferredPositions(orderedShownIDs: shown, orderedHiddenIDs: hidden, orderedAlwaysHiddenIDs: always, existingPositions: ["status:old::Item-0": -4])
        XCTAssertEqual(a, b)
        XCTAssertEqual(a[SystemMenuBarModule.clock.plistKey], 0)
        XCTAssertEqual(a[SystemMenuBarModule.controlCenter.plistKey], 10)
        XCTAssertEqual(a[MenuBarPositionEditor.triggerPlistKey], 15)
        XCTAssertTrue(a.values.allSatisfy { $0 >= 0 && $0.rounded() == $0 })
        XCTAssertGreaterThan(a[shown[0]]!, a[shown[1]]!)
        XCTAssertGreaterThan(a[shown[1]]!, a[MenuBarPositionEditor.triggerPlistKey]!)
        XCTAssertGreaterThan(a[hidden[0]]!, a[shown[0]]!)
        XCTAssertGreaterThan(a[always[0]]!, a[hidden[0]]!)
    }

    func testLayoutStoreRoundTripsOfflineItemsAcrossColdRestart() throws {
        let url = temporaryURL("layout.json")
        let record = MenuBarItemRecord(id: "status:offline::Item-0", bundleIdentifier: "status.offline", displayName: "Offline", lastSeenAt: Date(timeIntervalSince1970: 123))
        let store = MenuBarLayoutStore(storeURL: url)
        try store.save(PersistedLayoutDocument(settings: NexusSettings(), items: [record]))
        let reloaded = MenuBarLayoutStore(storeURL: url).load()
        XCTAssertEqual(reloaded?.items, [record])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor
    func testSpacerMutationsPersistAcrossColdRestart() throws {
        let url = temporaryURL("spacers.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        engine.addSpacer(style: .divider, width: 22, in: .shown, atIndex: nil)
        let spacerID = try XCTUnwrap(engine.items.first(where: { $0.record.isSpacer })?.id)
        XCTAssertEqual(engine.items.first(where: { $0.id == spacerID })?.record.spacerStyle, .divider)
        engine.updateSpacer(itemID: spacerID, style: .dot, width: 31)
        XCTAssertEqual(engine.items.first(where: { $0.id == spacerID })?.record.spacerWidth, 31)

        let cold = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        cold.reloadFromDiskOnly()
        let persisted = try XCTUnwrap(cold.items.first(where: { $0.id == spacerID }))
        XCTAssertTrue(persisted.record.isSpacer)
        XCTAssertEqual(persisted.record.spacerStyle, .dot)
        XCTAssertEqual(persisted.record.spacerWidth, 31)
        cold.removeSpacer(itemID: spacerID)
        let afterRemoval = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        afterRemoval.reloadFromDiskOnly()
        XCTAssertFalse(afterRemoval.items.contains { $0.id == spacerID })
    }

    @MainActor
    func testActiveShownItemsSeparatesOfflineItemsAndPreservesOrder() throws {
        let url = temporaryURL("active-items.json")
        let offline = MenuBarItemRecord(id: "status:offline::Item-0", displayName: "Offline", orderIndex: 0)
        let clock = MenuBarItemRecord(id: SystemMenuBarModule.clock.plistKey, systemModule: .clock, displayName: "Clock", orderIndex: 1)
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        try engine.importLayoutJSON(JSONEncoder().encode(PersistedLayoutDocument(items: [offline, clock])))
        engine.addSpacer(style: .blank, width: 18, in: .shown, atIndex: 2)
        XCTAssertEqual(engine.shownItems.count, 3)
        XCTAssertEqual(engine.activeShownItems.map(\.id), [clock.id, engine.shownItems[2].id])
        XCTAssertEqual(engine.shownItems.map(\.id), [offline.id, clock.id, engine.shownItems[2].id])
    }

    func testControlCenterDecodesInterleavedTrackedApplications() throws {
        let url = temporaryURL("controlcenter.plist")
        let tracked: [Any] = [
            ["bundle": ["_0": "com.example.blocked"]], ["location": "menuBar", "isAllowed": false],
            ["bundle": ["_0": "com.vincent.dualsense-touch-mouse"]], ["location": "menuBar", "isAllowed": true, "adhocBinary": "DualSenseTouchMouse"]
        ]
        let encoded = try PropertyListSerialization.data(fromPropertyList: tracked, format: .binary, options: 0)
        let root: [String: Any] = ["trackedApplications": encoded]
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0).write(to: url)
        let backend = ControlCenterBackend(plistURL: url, journalURL: temporaryURL("journal.json"))
        XCTAssertEqual(backend.blockedBundleIDs, ["com.example.blocked"])
        XCTAssertEqual(backend.adhocBinaryToBundleMap["DualSenseTouchMouse"], "com.vincent.dualsense-touch-mouse")
    }

    func testBartenderImporterSyntheticFixtureAndOptionalRealFile() throws {
        let bartenderURL = temporaryURL("Bartender.plist")
        let menuURL = temporaryURL("MenuBar.plist")
        let root: [String: Any] = [
            "GoldenGateHiddenItemOrderKeys": ["plist:status:foo::Item-0"],
            "GoldenGateAlwaysHiddenItemOrderKeys": ["plist:status:bar::Item-0"]
        ]
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0).write(to: bartenderURL)
        try PropertyListSerialization.data(fromPropertyList: ["TrailingItemPreferredPositions": ["status:foo::Item-0": 20.0, "status:bar::Item-0": 30.0]], format: .binary, options: 0).write(to: menuURL)
        let preview = BartenderImporter(bartenderURL: bartenderURL, menuBarURL: menuURL, controlCenterBackend: ControlCenterBackend(plistURL: temporaryURL("missing.plist"))).preview()
        XCTAssertTrue(preview.sourceExists)
        XCTAssertEqual(preview.hiddenItems.first?.section, .hidden)
        XCTAssertEqual(preview.alwaysHiddenItems.first?.section, .alwaysHidden)
        let real = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/com.surteesstudios.Bartender.plist")
        if FileManager.default.fileExists(atPath: real.path) { XCTAssertTrue(BartenderImporter().preview().sourceExists) }
    }

    func testAssessmentCachedClockFrameHitTestDoesNotScan() {
        let backend = AssessmentModeBackend()
        backend.updateCachedClockFrame(CGRect(x: 10, y: 10, width: 40, height: 20))
        XCTAssertTrue(backend.isCachedClockFrameHit(at: CGPoint(x: 20, y: 20)))
        XCTAssertFalse(backend.isCachedClockFrameHit(at: CGPoint(x: 100, y: 100)))
        backend.updateCachedClockFrame(nil)
        XCTAssertFalse(backend.isCachedClockFrameHit(at: CGPoint(x: 20, y: 20)))
    }

    func testMenuBarSpacingControllerClampsAndPersists() throws {
        let controller = MenuBarSpacingController(safePreviewMode: true)
        try controller.apply(spacing: -10, selectionPadding: 999, restartMenuBarAgent: true)
        let values = controller.readSpacing()
        XCTAssertEqual(values.spacing, MenuBarSpacingController.allowedRange.lowerBound)
        XCTAssertEqual(values.selectionPadding, MenuBarSpacingController.allowedRange.upperBound)
        try controller.reset(restartMenuBarAgent: false)
        XCTAssertNil(controller.readSpacing().spacing)
        XCTAssertNil(controller.readSpacing().selectionPadding)
    }

    @MainActor
    func testSafePreviewEngineMovesBundlesPausesAndExportsImports() throws {
        let url = temporaryURL("engine.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        let one = MenuBarItemRecord(id: "status:com.example.multi::iconA", bundleIdentifier: "com.example.multi", autosaveName: "iconA", displayName: "Multi · A")
        let two = MenuBarItemRecord(id: "status:com.example.multi::iconB", bundleIdentifier: "com.example.multi", autosaveName: "iconB", displayName: "Multi · B")
        let json = try JSONEncoder().encode(PersistedLayoutDocument(items: [one, two]))
        try engine.importLayoutJSON(json)
        XCTAssertEqual(engine.items.count, 2)
        engine.moveItem(itemID: one.id, toSection: .hidden, atIndex: 0)
        XCTAssertEqual(engine.hiddenItems.count, 2)
        XCTAssertTrue(engine.hiddenItems.allSatisfy { $0.record.bundleIdentifier == one.bundleIdentifier })
        XCTAssertTrue(engine.lastStatusMessage?.contains("all icons") == true)
        engine.setHidingPaused(true)
        XCTAssertTrue(engine.settings.isHidingPaused)
        engine.setHidingPaused(false)
        XCTAssertFalse(engine.settings.isHidingPaused)
        let exported = try XCTUnwrap(engine.exportLayoutJSON())
        let imported = NexusMenuBarEngine(safePreviewMode: true, storeURL: temporaryURL("engine2.json"))
        try imported.importLayoutJSON(exported)
        XCTAssertEqual(imported.items.map(\.id), engine.items.map(\.id))
    }

    @MainActor
    func testIStatMenusPerModuleIndependentMoveDoesNotDragSiblings() throws {
        let istatPlist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.bjango.istatmenus.menubar.7.plist")
        guard FileManager.default.fileExists(atPath: istatPlist.path) else { return }
        let url = temporaryURL("istat-engine.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        let sensors = MenuBarItemRecord(
            id: "status:com.bjango.istatmenus.status::com.bjango.istatmenus.sensors",
            bundleIdentifier: "com.bjango.istatmenus.status",
            autosaveName: "com.bjango.istatmenus.sensors",
            displayName: "iStat Menus · Sensors",
            section: .shown,
            orderIndex: 0
        )
        let combined = MenuBarItemRecord(
            id: "status:com.bjango.istatmenus.status::com.bjango.istatmenus.combined",
            bundleIdentifier: "com.bjango.istatmenus.status",
            autosaveName: "com.bjango.istatmenus.combined",
            displayName: "iStat Menus · Combined",
            section: .shown,
            orderIndex: 1
        )
        try engine.importLayoutJSON(JSONEncoder().encode(PersistedLayoutDocument(items: [sensors, combined])))
        engine.moveItem(itemID: sensors.id, toSection: .hidden, atIndex: 0)
        XCTAssertEqual(engine.hiddenItems.map(\.id), [sensors.id])
        XCTAssertEqual(engine.shownItems.map(\.id), [combined.id])
        XCTAssertTrue(engine.lastStatusMessage?.contains("per-module") == true)
    }

    @MainActor
    func testEngineRevealSecondClickCollapsesAndReorderAndIconStyle() throws {
        let url = temporaryURL("engine-toggle.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        let first = MenuBarItemRecord(id: "status:first::Item-0", bundleIdentifier: "com.example.first", displayName: "First", orderIndex: 0)
        let second = MenuBarItemRecord(id: "status:second::Item-0", bundleIdentifier: "com.example.second", displayName: "Second", orderIndex: 1)
        try engine.importLayoutJSON(JSONEncoder().encode(PersistedLayoutDocument(items: [first, second])))
        engine.toggleRevealHidden()
        XCTAssertTrue(engine.isRevealingHidden)
        engine.toggleRevealHidden()
        XCTAssertFalse(engine.isRevealingHidden)
        engine.reorderSection(.shown, orderedIDs: [second.id, first.id])
        XCTAssertEqual(engine.shownItems.map(\.id), [second.id, first.id])
        engine.setTriggerIconStyle(.nexusMark)
        XCTAssertEqual(engine.settings.triggerIconStyle, .nexusMark)
    }

    @MainActor
    func testMCPInitializeToolsStatusAndMutations() throws {
        let url = temporaryURL("mcp.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        let record = MenuBarItemRecord(id: "status:example::Item-0", bundleIdentifier: "com.example.app", displayName: "Example")
        try engine.importLayoutJSON(JSONEncoder().encode(PersistedLayoutDocument(items: [record])))
        let handler = MCPServerHandler(engine: engine)

        let initialized = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2024-11-05"]]))
        XCTAssertEqual((initialized["result"] as? [String: Any])?["protocolVersion"] as? String, "2024-11-05")
        let tools = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 2, "method": "tools/list"]))
        XCTAssertEqual(((tools["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.count, 13)

        let status = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": "menubar_get_status"]]))
        XCTAssertFalse(((status["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        let moved = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "menubar_set_section", "arguments": ["itemID": record.id, "section": "hidden"]]]))
        XCTAssertFalse(((moved["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        _ = handler.handle(request: ["jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": ["name": "menubar_update_settings", "arguments": ["triggerIconStyle": "sliders", "language": "zh-Hans", "ephemeralRevealDurationSeconds": 60]]])
        XCTAssertEqual(engine.settings.triggerIconStyle, .sliders)
        XCTAssertEqual(engine.settings.language, .zhHans)
        XCTAssertEqual(engine.settings.ephemeralRevealDurationSeconds, 60)
        let listed = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": ["name": "menubar_list_items", "arguments": ["section": "hidden"]]]))
        XCTAssertFalse(((listed["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        let promoted = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 60, "method": "tools/call", "params": ["name": "menubar_reveal", "arguments": ["action": "activate", "itemID": record.id]]]))
        XCTAssertFalse(((promoted["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        XCTAssertTrue(engine.ephemeralRevealedItemIDs.keys.contains(record.id))
        XCTAssertEqual(engine.items.first(where: { $0.id == record.id })?.record.section, .hidden)
        let returned = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 61, "method": "tools/call", "params": ["name": "menubar_reveal", "arguments": ["action": "returnTemp"]]]))
        XCTAssertFalse(((returned["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        XCTAssertTrue(engine.ephemeralRevealedItemIDs.isEmpty)
        let added = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": "menubar_add_spacer", "arguments": ["style": "divider", "width": 24.0]]]))
        XCTAssertFalse(((added["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        let spacerID = try XCTUnwrap(engine.items.first(where: { $0.record.isSpacer })?.id)
        let removed = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": ["name": "menubar_remove_spacer", "arguments": ["itemID": spacerID]]]))
        XCTAssertFalse(((removed["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
        let captured = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": ["name": "menubar_capture_snapshots"]]))
        XCTAssertFalse(((captured["result"] as? [String: Any])?["isError"] as? Bool) ?? true)
    }

    @MainActor
    func testEphemeralPromotionDoesNotMutatePersistedSectionAndReturnsCleanly() throws {
        let url = temporaryURL("ephemeral.json")
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: url)
        let hiddenItem = MenuBarItemRecord(
            id: SystemMenuBarModule.bluetooth.plistKey,
            systemModule: .bluetooth,
            displayName: "Bluetooth",
            section: .hidden,
            orderIndex: 0
        )
        try engine.importLayoutJSON(JSONEncoder().encode(PersistedLayoutDocument(items: [hiddenItem])))
        engine.setEphemeralRevealDuration(45)
        XCTAssertEqual(engine.settings.ephemeralRevealDurationSeconds, 45)
        engine.activateItem(itemID: hiddenItem.id)
        XCTAssertNotNil(engine.ephemeralRevealedItemIDs[hiddenItem.id])
        // Persisted section on disk must stay `.hidden`
        let reloaded = try XCTUnwrap(MenuBarLayoutStore(storeURL: url).load())
        XCTAssertEqual(reloaded.items.first?.section, .hidden)
        XCTAssertEqual(reloaded.settings.ephemeralRevealDurationSeconds, 45)

        engine.returnEphemeralItem(itemID: hiddenItem.id)
        XCTAssertTrue(engine.ephemeralRevealedItemIDs.isEmpty)
        engine.activateItem(itemID: hiddenItem.id)
        XCTAssertEqual(engine.ephemeralRevealedItemIDs.count, 1)
        engine.returnEphemeralItemsNow()
        XCTAssertTrue(engine.ephemeralRevealedItemIDs.isEmpty)
    }

    func testSnapshotValidatorRejectsBlankTransparentAndFlatWallpaperButAcceptsRealGlyph() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        // 1. 100% transparent image (like macOS 27 empty MenuBarAgent window)
        var transparent = [UInt8](repeating: 0, count: 32 * 32 * 4)
        let tCtx = try XCTUnwrap(CGContext(data: &transparent, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4, space: cs, bitmapInfo: bitmapInfo))
        XCTAssertFalse(MenuBarSnapshotCapturer.hasVisibleGlyphContent(try XCTUnwrap(tCtx.makeImage())))

        // 2. Flat solid wallpaper patch (opaque blue, zero contrast)
        var flat = [UInt8](repeating: 0, count: 32 * 32 * 4)
        for i in stride(from: 0, to: flat.count, by: 4) {
            flat[i] = 75; flat[i + 1] = 105; flat[i + 2] = 148; flat[i + 3] = 255
        }
        let fCtx = try XCTUnwrap(CGContext(data: &flat, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4, space: cs, bitmapInfo: bitmapInfo))
        XCTAssertFalse(MenuBarSnapshotCapturer.hasVisibleGlyphContent(try XCTUnwrap(fCtx.makeImage())))

        // 3. Real glyph (white icon pixels on transparent background)
        var glyph = [UInt8](repeating: 0, count: 32 * 32 * 4)
        for y in 8..<24 {
            for x in 8..<24 {
                let idx = (y * 32 + x) * 4
                glyph[idx] = 255; glyph[idx + 1] = 255; glyph[idx + 2] = 255; glyph[idx + 3] = 255
            }
        }
        let gCtx = try XCTUnwrap(CGContext(data: &glyph, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4, space: cs, bitmapInfo: bitmapInfo))
        XCTAssertTrue(MenuBarSnapshotCapturer.hasVisibleGlyphContent(try XCTUnwrap(gCtx.makeImage())))
    }

    @MainActor
    func testMCPBackupRoundTrip() throws {
        let engine = NexusMenuBarEngine(safePreviewMode: true, storeURL: temporaryURL("backup.json"))
        let handler = MCPServerHandler(engine: engine)
        let response = try XCTUnwrap(handler.handle(request: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "menubar_backup", "arguments": ["action": "export"]]]))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        XCTAssertEqual(result["isError"] as? Bool, false)
        XCTAssertNotNil((result["content"] as? [[String: Any]])?.first?["text"] as? String)
    }

    private func temporaryURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("NexusMenuBarCoreTests-\(UUID().uuidString)-\(name)")
    }
}
