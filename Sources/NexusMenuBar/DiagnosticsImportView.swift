import AppKit
import ApplicationServices
import NexusMenuBarCore
import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticsImportView: View {
    @Environment(\.colorScheme) private var colorScheme

    let engine: NexusMenuBarEngine

    @State private var bartenderPreview: BartenderImportPreview = BartenderImportPreview()
    @State private var showImportDetails: Bool = false
    @State private var backupNotice: String? = nil
    @State private var backupNoticeIsError: Bool = false
    @State private var mcpCopiedFeedback: Bool = false

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    private static let mcpToolNames: [String] = [
        "menubar_get_status",
        "menubar_list_items",
        "menubar_set_section",
        "menubar_reorder_section",
        "menubar_update_settings",
        "menubar_set_spacing",
        "menubar_reveal",
        "menubar_import_bartender",
        "menubar_unblock_app",
        "menubar_backup"
    ]

    private var configFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Nexus Menu Bar", isDirectory: true)
            .appendingPathComponent("layout.json", isDirectory: false)
    }

    private let healthGridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 14) {
                environmentHealthSection
                mcpIntegrationCard
                bartenderMigrationCard
                backupPortabilityCard
            }
            .frame(maxWidth: 760)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            refreshPreview()
        }
    }

    // MARK: - Environment Health Section

    private var environmentHealthSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(l10n.t("运行环境诊断", "Environment Health"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(l10n.t("实时检查 macOS 27 App 控制、系统框架、间距配置与安装路径状态。", "Live macOS 27 App Control, framework, spacing, and install diagnostics."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                NexusActionButton(
                    l10n.t("重新检测", "Re-check"),
                    systemImage: "arrow.clockwise",
                    variant: .secondary,
                    size: .compact
                ) {
                    engine.refreshNow()
                    refreshPreview()
                }
            }

            // 1. Featured Full-Width macOS 27.3 App Control / Accessibility Override Card
            appControlOverrideCard

            // 2-3. Supporting Health Cards
            LazyVGrid(columns: healthGridColumns, spacing: 10) {
                // Menu Bar Layout File
                healthStatusCard(
                    title: l10n.t("菜单栏布局文件", "Menu Bar Layout File"),
                    symbol: "doc.badge.gearshape",
                    badgeText: engine.health.hasMenuBarPlistAccess
                        ? l10n.t("已连接", "Connected")
                        : l10n.t("需授权选择", "Select Needed"),
                    badgeTint: engine.health.hasMenuBarPlistAccess ? NexusTokens.live : NexusTokens.warning,
                    detail: l10n.t(
                        "读取并同步 com.apple.MenuBar.plist 中的精确图标排序。",
                        "Reads & syncs exact icon order in com.apple.MenuBar.plist."
                    ),
                    actionTitle: l10n.t("选择文件", "Select File"),
                    action: { engine.requestMenuBarPlistAccess() }
                )

                // Control Center / Full Disk Access
                healthStatusCard(
                    title: l10n.t("控制中心 / 完全磁盘访问", "Control Center / FDA"),
                    symbol: "lock.shield",
                    badgeText: engine.health.hasControlCenterAccess
                        ? l10n.t("可用", "Available")
                        : l10n.t("原生模式可选", "Optional"),
                    badgeTint: engine.health.hasControlCenterAccess ? NexusTokens.live : NexusTokens.brandPrimary,
                    detail: engine.health.hasControlCenterAccess
                        ? l10n.t(
                            "可读取并一键解除控制中心 trackedApplications 拦截，并运行原生模式。",
                            "Can read & unblock Control Center trackedApplications and run Native Mode."
                        )
                        : l10n.t(
                            "标准模式无需完全磁盘访问权限。仅在使用原生模式或一键解除拦截时才需授权。",
                            "Standard Mode works without FDA. Grant FDA only for Native Mode or 1-click Unblock."
                        ),
                    actionTitle: l10n.t("打开设置", "Open Settings"),
                    action: { engine.openFullDiskAccessSettings() }
                )
            }

            // 4. Optional Screen Recording (Real Icon Previews) Compact Row
            screenRecordingPreviewCard

            // 5. Installation & Runtime Strip Card
            healthStatusCard(
                title: l10n.t("安装路径与运行环境", "Installation & Runtime"),
                symbol: "app.badge.checkmark",
                badgeText: engine.health.isInstalledInApplications
                    ? l10n.t("/Applications 正常", "/Applications OK")
                    : l10n.t("开发路径", "Dev Path"),
                badgeTint: engine.health.isInstalledInApplications ? NexusTokens.live : NexusTokens.brandPrimary,
                detail: runtimeSummaryText,
                actionTitle: nil,
                action: {},
                minHeight: 84
            )
        }
    }

    private var screenRecordingPreviewCard: some View {
        let isGranted = engine.health.hasScreenRecordingPermission
        let count = engine.health.capturedSnapshotCount
        let badgeTint = isGranted ? NexusTokens.live : NexusTokens.brandPrimary
        let badgeText = isGranted
            ? l10n.t("已授权 · 已缓存 \(count) 个", "Granted · \(count) cached")
            : l10n.t("可选 · 真实图标预览", "Optional · Real Icons")

        return LiquidGlassCard(padding: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(badgeTint)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(badgeTint.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(l10n.t("屏幕录制", "Screen Recording"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                        NexusBadgePill(text: badgeText, tint: badgeTint)
                            .fixedSize()
                    }

                    Text(
                        isGranted
                            ? l10n.t(
                                "通过 ScreenCaptureKit 抓取真实菜单栏图标像素（如 iStat Menus 的传感器、天气与组合模块），用于 1:1 实时预览。",
                                "Captures real live menu bar glyph pixels (such as individual iStat Menus Sensors, Weather & Combined modules) for the 1:1 preview."
                            )
                            : l10n.t(
                                "隐藏与排序均无需此权限。仅在希望实时预览条展示真实菜单栏图标像素时开启。",
                                "Not required for hiding or reordering. Enable only if you want real captured menu bar icon pixels in the Live Menu Bar Preview."
                            )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if isGranted {
                    NexusActionButton(
                        l10n.t("抓取真实图标", "Capture Real Icons"),
                        systemImage: "camera.viewfinder",
                        variant: .secondary,
                        size: .compact
                    ) {
                        engine.captureLiveSnapshots()
                    }
                    .fixedSize()
                } else {
                    NexusActionButton(
                        l10n.t("启用图标抓取", "Enable Icon Capture"),
                        systemImage: "camera.viewfinder",
                        variant: .primary,
                        size: .compact
                    ) {
                        engine.requestScreenRecordingPermission()
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var appControlOverrideCard: some View {
        let isTrusted = AXIsProcessTrusted()
        let liveCount = engine.health.liveAXItemCount
        let isHealthy = isTrusted && liveCount > 0
        let needsOverride = engine.health.needsMacOS27AppControlOverride

        let badgeText: String
        let badgeTint: Color
        if isHealthy {
            badgeText = l10n.t("已授权 · 正读取 \(liveCount) 个实时项", "Granted · Reading \(liveCount) live items")
            badgeTint = NexusTokens.live
        } else if needsOverride {
            badgeText = l10n.t("需要 macOS 27 App 控制覆盖", "Needs macOS 27 App Control Override")
            badgeTint = NexusTokens.warning
        } else {
            badgeText = isTrusted
                ? l10n.t("已信任 · 0 个 AX 项", "Trusted · 0 AX items")
                : l10n.t("必需", "Required")
            badgeTint = NexusTokens.warning
        }

        return LiquidGlassCard(
            padding: 14,
            isHighlighted: needsOverride && !isHealthy,
            highlightColor: NexusTokens.warning
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: isHealthy ? "accessibility.fill" : "hand.raised.app.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(badgeTint)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(badgeTint.opacity(0.15))
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.t("macOS 27.3 App 控制与辅助功能覆盖", "macOS 27.3 App Control Override"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(l10n.t("用于实时发现 MenuBarAgent 菜单栏项目并支持点击激活。", "Required for live MenuBarAgent icon discovery and click-to-activate."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 6)

                    NexusBadgePill(text: badgeText, tint: badgeTint)
                }

                if isHealthy {
                    Text(
                        l10n.t(
                            "实时 MenuBarAgent 辅助功能检查已就绪，当前正在读取 \(liveCount) 个菜单栏项目，完整支持点击临时展示与激活。",
                            "Live MenuBarAgent AX inspection is active and reading \(liveCount) menu bar items with full click-to-activate support."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                } else if needsOverride {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NexusTokens.warning)
                            .padding(.top, 1)
                        Text(
                            l10n.t(
                                "请前往 macOS 27 系统设置 → 隐私与安全性 → 辅助功能（App 控制），点开 Nexus Menu Bar 并启用全局「系统 App 控制覆盖（允许控制你的 Mac）」，即可读取全部 MenuBarAgent 菜单栏项目。",
                                "In macOS 27 System Settings → Privacy & Security → Accessibility (App Control), open Nexus Menu Bar and turn on global System App Control Override (Allow Control of Your Mac) so MenuBarAgent items are readable."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(NexusTokens.warning.opacity(colorScheme == .dark ? 0.14 : 0.09))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(NexusTokens.warning.opacity(0.32), lineWidth: 0.75)
                    )
                } else {
                    Text(
                        l10n.t(
                            "授予辅助功能权限并开启 macOS 27 系统 App 控制覆盖，使 Nexus Menu Bar 能够实时识别 MenuBarAgent 图标并激活隐藏项。",
                            "Grant Accessibility access and enable macOS 27 System App Control Override so Nexus Menu Bar can inspect live MenuBarAgent items and activate hidden icons."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    NexusActionButton(
                        l10n.t("打开 App 控制设置", "Open App Control Settings"),
                        systemImage: "lock.shield",
                        variant: isHealthy ? .primary : .subtleWarning,
                        size: .compact
                    ) {
                        engine.openAccessibilityOverrideSettings()
                    }

                    NexusActionButton(
                        l10n.t("打开 macOS 菜单栏设置", "Open macOS Menu Bar Settings"),
                        systemImage: "menubar.rectangle",
                        variant: .secondary,
                        size: .compact
                    ) {
                        engine.openMacOSMenuBarSettings()
                    }

                    if !isTrusted {
                        NexusActionButton(
                            l10n.t("请求授权弹窗", "Request Prompt"),
                            systemImage: "accessibility",
                            variant: .secondary,
                            size: .compact
                        ) {
                            engine.requestAccessibilityPermission()
                        }
                    }

                    Spacer()
                }
            }
        }
    }

    private var runtimeSummaryText: String {
        let clientCore = engine.health.isMenuBarClientCoreAvailable
            ? l10n.t("可用", "Available")
            : l10n.t("不可用", "Unavailable")
        let installText = engine.health.isInstalledInApplications
            ? l10n.t("已安装于 /Applications/Nexus Menu Bar.app", "Installed in /Applications/Nexus Menu Bar.app")
            : l10n.t("当前未从 /Applications/Nexus Menu Bar.app 运行", "Not running from /Applications/Nexus Menu Bar.app")
        let defaultText = l10n.t("系统默认", "System")
        let spacingText = engine.health.currentItemSpacing.map { "\($0)pt" } ?? defaultText
        let paddingText = engine.health.currentSelectionPadding.map { "\($0)pt" } ?? defaultText
        return l10n.t(
            "\(installText)\nmacOS：\(engine.health.macOSVersionString) • MenuBarClientCore：\(clientCore) • 断言状态：\(engine.health.activeAssertionSummary)\n实时 AX 项：\(engine.health.liveAXItemCount) • 图标间距：\(spacingText) • 点击边距：\(paddingText)",
            "\(installText)\nmacOS: \(engine.health.macOSVersionString) • MenuBarClientCore: \(clientCore) • Assertion: \(engine.health.activeAssertionSummary)\nLive AX Items: \(engine.health.liveAXItemCount) • Spacing: \(spacingText) • Selection Padding: \(paddingText)"
        )
    }

    private func healthStatusCard(
        title: String,
        symbol: String,
        badgeText: String,
        badgeTint: Color,
        detail: String,
        actionTitle: String?,
        action: @escaping () -> Void,
        minHeight: CGFloat = 108
    ) -> some View {
        LiquidGlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(badgeTint)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(badgeTint.opacity(0.14))
                        )

                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    NexusBadgePill(text: badgeText, tint: badgeTint)
                        .fixedSize()
                }

                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                if let actionTitle {
                    HStack {
                        Spacer()
                        NexusActionButton(
                            actionTitle,
                            variant: .secondary,
                            size: .compact,
                            action: action
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        }
    }

    // MARK: - MCP Server Integration Card

    private var mcpIntegrationCard: some View {
        let binaryPath = engine.health.mcpBinaryPath
        let isInstalled = binaryPath != nil

        return LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(NexusTokens.brandAccentSurface)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.t("AI Agent / MCP 服务集成", "MCP Server Integration"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(
                            binaryPath ?? l10n.t(
                                "未检测到 nexus-menubar-mcp（可通过 scripts/build-and-install.sh 安装）",
                                "nexus-menubar-mcp not detected (install via scripts/build-and-install.sh)"
                            )
                        )
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    }

                    Spacer(minLength: 8)

                    NexusBadgePill(
                        text: isInstalled ? l10n.t("就绪", "Ready") : l10n.t("未安装", "Not Installed"),
                        systemImage: isInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        tint: isInstalled ? NexusTokens.live : NexusTokens.warning
                    )
                    .fixedSize()
                }

                // 10 Available MCP Tools Grid
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.t("可用 MCP 工具 (\(Self.mcpToolNames.count))", "Available MCP Tools (\(Self.mcpToolNames.count))"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(Self.mcpToolNames, id: \.self) { toolName in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(NexusTokens.brandPrimary.opacity(0.8))
                                    .frame(width: 5, height: 5)
                                Text(toolName)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(NexusTokens.subtleStroke(for: colorScheme), lineWidth: 0.5)
                            )
                        }
                    }
                }

                HStack(spacing: 10) {
                    Text(
                        l10n.t(
                            "支持 Claude Code、Codex、Antigravity、Cursor 及任意 stdio MCP 客户端。",
                            "Use with Claude Code, Codex, Antigravity, Cursor, or any stdio MCP client."
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                    Spacer()

                    if mcpCopiedFeedback {
                        NexusBadgePill(
                            text: l10n.t("已复制！", "Copied!"),
                            systemImage: "checkmark",
                            tint: NexusTokens.live
                        )
                    }

                    NexusActionButton(
                        l10n.t("复制 MCP JSON 配置", "Copy MCP JSON Config"),
                        systemImage: "doc.on.doc",
                        variant: .primary,
                        size: .compact
                    ) {
                        copyMCPJSONConfig()
                    }
                }
            }
        }
    }

    private func copyMCPJSONConfig() {
        let resolvedCommand = engine.health.mcpBinaryPath
            ?? "\(NSHomeDirectory())/.local/bin/nexus-menubar-mcp"
        let escapedCommand = resolvedCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let json = """
        {
          "mcpServers": {
            "nexus-menubar": {
              "command": "\(escapedCommand)",
              "args": []
            }
          }
        }
        """

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(json, forType: .string)

        mcpCopiedFeedback = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            mcpCopiedFeedback = false
        }
    }

    // MARK: - 1-Click Bartender 7 Migration Card

    private var bartenderMigrationCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(NexusTokens.brandAccentSurface)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.t("一键导入 Bartender 7 布局", "1-Click Import from Bartender 7"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(
                            l10n.t(
                                "只读解析 com.surteesstudios.Bartender.plist，原子化迁移全部菜单栏分区与顺序。",
                                "Read-only inspection of com.surteesstudios.Bartender.plist — migrates layout atomically."
                            )
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    NexusActionButton(
                        l10n.t("重新扫描", "Re-scan"),
                        systemImage: "arrow.clockwise",
                        variant: .secondary,
                        size: .compact
                    ) {
                        refreshPreview()
                    }
                }

                if bartenderPreview.sourceExists {
                    // Metric Pills Row
                    HStack(spacing: 8) {
                        metricChip(label: l10n.sectionTitle(.shown), value: bartenderPreview.shownCount, tint: NexusTokens.live)
                        metricChip(label: l10n.sectionTitle(.hidden), value: bartenderPreview.hiddenItems.count, tint: NexusTokens.brandPrimary)
                        metricChip(label: l10n.sectionTitle(.alwaysHidden), value: bartenderPreview.alwaysHiddenItems.count, tint: .purple)
                        metricChip(label: l10n.t("已去重", "Deduplicated"), value: bartenderPreview.deduplicatedAliases.count, tint: .blue)
                        metricChip(label: l10n.t("被拦截", "Blocked"), value: bartenderPreview.blockedByControlCenter.count, tint: NexusTokens.warning)
                        Spacer(minLength: 0)
                    }

                    // Expandable Preview Breakdown
                    DisclosureGroup(isExpanded: $showImportDetails) {
                        VStack(alignment: .leading, spacing: 8) {
                            if !bartenderPreview.hiddenItems.isEmpty {
                                previewItemList(
                                    title: "\(l10n.sectionTitle(.hidden)) (\(bartenderPreview.hiddenItems.count))",
                                    items: bartenderPreview.hiddenItems
                                )
                            }
                            if !bartenderPreview.alwaysHiddenItems.isEmpty {
                                previewItemList(
                                    title: "\(l10n.sectionTitle(.alwaysHidden)) (\(bartenderPreview.alwaysHiddenItems.count))",
                                    items: bartenderPreview.alwaysHiddenItems
                                )
                            }
                            if !bartenderPreview.deduplicatedAliases.isEmpty {
                                previewStringList(
                                    title: l10n.t("已去重别名", "Deduplicated Aliases"),
                                    values: bartenderPreview.deduplicatedAliases,
                                    tint: .blue
                                )
                            }
                            if !bartenderPreview.blockedByControlCenter.isEmpty {
                                previewStringList(
                                    title: l10n.t("被 macOS 控制中心拦截", "Blocked by macOS Control Center"),
                                    values: bartenderPreview.blockedByControlCenter,
                                    tint: NexusTokens.warning
                                )
                            }
                            if !bartenderPreview.notes.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(l10n.t("迁移说明", "Migration Notes"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(bartenderPreview.notes, id: \.self) { note in
                                        Text("• \(note)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text(
                            showImportDetails
                                ? l10n.t("收起迁移预览详情", "Hide migration preview details")
                                : l10n.t("查看待导入项目、去重别名与被拦截应用", "Inspect items, deduplicated aliases & blocked apps")
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NexusTokens.brandPrimary)
                    }

                    HStack {
                        if engine.health.isBartenderRunning {
                            Label(
                                l10n.t("Bartender 7 正在运行 — 导入完成后建议退出以避免冲突。", "Bartender 7 is running — consider quitting it after import."),
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(NexusTokens.warning)
                        }
                        Spacer()
                        NexusActionButton(
                            l10n.t("从 Bartender 7 导入布局", "Import Layout from Bartender 7"),
                            systemImage: "square.and.arrow.down.fill",
                            variant: .primary,
                            size: .regular
                        ) {
                            engine.applyBartenderImport(preview: bartenderPreview)
                            refreshPreview()
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                        Text(
                            l10n.t(
                                "未在 ~/Library/Preferences/com.surteesstudios.Bartender.plist 检测到 Bartender 7 配置文件。",
                                "No Bartender 7 preferences file found at ~/Library/Preferences/com.surteesstudios.Bartender.plist."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))
                    )
                }
            }
        }
    }

    private func metricChip(label: String, value: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func previewItemList(title: String, items: [MenuBarItemRecord]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(items) { record in
                    HStack(spacing: 6) {
                        ItemIconView(record: record, size: 18)
                        Text(MenuBarModuleMetadata.cleanDisplayName(for: record))
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                    )
                }
            }
        }
    }

    private func previewStringList(title: String, values: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                ForEach(values.prefix(8), id: \.self) { value in
                    NexusBadgePill(text: value, tint: tint)
                }
                if values.count > 8 {
                    Text(l10n.t("另有 \(values.count - 8) 项", "+\(values.count - 8) more"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Backup & Portability Card

    private var backupPortabilityCard: some View {
        LiquidGlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(NexusTokens.brandAccentSurface)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.t("备份与迁移", "Backup & Portability"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("~/Library/Application Support/Nexus Menu Bar/layout.json")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    NexusActionButton(
                        l10n.t("在访达中显示", "Reveal in Finder"),
                        systemImage: "folder",
                        variant: .secondary,
                        size: .regular
                    ) {
                        revealConfigInFinder()
                    }

                    NexusActionButton(
                        l10n.t("导出 JSON…", "Export JSON…"),
                        systemImage: "square.and.arrow.up",
                        variant: .secondary,
                        size: .regular
                    ) {
                        exportLayoutJSON()
                    }

                    NexusActionButton(
                        l10n.t("导入 JSON…", "Import JSON…"),
                        systemImage: "square.and.arrow.down",
                        variant: .secondary,
                        size: .regular
                    ) {
                        importLayoutJSON()
                    }

                    Spacer()
                }

                if let notice = backupNotice {
                    HStack(spacing: 6) {
                        Image(systemName: backupNoticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(backupNoticeIsError ? NexusTokens.danger : NexusTokens.live)
                        Text(notice)
                            .font(.system(size: 11.5))
                            .foregroundStyle(backupNoticeIsError ? NexusTokens.danger : .secondary)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func refreshPreview() {
        bartenderPreview = engine.previewBartenderImport()
    }

    private func revealConfigInFinder() {
        let fm = FileManager.default
        let dirURL = configFileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dirURL.path) {
            try? fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: configFileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([configFileURL])
        } else {
            NSWorkspace.shared.open(dirURL)
        }
    }

    private func exportLayoutJSON() {
        guard let data = engine.exportLayoutJSON() else {
            backupNotice = l10n.t("无法序列化当前布局。", "Unable to serialize current layout.")
            backupNoticeIsError = true
            return
        }

        let panel = NSSavePanel()
        panel.title = l10n.t("导出 Nexus Menu Bar 布局", "Export Nexus Menu Bar Layout")
        panel.nameFieldStringValue = "nexus-menubar-layout.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try data.write(to: destination, options: .atomic)
            backupNotice = l10n.t("已导出布局至 \(destination.lastPathComponent)。", "Exported layout to \(destination.lastPathComponent).")
            backupNoticeIsError = false
        } catch {
            backupNotice = l10n.t("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
            backupNoticeIsError = true
        }
    }

    private func importLayoutJSON() {
        let panel = NSOpenPanel()
        panel.title = l10n.t("导入 Nexus Menu Bar 布局", "Import Nexus Menu Bar Layout")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let data = try Data(contentsOf: source)
            try engine.importLayoutJSON(data)
            backupNotice = l10n.t("已从 \(source.lastPathComponent) 导入布局。", "Imported layout from \(source.lastPathComponent).")
            backupNoticeIsError = false
        } catch {
            backupNotice = l10n.t("导入失败：\(error.localizedDescription)", "Import failed: \(error.localizedDescription)")
            backupNoticeIsError = true
        }
    }
}
