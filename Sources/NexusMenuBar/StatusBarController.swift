import AppKit
import NexusMenuBarCore

/// Manages the native macOS menu bar trigger (`NSStatusItem`), outside-click auto-collapse monitors,
/// and the right-click context menu.
@MainActor
final class StatusBarController: NSObject {
    private let engine: NexusMenuBarEngine
    private let floatingPanelController: FloatingRevealPanelController
    private let onOpenSettings: (SettingsTab?) -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem
    private var globalOutsideClickMonitor: Any?
    private var localOutsideClickMonitor: Any?
    private var localEscapeKeyMonitor: Any?

    /// Height of the top menu bar band (pt) where clicks stay active so users can interact with revealed icons.
    private static let menuBarBandHeight: CGFloat = 48.0

    init(
        engine: NexusMenuBarEngine,
        floatingPanelController: FloatingRevealPanelController,
        onOpenSettings: @escaping (SettingsTab?) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.engine = engine
        self.floatingPanelController = floatingPanelController
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem.autosaveName = "NexusMenuBarTrigger"
        super.init()

        configureButton()
        updateAppearanceAndState()
    }

    func tearDown() {
        removeOutsideClickMonitors()
        floatingPanelController.dismiss()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func updateAppearanceAndState() {
        syncOutsideClickMonitors()

        guard let button = statusItem.button else { return }

        let isExpanded = engine.isRevealingHidden
            || engine.isRevealingAlwaysHidden
            || floatingPanelController.isVisible

        let iconStyle = engine.settings.triggerIconStyle
        let symbolName = iconStyle.sfSymbol(expanded: isExpanded)
        let pointSize: CGFloat = iconStyle == .minimalDot ? 10.5 : 14.0
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)

        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Nexus Menu Bar")?
            .withSymbolConfiguration(config) {
            image.isTemplate = true
            button.image = image
        }

        button.alphaValue = engine.settings.isHidingPaused ? 0.45 : 1.0

        let l10n = L10n(engine.settings.language)
        var tooltipLines = ["Nexus Menu Bar"]
        if engine.isSafePreviewMode {
            tooltipLines.append(l10n.t("安全预览模式", "Safe Preview Mode"))
        } else if engine.settings.isHidingPaused {
            tooltipLines.append(l10n.t("隐藏已暂停", "Hiding Paused"))
        } else if isExpanded {
            tooltipLines.append(l10n.t("点击收起已展开的图标", "Click to collapse revealed items"))
        } else {
            let modeLabel = l10n.revealModeTitle(engine.settings.revealMode)
            tooltipLines.append(
                l10n.t(
                    "左键（\(modeLabel)）：隐藏区 (\(engine.hiddenItems.count)) • Option-点击：总是隐藏 (\(engine.alwaysHiddenItems.count))",
                    "Left-click (\(modeLabel)): Hidden (\(engine.hiddenItems.count)) • Option-click: Always Hidden (\(engine.alwaysHiddenItems.count))"
                )
            )
        }
        let tempCount = engine.ephemeralRevealedItemIDs.count
        if tempCount > 0 {
            tooltipLines.append(
                l10n.t(
                    "顶栏临时展示中：\(tempCount) 个图标",
                    "Temporarily in top bar: \(tempCount) \(tempCount == 1 ? "item" : "items")"
                )
            )
        }
        tooltipLines.append(l10n.t("右键：菜单与设置", "Right-click: Menu & Settings"))
        button.toolTip = tooltipLines.joined(separator: "\n")
        button.needsDisplay = true
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        // Trigger on mouseDown so macOS 27 MenuBarAgent reflows never swallow mouseUp.
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.imagePosition = .imageOnly
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            handlePrimaryClick(optionPressed: false)
            return
        }

