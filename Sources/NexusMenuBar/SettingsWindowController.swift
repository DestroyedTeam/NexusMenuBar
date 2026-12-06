import AppKit
import NexusMenuBarCore
import Observation
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable, Hashable {
    case layout
    case general
    case diagnostics

    var id: String { rawValue }

    func title(for language: AppLanguageMode) -> String {
        let l10n = L10n(language)
        switch self {
        case .layout: return l10n.t("布局", "Layout")
        case .general: return l10n.t("通用", "General")
        case .diagnostics: return l10n.t("诊断与导入", "Diagnostics & Import")
        }
    }

    var systemImage: String {
        switch self {
        case .layout: return "square.grid.2x2"
        case .general: return "gearshape"
        case .diagnostics: return "stethoscope"
        }
    }
}

@MainActor
@Observable
final class SettingsNavigationState {
    var selectedTab: SettingsTab = .layout
    var keepOnTop: Bool = true
}

/// Manages the single native macOS Tahoe Settings window (`880 × 640`, min `740 × 520`).
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let engine: NexusMenuBarEngine
    private let navigation = SettingsNavigationState()

    init(engine: NexusMenuBarEngine) {
        self.engine = engine

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Nexus Menu Bar"
        window.subtitle = engine.isSafePreviewMode
            ? L10n.t(engine.settings.language, zh: "安全预览", en: "Safe Preview")
            : navigation.selectedTab.title(for: engine.settings.language)
        window.minSize = NSSize(width: 740, height: 520)
        window.setContentSize(NSSize(width: 880, height: 640))
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.canHide = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.level = navigation.keepOnTop ? .floating : .normal
        window.toolbarStyle = .unified
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .visible
        window.backgroundColor = .clear
        window.isOpaque = false
        window.setFrameAutosaveName("NexusMenuBarSettingsWindow")

        super.init(window: window)
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setKeepOnTop(_ enabled: Bool) {
        navigation.keepOnTop = enabled
        window?.level = enabled ? .floating : .normal
    }

    func updateWindowSubtitle() {
        guard let window else { return }
        let lang = engine.settings.language
        window.subtitle = engine.isSafePreviewMode
            ? L10n.t(lang, zh: "安全预览", en: "Safe Preview")
            : navigation.selectedTab.title(for: lang)
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        guard let window else { return }
        let targetAppearance: NSAppearance?
        switch mode {
        case .system:
            targetAppearance = nil
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        }
        window.appearance = targetAppearance
        window.contentView?.needsDisplay = true
        window.invalidateShadow()
    }

    func showWindow(selecting tab: SettingsTab? = nil) {
        if let tab {
            navigation.selectedTab = tab
        }
        guard let window else { return }

        // Temporarily switch to a regular app while the Settings/Layout window is open so
        // Nexus Menu Bar has a Dock icon and Cmd+Tab entry and can never get lost behind other apps.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }

        if !(window.contentView is NSHostingView<SettingsWindowView>) {
            let rootView = SettingsWindowView(
                engine: engine,
                navigation: navigation,
                onToggleKeepOnTop: { [weak self] enabled in
                    self?.setKeepOnTop(enabled)
                },
                onTabChanged: { [weak self] _ in
                    self?.updateWindowSubtitle()
                }
            )
            window.contentView = NSHostingView(rootView: rootView)
        }

        syncAppearance(engine.settings.appearance)
        updateWindowSubtitle()
        window.level = navigation.keepOnTop ? .floating : .normal
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        if !window.isVisible {
            window.center()
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        // Release the SwiftUI hosting view while closed so zero background layout transactions run,
        // reset window level, and return cleanly to a zero-Dock menu bar accessory app.
        window?.contentView = nil
        window?.level = .normal
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
