import Foundation

/// In-process JSON-RPC dispatcher shared by the stdio executable and Core tests.
@MainActor
public final class MCPServerHandler {
    public static let protocolVersion = "2024-11-05"

    public let engine: NexusMenuBarEngine

    public init(engine: NexusMenuBarEngine? = nil, startEngine: Bool = false) {
        // Default headless MCP engine runs in safePreviewMode against the real layout store
        // so it NEVER holds a competing MBAssessmentModeAssertion or CGEventTap against the live app.
        self.engine = engine ?? NexusMenuBarEngine(safePreviewMode: true, storeURL: MenuBarLayoutStore.defaultURL)
        if startEngine { self.engine.reloadFromDiskOnly() }
    }

    public func start() { engine.reloadFromDiskOnly() }

    /// Returns one newline-delimited JSON-RPC response, or nil for a notification.
    public func handle(_ line: String) -> String? {
        guard let data = line.data(using: .utf8) else { return nil }
        guard let response = handle(data) else { return nil }
        return String(data: response, encoding: .utf8)
    }

    public func handle(json line: String) -> String? { handle(line) }

    public func handle(request object: [String: Any]) -> [String: Any]? {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let response = handle(data),
              let value = try? JSONSerialization.jsonObject(with: response) as? [String: Any] else { return nil }
        return value
    }

