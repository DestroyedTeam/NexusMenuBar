import AppKit
import NexusMenuBarCore
import Observation
import SwiftUI

enum FloatingPanelFilter: String, CaseIterable, Identifiable {
    case hidden
    case alwaysHidden
    case all

    var id: String { rawValue }

    func title(for language: AppLanguageMode) -> String {
        let l10n = L10n(language)
        switch self {
        case .hidden: return l10n.t("隐藏区", "Hidden")
        case .alwaysHidden: return l10n.t("总是隐藏", "Always Hidden")
        case .all: return l10n.t("全部", "All")
        }
    }
}

@MainActor
@Observable
private final class FloatingPanelPresentationState {
    var isPresented: Bool = false
}

/// Non-activating macOS Tahoe Liquid Glass panel anchored directly below the Nexus menu bar item.
@MainActor
final class FloatingRevealPanelController {
    private let engine: NexusMenuBarEngine
    private let onOpenSettings: () -> Void
    private var panel: FloatingKeyablePanel?
    private var presentationState = FloatingPanelPresentationState()
    private var presentationGeneration: UInt64 = 0
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var currentFilter: FloatingPanelFilter = .hidden
    private var anchorScreenRect: CGRect?
    private var lastDismissedAt: Date = .distantPast

    var onVisibilityChanged: (() -> Void)?

    var isVisible: Bool {
        (panel?.isVisible ?? false) && presentationState.isPresented
    }

    init(engine: NexusMenuBarEngine, onOpenSettings: @escaping () -> Void) {
        self.engine = engine
        self.onOpenSettings = onOpenSettings
    }

    func toggle(anchoredTo anchorButton: NSStatusBarButton?, filter: FloatingPanelFilter = .hidden) {
        if isVisible && currentFilter == filter {
            dismiss()
            return
        }
        // Guard against globalClickMonitor dismissing on the same mouseDown that toggled the status item.
        if Date().timeIntervalSince(lastDismissedAt) < 0.18 && currentFilter == filter {
            return
        }
        show(anchoredTo: anchorButton, filter: filter)
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        guard let panel else { return }
        let targetAppearance: NSAppearance?
        switch mode {
        case .system:
            targetAppearance = nil
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        }
        panel.appearance = targetAppearance
        panel.contentView?.needsDisplay = true
        panel.invalidateShadow()
    }

    func show(anchoredTo anchorButton: NSStatusBarButton?, filter: FloatingPanelFilter = .hidden) {
        currentFilter = filter
        presentationGeneration &+= 1
        let size = panelSize(for: engine.settings.floatingBarDensity)

        let panel = ensurePanel(width: size.width, height: size.height)
        syncAppearance(engine.settings.appearance)
        presentationState.isPresented = false

        let rootView = FloatingRevealContentView(
            engine: engine,
            presentationState: presentationState,
            initialFilter: filter,
            panelSize: size,
            onActivate: { [weak self] itemID, rightClick in
                self?.dismiss(immediately: true)
                Task { @MainActor [weak self] in
                    // Yield briefly so the non-activating floating panel finishes ordering out before
                    // MenuBarAgent receives the click and opens the target app's popover.
                    try? await Task.sleep(for: .milliseconds(45))
                    self?.engine.activateItem(itemID: itemID, rightClick: rightClick)
                }
            },
            onOpenSettings: { [weak self] in
                self?.dismiss()
                self?.onOpenSettings()
            },
            onDismiss: { [weak self] in
                self?.dismiss()
            }
        )
        panel.contentView = NSHostingView(rootView: rootView)

        position(panel: panel, relativeTo: anchorButton, size: size)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        panel.makeKey()

        installEventMonitors()

        let expectedGen = presentationGeneration
        Task { @MainActor [weak self] in
            guard let self, self.presentationGeneration == expectedGen else { return }
            self.presentationState.isPresented = true
            self.onVisibilityChanged?()
        }
    }

