import AppKit
import NexusMenuBarCore
import Observation

@main
@MainActor
enum NexusMenuBarMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let bundleIdentifier = "dev.nexus.menubar"
    private static let openSettingsNotificationName = Notification.Name("dev.nexus.menubar.openSettings")
    private static let systemThemeChangedNotificationName = Notification.Name("AppleInterfaceThemeChangedNotification")

    private var engine: NexusMenuBarEngine!
    private var settingsWindowController: SettingsWindowController?
    private var floatingPanelController: FloatingRevealPanelController?
    private var statusBarController: StatusBarController?
    private var openSettingsObserver: (any NSObjectProtocol)?
    private var systemThemeObserver: (any NSObjectProtocol)?

    private var isPreviewSettingsLaunch: Bool = false
    private var isShowSettingsLaunch: Bool = false
    private var isObservingEngine: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = Set(CommandLine.arguments)
        isPreviewSettingsLaunch = args.contains("--preview-settings")
        isShowSettingsLaunch = args.contains("--show-settings")

        // Single-instance check for dev.nexus.menubar (skip termination in explicit --preview-settings mode).
        if !isPreviewSettingsLaunch && terminateIfDuplicateInstanceRunning() {
            return
        }

        // Clean LSUIElement menu-bar-only accessory policy.
        NSApp.setActivationPolicy(.accessory)

        engine = NexusMenuBarEngine(safePreviewMode: isPreviewSettingsLaunch)

        applyAppearance(engine.settings.appearance)

        let settingsController = SettingsWindowController(engine: engine)
        self.settingsWindowController = settingsController

        let floatingController = FloatingRevealPanelController(
            engine: engine,
            onOpenSettings: { [weak self] in
                self?.showSettingsWindow(selecting: .layout)
            }
        )
        self.floatingPanelController = floatingController

        let statusController = StatusBarController(
            engine: engine,
            floatingPanelController: floatingController,
            onOpenSettings: { [weak self] tab in
                self?.showSettingsWindow(selecting: tab)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        self.statusBarController = statusController
        floatingController.onVisibilityChanged = { [weak statusController] in
            statusController?.updateAppearanceAndState()
        }

        registerOpenSettingsObserver()
        registerSystemThemeObserver()
        startObservingEngine()

        if isPreviewSettingsLaunch {
            engine.refreshNow()
            showSettingsWindow(selecting: .layout)
        } else {
            engine.start()
            if isShowSettingsLaunch {
                showSettingsWindow(selecting: .layout)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow(selecting: nil)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        isObservingEngine = false
        if let observer = openSettingsObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            openSettingsObserver = nil
        }
        if let observer = systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            systemThemeObserver = nil
        }
        statusBarController?.tearDown()
        // Fail open immediately so MBAssessmentModeAssertion releases all hidden items cleanly.
        engine?.stop()
    }

    // MARK: - Single Instance Handling

    private func terminateIfDuplicateInstanceRunning() -> Bool {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
            .filter { $0.processIdentifier != currentPID && !$0.isTerminated }

        guard !running.isEmpty else { return false }

        DistributedNotificationCenter.default().postNotificationName(
            Self.openSettingsNotificationName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        NSApp.terminate(nil)
        return true
    }

    private func registerOpenSettingsObserver() {
        openSettingsObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.openSettingsNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.showSettingsWindow(selecting: nil)
            }
        }
    }

    private func registerSystemThemeObserver() {
        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.systemThemeChangedNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let engine = self.engine else { return }
                self.applyAppearance(engine.settings.appearance, forceRefreshChrome: true)
                self.statusBarController?.updateAppearanceAndState()
            }
        }
    }

    // MARK: - Window & Reactive Appearance

    private func showSettingsWindow(selecting tab: SettingsTab?) {
        settingsWindowController?.showWindow(selecting: tab)
    }

    private func startObservingEngine() {
        isObservingEngine = true
        observeEngineTick()
    }

    private func observeEngineTick() {
        guard isObservingEngine, let engine else { return }

        withObservationTracking {
            let appearance = engine.settings.appearance
            _ = engine.settings.language
            _ = engine.ephemeralRevealedItemIDs.count
            _ = engine.isRevealingHidden
            _ = engine.isRevealingAlwaysHidden
            _ = engine.settings.isHidingPaused
            _ = engine.settings.revealMode
            _ = engine.settings.triggerIconStyle
            _ = engine.settings.collapseOnOutsideClick
            _ = engine.settings.floatingBarDensity
            _ = engine.hiddenItems.count
            _ = engine.alwaysHiddenItems.count
            _ = engine.health.isBartenderRunning

            applyAppearance(appearance)
            settingsWindowController?.updateWindowSubtitle()
            statusBarController?.updateAppearanceAndState()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeEngineTick()
            }
        }
    }

    private func applyAppearance(_ mode: AppAppearanceMode, forceRefreshChrome: Bool = false) {
        let targetAppearance: NSAppearance?
        switch mode {
        case .system:
            targetAppearance = nil
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        }

        let changed = NSApp.appearance?.name != targetAppearance?.name
        if changed || forceRefreshChrome {
            NSApp.appearance = targetAppearance
            settingsWindowController?.syncAppearance(mode)
            floatingPanelController?.syncAppearance(mode)
        }
    }
}