    public func handle(_ data: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let request = object as? [String: Any] else {
            return response(id: NSNull(), errorCode: -32700, message: "Parse error")
        }
        let id = request["id"] ?? NSNull()
        let method = request["method"] as? String ?? ""
        if method == "notifications/initialized" || request["id"] == nil {
            if method == "notifications/initialized" { return nil }
        }
        switch method {
        case "initialize":
            let requested = (request["params"] as? [String: Any])?["protocolVersion"] as? String
            return response(id: id, result: [
                "protocolVersion": requested ?? Self.protocolVersion,
                "serverInfo": ["name": "nexus-menubar", "version": "0.0.0.1"],
                "capabilities": ["tools": ["listChanged": false]]
            ])
        case "ping":
            return response(id: id, result: [:])
        case "tools/list":
            return response(id: id, result: ["tools": toolDefinitions()])
        case "tools/call":
            guard let params = request["params"] as? [String: Any],
                  let name = params["name"] as? String else {
                return response(id: id, errorCode: -32602, message: "tools/call requires params.name")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            return response(id: id, result: callTool(name: name, arguments: arguments))
        default:
            return response(id: id, errorCode: -32601, message: "Method not found: \(method)")
        }
    }

    private func callTool(name: String, arguments: [String: Any]) -> [String: Any] {
        do {
            let value: Any
            switch name {
            case "menubar_get_status": value = statusValue()
            case "menubar_list_items": value = listItems(arguments)
            case "menubar_set_section": value = try setSection(arguments)
            case "menubar_reorder_section": value = try reorderSection(arguments)
            case "menubar_update_settings": value = try updateSettings(arguments)
            case "menubar_set_spacing": value = try setSpacing(arguments)
            case "menubar_reveal": value = try reveal(arguments)
            case "menubar_import_bartender": value = try importBartender(arguments)
            case "menubar_unblock_app": value = try unblock(arguments)
            case "menubar_backup": value = try backup(arguments)
            case "menubar_add_spacer": value = try addSpacer(arguments)
            case "menubar_remove_spacer": value = try removeSpacer(arguments)
            case "menubar_capture_snapshots": value = captureSnapshots()
            default:
                return toolError("Unknown tool: \(name)")
            }
            return toolResult(value)
        } catch {
            return toolError(error.localizedDescription)
        }
    }

    private func toolResult(_ value: Any) -> [String: Any] {
        [
            "content": [["type": "text", "text": prettyJSON(value)]],
            "isError": false
        ]
    }

    private func toolError(_ message: String) -> [String: Any] {
        [
            "content": [["type": "text", "text": prettyJSON(["error": message])]],
            "isError": true
        ]
    }

    private func statusValue() -> [String: Any] {
        let h = engine.health
        return [
            "hasAccessibilityPermission": h.hasAccessibilityPermission,
            "hasMenuBarPlistAccess": h.hasMenuBarPlistAccess,
            "hasControlCenterAccess": h.hasControlCenterAccess,
            "isInstalledInApplications": h.isInstalledInApplications,
            "isMenuBarClientCoreAvailable": h.isMenuBarClientCoreAvailable,
            "isBartenderRunning": h.isBartenderRunning,
            "conflictingManagers": h.conflictingManagers,
            "blockedBundleIDs": h.blockedBundleIDs,
            "macOSVersionString": h.macOSVersionString,
            "activeAssertionSummary": h.activeAssertionSummary,
            "liveAXItemCount": h.liveAXItemCount,
            "hasScreenRecordingPermission": h.hasScreenRecordingPermission,
            "capturedSnapshotCount": h.capturedSnapshotCount,
            "needsMacOS27AppControlOverride": h.needsMacOS27AppControlOverride,
            "currentItemSpacing": h.currentItemSpacing ?? NSNull(),
            "currentSelectionPadding": h.currentSelectionPadding ?? NSNull(),
            "mcpBinaryPath": h.mcpBinaryPath ?? NSNull(),
            "ephemeralRevealedItemIDs": Array(engine.ephemeralRevealedItemIDs.keys).sorted(),
            "settings": settingsValue(),
            "sectionCounts": sectionCounts()
        ]
    }

    private func listItems(_ arguments: [String: Any]) -> [[String: Any]] {
        let section = arguments["section"] as? String ?? "all"
        let runningOnly = arguments["runningOnly"] as? Bool ?? false
        let query = (arguments["query"] as? String ?? "").lowercased()
        return engine.items
            .filter { section == "all" || $0.record.section.rawValue == section }
            .filter { !runningOnly || $0.isRunning }
            .filter {
                query.isEmpty || [$0.id, $0.record.displayName, $0.record.bundleIdentifier ?? ""]
                    .contains { $0.lowercased().contains(query) }
            }
            .sorted { ($0.record.section.rawValue, $0.record.orderIndex, $0.id) < ($1.record.section.rawValue, $1.record.orderIndex, $1.id) }
            .map(itemValue)
    }

    private func setSection(_ arguments: [String: Any]) throws -> Any {
        let section = try parseSection(arguments["section"] as? String)
        var ids = arguments["itemIDs"] as? [String] ?? []
        if let id = arguments["itemID"] as? String { ids.append(id) }
        guard !ids.isEmpty else { throw MCPError.invalidArguments("itemIDs or itemID is required") }
        let requestedIndex = arguments["index"] as? Int
        for (offset, id) in ids.enumerated() {
            let index = requestedIndex.map { $0 + offset } ?? engine.items.filter { $0.record.section == section }.count
            engine.moveItem(itemID: id, toSection: section, atIndex: index)
        }
        postReload()
        return listItems(["section": section.rawValue])
    }

    private func reorderSection(_ arguments: [String: Any]) throws -> Any {
        let section = try parseSection(arguments["section"] as? String)
        guard let ids = arguments["orderedIDs"] as? [String] else {
            throw MCPError.invalidArguments("orderedIDs is required")
        }
        engine.reorderSection(section, orderedIDs: ids)
        postReload()
        if arguments["restartMenuBarAgent"] as? Bool == true {
            engine.applyOrderToLiveMenuBar(refreshAgent: true)
            postCommand(action: "applyOrder", itemID: nil)
        }
        return ["section": section.rawValue, "items": listItems(["section": section.rawValue])]
    }

    private func updateSettings(_ arguments: [String: Any]) throws -> Any {
        if let value = arguments["engineMode"] as? String, let mode = HidingEngineMode(rawValue: value) { engine.setEngineMode(mode) }
        if let value = arguments["revealMode"] as? String {
            if let mode = RevealPresentationMode(rawValue: value) {
                engine.setRevealMode(mode)
            } else if value == "floatingBar" {
                engine.setRevealMode(.floatingPanel)
            }
        }
        if let value = arguments["appearance"] as? String, let mode = AppAppearanceMode(rawValue: value) { engine.setAppearance(mode) }
        if let value = arguments["language"] as? String {
            if let mode = AppLanguageMode(rawValue: value) {
                engine.setLanguage(mode)
            } else if value.lowercased().hasPrefix("zh") {
                engine.setLanguage(.zhHans)
            } else if value.lowercased().hasPrefix("en") {
                engine.setLanguage(.en)
            }
        }
        if let value = arguments["triggerIconStyle"] as? String, let style = TriggerIconStyle(rawValue: value) { engine.setTriggerIconStyle(style) }
        if let value = arguments["floatingBarDensity"] as? String, let density = FloatingBarDensity(rawValue: value) { engine.setFloatingBarDensity(density) }
        if let value = arguments["autoHideEnabled"] as? Bool { engine.settings.autoHideEnabled = value }
        if let value = arguments["autoHideDelaySeconds"] as? Double { engine.settings.autoHideDelaySeconds = max(1, value) }
        if let value = arguments["ephemeralRevealDurationSeconds"] as? Double { engine.setEphemeralRevealDuration(value) }
        else if let value = arguments["ephemeralRevealDurationSeconds"] as? Int { engine.setEphemeralRevealDuration(Double(value)) }
        if let value = arguments["collapseOnOutsideClick"] as? Bool { engine.setCollapseOnOutsideClick(value) }
        if let value = arguments["isHidingPaused"] as? Bool { engine.setHidingPaused(value) }
        if let value = arguments["allowSystemItemHiding"] as? Bool { engine.settings.allowSystemItemHiding = value }
        if let value = arguments["newItemsDefaultSection"] as? String, let section = MenuBarSection(rawValue: value) { engine.settings.newItemsDefaultSection = section }
        if let value = arguments["preferVisualBoard"] as? Bool { engine.setPreferVisualBoard(value) }
        engine.saveSettings()
        postReload()
        return settingsValue()
    }

    private func setSpacing(_ arguments: [String: Any]) throws -> Any {
        let restart = arguments["restartMenuBarAgent"] as? Bool ?? false
        if arguments["reset"] as? Bool == true {
            engine.resetMenuBarSpacing(restartMenuBarAgent: restart)
        } else {
            engine.applyMenuBarSpacing(
                spacing: optionalInt(arguments["itemSpacing"]),
                selectionPadding: optionalInt(arguments["selectionPadding"]),
                restartMenuBarAgent: restart
            )
        }
        postReload()
        let itemSpacing: Any = engine.settings.itemSpacing.map { $0 } ?? NSNull()
        let selectionPadding: Any = engine.settings.selectionPadding.map { $0 } ?? NSNull()
        return ["itemSpacing": itemSpacing, "selectionPadding": selectionPadding]
    }

    private func reveal(_ arguments: [String: Any]) throws -> Any {
        guard let action = arguments["action"] as? String else { throw MCPError.invalidArguments("action is required") }
        switch action {
        case "showHidden": if !engine.isRevealingHidden { engine.toggleRevealHidden() }
        case "showAlwaysHidden": if !engine.isRevealingAlwaysHidden { engine.toggleRevealAlwaysHidden() }
        case "toggleHidden": engine.toggleRevealHidden()
        case "collapse": engine.collapseRevealedItems()
        case "activate":
            guard let id = arguments["itemID"] as? String else { throw MCPError.invalidArguments("itemID is required") }
            engine.activateItem(itemID: id)
        case "returnTemp":
            if let id = arguments["itemID"] as? String {
                engine.returnEphemeralItem(itemID: id)
            } else {
                engine.returnEphemeralItemsNow()
            }
        default: throw MCPError.invalidArguments("Unsupported reveal action")
        }
        postCommand(action: action, itemID: arguments["itemID"] as? String)
        return [
            "action": action,
            "isRevealingHidden": engine.isRevealingHidden,
            "isRevealingAlwaysHidden": engine.isRevealingAlwaysHidden,
            "ephemeralRevealedItemIDs": Array(engine.ephemeralRevealedItemIDs.keys).sorted()
        ]
    }

    private func importBartender(_ arguments: [String: Any]) throws -> Any {
        let preview = engine.previewBartenderImport()
        guard arguments["apply"] as? Bool == true else { return bartenderValue(preview) }
        engine.applyBartenderImport(preview: preview)
        postReload()
        return bartenderValue(preview)
    }

    private func unblock(_ arguments: [String: Any]) throws -> Any {
        guard let bundleID = arguments["bundleID"] as? String, !bundleID.isEmpty else { throw MCPError.invalidArguments("bundleID is required") }
        engine.unblockInControlCenter(bundleID: bundleID)
        postReload()
        let error: Any = engine.lastErrorMessage.map { $0 } ?? NSNull()
        return ["bundleID": bundleID, "status": engine.lastErrorMessage == nil ? "unblocked" : "notUnblocked", "error": error]
    }

    private func backup(_ arguments: [String: Any]) throws -> Any {
        guard let action = arguments["action"] as? String else { throw MCPError.invalidArguments("action is required") }
        switch action {
        case "export":
            guard let data = engine.exportLayoutJSON(), let json = String(data: data, encoding: .utf8) else { throw MCPError.operationFailed("Could not export layout") }
            return ["json": json]
        case "import":
            guard let json = arguments["json"] as? String, let data = json.data(using: .utf8) else { throw MCPError.invalidArguments("json is required for import") }
            try engine.importLayoutJSON(data)
            postReload()
            return ["imported": true]
        default: throw MCPError.invalidArguments("action must be export or import")
        }
    }

    private func addSpacer(_ arguments: [String: Any]) throws -> Any {
        guard let rawStyle = arguments["style"] as? String,
              let style = SpacerVisualStyle(rawValue: rawStyle) else {
            throw MCPError.invalidArguments("style must be blank, divider, or dot")
        }
        let width = arguments["width"] as? Double ?? 18
        let section = try parseSection(arguments["section"] as? String ?? "shown")
        let existingIDs = Set(engine.items.map(\.id))
        engine.addSpacer(style: style, width: width, in: section, atIndex: arguments["index"] as? Int)
        postReload()
        if let added = engine.items.first(where: { $0.record.isSpacer && !existingIDs.contains($0.id) }) {
            return itemValue(added)
        }
        throw MCPError.operationFailed("Could not add spacer")
    }

    private func removeSpacer(_ arguments: [String: Any]) throws -> Any {
        guard let itemID = arguments["itemID"] as? String else {
            throw MCPError.invalidArguments("itemID is required")
        }
        engine.removeSpacer(itemID: itemID)
        postReload()
        return ["removed": true, "itemID": itemID]
    }

    private func captureSnapshots() -> Any {
        engine.captureLiveSnapshots()
        return [
            "hasScreenRecordingPermission": engine.health.hasScreenRecordingPermission,
            "capturedSnapshotCount": engine.health.capturedSnapshotCount
        ]
    }

    private func toolDefinitions() -> [[String: Any]] {
        func property(_ type: String, enum values: [String]? = nil, items: [String: Any]? = nil) -> [String: Any] {
            var value: [String: Any] = ["type": type]
            if let values { value["enum"] = values }
            if let items { value["items"] = items }
            return value
        }
        func unionProperty(_ types: [String]) -> [String: Any] { ["type": types] }
        func schema(_ properties: [String: Any] = [:], required: [String] = []) -> [String: Any] {
            var value: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { value["required"] = required }
            return value
        }
        func tool(_ name: String, _ description: String, _ inputSchema: [String: Any]? = nil) -> [String: Any] {
            ["name": name, "description": description, "inputSchema": inputSchema ?? schema()]
        }
        let sectionEnum = property("string", enum: ["shown", "hidden", "alwaysHidden"])
        let allSectionEnum = property("string", enum: ["shown", "hidden", "alwaysHidden", "all"])
        let stringArray = property("array", items: property("string"))
        return [
            tool("menubar_get_status", "Return Nexus Menu Bar health, settings, and section counts."),
            tool("menubar_list_items", "List known menu bar items with optional section, running, and query filters.", schema(["section": allSectionEnum, "runningOnly": property("boolean"), "query": property("string")])),
            tool("menubar_set_section", "Move one or more menu bar items to a section.", schema(["itemIDs": stringArray, "itemID": property("string"), "section": sectionEnum, "index": property("integer")], required: ["section"])),
            tool("menubar_reorder_section", "Reorder a menu bar section deterministically (left-to-right).", schema(["section": sectionEnum, "orderedIDs": stringArray, "restartMenuBarAgent": property("boolean")], required: ["section", "orderedIDs"])),
            tool("menubar_update_settings", "Persist selected Nexus Menu Bar settings (appearance, language, reveal mode, temporary reveal duration, auto-hide, trigger style, pause).", schema([
                "engineMode": property("string", enum: HidingEngineMode.allCases.map(\.rawValue)),
                "revealMode": property("string", enum: RevealPresentationMode.allCases.map(\.rawValue)),
                "appearance": property("string", enum: AppAppearanceMode.allCases.map(\.rawValue)),
                "language": property("string", enum: AppLanguageMode.allCases.map(\.rawValue)),
                "triggerIconStyle": property("string", enum: TriggerIconStyle.allCases.map(\.rawValue)),
                "floatingBarDensity": property("string", enum: FloatingBarDensity.allCases.map(\.rawValue)),
                "autoHideEnabled": property("boolean"),
                "autoHideDelaySeconds": property("number"),
                "ephemeralRevealDurationSeconds": property("number"),
                "collapseOnOutsideClick": property("boolean"),
                "isHidingPaused": property("boolean"),
                "allowSystemItemHiding": property("boolean"),
                "newItemsDefaultSection": sectionEnum,
                "preferVisualBoard": property("boolean")
            ])),
            tool("menubar_set_spacing", "Set or reset macOS menu bar item spacing.", schema(["itemSpacing": unionProperty(["integer", "null"]), "selectionPadding": unionProperty(["integer", "null"]), "reset": property("boolean"), "restartMenuBarAgent": property("boolean")])),
            tool("menubar_reveal", "Reveal, collapse, toggle, temporarily promote a hidden item to the top menu bar (activate), or return temporarily shown items (returnTemp).", schema(["action": property("string", enum: ["showHidden", "showAlwaysHidden", "toggleHidden", "collapse", "activate", "returnTemp"]), "itemID": property("string")], required: ["action"])),
            tool("menubar_import_bartender", "Preview or apply Bartender 7 migration.", schema(["apply": property("boolean")])),
            tool("menubar_unblock_app", "Allow a bundle in macOS Control Center.", schema(["bundleID": property("string")], required: ["bundleID"])),
            tool("menubar_backup", "Export or import the Nexus layout JSON.", schema(["action": property("string", enum: ["export", "import"]), "json": property("string")], required: ["action"])),
            tool("menubar_add_spacer", "Add a real draggable blank, divider, or dot status item spacer.", schema(["style": property("string", enum: ["blank", "divider", "dot"]), "width": property("number"), "section": sectionEnum, "index": property("integer")], required: ["style"])),
            tool("menubar_remove_spacer", "Remove a persisted real menu bar spacer.", schema(["itemID": property("string")], required: ["itemID"])),
            tool("menubar_capture_snapshots", "Capture live MenuBarAgent glyph snapshots when Screen Recording is granted.")
        ]
    }

    private func itemValue(_ item: MenuBarItemViewModel) -> [String: Any] {
        ["id": item.id, "displayName": item.record.displayName, "bundleIdentifier": item.record.bundleIdentifier ?? NSNull(), "section": item.record.section.rawValue, "orderIndex": item.record.orderIndex, "isRunning": item.isRunning, "isSpacer": item.record.isSpacer, "spacerStyle": item.record.spacerStyle?.rawValue ?? NSNull(), "spacerWidth": item.record.spacerWidth ?? NSNull(), "isBlockedByControlCenter": item.isBlockedByControlCenter, "bundleSiblingCount": item.bundleSiblingCount]
    }

    private func settingsValue() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(engine.settings), let object = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        return object as? [String: Any] ?? [:]
    }