    func dismiss(immediately: Bool = false) {
        let wasVisible = (panel?.isVisible ?? false) || presentationState.isPresented
        removeEventMonitors()
        presentationGeneration &+= 1
        let dismissGen = presentationGeneration

        presentationState.isPresented = false
        if wasVisible {
            lastDismissedAt = Date()
            onVisibilityChanged?()
        }

        guard let panel, panel.isVisible else {
            self.panel?.contentView = nil
            return
        }

        if immediately || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            panel.contentView = nil
        } else {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard let self, self.presentationGeneration == dismissGen else { return }
                self.panel?.orderOut(nil)
                self.panel?.contentView = nil
            }
        }
    }

    private func panelSize(for density: FloatingBarDensity) -> NSSize {
        switch density {
        case .compact:
            return NSSize(width: 382, height: 310)
        case .standard:
            return NSSize(width: 404, height: 332)
        case .airy:
            return NSSize(width: 444, height: 364)
        }
    }

    private func ensurePanel(width: CGFloat, height: CGFloat) -> FloatingKeyablePanel {
        if let existing = panel {
            return existing
        }
        let created = FloatingKeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.isMovableByWindowBackground = false
        created.hidesOnDeactivate = false
        created.animationBehavior = .none
        self.panel = created
        return created
    }

    private func position(panel: NSPanel, relativeTo anchorButton: NSStatusBarButton?, size: NSSize) {
        // Always prefer the screen containing the actual mouse click so dual-monitor setups open under the clicked bar.
        let mouseLocation = NSEvent.mouseLocation
        let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
        let screen = mouseScreen ?? anchorButton?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let screenFrame = screen?.frame ?? visibleFrame

        var originX = mouseLocation.x - (size.width / 2.0)
        var originY = visibleFrame.maxY - size.height - 6
        anchorScreenRect = CGRect(x: mouseLocation.x - 24, y: visibleFrame.maxY - 6, width: 48, height: 48)

        if let button = anchorButton, let buttonWindow = button.window {
            let buttonRectInWindow = button.convert(button.bounds, to: nil)
            let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)
            if screenFrame.contains(CGPoint(x: buttonScreenRect.midX, y: buttonScreenRect.midY)) {
                originX = buttonScreenRect.midX - (size.width / 2.0)
                originY = buttonScreenRect.minY - size.height - 6
                anchorScreenRect = buttonScreenRect.insetBy(dx: -8, dy: -8)
            }
        }

        let minX = screenFrame.minX + 10
        let maxX = screenFrame.maxX - size.width - 10
        let clampedX = min(max(originX, minX), max(minX, maxX))

        let minY = visibleFrame.minY + 10
        let maxY = visibleFrame.maxY - size.height - 4
        let clampedY = min(max(originY, minY), max(minY, maxY))

        panel.setFrame(NSRect(x: round(clampedX), y: round(clampedY), width: size.width, height: size.height), display: true)
    }

    private func installEventMonitors() {
        removeEventMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let mouseLocation = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                if let anchor = self.anchorScreenRect, anchor.contains(mouseLocation) {
                    return
                }
                if !panel.frame.contains(mouseLocation) {
                    self.dismiss()
                }
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let mouseLocation = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                if let anchor = self.anchorScreenRect, anchor.contains(mouseLocation) {
                    return
                }
                if !panel.frame.contains(mouseLocation) {
                    self.dismiss()
                }
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor [weak self] in
                    self?.dismiss()
                }
                return nil
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}