        let isRightClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))

        if isRightClick {
            floatingPanelController.dismiss()
            showContextMenu(from: sender)
            return
        }

        let optionPressed = event.modifierFlags.contains(.option)
        handlePrimaryClick(optionPressed: optionPressed)
    }

    private func handlePrimaryClick(optionPressed: Bool) {
        switch engine.settings.revealMode {
        case .floatingPanel:
            if engine.isRevealingHidden || engine.isRevealingAlwaysHidden {
                engine.collapseRevealedItems()
            }
            let filter: FloatingPanelFilter = optionPressed ? .alwaysHidden : .hidden
            floatingPanelController.toggle(anchoredTo: statusItem.button, filter: filter)

        case .inlineMenuBar:
            floatingPanelController.dismiss()
            if engine.isRevealingHidden || engine.isRevealingAlwaysHidden {
                if optionPressed && !engine.isRevealingAlwaysHidden {
                    engine.toggleRevealAlwaysHidden()
                } else {
                    // Always collapse immediately on click rather than waiting for auto-hide timer.
                    engine.collapseRevealedItems()
                }
            } else {
                if optionPressed {
                    engine.toggleRevealAlwaysHidden()
                } else {
                    engine.toggleRevealHidden()
                }
            }
        }
        updateAppearanceAndState()
    }

    // MARK: - Outside-Click & Escape Collapse Monitors

    private func syncOutsideClickMonitors() {
        let shouldMonitor = engine.settings.collapseOnOutsideClick
            && (engine.isRevealingHidden || engine.isRevealingAlwaysHidden)

        if shouldMonitor {
            installOutsideClickMonitorsIfNeeded()
        } else {
            removeOutsideClickMonitors()
        }
    }

    private func installOutsideClickMonitorsIfNeeded() {
        if globalOutsideClickMonitor == nil {
            globalOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                let location = NSEvent.mouseLocation
                Task { @MainActor [weak self] in
                    self?.handlePotentialOutsideClick(at: location)
                }
            }
        }

        if localOutsideClickMonitor == nil {
            localOutsideClickMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                let location = NSEvent.mouseLocation
                Task { @MainActor [weak self] in
                    self?.handlePotentialOutsideClick(at: location)
                }
                return event
            }
        }

        if localEscapeKeyMonitor == nil {
            localEscapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                guard event.keyCode == 53 else { return event } // Escape key
                Task { @MainActor [weak self] in
                    guard let self,
                          self.engine.isRevealingHidden || self.engine.isRevealingAlwaysHidden else {
                        return
                    }
                    self.engine.collapseRevealedItems()
                    self.updateAppearanceAndState()
                }
                return nil
            }
        }
    }

    private func removeOutsideClickMonitors() {
        if let monitor = globalOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalOutsideClickMonitor = nil
        }
        if let monitor = localOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            localOutsideClickMonitor = nil
        }
        if let monitor = localEscapeKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localEscapeKeyMonitor = nil
        }
    }

    private func handlePotentialOutsideClick(at screenPoint: NSPoint) {
        guard engine.settings.collapseOnOutsideClick,
              engine.isRevealingHidden || engine.isRevealingAlwaysHidden else {
            removeOutsideClickMonitors()
            return
        }

        guard isPointBelowMenuBar(screenPoint) else {
            return
        }

        engine.collapseRevealedItems()
        updateAppearanceAndState()
    }

    private func isPointBelowMenuBar(_ point: NSPoint) -> Bool {
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) })
            ?? statusItem.button?.window?.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = activeScreen else { return true }
        return point.y < (screen.frame.maxY - Self.menuBarBandHeight)
    }

    // MARK: - Context Menu

    private func showContextMenu(from button: NSStatusBarButton) {
        let l10n = L10n(engine.settings.language)
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Return Temporarily Shown Items (when any are pinned in the top menu bar)
        let tempCount = engine.ephemeralRevealedItemIDs.count
        if tempCount > 0 {
            let returnTempItem = NSMenuItem(
                title: l10n.t("立即收回临时图标 (\(tempCount))", "Return Temp Items (\(tempCount))"),
                action: #selector(menuReturnTempItems),
                keyEquivalent: ""
            )
            returnTempItem.target = self
            returnTempItem.image = NSImage(
                systemSymbolName: "arrow.uturn.backward.circle.fill",
                accessibilityDescription: nil
            )
            menu.addItem(returnTempItem)
            menu.addItem(.separator())
        }

        // Show / Hide Hidden Items
        let hiddenTitle = engine.isRevealingHidden
            ? l10n.t("收起隐藏区图标", "Hide Hidden Items")
            : l10n.t("显示隐藏区图标 (\(engine.hiddenItems.count))", "Show Hidden Items (\(engine.hiddenItems.count))")
        let toggleHiddenItem = NSMenuItem(
            title: hiddenTitle,
            action: #selector(menuToggleHidden),
            keyEquivalent: ""
        )
        toggleHiddenItem.target = self
        toggleHiddenItem.image = NSImage(
            systemSymbolName: engine.isRevealingHidden ? "eye.slash" : "eye",
            accessibilityDescription: nil
        )
        menu.addItem(toggleHiddenItem)

        // Show / Hide Always Hidden
        let alwaysHiddenTitle = engine.isRevealingAlwaysHidden
            ? l10n.t("收起总是隐藏图标", "Hide Always Hidden Items")
            : l10n.t("显示总是隐藏 (\(engine.alwaysHiddenItems.count))", "Show Always Hidden (\(engine.alwaysHiddenItems.count))")
        let toggleAlwaysHiddenItem = NSMenuItem(
            title: alwaysHiddenTitle,
            action: #selector(menuToggleAlwaysHidden),
            keyEquivalent: ""
        )
        toggleAlwaysHiddenItem.target = self
        toggleAlwaysHiddenItem.image = NSImage(
            systemSymbolName: "sparkles.rectangle.stack",
            accessibilityDescription: nil
        )
        menu.addItem(toggleAlwaysHiddenItem)

        // Quick toggle between Inline Menu Bar & Floating Nexus Bar
        let isInline = engine.settings.revealMode == .inlineMenuBar
        let revealModeToggleItem = NSMenuItem(
            title: isInline
                ? l10n.t("切换为 Nexus 悬浮栏", "Switch to Floating Nexus Bar")
                : l10n.t("切换为顶栏内联展开", "Switch to Inline Menu Bar"),
            action: #selector(menuToggleRevealMode),
            keyEquivalent: ""
        )
        revealModeToggleItem.target = self
        revealModeToggleItem.image = NSImage(
            systemSymbolName: isInline ? "macwindow.on.rectangle" : "menubar.arrow.up.rectangle",
            accessibilityDescription: nil
        )
        menu.addItem(revealModeToggleItem)

        menu.addItem(.separator())

        // Layout & Settings
        let settingsItem = NSMenuItem(
            title: l10n.t("布局与设置…", "Layout & Settings…"),
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        // Import from Bartender 7
        let importItem = NSMenuItem(
            title: l10n.t("从 Bartender 7 导入…", "Import from Bartender 7…"),
            action: #selector(menuOpenBartenderImport),
            keyEquivalent: ""
        )
        importItem.target = self
        importItem.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
        menu.addItem(importItem)

        menu.addItem(.separator())

        // Pause / Resume Hiding
        let pauseTitle = engine.settings.isHidingPaused
            ? l10n.t("恢复隐藏", "Resume Hiding")
            : l10n.t("暂停隐藏", "Pause Hiding")
        let pauseItem = NSMenuItem(
            title: pauseTitle,
            action: #selector(menuTogglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        pauseItem.image = NSImage(
            systemSymbolName: engine.settings.isHidingPaused ? "play.circle" : "pause.circle",
            accessibilityDescription: nil
        )
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        // Quit
        let quitItem = NSMenuItem(
            title: l10n.t("退出 Nexus Menu Bar", "Quit Nexus Menu Bar"),
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuReturnTempItems() {
        engine.returnEphemeralItemsNow()
        updateAppearanceAndState()
    }

    @objc private func menuToggleHidden() {
        handlePrimaryClick(optionPressed: false)
    }

    @objc private func menuToggleAlwaysHidden() {
        handlePrimaryClick(optionPressed: true)
    }

    @objc private func menuToggleRevealMode() {
        floatingPanelController.dismiss()
        if engine.isRevealingHidden || engine.isRevealingAlwaysHidden {
            engine.collapseRevealedItems()
        }
        let nextMode: RevealPresentationMode = engine.settings.revealMode == .inlineMenuBar
            ? .floatingPanel
            : .inlineMenuBar
        engine.setRevealMode(nextMode)
        updateAppearanceAndState()
    }

    @objc private func menuOpenSettings() {
        onOpenSettings(.layout)
    }

    @objc private func menuOpenBartenderImport() {
        onOpenSettings(.diagnostics)
    }

    @objc private func menuTogglePause() {
        engine.setHidingPaused(!engine.settings.isHidingPaused)
        updateAppearanceAndState()
    }

    @objc private func menuQuit() {
        onQuit()
    }
}