    private func sectionCounts() -> [String: Int] {
        Dictionary(grouping: engine.items, by: { $0.record.section.rawValue }).mapValues(\.count)
    }

    private func bartenderValue(_ preview: BartenderImportPreview) -> [String: Any] {
        ["sourceExists": preview.sourceExists, "shownCount": preview.shownCount, "hiddenCount": preview.hiddenItems.count, "alwaysHiddenCount": preview.alwaysHiddenItems.count, "deduplicatedAliases": preview.deduplicatedAliases, "blockedByControlCenter": preview.blockedByControlCenter, "notes": preview.notes]
    }

    private func parseSection(_ raw: String?) throws -> MenuBarSection {
        guard let raw, let section = MenuBarSection(rawValue: raw), section != .shown || raw == "shown" else { throw MCPError.invalidArguments("Invalid section") }
        return section
    }

    private func optionalInt(_ value: Any?) -> Int? {
        if value is NSNull { return nil }
        return value as? Int
    }

    private func postReload() {
        DistributedNotificationCenter.default().postNotificationName(
            NexusIPC.reloadNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func postCommand(action: String, itemID: String?) {
        var info: [String: Any] = ["command": action]
        if let itemID { info["itemID"] = itemID }
        DistributedNotificationCenter.default().postNotificationName(
            NexusIPC.commandNotification,
            object: nil,
            userInfo: info,
            deliverImmediately: true
        )
    }

    private func prettyJSON(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private func response(id: Any, result: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "result": result], options: [.sortedKeys])
    }

    private func response(id: Any, errorCode: Int, message: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "error": ["code": errorCode, "message": message]], options: [.sortedKeys])
    }
}

private enum MCPError: Error, LocalizedError {
    case invalidArguments(String)
    case operationFailed(String)
    var errorDescription: String? {
        switch self { case .invalidArguments(let value), .operationFailed(let value): return value }
    }
}
