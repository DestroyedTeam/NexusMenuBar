import AppKit
import NexusMenuBarCore
import SwiftUI

struct SettingsWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let engine: NexusMenuBarEngine
    @Bindable var navigation: SettingsNavigationState
    let onToggleKeepOnTop: (Bool) -> Void
    let onTabChanged: (SettingsTab) -> Void

    @State private var hoveredTab: SettingsTab? = nil

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    var body: some View {
        ZStack {
            // Continuous macOS Tahoe Liquid Glass window backdrop
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
            } else {
                VisualEffectBackground(
                    material: .underWindowBackground,
                    blendingMode: .behindWindow,
                    state: .followsWindowActiveState
                )
                .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                topNavigationBar

                Divider()
                    .opacity(0.6)

                Group {
                    switch navigation.selectedTab {
                    case .layout:
                        LayoutBoardView(engine: engine)
                    case .general:
                        GeneralSettingsView(engine: engine)
                    case .diagnostics:
                        DiagnosticsImportView(engine: engine)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 740, minHeight: 520)
        .onChange(of: navigation.selectedTab) { _, newTab in
            onTabChanged(newTab)
        }
        .onChange(of: engine.settings.language) { _, _ in
            onTabChanged(navigation.selectedTab)
        }
    }

    /// Secondary compact header bar ensuring tab navigation is always obvious even on compact window chrome.
    private var topNavigationBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                if let appIcon = NSApp.applicationIconImage, appIcon.size.width > 0 {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 28, height: 28)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [NexusTokens.brandPrimaryHover, NexusTokens.brandDeepTeal],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 26, height: 26)
                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Nexus Menu Bar")
                        .font(.system(size: 13, weight: .semibold))
                    Text(l10n.t("macOS 27 原生菜单栏管理器", "macOS 27 Native Menu Bar Manager"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            tabSegmentedBar

            Spacer()

            // Right-aligned Pin / Keep on Top toggle + single authoritative status indicator
            HStack(spacing: 8) {
                keepOnTopButton

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(statusLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(statusForegroundColor)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    Capsule(style: .continuous)
                        .fill(statusDotColor.opacity(colorScheme == .dark ? 0.16 : 0.12))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(statusDotColor.opacity(0.32), lineWidth: 0.75)
                )
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var tabSegmentedBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = navigation.selectedTab == tab
                let isHovered = hoveredTab == tab && !isSelected
                Button {
                    withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                        navigation.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 12, weight: .medium))
                        Text(tab.title(for: engine.settings.language))
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .foregroundStyle(isSelected ? Color.white : (isHovered ? Color.primary : Color.primary.opacity(0.86)))
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [NexusTokens.brandPrimaryHover, NexusTokens.brandPrimary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                                )
                        } else if isHovered {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.97))
                .onHover { hovering in
                    hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                }
            }
        }
        .padding(3)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(NexusTokens.subtleStroke(for: colorScheme), lineWidth: 0.75)
        )
    }

    private var keepOnTopButton: some View {
        let isPinned = navigation.keepOnTop
        return NexusChipToggle(
            title: isPinned ? l10n.t("置顶", "On Top") : l10n.t("置顶", "Pin"),
            activeIcon: "pin.fill",
            inactiveIcon: "pin",
            isOn: isPinned,
            iconRotationWhenOff: 25
        ) {
            onToggleKeepOnTop(!isPinned)
        }
        .help(l10n.t("编辑布局时保持窗口置顶在其他应用之上", "Keep Layout window above other apps while editing"))
    }

    private var statusDotColor: Color {
        if engine.isSafePreviewMode {
            return NexusTokens.brandPrimary
        }
        return engine.settings.isHidingPaused ? NexusTokens.warning : NexusTokens.live
    }

    private var statusForegroundColor: Color {
        if engine.isSafePreviewMode {
            return NexusTokens.accentForeground(for: colorScheme)
        }
        return engine.settings.isHidingPaused
            ? NexusTokens.warningForeground(for: colorScheme)
            : NexusTokens.liveForeground(for: colorScheme)
    }

    private var statusLabel: String {
        if engine.isSafePreviewMode {
            return l10n.t("安全预览", "Safe Preview")
        }
        return engine.settings.isHidingPaused
            ? l10n.t("已暂停", "Paused")
            : l10n.t("运行中", "Active")
    }
}