private final class FloatingKeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct FloatingRevealContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    let engine: NexusMenuBarEngine
    let presentationState: FloatingPanelPresentationState
    let panelSize: NSSize
    let onActivate: (String, Bool) -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    @State private var selectedFilter: FloatingPanelFilter
    @State private var searchText: String = ""
    @State private var showInactiveApps: Bool = false

    init(
        engine: NexusMenuBarEngine,
        presentationState: FloatingPanelPresentationState,
        initialFilter: FloatingPanelFilter,
        panelSize: NSSize,
        onActivate: @escaping (String, Bool) -> Void,
        onOpenSettings: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.engine = engine
        self.presentationState = presentationState
        self.panelSize = panelSize
        self.onActivate = onActivate
        self.onOpenSettings = onOpenSettings
        self.onDismiss = onDismiss
        self._selectedFilter = State(initialValue: initialFilter)
    }

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    private var density: FloatingBarDensity {
        engine.settings.floatingBarDensity
    }

    private var gridSpacing: CGFloat {
        CGFloat(density.gridSpacing)
    }

    private var tileIconSize: CGFloat {
        CGFloat(density.tileIconSize)
    }

    private var columns: [GridItem] {
        let minWidth: CGFloat
        let maxWidth: CGFloat
        switch density {
        case .compact:
            minWidth = 68
            maxWidth = 78
        case .standard:
            minWidth = 82
            maxWidth = 94
        case .airy:
            minWidth = 96
            maxWidth = 112
        }
        return [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: gridSpacing)]
    }

    private var filteredItems: [MenuBarItemViewModel] {
        let base: [MenuBarItemViewModel]
        switch selectedFilter {
        case .hidden:
            base = engine.hiddenItems
        case .alwaysHidden:
            base = engine.alwaysHiddenItems
        case .all:
            base = engine.hiddenItems + engine.alwaysHiddenItems + engine.shownItems
        }

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter { item in
            item.record.displayName.lowercased().contains(trimmed)
                || MenuBarModuleMetadata.cleanDisplayName(for: item.record).lowercased().contains(trimmed)
                || MenuBarModuleMetadata.shortTileLabel(for: item.record, language: engine.settings.language).lowercased().contains(trimmed)
                || (item.record.bundleIdentifier?.lowercased().contains(trimmed) ?? false)
                || item.record.id.lowercased().contains(trimmed)
        }
    }

    private var activeFilteredItems: [MenuBarItemViewModel] {
        filteredItems.filter { $0.isRunning || $0.record.isSpacer }
    }

    private var inactiveFilteredItems: [MenuBarItemViewModel] {
        filteredItems.filter { !$0.isRunning && !$0.record.isSpacer }
    }

    private var isInactiveSectionExpanded: Bool {
        showInactiveApps
            || activeFilteredItems.isEmpty
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var springMotion: Animation {
        reduceMotion
            ? .easeOut(duration: NexusTokens.reducedDuration)
            : .spring(response: 0.24, dampingFraction: 0.84)
    }

    var body: some View {
        VStack(spacing: 10) {
            // Search + Unified Settings & Close Header
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(l10n.t("搜索菜单栏图标…", "Search menu bar items…"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NexusTokens.controlStroke(for: colorScheme), lineWidth: 0.75)
                )

                NexusIconButton(
                    systemImage: "gearshape",
                    dimension: 28,
                    iconSize: 12.5
                ) {
                    onOpenSettings()
                }
                .help(l10n.t("打开布局与设置", "Open Layout & Settings"))

                NexusIconButton(
                    systemImage: "xmark",
                    dimension: 28,
                    iconSize: 10.5
                ) {
                    onDismiss()
                }
                .help(l10n.t("关闭悬浮栏 (Esc)", "Close Floating Bar (Esc)"))
            }

            // Unified Liquid Glass Section Filter Segmented Bar
            HStack(spacing: 6) {
                NexusSegmentedControl(
                    options: FloatingPanelFilter.allCases,
                    selection: $selectedFilter,
                    title: { $0.title(for: engine.settings.language) },
                    badgeCount: countFor
                )
                Spacer(minLength: 0)
            }

            // Density-Aware Symmetric Item Grid (Active apps first; Inactive/unlaunched apps isolated in collapsible section)
            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(emptyMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        if !activeFilteredItems.isEmpty {
                            LazyVGrid(columns: columns, spacing: gridSpacing) {
                                ForEach(activeFilteredItems) { item in
                                    FloatingItemTile(
                                        item: item,
                                        iconSize: tileIconSize,
                                        density: density,
                                        isTemporarilyInBar: engine.ephemeralRevealedItemIDs[item.id] != nil,
                                        language: engine.settings.language,
                                        onTap: {
                                            onActivate(item.id, false)
                                        },
                                        onRightClickOpen: {
                                            onActivate(item.id, true)
                                        },
                                        onReturnTemp: {
                                            engine.returnEphemeralItem(itemID: item.id)
                                        }
                                    )
                                }
                            }
                        }

                        if !inactiveFilteredItems.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                Button {
                                    withAnimation(springMotion) {
                                        showInactiveApps.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: isInactiveSectionExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 10)
                                        Image(systemName: "moon.zzz")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text(
                                            l10n.t(
                                                "未激活应用 (\(inactiveFilteredItems.count))",
                                                "Inactive Apps (\(inactiveFilteredItems.count))"
                                            )
                                        )
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)

                                        Spacer(minLength: 4)

                                        Text(l10n.t("点击可启动", "Click to launch"))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(NexusTokens.subtleStroke(for: colorScheme), lineWidth: 0.75)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.99))

                                if isInactiveSectionExpanded {
                                    LazyVGrid(columns: columns, spacing: gridSpacing) {
                                        ForEach(inactiveFilteredItems) { item in
                                            FloatingItemTile(
                                                item: item,
                                                iconSize: tileIconSize,
                                                density: density,
                                                isTemporarilyInBar: false,
                                                language: engine.settings.language,
                                                onTap: {
                                                    onActivate(item.id, false)
                                                },
                                                onRightClickOpen: {
                                                    onActivate(item.id, true)
                                                },
                                                onReturnTemp: {}
                                            )
                                            .opacity(0.82)
                                        }
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                            .padding(.top, activeFilteredItems.isEmpty ? 0 : 4)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Footer
            let tempCount = engine.ephemeralRevealedItemIDs.count
            HStack(spacing: 8) {
                if tempCount > 0 {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(NexusTokens.brandPrimaryHover)
                            .frame(width: 6, height: 6)
                        NexusActionButton(
                            l10n.t("收回临时图标 (\(tempCount))", "Return Temp (\(tempCount))"),
                            systemImage: "arrow.uturn.backward.circle",
                            variant: .secondary,
                            size: .mini
                        ) {
                            engine.returnEphemeralItemsNow()
                        }
                    }
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(engine.settings.isHidingPaused ? NexusTokens.warning : NexusTokens.live)
                            .frame(width: 6, height: 6)
                        Text(
                            engine.settings.isHidingPaused
                                ? l10n.t("隐藏已暂停", "Hiding Paused")
                                : l10n.t("点击即移至顶栏并打开菜单", "Click to show & open menu")
                        )
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text(
                    tempCount > 0
                        ? l10n.t("Esc 关闭", "Esc to close")
                        : "\(l10n.densityTitle(density)) • \(l10n.t("Esc 关闭", "Esc to close"))"
                )
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: panelSize.width, height: panelSize.height)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
            } else {
                VisualEffectBackground(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    state: .active,
                    cornerRadius: NexusTokens.radiusPanel
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
                .strokeBorder(
                    NexusTokens.glassRim(
                        for: colorScheme,
                        highContrast: colorSchemeContrast == .increased
                    ),
                    lineWidth: 1
                )
        }
        .scaleEffect(presentationState.isPresented ? 1.0 : (reduceMotion ? 1.0 : 0.94), anchor: .top)
        .offset(y: presentationState.isPresented ? 0 : (reduceMotion ? 0 : -6))
        .opacity(presentationState.isPresented ? 1.0 : 0.0)
        .animation(springMotion, value: presentationState.isPresented)
    }

    private func countFor(_ filter: FloatingPanelFilter) -> Int {
        switch filter {
        case .hidden: return engine.hiddenItems.filter { $0.isRunning || $0.record.isSpacer }.count
        case .alwaysHidden: return engine.alwaysHiddenItems.filter { $0.isRunning || $0.record.isSpacer }.count
        case .all: return engine.items.filter { $0.isRunning || $0.record.isSpacer }.count
        }
    }

    private var emptyMessage: String {
        if !searchText.isEmpty {
            return l10n.t("未找到匹配“\(searchText)”的项目", "No items matching \"\(searchText)\"")
        }
        switch selectedFilter {
        case .hidden:
            return l10n.t(
                "隐藏区暂无图标。\n请在设置中将图标拖入隐藏区。",
                "No hidden items yet.\nMove items to Hidden in Settings."
            )
        case .alwaysHidden:
            return l10n.t("总是隐藏区暂无图标。", "No Always Hidden items.")
        case .all:
            return l10n.t("暂未发现菜单栏图标。", "No menu bar items discovered yet.")
        }
    }
}

private struct FloatingItemTile: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: MenuBarItemViewModel
    let iconSize: CGFloat
    let density: FloatingBarDensity
    let isTemporarilyInBar: Bool
    let language: AppLanguageMode
    let onTap: () -> Void
    let onRightClickOpen: () -> Void
    let onReturnTemp: () -> Void

    @State private var isHovered: Bool = false

    private var l10n: L10n {
        L10n(language)
    }

    private var tileTitle: String {
        MenuBarModuleMetadata.shortTileLabel(for: item.record, language: language)
    }

    private var verticalPadding: CGFloat {
        switch density {
        case .compact: return 6
        case .standard: return 8
        case .airy: return 11
        }
    }

    private var horizontalPadding: CGFloat {
        switch density {
        case .compact: return 5
        case .standard: return 6
        case .airy: return 8
        }
    }

    private var labelFontSize: CGFloat {
        switch density {
        case .compact: return 10.5
        case .standard: return 11
        case .airy: return 11.5
        }
    }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: density == .compact ? 4 : 6) {
                    ZStack(alignment: .bottomTrailing) {
                        ItemIconView(item: item, size: iconSize)
                        Circle()
                            .fill(isTemporarilyInBar ? NexusTokens.brandPrimaryHover : (item.isRunning ? NexusTokens.live : NexusTokens.offline))
                            .frame(width: 7.5, height: 7.5)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.2)
                            )
                            .offset(x: 2, y: 2)
                    }

                    Text(tileTitle)
                        .font(.system(size: labelFontSize, weight: .medium))
                        .foregroundStyle(item.isRunning ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .frame(maxWidth: .infinity)

                if isTemporarilyInBar {
                    Text(l10n.t("顶栏中", "In Bar"))
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [NexusTokens.brandPrimaryHover, NexusTokens.brandPrimary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5)
                        )
                        .padding(.top, 3)
                        .padding(.trailing, 3)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isHovered
                            ? NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.24 : 0.16)
                            : (isTemporarilyInBar
                                ? NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.14 : 0.09)
                                : Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        (isHovered || isTemporarilyInBar)
                            ? NexusTokens.brandPrimaryHover.opacity(isHovered ? 0.72 : 0.56)
                            : NexusTokens.subtleStroke(for: colorScheme),
                        lineWidth: (isHovered || isTemporarilyInBar) ? 1 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(isHovered ? 1.02 : 1.0)
            .animation(
                reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
                value: isHovered
            )
        }
        .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.96))
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button(l10n.t("移至顶栏并左键打开菜单", "Show in Bar & Left-Click Menu")) {
                onTap()
            }
            Button(l10n.t("移至顶栏并右键打开菜单", "Show in Bar & Right-Click Menu")) {
                onRightClickOpen()
            }
            if isTemporarilyInBar {
                Divider()
                Button(l10n.t("立即收回原分区", "Return to Original Section")) {
                    onReturnTemp()
                }
            }
        }
        .help(tileTooltip)
    }

    private var tileTooltip: String {
        var parts = [MenuBarModuleMetadata.cleanDisplayName(for: item.record)]
        parts.append(item.isRunning ? l10n.t("运行中", "Running") : l10n.t("未激活 • 点击启动应用", "Inactive • Click to launch app"))
        if isTemporarilyInBar {
            parts.append(
                l10n.t(
                    "当前已临时固定在顶部菜单栏中，倒计时结束后自动收回",
                    "Currently pinned temporarily in the top menu bar — auto-returns after timer"
                )
            )
        }
        if item.isBlockedByControlCenter {
            parts.append(l10n.t("已被 macOS 控制中心拦截", "Blocked by macOS Control Center"))
        }
        return parts.joined(separator: " • ")
    }
}
