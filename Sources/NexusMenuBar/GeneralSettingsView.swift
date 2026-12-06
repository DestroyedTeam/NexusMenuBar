import AppKit
import NexusMenuBarCore
import SwiftUI

private enum EphemeralDurationPreset: Int, CaseIterable, Identifiable, Hashable {
    case s15 = 15
    case s30 = 30
    case s45 = 45
    case s60 = 60
    case s120 = 120

    var id: Int { rawValue }
    var label: String { "\(rawValue)s" }

    static func closest(to seconds: Double) -> Self {
        let target = Int(round(seconds))
        return Self.allCases.min(by: { abs($0.rawValue - target) < abs($1.rawValue - target) }) ?? .s30
    }
}

struct GeneralSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let engine: NexusMenuBarEngine

    @State private var draftSpacing: Int? = nil
    @State private var draftSelectionPadding: Int? = nil
    @State private var hasSyncedSpacingDrafts: Bool = false

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    private var spacingPresets: [(id: String, title: String, value: Int?)] {
        [
            ("default", l10n.t("系统默认", "System Default"), nil),
            ("4", l10n.t("紧凑 (4pt)", "Compact (4pt)"), 4),
            ("6", l10n.t("偏紧 (6pt)", "Tight (6pt)"), 6),
            ("10", l10n.t("均衡 (10pt)", "Balanced (10pt)"), 10),
            ("14", l10n.t("舒展 (14pt)", "Relaxed (14pt)"), 14),
            ("18", l10n.t("宽松 (18pt)", "Wide (18pt)"), 18)
        ]
    }

    private var autoHideEnabledBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.autoHideEnabled },
            set: { newValue in
                engine.settings.autoHideEnabled = newValue
                engine.saveSettings()
            }
        )
    }

    private var autoHideDelayBinding: Binding<Double> {
        Binding(
            get: { min(max(engine.settings.autoHideDelaySeconds, 2.0), 30.0) },
            set: { newValue in
                engine.settings.autoHideDelaySeconds = round(newValue)
                engine.saveSettings()
            }
        )
    }

    private var ephemeralDurationBinding: Binding<EphemeralDurationPreset> {
        Binding(
            get: { EphemeralDurationPreset.closest(to: engine.settings.ephemeralRevealDurationSeconds) },
            set: { newPreset in
                engine.setEphemeralRevealDuration(Double(newPreset.rawValue))
            }
        )
    }

    private var collapseOnOutsideClickBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.collapseOnOutsideClick },
            set: { newValue in
                engine.setCollapseOnOutsideClick(newValue)
            }
        )
    }

    private var floatingBarDensityBinding: Binding<FloatingBarDensity> {
        Binding(
            get: { engine.settings.floatingBarDensity },
            set: { newValue in
                engine.setFloatingBarDensity(newValue)
            }
        )
    }

    private var allowSystemItemHidingBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.allowSystemItemHiding },
            set: { newValue in
                engine.settings.allowSystemItemHiding = newValue
                engine.saveSettings()
            }
        )
    }

    private var newItemsSectionBinding: Binding<MenuBarSection> {
        Binding(
            get: { engine.settings.newItemsDefaultSection },
            set: { newValue in
                engine.settings.newItemsDefaultSection = newValue
                engine.saveSettings()
            }
        )
    }

    private var appearanceBinding: Binding<AppAppearanceMode> {
        Binding(
            get: { engine.settings.appearance },
            set: { newValue in
                engine.setAppearance(newValue)
            }
        )
    }

    private var languageBinding: Binding<AppLanguageMode> {
        Binding(
            get: { engine.settings.language },
            set: { newValue in
                engine.setLanguage(newValue)
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.launchAtLogin },
            set: { newValue in
                engine.setLaunchAtLogin(newValue)
            }
        )
    }

    private var pauseHidingBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.isHidingPaused },
            set: { newValue in
                engine.setHidingPaused(newValue)
            }
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 14) {
                appearanceAndLanguageCard
                revealAndAutoHideCard
                triggerIconAndFloatingBarCard
                menuBarSpacingCard
                hidingEngineCard
            }
            .frame(maxWidth: 740)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if !hasSyncedSpacingDrafts {
                draftSpacing = engine.settings.itemSpacing ?? engine.health.currentItemSpacing
                draftSelectionPadding = engine.settings.selectionPadding ?? engine.health.currentSelectionPadding
                hasSyncedSpacingDrafts = true
            }
        }
        .onChange(of: engine.settings.itemSpacing) { _, newValue in
            draftSpacing = newValue
        }
        .onChange(of: engine.settings.selectionPadding) { _, newValue in
            draftSelectionPadding = newValue
        }
    }

    // MARK: - Appearance & Language Card

    private var appearanceAndLanguageCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(
                    title: l10n.t("外观与语言", "Appearance & Language"),
                    subtitle: l10n.t(
                        "自动跟随 macOS 外观与系统语言，或手动固定界面语言、浅色/深色与启动选项。",
                        "Follow macOS appearance and language automatically, or pin UI language, Light / Dark mode, and startup behavior."
                    ),
                    symbol: "circle.lefthalf.filled"
                )

                // Language 3-mode Segmented Control
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("语言", "Language"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("实时切换全部窗口、悬浮栏与右键菜单语言，无需重启。", "Updates all views, Floating Bar, and menus live without restarting."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    NexusSegmentedControl(
                        options: AppLanguageMode.allCases,
                        selection: languageBinding,
                        title: { l10n.languageOptionTitle($0) }
                    )
                    .fixedSize()
                }

                Divider().opacity(0.5)

                // Theme 3-Mode Appearance Control
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("主题", "Theme"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("立即同步至设置窗口、悬浮栏与系统明暗切换。", "Applies immediately to Settings, Floating Nexus Bar, and live OS theme changes."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    NexusSegmentedControl(
                        options: AppAppearanceMode.allCases,
                        selection: appearanceBinding,
                        title: { l10n.appearanceTitle($0) }
                    )
                    .fixedSize()
                }

                Divider().opacity(0.5)

                // Launch at Login
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("登录时启动", "Launch at Login"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("登录 macOS 时自动在后台启动 Nexus Menu Bar。", "Start Nexus Menu Bar automatically when you sign in to macOS."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(NexusSwitchStyle(showsLabel: false))
                }

                Divider().opacity(0.5)

                // Pause Hiding
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("暂停隐藏（安全恢复）", "Pause Hiding (Fail-Open)"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("临时恢复显示所有被隐藏的图标，同时保留已保存的布局。", "Temporarily restores all hidden icons without discarding your saved layout."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: pauseHidingBinding)
                        .labelsHidden()
                        .toggleStyle(
                            NexusSwitchStyle(
                                activeTint: NexusTokens.warning,
                                activeHighlight: NexusTokens.warning,
                                showsLabel: false
                            )
                        )
                }
            }
        }
    }

    // MARK: - Reveal & Auto-Hide Card

    private var revealAndAutoHideCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(
                    title: l10n.t("展开与自动隐藏", "Reveal & Auto-Hide"),
                    subtitle: l10n.t(
                        "控制点击 Nexus 菜单栏图标时的展开方式、临时顶栏展示时长与自动收起规则。",
                        "Control how hidden items appear when clicking the Nexus menu bar icon, temporary top-bar duration, and auto-hide behavior."
                    ),
                    symbol: "sparkles.rectangle.stack"
                )

                // Reveal Mode Selector
                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.t("展开方式", "Reveal Presentation"))
                        .font(.system(size: 12, weight: .semibold))

                    HStack(spacing: 10) {
                        ForEach(RevealPresentationMode.allCases) { mode in
                            revealModeButton(for: mode)
                        }
                    }
                }

                Divider().opacity(0.5)

                // Temporary Top-Bar Duration (Ephemeral Reveal from Floating Bar)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.t("悬浮栏点击临时展示时长", "Temporary Top-Bar Duration"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(
                                l10n.t(
                                    "点击悬浮栏中的图标时，仅将该图标临时移至顶部菜单栏方便点击，随后自动收回原隐藏区 / 总是隐藏区。",
                                    "Clicking an icon in the Floating Bar temporarily moves ONLY that icon to your top menu bar for easy clicking, then automatically returns it to Hidden / Always Hidden."
                                )
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        NexusSegmentedControl(
                            options: EphemeralDurationPreset.allCases,
                            selection: ephemeralDurationBinding,
                            title: \.label
                        )
                        .fixedSize()
                    }
                }

                Divider().opacity(0.5)

                // Auto-Hide Toggle + Delay Slider
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.t("自动收起已展开图标", "Auto-hide revealed items"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(l10n.t("在无操作一段时间后自动重新隐藏顶栏内联展开的图标。", "Automatically collapse revealed menu bar icons after inactivity."))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: autoHideEnabledBinding)
                            .labelsHidden()
                            .toggleStyle(NexusSwitchStyle(showsLabel: false))
                    }

                    HStack(spacing: 12) {
                        Text(l10n.t("自动收起延迟", "Auto-hide delay"))
                            .font(.system(size: 12))
                            .foregroundStyle(engine.settings.autoHideEnabled ? .primary : .secondary)

                        Slider(value: autoHideDelayBinding, in: 2...30, step: 1)
                            .disabled(!engine.settings.autoHideEnabled)
                            .tint(NexusTokens.brandPrimary)

                        Text("\(Int(round(engine.settings.autoHideDelaySeconds)))s")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(engine.settings.autoHideEnabled ? NexusTokens.accentForeground(for: colorScheme) : .secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .opacity(engine.settings.autoHideEnabled ? 1.0 : 0.5)
                }

                Divider().opacity(0.5)

                // Allow System Item Hiding
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("允许隐藏系统图标", "Allow hiding system items"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("允许隐藏 Wi-Fi、声音、输入法、电池等非强制固定的 macOS 系统项目。", "Permit hiding Wi-Fi, Sound, Input Source, Battery, and other non-pinned macOS items."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: allowSystemItemHidingBinding)
                        .labelsHidden()
                        .toggleStyle(NexusSwitchStyle(showsLabel: false))
                }

                Divider().opacity(0.5)

                // New Items Default Section
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("新发现应用的默认分区", "Default section for newly discovered apps"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("首次检测到新菜单栏图标时自动放入的分区。", "Choose where new menu bar items are placed the first time Nexus detects them."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    let currentDefault = engine.settings.newItemsDefaultSection
                    Menu {
                        ForEach(MenuBarSection.allCases) { section in
                            Button {
                                newItemsSectionBinding.wrappedValue = section
                            } label: {
                                Label(
                                    l10n.sectionTitle(section),
                                    systemImage: section == currentDefault ? "checkmark" : sectionSymbol(for: section)
                                )
                            }
                        }
                    } label: {
                        NexusMenuLabel(
                            title: l10n.sectionTitle(currentDefault),
                            systemImage: sectionSymbol(for: currentDefault),
                            size: .regular,
                            minWidth: 148
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
        }
    }

    private func revealModeButton(for mode: RevealPresentationMode) -> some View {
        let isSelected = engine.settings.revealMode == mode
        let symbol = mode == .inlineMenuBar ? "menubar.arrow.up.rectangle" : "macwindow.on.rectangle"

        return Button {
            withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                engine.setRevealMode(mode)
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isSelected ? NexusTokens.brandPrimary : .secondary)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(l10n.revealModeTitle(mode))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(l10n.revealModeCaption(mode))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.16 : 0.10)
                            : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? NexusTokens.brandPrimary.opacity(0.75) : NexusTokens.controlStroke(for: colorScheme),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.985))
    }

    // MARK: - Trigger Icon & Floating Bar Card

    private var triggerIconAndFloatingBarCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(
                    title: l10n.t("触发图标与悬浮栏", "Trigger Icon & Floating Bar"),
                    subtitle: l10n.t(
                        "自定义 Nexus 菜单栏触发图标样式、悬浮栏网格密度以及点击外部自动收起。",
                        "Customize Nexus Menu Bar's status icon, Floating Bar density, and outside-click collapse."
                    ),
                    symbol: "menubar.dock.rectangle"
                )

                // Visual Selectable Cards for all 5 TriggerIconStyle options
                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.t("菜单栏触发图标", "Menu Bar Trigger Icon"))
                        .font(.system(size: 12, weight: .semibold))

                    HStack(spacing: 8) {
                        ForEach(TriggerIconStyle.allCases) { style in
                            triggerIconCard(for: style)
                        }
                    }
                }

                Divider().opacity(0.5)

                // FloatingBarDensity Segmented Control
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("Nexus 悬浮栏密度", "Floating Nexus Bar Density"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("调整悬浮面板中的图标尺寸与网格间距。", "Adjust tile icon size and grid spacing inside the floating reveal bar."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    NexusSegmentedControl(
                        options: FloatingBarDensity.allCases,
                        selection: floatingBarDensityBinding,
                        title: { l10n.densityTitle($0) }
                    )
                    .fixedSize()
                }

                Divider().opacity(0.5)

                // Collapse on Outside Click Toggle
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("点击菜单栏外部时自动收起", "Collapse when clicking outside menu bar"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(l10n.t("点击菜单栏下方的任意应用窗口（或按 Esc）时立即重新隐藏已展开图标。", "Immediately re-hide revealed icons when clicking into an app below the menu bar (or pressing Escape)."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: collapseOnOutsideClickBinding)
                        .labelsHidden()
                        .toggleStyle(NexusSwitchStyle(showsLabel: false))
                }
            }
        }
    }

    private func triggerIconCard(for style: TriggerIconStyle) -> some View {
        let isSelected = engine.settings.triggerIconStyle == style
        return Button {
            withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                engine.setTriggerIconStyle(style)
            }
        } label: {
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Image(systemName: style.sfSymbol(expanded: false))
                        .font(.system(size: style == .minimalDot ? 11 : 15, weight: .medium))
                        .foregroundStyle(isSelected ? NexusTokens.brandPrimary : .primary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Image(systemName: style.sfSymbol(expanded: true))
                        .font(.system(size: style == .minimalDot ? 11 : 15, weight: .medium))
                        .foregroundStyle(isSelected ? NexusTokens.brandPrimaryHover : .secondary)
                }
                .frame(height: 24)

                Text(l10n.triggerIconTitle(style))
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NexusTokens.brandPrimary : .primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.18 : 0.11)
                            : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelected ? NexusTokens.brandPrimary.opacity(0.8) : NexusTokens.controlStroke(for: colorScheme),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.975))
    }

    // MARK: - Menu Bar Spacing & Padding Card

    private var menuBarSpacingCard: some View {
        let spacingSliderBinding = Binding<Double>(
            get: { Double(draftSpacing ?? 10) },
            set: { newValue in
                draftSpacing = Int(round(newValue))
            }
        )

        let paddingSliderBinding = Binding<Double>(
            get: { Double(draftSelectionPadding ?? 6) },
            set: { newValue in
                draftSelectionPadding = Int(round(newValue))
            }
        )

        let activeSpacingSummary: String = {
            let sp = engine.settings.itemSpacing ?? engine.health.currentItemSpacing
            let pd = engine.settings.selectionPadding ?? engine.health.currentSelectionPadding
            let defaultText = l10n.t("系统默认", "System")
            let spText = sp.map { "\($0)pt" } ?? defaultText
            let pdText = pd.map { "\($0)pt" } ?? defaultText
            return l10n.t("当前：间距 \(spText) · 边距 \(pdText)", "Active: Spacing \(spText) · Padding \(pdText)")
        }()

        return LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    sectionHeader(
                        title: l10n.t("菜单栏间距与边距", "Menu Bar Spacing & Padding"),
                        subtitle: l10n.t(
                            "调节 macOS 全局 NSStatusItemSpacing 与 NSStatusItemSelectionPadding，在刘海右侧容纳更多图标。",
                            "Tune macOS global NSStatusItemSpacing and NSStatusItemSelectionPadding to fit more icons beside the notch."
                        ),
                        symbol: "arrow.left.and.right"
                    )
                    Spacer(minLength: 8)
                    NexusBadgePill(text: activeSpacingSummary, tint: NexusTokens.brandPrimary)
                }

                // Icon Spacing Presets + Live Slider
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l10n.t("图标间距 (NSStatusItemSpacing)", "Icon Spacing (NSStatusItemSpacing)"))
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text(draftSpacing.map { "\($0) pt" } ?? l10n.t("系统默认", "System Default"))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(draftSpacing == nil ? .secondary : NexusTokens.brandPrimary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 6)], spacing: 6) {
                        ForEach(spacingPresets, id: \.id) { preset in
                            let isSelected = draftSpacing == preset.value
                            Button {
                                withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                                    draftSpacing = preset.value
                                }
                            } label: {
                                Text(preset.title)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 26)
                                    .padding(.horizontal, 6)
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(
                                                isSelected
                                                    ? AnyShapeStyle(
                                                        LinearGradient(
                                                            colors: [NexusTokens.brandPrimaryHover, NexusTokens.brandPrimary],
                                                            startPoint: .top,
                                                            endPoint: .bottom
                                                        )
                                                    )
                                                    : AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                                            )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                isSelected
                                                    ? Color.white.opacity(0.24)
                                                    : NexusTokens.controlStroke(for: colorScheme),
                                                lineWidth: 0.75
                                            )
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.97))
                        }
                    }

                    HStack(spacing: 10) {
                        Text("4pt")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Slider(value: spacingSliderBinding, in: 4...24, step: 1)
                            .tint(NexusTokens.brandPrimary)
                        Text("24pt")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.5)

                // Selection Padding Slider
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l10n.t("点击高亮边距 (NSStatusItemSelectionPadding)", "Selection Padding (NSStatusItemSelectionPadding)"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(l10n.t("每个菜单栏图标点击区域内部的水平留白。", "Horizontal highlight padding inside each menu bar icon hitbox."))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        NexusChipToggle(
                            title: l10n.t("系统默认", "System Default"),
                            activeIcon: "checkmark.circle.fill",
                            inactiveIcon: "arrow.counterclockwise",
                            isOn: draftSelectionPadding == nil
                        ) {
                            draftSelectionPadding = nil
                        }

                        Text(draftSelectionPadding.map { "\($0) pt" } ?? l10n.t("默认", "Default"))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(draftSelectionPadding == nil ? .secondary : NexusTokens.accentForeground(for: colorScheme))
                            .frame(width: 52, alignment: .trailing)
                    }

                    HStack(spacing: 10) {
                        Text("2pt")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Slider(value: paddingSliderBinding, in: 2...14, step: 1)
                            .tint(NexusTokens.brandPrimary)
                        Text("14pt")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.5)

                // Action Buttons + Inline Note
                HStack(spacing: 8) {
                    NexusActionButton(
                        l10n.t("应用间距", "Apply Spacing"),
                        systemImage: "checkmark.circle",
                        variant: .secondary,
                        size: .regular
                    ) {
                        engine.applyMenuBarSpacing(
                            spacing: draftSpacing,
                            selectionPadding: draftSelectionPadding,
                            restartMenuBarAgent: false
                        )
                    }

                    NexusActionButton(
                        l10n.t("应用并刷新菜单栏", "Apply & Refresh Bar"),
                        systemImage: "bolt.fill",
                        variant: .primary,
                        size: .regular
                    ) {
                        engine.applyMenuBarSpacing(
                            spacing: draftSpacing,
                            selectionPadding: draftSelectionPadding,
                            restartMenuBarAgent: true
                        )
                    }

                    Spacer()

                    NexusActionButton(
                        l10n.t("恢复默认", "Reset Default"),
                        systemImage: "arrow.counterclockwise",
                        variant: .secondary,
                        size: .regular
                    ) {
                        draftSpacing = nil
                        draftSelectionPadding = nil
                        engine.resetMenuBarSpacing(restartMenuBarAgent: true)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(
                        l10n.t(
                            "「应用间距」静默写入系统偏好并对新启动应用生效；「应用并刷新菜单栏」会重启 MenuBarAgent 使间距变化立即呈现。",
                            "Apply Spacing updates macOS defaults silently for newly started apps; Apply & Refresh Bar restarts MenuBarAgent so spacing changes appear immediately."
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Hiding Engine Card

    private var hidingEngineCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    title: l10n.t("隐藏引擎", "Hiding Engine"),
                    subtitle: l10n.t("选择 Nexus Menu Bar 在 macOS 27 上隐藏菜单栏项目的方式。", "Choose how Nexus Menu Bar hides items on macOS 27."),
                    symbol: "cpu"
                )

                HStack(alignment: .top, spacing: 10) {
                    ForEach(HidingEngineMode.allCases) { mode in
                        engineModeRadioCard(for: mode)
                    }
                }
            }
        }
    }

    private func engineModeRadioCard(for mode: HidingEngineMode) -> some View {
        let isSelected = engine.settings.engineMode == mode
        return Button {
            withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                engine.setEngineMode(mode)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? NexusTokens.brandPrimary : .secondary)

                    Text(l10n.hidingEngineTitle(mode))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 4)

                    if mode == .standardAssessment {
                        NexusBadgePill(text: l10n.t("推荐", "Recommended"), tint: NexusTokens.brandPrimary)
                    } else if !engine.health.hasControlCenterAccess {
                        NexusBadgePill(text: l10n.t("需完全磁盘访问", "Needs FDA"), tint: NexusTokens.warning)
                    }
                }

                Text(l10n.hidingEngineDetail(mode))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 106, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.18 : 0.10)
                            : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelected ? NexusTokens.brandPrimary.opacity(0.75) : NexusTokens.controlStroke(for: colorScheme),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.985))
    }

    private func sectionSymbol(for section: MenuBarSection) -> String {
        switch section {
        case .shown: return "eye.fill"
        case .hidden: return "eye.slash.fill"
        case .alwaysHidden: return "lock.rectangle.stack.fill"
        }
    }

    private func sectionHeader(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NexusTokens.brandPrimary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(NexusTokens.brandAccentSurface)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
