import AppKit
import NexusMenuBarCore
import SwiftUI

struct LayoutBoardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let engine: NexusMenuBarEngine

    @State private var searchText: String = ""
    @State private var dropTargetSection: MenuBarSection? = nil
    @State private var draftSpacing: Int? = nil
    @State private var isSpacingSliderExpanded: Bool = false
    @State private var hasSyncedInitialSpacing: Bool = false
    @State private var isOfflineTrayExpanded: Bool = false
    @State private var autoApplyOrderLive: Bool = false
    @State private var hasPendingOrderApply: Bool = false

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    private var quickSpacingPresets: [(id: String, label: String, value: Int?)] {
        [
            ("default", l10n.t("系统默认", "Default"), nil),
            ("4", "4pt", 4),
            ("8", "8pt", 8),
            ("12", "12pt", 12),
            ("16", "16pt", 16)
        ]
    }

    private var showOfflineBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.showOfflineItemsInBoard },
            set: { newValue in
                engine.settings.showOfflineItemsInBoard = newValue
                engine.saveSettings()
            }
        )
    }

    private var hasActionableHealthAlerts: Bool {
        engine.health.isBartenderRunning || !engine.health.blockedBundleIDs.isEmpty
    }

    private var effectivePreviewSpacing: CGFloat {
        CGFloat(draftSpacing ?? engine.settings.itemSpacing ?? 8)
    }

    private var springAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: NexusTokens.reducedDuration)
            : .spring(response: 0.24, dampingFraction: 0.84)
    }

    var body: some View {
        VStack(spacing: 0) {
            topControlBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)

            if hasActionableHealthAlerts {
                healthAlertStrip
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }

            ScrollView(.vertical, showsIndicators: true) {
                Group {
                    if engine.settings.preferVisualBoard {
                        visualBoardContent
                    } else {
                        listBoardContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }

            if let toast = activeToast {
                statusToastBar(text: toast.text, isError: toast.isError)
                    .transition(.opacity)
            }
        }
        .onAppear {
            if !hasSyncedInitialSpacing {
                draftSpacing = engine.settings.itemSpacing ?? engine.health.currentItemSpacing
                hasSyncedInitialSpacing = true
            }
        }
        .onChange(of: engine.settings.itemSpacing) { _, newValue in
            draftSpacing = newValue
        }
        .onChange(of: autoApplyOrderLive) { _, isEnabled in
            if isEnabled && hasPendingOrderApply {
                applyOrderLiveNow()
            }
        }
    }

    // MARK: - Top Control Bar

    private var topControlBar: some View {
        let isPaused = engine.settings.isHidingPaused
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                boardModeSwitcher

                Spacer(minLength: 8)

                NexusActionButton(
                    l10n.t("刷新", "Refresh"),
                    systemImage: "arrow.clockwise",
                    variant: .secondary,
                    size: .compact
                ) {
                    engine.refreshNow()
                }

                NexusActionButton(
                    isPaused ? l10n.t("恢复隐藏", "Resume Hiding") : l10n.t("暂停隐藏", "Pause Hiding"),
                    systemImage: isPaused ? "play.fill" : "pause.fill",
                    variant: isPaused ? .subtleLive : .subtleWarning,
                    size: .compact
                ) {
                    engine.setHidingPaused(!isPaused)
                }
            }

            HStack(spacing: 8) {
                // Search Field
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(l10n.t("按应用名称、Bundle ID 或键值筛选…", "Filter by app name, bundle ID, or key…"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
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
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NexusTokens.controlStroke(for: colorScheme), lineWidth: 0.75)
                )

                NexusChipToggle(
                    title: l10n.t("离线", "Offline"),
                    activeIcon: "eye",
                    inactiveIcon: "eye.slash",
                    isOn: showOfflineBinding
                )
                .fixedSize()
                .help(l10n.t("在面板中显示或隐藏已保存的离线应用", "Show or hide saved offline apps in the board"))
            }
        }
    }

    private var boardModeSwitcher: some View {
        HStack(spacing: 3) {
            boardModePill(
                title: l10n.t("可视化菜单栏", "Visual Bar"),
                symbol: "menubar.rectangle",
                isSelected: engine.settings.preferVisualBoard
            ) {
                withAnimation(springAnimation) {
                    engine.setPreferVisualBoard(true)
                }
            }

            boardModePill(
                title: l10n.t("详细列表", "List"),
                symbol: "list.bullet",
                isSelected: !engine.settings.preferVisualBoard
            ) {
                withAnimation(springAnimation) {
                    engine.setPreferVisualBoard(false)
                }
            }
        }
        .padding(2.5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(NexusTokens.subtleStroke(for: colorScheme), lineWidth: 0.75)
        )
    }

    private func boardModePill(
        title: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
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
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.97))
    }

    // MARK: - Visual Bar Canvas

    private var visualBoardContent: some View {
        let shownActiveItems = activeVisualItems(for: .shown)
        let shownActiveTotal = engine.shownItems.filter { $0.isRunning || $0.record.isSpacer }.count
        let shownOfflineCount = engine.shownItems.count - shownActiveTotal
        let offlineItems = savedOfflineVisualItems

        return VStack(spacing: 12) {
            // 1. Interactive 44pt Real Menu Bar Preview · Shown (始终显示)
            LiveMenuBarPreviewCard(
                engine: engine,
                items: shownActiveItems,
                activeTotalCount: shownActiveTotal,
                offlineCount: shownOfflineCount,
                liveSpacing: effectivePreviewSpacing,
                isSectionDropTargeted: dropTargetSection == .shown,
                autoApplyOrder: $autoApplyOrderLive,
                hasPendingOrderApply: hasPendingOrderApply,
                onApplyOrderLive: {
                    applyOrderLiveNow()
                },
                onMoveSection: { itemID, targetSection in
                    performMoveSection(itemID: itemID, to: targetSection)
                },
                onReorderRelative: { itemID, delta in
                    performMoveRelative(itemID: itemID, in: .shown, visibleItems: shownActiveItems, delta: delta)
                },
                onDropBefore: { droppedID, beforeIndex in
                    performDrop(droppedID: droppedID, into: .shown, beforeIndex: beforeIndex, visibleItems: shownActiveItems)
                },
                onDropAtEnd: { droppedID in
                    performDropAtEnd(droppedID: droppedID, into: .shown)
                },
                onDropTargetedChanged: { targeted in
                    withAnimation(springAnimation) {
                        dropTargetSection = targeted ? .shown : (dropTargetSection == .shown ? nil : dropTargetSection)
                    }
                },
                onRemoveOffline: { itemID in
                    withAnimation(springAnimation) {
                        engine.removeOfflineItem(itemID: itemID)
                    }
                },
                onUnblock: { bundleID in
                    engine.unblockInControlCenter(bundleID: bundleID)
                },
                onUpdateSpacer: { itemID, style, width in
                    withAnimation(springAnimation) {
                        engine.updateSpacer(itemID: itemID, style: style, width: width)
                    }
                    markShownOrderMutated()
                },
                onRemoveSpacer: { itemID in
                    withAnimation(springAnimation) {
                        engine.removeSpacer(itemID: itemID)
                    }
                    markShownOrderMutated()
                }
            )

            // 2. Compact Icon Spacing + "+ Spacer" Preset Bar
            liveSpacingAndSpacerBar

            // 3. Hidden · 隐藏区 Drag Tray
            visualTraySection(
                section: .hidden,
                items: activeVisualItems(for: .hidden),
                isCyanGlass: true
            )

            // 4. Always Hidden · 总是隐藏 Drag Tray
            visualTraySection(
                section: .alwaysHidden,
                items: activeVisualItems(for: .alwaysHidden),
                isCyanGlass: false
            )

            // 5. Collapsible Saved Offline Apps Footer Tray
            if engine.settings.showOfflineItemsInBoard && !offlineItems.isEmpty {
                savedOfflineFooterTray(items: offlineItems)
            }
        }
    }

    private var liveSpacingAndSpacerBar: some View {
        let currentLiveText: String = {
            if let live = engine.settings.itemSpacing ?? engine.health.currentItemSpacing {
                return "\(live)pt"
            }
            return l10n.t("系统默认", "System")
        }()

        let sliderBinding = Binding<Double>(
            get: { Double(draftSpacing ?? 8) },
            set: { newValue in
                draftSpacing = Int(round(newValue))
            }
        )

        return LiquidGlassCard(cornerRadius: 11, padding: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left.and.right.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NexusTokens.brandPrimary)
                        Text(l10n.t("图标间距", "Icon Spacing"))
                            .font(.system(size: 12, weight: .semibold))
                        Text("· \(currentLiveText)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        ForEach(quickSpacingPresets, id: \.id) { preset in
                            let isSelected = draftSpacing == preset.value
                            Button {
                                withAnimation(springAnimation) {
                                    draftSpacing = preset.value
                                }
                            } label: {
                                Text(preset.label)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium).monospacedDigit())
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .background(
                                        Capsule(style: .continuous)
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
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                isSelected
                                                    ? Color.white.opacity(0.24)
                                                    : NexusTokens.controlStroke(for: colorScheme),
                                                lineWidth: 0.75
                                            )
                                    )
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.96))
                        }
                    }

                    NexusIconButton(
                        systemImage: isSpacingSliderExpanded ? "chevron.up" : "slider.horizontal.3",
                        dimension: 26,
                        iconSize: 11,
                        isActive: isSpacingSliderExpanded
                    ) {
                        withAnimation(springAnimation) {
                            isSpacingSliderExpanded.toggle()
                        }
                    }
                    .help(l10n.t("微调自定义图标间距 (4pt–24pt)", "Fine-tune custom icon spacing (4pt–24pt)"))

                    NexusActionButton(
                        l10n.t("应用间距", "Apply Spacing"),
                        systemImage: "checkmark.circle",
                        variant: .secondary,
                        size: .compact
                    ) {
                        if let spacing = draftSpacing {
                            engine.applyMenuBarSpacing(
                                spacing: spacing,
                                selectionPadding: engine.settings.selectionPadding,
                                restartMenuBarAgent: true
                            )
                        } else {
                            engine.resetMenuBarSpacing(restartMenuBarAgent: true)
                        }
                    }

                    Divider()
                        .frame(height: 18)
                        .opacity(0.45)

                    // + Spacer Preset Menu
                    Menu {
                        Button {
                            withAnimation(springAnimation) {
                                engine.addSpacer(style: .blank, width: 12, in: .shown, atIndex: nil)
                            }
                            markShownOrderMutated()
                        } label: {
                            Label(l10n.t("窄间距 (12pt)", "Small Gap (12pt)"), systemImage: "arrow.left.and.right")
                        }

                        Button {
                            withAnimation(springAnimation) {
                                engine.addSpacer(style: .blank, width: 24, in: .shown, atIndex: nil)
                            }
                            markShownOrderMutated()
                        } label: {
                            Label(l10n.t("中间距 (24pt)", "Medium Gap (24pt)"), systemImage: "arrow.left.and.right")
                        }

                        Button {
                            withAnimation(springAnimation) {
                                engine.addSpacer(style: .blank, width: 40, in: .shown, atIndex: nil)
                            }
                            markShownOrderMutated()
                        } label: {
                            Label(l10n.t("宽间距 (40pt)", "Wide Gap (40pt)"), systemImage: "arrow.left.and.right")
                        }

                        Divider()

                        Button {
                            withAnimation(springAnimation) {
                                engine.addSpacer(style: .divider, width: 14, in: .shown, atIndex: nil)
                            }
                            markShownOrderMutated()
                        } label: {
                            Label(l10n.t("竖线分隔 | (14pt)", "Vertical Divider | (14pt)"), systemImage: "line.diagonal")
                        }

                        Button {
                            withAnimation(springAnimation) {
                                engine.addSpacer(style: .dot, width: 14, in: .shown, atIndex: nil)
                            }
                            markShownOrderMutated()
                        } label: {
                            Label(l10n.t("圆点分隔 • (14pt)", "Subtle Dot • (14pt)"), systemImage: "circle.fill")
                        }
                    } label: {
                        NexusMenuLabel(
                            title: l10n.t("+ 间距", "+ Spacer"),
                            systemImage: "plus.rectangle.on.rectangle",
                            size: .compact,
                            isAccent: true
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(l10n.t("向菜单栏插入可拖拽的自定义空白间距或分隔线", "Insert a draggable custom spacer or divider into your menu bar"))
                }

                if isSpacingSliderExpanded {
                    HStack(spacing: 10) {
                        Text(l10n.t("微调", "Fine tune"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Slider(value: sliderBinding, in: 4...24, step: 1)
                            .tint(NexusTokens.brandPrimary)
                        Text(draftSpacing.map { "\($0) pt" } ?? l10n.t("系统默认", "System"))
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(NexusTokens.brandPrimary)
                            .frame(width: 56, alignment: .trailing)
                    }
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func visualTraySection(
        section: MenuBarSection,
        items: [MenuBarItemViewModel],
        isCyanGlass: Bool
    ) -> some View {
        let isTargeted = dropTargetSection == section
        let allInSection = sectionItems(for: section)
        let activeTotal = allInSection.filter { $0.isRunning || $0.record.isSpacer }.count
        let offlineCount = allInSection.count - activeTotal

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: sectionSymbol(for: section))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isCyanGlass ? NexusTokens.brandPrimary : .secondary)

                Text(l10n.sectionTitle(section))
                    .font(.system(size: 13, weight: .semibold))

                Text("\(items.count)\(items.count != activeTotal ? " / \(activeTotal)" : "") \(l10n.t("实时", "live"))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isCyanGlass ? NexusTokens.brandPrimary : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill((isCyanGlass ? NexusTokens.brandPrimary : Color.secondary).opacity(0.14))
                    )

                if offlineCount > 0 {
                    Text("+\(offlineCount) \(l10n.t("离线", "offline"))")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(isTargeted ? l10n.t("松手移入\(l10n.sectionTitle(section))", "Release to move into \(l10n.sectionTitle(section))") : l10n.sectionSubtitle(section))
                    .font(.system(size: 11, weight: isTargeted ? .semibold : .regular))
                    .foregroundStyle(isTargeted ? NexusTokens.brandPrimaryHover : .secondary)
            }

            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 13))
                        .foregroundStyle(isTargeted ? NexusTokens.brandPrimaryHover : Color.secondary.opacity(0.65))
                    Text(isTargeted ? l10n.t("拖放到此移入\(l10n.sectionTitle(section))", "Drop here to move into \(l10n.sectionTitle(section))") : emptySectionCopy(for: section))
                        .font(.system(size: 12, weight: isTargeted ? .medium : .regular))
                        .foregroundStyle(isTargeted ? NexusTokens.brandPrimaryHover : .secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 68, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1, dash: [5, 4])
                        )
                        .foregroundStyle(isTargeted ? NexusTokens.brandPrimaryHover : Color.secondary.opacity(0.28))
                )
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            VisualMenuBarTile(
                                item: item,
                                index: index,
                                totalCount: items.count,
                                section: section,
                                language: engine.settings.language,
                                showSectionTag: false,
                                onMoveSection: { targetSection in
                                    performMoveSection(itemID: item.id, to: targetSection)
                                },
                                onReorderRelative: { delta in
                                    performMoveRelative(itemID: item.id, in: section, visibleItems: items, delta: delta)
                                },
                                onDropBefore: { droppedID in
                                    performDrop(droppedID: droppedID, into: section, beforeIndex: index, visibleItems: items)
                                },
                                onRemoveOffline: {
                                    withAnimation(springAnimation) {
                                        engine.removeOfflineItem(itemID: item.id)
                                    }
                                },
                                onUnblock: { bundleID in
                                    engine.unblockInControlCenter(bundleID: bundleID)
                                },
                                onUpdateSpacer: { style, width in
                                    withAnimation(springAnimation) {
                                        engine.updateSpacer(itemID: item.id, style: style, width: width)
                                    }
                                },
                                onRemoveSpacer: {
                                    withAnimation(springAnimation) {
                                        engine.removeSpacer(itemID: item.id)
                                    }
                                }
                            )
                        }

                        EndOfTrayDropZone { droppedID in
                            performDropAtEnd(droppedID: droppedID, into: section)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(trayBackground(isCyanGlass: isCyanGlass, isTargeted: isTargeted))
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
                    .strokeBorder(
                        NexusTokens.brandPrimaryHover,
                        style: StrokeStyle(lineWidth: 2, dash: [7, 4])
                    )
            } else {
                RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
                    .strokeBorder(
                        trayBorderColor(isTargeted: false, isCyanGlass: isCyanGlass),
                        lineWidth: 1
                    )
            }
        }
        .shadow(
            color: trayShadowColor(isTargeted: isTargeted),
            radius: isTargeted ? 12 : 6,
            x: 0,
            y: 2
        )
        .contentShape(RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous))
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return performDropAtEnd(droppedID: droppedID, into: section)
        } isTargeted: { targeted in
            withAnimation(springAnimation) {
                dropTargetSection = targeted ? section : (dropTargetSection == section ? nil : dropTargetSection)
            }
        }
    }

    // MARK: - Collapsible Saved Offline Apps Footer Tray

    private func savedOfflineFooterTray(items: [MenuBarItemViewModel]) -> some View {
        let isExpanded = isOfflineTrayExpanded || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let columns = [GridItem(.adaptive(minimum: 68, maximum: 82), spacing: 8)]

        return LiquidGlassCard(cornerRadius: NexusTokens.radiusPanel, padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(springAnimation) {
                        isOfflineTrayExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)

                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(NexusTokens.offline)

                        Text(l10n.t("离线保留应用 (\(items.count))", "Saved Offline Apps (\(items.count))"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)

                        Spacer()

                        Text(
                            isExpanded
                                ? l10n.t("点击任意应用切换分区或移除", "Click any app to change section or remove")
                                : l10n.t("应用启动前暂不占用实时菜单栏", "Kept out of your live strip until launched")
                        )
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    Divider().opacity(0.4)

                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            VisualMenuBarTile(
                                item: item,
                                index: index,
                                totalCount: items.count,
                                section: item.record.section,
                                language: engine.settings.language,
                                showSectionTag: true,
                                onMoveSection: { targetSection in
                                    performMoveSection(itemID: item.id, to: targetSection)
                                },
                                onReorderRelative: { delta in
                                    let sectionList = sectionItems(for: item.record.section)
                                    performMoveRelative(itemID: item.id, in: item.record.section, visibleItems: sectionList, delta: delta)
                                },
                                onDropBefore: { droppedID in
                                    performDrop(
                                        droppedID: droppedID,
                                        into: item.record.section,
                                        beforeIndex: index,
                                        visibleItems: items
                                    )
                                },
                                onRemoveOffline: {
                                    withAnimation(springAnimation) {
                                        engine.removeOfflineItem(itemID: item.id)
                                    }
                                },
                                onUnblock: { bundleID in
                                    engine.unblockInControlCenter(bundleID: bundleID)
                                },
                                onUpdateSpacer: { style, width in
                                    withAnimation(springAnimation) {
                                        engine.updateSpacer(itemID: item.id, style: style, width: width)
                                    }
                                },
                                onRemoveSpacer: {
                                    withAnimation(springAnimation) {
                                        engine.removeSpacer(itemID: item.id)
                                    }
                                }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private func trayBackground(isCyanGlass: Bool, isTargeted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
        let topAlpha: Double = colorScheme == .dark ? 0.14 : 0.09
        let bottomAlpha: Double = colorScheme == .dark ? 0.05 : 0.03
        let neutralAlpha: Double = colorScheme == .dark ? 0.035 : 0.025

        ZStack {
            shape.fill(trayBaseFill)
            if isTargeted {
                shape
                    .fill(NexusTokens.brandPrimaryHover.opacity(colorScheme == .dark ? 0.16 : 0.10))
                    .allowsHitTesting(false)
            } else if isCyanGlass {
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                NexusTokens.brandPrimary.opacity(topAlpha),
                                NexusTokens.brandPrimary.opacity(bottomAlpha)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .allowsHitTesting(false)
            } else {
                shape
                    .fill(Color.primary.opacity(neutralAlpha))
                    .allowsHitTesting(false)
            }
        }
    }

    private func trayBorderColor(isTargeted: Bool, isCyanGlass: Bool) -> Color {
        if isTargeted {
            return NexusTokens.brandPrimaryHover
        }
        if isCyanGlass {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.34 : 0.28)
        }
        return NexusTokens.subtleStroke(for: colorScheme)
    }

    private func trayShadowColor(isTargeted: Bool) -> Color {
        if isTargeted {
            return NexusTokens.brandPrimaryHover.opacity(0.24)
        }
        return Color.black.opacity(colorScheme == .dark ? 0.20 : 0.05)
    }

    private var trayBaseFill: AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
        }
        return AnyShapeStyle(.regularMaterial)
    }

    // MARK: - List Board Content

    private var listBoardContent: some View {
        VStack(spacing: 12) {
            sectionZone(for: .shown, items: filteredItems(for: .shown))
            sectionZone(for: .hidden, items: filteredItems(for: .hidden))
            sectionZone(for: .alwaysHidden, items: filteredItems(for: .alwaysHidden))
        }
    }

    // MARK: - Drag & Drop Mutation Helpers

    private func applyOrderLiveNow() {
        engine.applyOrderToLiveMenuBar(refreshAgent: true)
        withAnimation(springAnimation) {
            hasPendingOrderApply = false
        }
    }

    private func markShownOrderMutated() {
        if autoApplyOrderLive {
            applyOrderLiveNow()
        } else {
            withAnimation(springAnimation) {
                hasPendingOrderApply = true
            }
        }
    }

    private func performMoveSection(itemID: String, to targetSection: MenuBarSection) {
        withAnimation(springAnimation) {
            engine.setSection(targetSection, for: itemID)
        }
        if targetSection == .shown {
            markShownOrderMutated()
        }
    }

    private func performReorder(itemID: String, in section: MenuBarSection, toIndex: Int) {
        withAnimation(springAnimation) {
            engine.moveItem(itemID: itemID, toSection: section, atIndex: toIndex)
        }
        if section == .shown {
            markShownOrderMutated()
        }
    }

    /// Moves an item by `delta` (`-1` = left/up, `+1` = right/down) within `visibleItems`,
    /// accurately mapping back to the full underlying section array even when offline items are separated.
    private func performMoveRelative(
        itemID: String,
        in section: MenuBarSection,
        visibleItems: [MenuBarItemViewModel],
        delta: Int
    ) {
        guard let visibleIdx = visibleItems.firstIndex(where: { $0.id == itemID }) else { return }
        let targetVisibleIdx = visibleIdx + delta
        guard targetVisibleIdx >= 0 && targetVisibleIdx < visibleItems.count else { return }

        let neighborID = visibleItems[targetVisibleIdx].id
        let allItems = sectionItems(for: section)
        guard let neighborFullIdx = allItems.firstIndex(where: { $0.id == neighborID }) else { return }

        withAnimation(springAnimation) {
            engine.moveItem(itemID: itemID, toSection: section, atIndex: neighborFullIdx)
        }
        if section == .shown {
            markShownOrderMutated()
        }
    }

    private func performDrop(
        droppedID: String,
        into targetSection: MenuBarSection,
        beforeIndex: Int,
        visibleItems: [MenuBarItemViewModel]
    ) -> Bool {
        guard beforeIndex < visibleItems.count else {
            return performDropAtEnd(droppedID: droppedID, into: targetSection)
        }
        let anchorItem = visibleItems[beforeIndex]
        guard droppedID != anchorItem.id else { return false }

        let allSectionItems = sectionItems(for: targetSection)
        let targetFullIndex = allSectionItems.firstIndex(where: { $0.id == anchorItem.id }) ?? allSectionItems.count

        let adjustedIndex: Int
        if let sourceFullIndex = allSectionItems.firstIndex(where: { $0.id == droppedID }),
           sourceFullIndex < targetFullIndex {
            adjustedIndex = max(0, targetFullIndex - 1)
        } else {
            adjustedIndex = targetFullIndex
        }

        withAnimation(springAnimation) {
            engine.moveItem(itemID: droppedID, toSection: targetSection, atIndex: adjustedIndex)
        }
        if targetSection == .shown {
            markShownOrderMutated()
        }
        return true
    }

    private func performDropAtEnd(droppedID: String, into targetSection: MenuBarSection) -> Bool {
        let targetCount = sectionItems(for: targetSection).count
        withAnimation(springAnimation) {
            engine.moveItem(itemID: droppedID, toSection: targetSection, atIndex: targetCount)
        }
        if targetSection == .shown {
            markShownOrderMutated()
        }
        return true
    }

    private func sectionItems(for section: MenuBarSection) -> [MenuBarItemViewModel] {
        switch section {
        case .shown: return engine.shownItems
        case .hidden: return engine.hiddenItems
        case .alwaysHidden: return engine.alwaysHiddenItems
        }
    }

    // MARK: - Filtering Helpers

    private func matchesSearch(_ item: MenuBarItemViewModel) -> Bool {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        return item.record.displayName.lowercased().contains(trimmed)
            || MenuBarModuleMetadata.cleanDisplayName(for: item.record).lowercased().contains(trimmed)
            || MenuBarModuleMetadata.shortTileLabel(for: item.record, language: engine.settings.language).lowercased().contains(trimmed)
            || (item.record.bundleIdentifier?.lowercased().contains(trimmed) ?? false)
            || (item.record.autosaveName?.lowercased().contains(trimmed) ?? false)
            || item.record.id.lowercased().contains(trimmed)
            || (item.record.isSpacer && ("spacer".contains(trimmed) || "间距".contains(trimmed)))
    }

    /// Visual Bar trays strictly show live/running items & custom spacers so offline apps never clutter the live strip.
    private func activeVisualItems(for section: MenuBarSection) -> [MenuBarItemViewModel] {
        sectionItems(for: section)
            .filter { ($0.isRunning || $0.record.isSpacer) && matchesSearch($0) }
    }

    /// All saved offline apps across all 3 sections for the collapsible Visual Bar footer tray.
    private var savedOfflineVisualItems: [MenuBarItemViewModel] {
        (engine.shownItems + engine.hiddenItems + engine.alwaysHiddenItems)
            .filter { !$0.isRunning && !$0.record.isSpacer && matchesSearch($0) }
    }

    /// List mode filtering (inline offline toggle).
    private func filteredItems(for section: MenuBarSection) -> [MenuBarItemViewModel] {
        let base = sectionItems(for: section)
        let offlineFiltered = engine.settings.showOfflineItemsInBoard
            ? base
            : base.filter { $0.isRunning || $0.record.isSpacer }
        return offlineFiltered.filter(matchesSearch)
    }

    // MARK: - Actionable Health Alert Strip

    private var healthAlertStrip: some View {
        VStack(spacing: 8) {
            if engine.health.isBartenderRunning {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(NexusTokens.warning)

                    Text(
                        l10n.t(
                            "Bartender 7 正在运行 — 同时运行两个菜单栏管理工具会导致图标显示冲突。",
                            "Bartender 7 is currently running — running two menu bar managers simultaneously causes conflicts."
                        )
                    )
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    NexusActionButton(
                        l10n.t("退出 Bartender 7", "Quit Bartender 7"),
                        systemImage: "xmark.circle",
                        variant: .subtleWarning,
                        size: .compact
                    ) {
                        engine.quitBartenderIfRunning()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: NexusTokens.radiusCard, style: .continuous)
                        .fill(NexusTokens.warning.opacity(colorScheme == .dark ? 0.18 : 0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NexusTokens.radiusCard, style: .continuous)
                        .strokeBorder(NexusTokens.warning.opacity(0.45), lineWidth: 1)
                )
            }

            if !engine.health.blockedBundleIDs.isEmpty {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(NexusTokens.warning)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.t("被 macOS 控制中心拦截 (\(engine.health.blockedBundleIDs.count))", "Blocked by macOS Control Center (\(engine.health.blockedBundleIDs.count))"))
                            .font(.system(size: 12, weight: .semibold))
                        Text(l10n.t("macOS 系统设置 → 菜单栏当前拦截了：\(blockedSummaryText)", "macOS System Settings → Menu Bar is currently blocking: \(blockedSummaryText)"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 6) {
                        ForEach(engine.health.blockedBundleIDs.prefix(3), id: \.self) { bundleID in
                            NexusActionButton(
                                l10n.t("解除拦截 \(friendlyAppName(for: bundleID))", "Unblock \(friendlyAppName(for: bundleID))"),
                                variant: .secondary,
                                size: .compact
                            ) {
                                engine.unblockInControlCenter(bundleID: bundleID)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: NexusTokens.radiusCard, style: .continuous)
                        .fill(NexusTokens.warning.opacity(colorScheme == .dark ? 0.14 : 0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NexusTokens.radiusCard, style: .continuous)
                        .strokeBorder(NexusTokens.warning.opacity(0.35), lineWidth: 1)
                )
            }
        }
    }

    private var blockedSummaryText: String {
        engine.health.blockedBundleIDs.map(friendlyAppName(for:)).joined(separator: ", ")
    }

    private func friendlyAppName(for bundleID: String) -> String {
        if let matched = engine.items.first(where: { $0.record.bundleIdentifier == bundleID }) {
            return MenuBarModuleMetadata.cleanDisplayName(for: matched.record)
        }
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }

    // MARK: - List Section Zone

    private func sectionZone(for section: MenuBarSection, items: [MenuBarItemViewModel]) -> some View {
        let isTargeted = dropTargetSection == section
        let totalInSection = sectionItems(for: section).count

        return LiquidGlassCard(
            cornerRadius: NexusTokens.radiusCard,
            padding: 12,
            isHighlighted: isTargeted,
            highlightColor: NexusTokens.brandPrimary
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: sectionSymbol(for: section))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(sectionTint(for: section))

                    Text(l10n.sectionTitle(section))
                        .font(.system(size: 13, weight: .semibold))

                    Text("\(items.count)\(items.count != totalInSection ? " / \(totalInSection)" : "")")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(sectionTint(for: section))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(sectionTint(for: section).opacity(0.14))
                        )

                    Spacer()

                    Text(l10n.sectionSubtitle(section))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if items.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                        Text(isTargeted ? l10n.t("拖放到此移入\(l10n.sectionTitle(section))", "Drop here to move into \(l10n.sectionTitle(section))") : emptySectionCopy(for: section))
                            .font(.system(size: 12))
                            .foregroundStyle(isTargeted ? NexusTokens.brandPrimary : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )
                            .foregroundStyle(isTargeted ? NexusTokens.brandPrimary.opacity(0.75) : Color.secondary.opacity(0.25))
                    )
                } else {
                    VStack(spacing: 5) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            LayoutItemRow(
                                item: item,
                                index: index,
                                totalCount: items.count,
                                language: engine.settings.language,
                                onMoveSection: { targetSection in
                                    performMoveSection(itemID: item.id, to: targetSection)
                                },
                                onReorder: { targetIndex in
                                    performReorder(itemID: item.id, in: section, toIndex: targetIndex)
                                },
                                onDropItemBefore: { droppedID in
                                    performDrop(droppedID: droppedID, into: section, beforeIndex: index, visibleItems: items)
                                },
                                onRemoveOffline: {
                                    withAnimation(springAnimation) {
                                        engine.removeOfflineItem(itemID: item.id)
                                    }
                                },
                                onRemoveSpacer: {
                                    withAnimation(springAnimation) {
                                        engine.removeSpacer(itemID: item.id)
                                    }
                                },
                                onUnblock: { bundleID in
                                    engine.unblockInControlCenter(bundleID: bundleID)
                                }
                            )
                        }
                    }
                }
            }
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return performDropAtEnd(droppedID: droppedID, into: section)
        } isTargeted: { targeted in
            withAnimation(springAnimation) {
                dropTargetSection = targeted ? section : (dropTargetSection == section ? nil : dropTargetSection)
            }
        }
    }

    private func sectionSymbol(for section: MenuBarSection) -> String {
        switch section {
        case .shown: return "eye.fill"
        case .hidden: return "eye.slash.fill"
        case .alwaysHidden: return "lock.rectangle.stack.fill"
        }
    }

    private func sectionTint(for section: MenuBarSection) -> Color {
        switch section {
        case .shown: return NexusTokens.live
        case .hidden: return NexusTokens.brandPrimary
        case .alwaysHidden: return Color.purple
        }
    }

    private func emptySectionCopy(for section: MenuBarSection) -> String {
        let name = l10n.sectionTitle(section)
        if !searchText.isEmpty {
            return l10n.t("\(name)中没有匹配的实时项目。", "No matching live items in \(name).")
        }
        return l10n.t("将任意图标或间距拖放到此处以放入\(name)。", "Drag any icon or spacer here to place it in \(name).")
    }

    // MARK: - Bottom Status Toast

    private var activeToast: (text: String, isError: Bool)? {
        if let err = engine.lastErrorMessage, !err.isEmpty {
            return (err, true)
        }
        if let msg = engine.lastStatusMessage, !msg.isEmpty {
            return (msg, false)
        }
        return nil
    }

    private func statusToastBar(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.octagon.fill" : "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isError ? NexusTokens.danger : NexusTokens.brandPrimary)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(
            (isError ? NexusTokens.danger : NexusTokens.brandPrimary)
                .opacity(colorScheme == .dark ? 0.18 : 0.11)
        )
        .overlay(alignment: .top) {
            Divider().opacity(0.5)
        }
    }
}

// MARK: - Interactive 44pt Live macOS 27 Tahoe Menu Bar Preview Card (Shown · 始终显示)

private struct LiveMenuBarPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let engine: NexusMenuBarEngine
    let items: [MenuBarItemViewModel]
    let activeTotalCount: Int
    let offlineCount: Int
    let liveSpacing: CGFloat
    let isSectionDropTargeted: Bool
    @Binding var autoApplyOrder: Bool
    let hasPendingOrderApply: Bool
    let onApplyOrderLive: () -> Void
    let onMoveSection: (String, MenuBarSection) -> Void
    let onReorderRelative: (String, Int) -> Void
    let onDropBefore: (String, Int) -> Bool
    let onDropAtEnd: (String) -> Bool
    let onDropTargetedChanged: (Bool) -> Void
    let onRemoveOffline: (String) -> Void
    let onUnblock: (String) -> Void
    let onUpdateSpacer: (String, SpacerVisualStyle, Double) -> Void
    let onRemoveSpacer: (String) -> Void

    private static let notchBudgetPt: Int = 680
    private static let overflowWarningThresholdPt: Int = 620

    private var l10n: L10n {
        L10n(engine.settings.language)
    }

    private var allActiveShownItems: [MenuBarItemViewModel] {
        engine.activeShownItems.filter {
            $0.record.systemModule != .clock && $0.record.systemModule != .controlCenter
        }
    }

    /// Items rendered in the middle draggable preview strip (Clock & Control Center are permanently
    /// anchored at the far right of the preview bar so they are never duplicated or double-counted).
    private var previewStripItems: [MenuBarItemViewModel] {
        items.filter {
            $0.record.systemModule != .clock && $0.record.systemModule != .controlCenter
        }
    }

    private var estimatedRightSideWidthPt: Int {
        let itemsWidth: CGFloat = allActiveShownItems.reduce(0) { partial, item in
            if item.record.isSpacer {
                return partial + max(8, CGFloat(item.record.spacerWidth ?? 20))
            }
            if let liveW = item.liveWidth, liveW > 4 {
                return partial + CGFloat(liveW)
            }
            if MenuBarModuleMetadata.moduleGlyph(for: item.record) != nil {
                return partial + 54
            }
            return partial + 24
        }
        let interItemGaps = CGFloat(max(0, allActiveShownItems.count - 1)) * max(2, liveSpacing)
        // Pinned anchors on far right: Nexus trigger (~28pt) + Control Center (~26pt) + Clock (~78pt) + gaps (~16pt)
        let pinnedAnchorsWidth: CGFloat = 148
        return Int(round(itemsWidth + interItemGaps + pinnedAnchorsWidth))
    }

    private var isNearOverflow: Bool {
        estimatedRightSideWidthPt > Self.overflowWarningThresholdPt
    }

    private var springAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: NexusTokens.reducedDuration)
            : .spring(response: 0.24, dampingFraction: 0.84)
    }

    var body: some View {
        LiquidGlassCard(
            cornerRadius: NexusTokens.radiusPanel,
            padding: 12,
            isHighlighted: isSectionDropTargeted,
            highlightColor: NexusTokens.brandPrimaryHover
        ) {
            VStack(alignment: .leading, spacing: 9) {
                headerSection
                tahoeMenuBarPreviewFrame
            }
        }
        .overlay {
            if isSectionDropTargeted {
                RoundedRectangle(cornerRadius: NexusTokens.radiusPanel, style: .continuous)
                    .strokeBorder(
                        NexusTokens.brandPrimaryHover,
                        style: StrokeStyle(lineWidth: 2, dash: [7, 4])
                    )
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropAtEnd(droppedID)
        } isTargeted: { targeted in
            onDropTargetedChanged(targeted)
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Row 1: Title + Live Badge + Capture Real Icons + Apply Order Live
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                    Text(l10n.t("真实菜单栏预览 · 始终显示", "Real Menu Bar Preview · Shown"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    Text("\(items.count)\(items.count != activeTotalCount ? " / \(activeTotalCount)" : "") \(l10n.t("实时", "live"))")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(NexusTokens.live)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(NexusTokens.live.opacity(0.14))
                        )

                    if offlineCount > 0 {
                        Text("+\(offlineCount) \(l10n.t("离线", "offline"))")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 6)

                // Capture Real Icons button
                NexusActionButton(
                    l10n.t("抓取真实图标", "Capture Real Icons"),
                    systemImage: "camera.viewfinder",
                    variant: .secondary,
                    size: .compact
                ) {
                    if engine.health.hasScreenRecordingPermission {
                        engine.captureLiveSnapshots()
                    } else {
                        engine.requestScreenRecordingPermission()
                    }
                }
                .help(captureTooltipText)

                // Apply Order Live button (luminous cyan primary button with glow when order changes are waiting)
                NexusActionButton(
                    variant: .primary,
                    size: .compact,
                    isGlowing: hasPendingOrderApply,
                    action: onApplyOrderLive
                ) {
                    HStack(spacing: 5) {
                        if hasPendingOrderApply {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 5.5, height: 5.5)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        Text(l10n.t("立即应用排序", "Apply Order Live"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .help(l10n.t("将拖拽后的图标与间距排序写入 macOS 27 并立即刷新 MenuBarAgent", "Write your dragged icon & spacer order to macOS 27 and refresh MenuBarAgent immediately"))
            }

            // Row 2: Crisp non-truncating subtitle + Live Width / Overflow Meter + Unified Tahoe Toggle
            HStack(spacing: 10) {
                Text(
                    isSectionDropTargeted
                        ? l10n.t("松手放入始终显示", "Release to place in Shown")
                        : l10n.t("左右拖拽排序，或拖入下方隐藏分区", "Drag to reorder or drop into trays below")
                )
                .font(.system(size: 11, weight: isSectionDropTargeted ? .semibold : .regular))
                .foregroundStyle(isSectionDropTargeted ? NexusTokens.brandPrimaryHover : .secondary)
                .lineLimit(1)

                Spacer(minLength: 8)

                overflowMeterPill

                Toggle(isOn: $autoApplyOrder) {
                    Text(l10n.t("自动同步排序", "Auto-Apply Order"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .toggleStyle(NexusSwitchStyle())
                .fixedSize()
                .help(l10n.t("每次在始终显示区调整排序后自动刷新 MenuBarAgent", "Automatically refresh MenuBarAgent immediately whenever you reorder icons in Shown"))
            }
        }
    }

    private var captureTooltipText: String {
        if engine.health.hasScreenRecordingPermission {
            let count = engine.health.capturedSnapshotCount
            return count > 0
                ? l10n.t("刷新 ScreenCaptureKit 实时菜单栏图标快照（已缓存 \(count) 个）。", "Refresh live ScreenCaptureKit menu bar icon snapshots (\(count) cached).")
                : l10n.t("通过 ScreenCaptureKit 抓取真实菜单栏图标像素（如 iStat Menus 传感器、天气与组合模块）。", "Capture real menu bar icon pixels via ScreenCaptureKit (e.g. iStat Menus Sensors, Weather & Combined).")
        }
        return l10n.t("可选 — 授予屏幕录制权限仅用于在此 1:1 预览条中展示真实菜单栏图标像素。", "Optional — grants Screen Recording solely to display real menu bar icon pixels (like iStat Menus Sensors & Weather) in this 1:1 preview.")
    }

    private var overflowMeterPill: some View {
        let total = estimatedRightSideWidthPt
        let tint = isNearOverflow ? NexusTokens.warning : NexusTokens.live
        let label = isNearOverflow
            ? "\(total)pt / \(Self.notchBudgetPt)pt · \(l10n.t("接近溢出", "Near Overflow"))"
            : "\(total)pt / \(Self.notchBudgetPt)pt · \(l10n.t("安全", "Safe"))"

        return HStack(spacing: 4) {
            if isNearOverflow {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9.5, weight: .bold))
            } else {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.14))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(0.32), lineWidth: 0.75)
        )
        .fixedSize()
        .help(l10n.t("MacBook 刘海右侧当前已显示图标与间距的估算总宽。保持在 620pt 以下可避免 macOS 27 出现 << 折叠溢出。", "Estimated width of your live Shown items + spacing right of the MacBook notch. Stay under 620pt to avoid macOS 27 << overflow."))
    }

    private var tahoeMenuBarPreviewFrame: some View {
        ZStack(alignment: .top) {
            // Subtle macOS 27 Tahoe desktop wallpaper strip underneath the translucent menu bar
            tahoeDesktopWallpaperStrip

            // 44pt authentic frosted glass macOS 27 Tahoe top menu bar
            HStack(spacing: 0) {
                // Left side: Apple + Finder File Edit View
                HStack(spacing: 11) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 13, weight: .semibold))
                    Text(l10n.t("访达", "Finder"))
                        .font(.system(size: 12.5, weight: .bold))
                    Text(l10n.t("文件", "File"))
                        .font(.system(size: 12.5, weight: .medium))
                        .opacity(0.86)
                    Text(l10n.t("编辑", "Edit"))
                        .font(.system(size: 12.5, weight: .medium))
                        .opacity(0.86)
                    Text(l10n.t("显示", "View"))
                        .font(.system(size: 12.5, weight: .medium))
                        .opacity(0.86)
                }
                .foregroundStyle(barTextColor)
                .padding(.leading, 12)
                .fixedSize()

                Spacer(minLength: 8)

                // Realistic MacBook Notch silhouette hugging the top edge with clean container separation
                livePreviewNotch
                    .padding(.leading, 6)
                    .padding(.trailing, 10)
                    .zIndex(2)

                // Interactive Right Side (exact L→R order): Directly draggable & droppable Shown items
                if previewStripItems.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSectionDropTargeted ? NexusTokens.brandPrimaryHover : barTextColor.opacity(0.62))
                        Text(
                            isSectionDropTargeted
                                ? l10n.t("松手即可在顶部菜单栏显示", "Drop here to show in Menu Bar")
                                : l10n.t("从下方隐藏区 / 总是隐藏区拖拽图标到此处", "Drag icons here from Hidden / Always Hidden")
                        )
                            .font(.system(size: 11.5, weight: isSectionDropTargeted ? .semibold : .medium))
                            .foregroundStyle(isSectionDropTargeted ? NexusTokens.brandPrimaryHover : barTextColor.opacity(0.68))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else {
                    GeometryReader { proxy in
                        let fadeFraction = min(0.10, 16.0 / max(1.0, proxy.size.width))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 0) {
                                // Empty leading area to the left of the first shown item inserts at index 0
                                StartOfPreviewBarDropZone { droppedID in
                                    onDropBefore(droppedID, 0)
                                }
                                .padding(.leading, 10)

                                HStack(spacing: max(2, liveSpacing)) {
                                    ForEach(Array(previewStripItems.enumerated()), id: \.element.id) { _, item in
                                        let originalIndex = items.firstIndex(where: { $0.id == item.id }) ?? 0
                                        LiveMenuBarPreviewItem(
                                            item: item,
                                            index: originalIndex,
                                            totalCount: items.count,
                                            barTextColor: barTextColor,
                                            language: engine.settings.language,
                                            onMoveSection: { targetSection in
                                                onMoveSection(item.id, targetSection)
                                            },
                                            onReorderRelative: { delta in
                                                onReorderRelative(item.id, delta)
                                            },
                                            onDropBefore: { droppedID in
                                                onDropBefore(droppedID, originalIndex)
                                            },
                                            onRemoveOffline: {
                                                onRemoveOffline(item.id)
                                            },
                                            onUnblock: onUnblock,
                                            onUpdateSpacer: { style, width in
                                                onUpdateSpacer(item.id, style, width)
                                            },
                                            onRemoveSpacer: {
                                                onRemoveSpacer(item.id)
                                            }
                                        )
                                    }
                                }
                                .animation(springAnimation, value: previewStripItems.map(\.id))
                                .animation(springAnimation, value: liveSpacing)

                                // Trailing drop zone right before pinned Nexus trigger appends to end of Shown
                                EndOfPreviewBarDropZone { droppedID in
                                    onDropAtEnd(droppedID)
                                }
                            }
                            .frame(minWidth: max(180, proxy.size.width), minHeight: 44, maxHeight: 44, alignment: .trailing)
                        }
                        .defaultScrollAnchor(.trailing)
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: fadeFraction),
                                    .init(color: .black, location: 0.985),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                }

                // Far-right pinned Nexus Trigger + Control Center + Clock
                HStack(spacing: max(6, min(12, liveSpacing))) {
                    // Pinned Nexus trigger icon
                    Image(systemName: engine.settings.triggerIconStyle.sfSymbol(expanded: false))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimaryHover)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.24 : 0.16))
                        )
                        .help(l10n.t("Nexus Menu Bar 触发图标（固定于最右侧）", "Nexus Menu Bar Trigger (Pinned at far right)"))

                    // Pinned Control Center
                    Image(systemName: "switch.2")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(barTextColor.opacity(0.92))
                        .help(l10n.t("控制中心（macOS 27 强制固定）", "Control Center (Pinned by macOS 27)"))

                    // Pinned Clock
                    Text(Self.formattedPreviewClock(for: engine.settings.language))
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(barTextColor.opacity(0.94))
                        .help(l10n.t("时钟（macOS 27 强制固定）", "Clock (Pinned by macOS 27)"))
                }
                .padding(.trailing, 12)
                .fixedSize()
            }
            .frame(height: 44)
            .background {
                if reduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.11 : 0.44),
                                    Color.white.opacity(colorScheme == .dark ? 0.02 : 0.12)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.65))
                    .frame(height: 0.75)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(
                        isSectionDropTargeted
                            ? NexusTokens.brandPrimaryHover.opacity(0.85)
                            : (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12))
                    )
                    .frame(height: isSectionDropTargeted ? 1.5 : 0.75)
            }
        }
        .frame(height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isSectionDropTargeted
                        ? NexusTokens.brandPrimaryHover
                        : (colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12)),
                    lineWidth: isSectionDropTargeted ? 1.75 : 0.85
                )
        )
        .shadow(
            color: isSectionDropTargeted ? NexusTokens.brandPrimaryHover.opacity(0.32) : .clear,
            radius: isSectionDropTargeted ? 9 : 0,
            x: 0,
            y: 0
        )
    }

    private var tahoeDesktopWallpaperStrip: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [
                        Color(red: 0.05, green: 0.12, blue: 0.22),
                        Color(red: 0.07, green: 0.24, blue: 0.34),
                        Color(red: 0.11, green: 0.19, blue: 0.36),
                        Color(red: 0.06, green: 0.14, blue: 0.24)
                    ]
                    : [
                        Color(red: 0.64, green: 0.82, blue: 0.94),
                        Color(red: 0.76, green: 0.90, blue: 0.95),
                        Color(red: 0.68, green: 0.84, blue: 0.92),
                        Color(red: 0.58, green: 0.76, blue: 0.90)
                    ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Soft atmospheric Lake Tahoe light band
            RadialGradient(
                colors: [
                    NexusTokens.brandPrimaryHover.opacity(colorScheme == .dark ? 0.34 : 0.26),
                    Color.clear
                ],
                center: .init(x: 0.68, y: 0.85),
                startRadius: 8,
                endRadius: 220
            )
        }
    }

    private var livePreviewNotch: some View {
        VStack(spacing: 0) {
            ZStack {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 9,
                    bottomTrailingRadius: 9,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(Color.black)
                .frame(width: 78, height: 24)

                Circle()
                    .fill(Color(red: 0.10, green: 0.18, blue: 0.30))
                    .frame(width: 6, height: 6)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5)
                    )
            }
            Spacer(minLength: 0)
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }

    private var barTextColor: Color {
        colorScheme == .dark ? Color.white : Color.black
    }

    private static func formattedPreviewClock(for language: AppLanguageMode) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language.resolvesToChinese ? "zh_Hans_CN" : "en_US_POSIX")
        formatter.dateFormat = "E HH:mm"
        return formatter.string(from: Date())
    }
}

// MARK: - Directly Draggable & Droppable Item inside the 44pt Real Menu Bar Preview

private struct LiveMenuBarPreviewItem: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: MenuBarItemViewModel
    let index: Int
    let totalCount: Int
    let barTextColor: Color
    let language: AppLanguageMode
    let onMoveSection: (MenuBarSection) -> Void
    let onReorderRelative: (Int) -> Void
    let onDropBefore: (String) -> Bool
    let onRemoveOffline: () -> Void
    let onUnblock: (String) -> Void
    let onUpdateSpacer: (SpacerVisualStyle, Double) -> Void
    let onRemoveSpacer: () -> Void

    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var showInspector: Bool = false

    private var l10n: L10n {
        L10n(language)
    }

    private var isLocked: Bool {
        item.isForceVisibleSystemItem
    }

    private var isSpacer: Bool {
        item.record.isSpacer
    }

    var body: some View {
        let interactiveBody = ZStack {
            // Subtle hover / active highlight capsule inside the 44pt menu bar
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(itemBackgroundFill)
                .overlay {
                    if isSpacer && (item.record.spacerStyle ?? .blank) == .blank {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                NexusTokens.brandPrimaryHover.opacity(isHovered || showInspector ? 0.85 : 0.34),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])
                            )
                    } else if isHovered || showInspector || isDropTargeted {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                showInspector || isDropTargeted
                                    ? NexusTokens.brandPrimaryHover.opacity(0.85)
                                    : barTextColor.opacity(colorScheme == .dark ? 0.24 : 0.16),
                                lineWidth: 0.9
                            )
                    }
                }

            MenuBarGlyphPreviewView(
                item: item,
                height: 24,
                isLivePreview: true,
                language: language
            )
            .padding(.horizontal, isSpacer ? 1 : 4)

            if !isSpacer && item.isBlockedByControlCenter {
                Circle()
                    .fill(NexusTokens.warning)
                    .frame(width: 6.5, height: 6.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .offset(x: -1, y: 2)
            } else if !isSpacer && isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(barTextColor.opacity(0.65))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .offset(x: -1, y: 2)
            }
        }
        .frame(
            minWidth: isSpacer ? max(16, CGFloat(item.record.spacerWidth ?? 20)) : 26,
            minHeight: 34,
            maxHeight: 34
        )
        .contentShape(Rectangle())
        .scaleEffect(isHovered ? 1.05 : 1.0)
        .animation(
            reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.20, dampingFraction: 0.82),
            value: isHovered
        )
        .onTapGesture {
            showInspector = true
        }
        .popover(isPresented: $showInspector, arrowEdge: .bottom) {
            MenuBarItemInspectorPopover(
                item: item,
                index: index,
                totalCount: totalCount,
                language: language,
                showSectionTag: false,
                onDismiss: { showInspector = false },
                onMoveSection: onMoveSection,
                onReorderRelative: onReorderRelative,
                onRemoveOffline: onRemoveOffline,
                onUnblock: onUnblock,
                onUpdateSpacer: onUpdateSpacer,
                onRemoveSpacer: onRemoveSpacer
            )
        }

        let draggableBody = Group {
            if isLocked {
                interactiveBody
            } else {
                interactiveBody.draggable(item.id) {
                    MenuBarItemDragPreview(item: item, language: language)
                }
            }
        }

        HStack(spacing: 2) {
            // Glowing cyan vertical insertion indicator on the left edge when hovering a drag over this item
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(NexusTokens.brandPrimaryHover)
                .frame(width: isDropTargeted ? 3 : 0, height: 28)
                .shadow(color: NexusTokens.brandPrimaryHover.opacity(0.90), radius: 5, x: 0, y: 0)
                .opacity(isDropTargeted ? 1 : 0)
                .animation(
                    reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
                    value: isDropTargeted
                )

            draggableBody
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropBefore(droppedID)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .help(tooltipText)
    }

    private var itemBackgroundFill: Color {
        if showInspector || isDropTargeted {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.30 : 0.22)
        }
        if isHovered {
            return barTextColor.opacity(colorScheme == .dark ? 0.16 : 0.10)
        }
        if isSpacer && (item.record.spacerStyle ?? .blank) == .blank {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.12 : 0.08)
        }
        return Color.clear
    }

    private var tooltipText: String {
        if isSpacer {
            let styleName = l10n.spacerStyleTitle(item.record.spacerStyle ?? .blank)
            let w = Int(round(item.record.spacerWidth ?? 20))
            return l10n.t(
                "间距（\(styleName) · \(w)pt）• 左右拖拽排序、向下拖入隐藏区，或点击编辑",
                "Spacer (\(styleName) · \(w)pt) • Drag L/R to reorder, drag down to hide, or click to edit"
            )
        }
        let cleanName = MenuBarModuleMetadata.cleanDisplayName(for: item.record)
        if isLocked {
            return l10n.t(
                "\(cleanName) • macOS 27 系统固定 • 点击查看详情",
                "\(cleanName) • System Pinned by macOS 27 • Click to inspect"
            )
        }
        return l10n.t(
            "\(cleanName) • 左右拖拽排序、向下拖入隐藏区，或点击查看详情",
            "\(cleanName) • Drag L/R to reorder, drag down to Hidden/Always Hidden, or click to inspect"
        )
    }
}

// MARK: - Leading & Trailing Drop Zones inside the 44pt Real Menu Bar Preview

private struct StartOfPreviewBarDropZone: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onDropAtStart: (String) -> Bool

    @State private var isTargeted: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 10)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(NexusTokens.brandPrimaryHover)
                .frame(width: isTargeted ? 3 : 0, height: 28)
                .shadow(color: NexusTokens.brandPrimaryHover.opacity(0.90), radius: 5, x: 0, y: 0)
                .opacity(isTargeted ? 1 : 0)
                .padding(.trailing, isTargeted ? 4 : 0)
        }
        .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
        .contentShape(Rectangle())
        .animation(
            reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
            value: isTargeted
        )
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropAtStart(droppedID)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

private struct EndOfPreviewBarDropZone: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onDropAtEnd: (String) -> Bool

    @State private var isTargeted: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(NexusTokens.brandPrimaryHover)
                .frame(width: isTargeted ? 3 : 0, height: 28)
                .shadow(color: NexusTokens.brandPrimaryHover.opacity(0.90), radius: 5, x: 0, y: 0)
                .opacity(isTargeted ? 1 : 0)
        }
        .frame(width: isTargeted ? 16 : 12, height: 38)
        .contentShape(Rectangle())
        .animation(
            reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
            value: isTargeted
        )
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropAtEnd(droppedID)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

// MARK: - End-of-Tray Drop Zone

private struct EndOfTrayDropZone: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onDropAtEnd: (String) -> Bool

    @State private var isTargeted: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(NexusTokens.brandPrimaryHover)
                .frame(width: isTargeted ? 3 : 0, height: 48)
                .shadow(color: NexusTokens.brandPrimaryHover.opacity(0.85), radius: 5, x: 0, y: 0)
                .opacity(isTargeted ? 1 : 0)
        }
        .frame(width: isTargeted ? 22 : 24, height: 64)
        .contentShape(Rectangle())
        .animation(
            reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
            value: isTargeted
        )
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropAtEnd(droppedID)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

// MARK: - Shared Drag Preview Pill

private struct MenuBarItemDragPreview: View {
    let item: MenuBarItemViewModel
    let language: AppLanguageMode

    private var l10n: L10n {
        L10n(language)
    }

    private var shortLabel: String {
        MenuBarModuleMetadata.shortTileLabel(for: item.record, language: language)
    }

    private var cleanName: String {
        MenuBarModuleMetadata.cleanDisplayName(for: item.record)
    }

    var body: some View {
        HStack(spacing: 7) {
            if item.record.isSpacer {
                MenuBarGlyphPreviewView(item: item, height: 20, isLivePreview: false, maxWidth: 32, language: language)
                Text("\(l10n.t("间距", "Spacer")) · \(shortLabel)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            } else if ItemIconCache.shared.snapshotImage(forPath: item.snapshotImagePath) != nil {
                MenuBarGlyphPreviewView(item: item, height: 20, isLivePreview: true, maxWidth: 44, language: language)
                Text(cleanName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            } else {
                ItemIconView(item: item, size: 22)
                Text(cleanName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(NexusTokens.brandPrimaryHover.opacity(0.75), lineWidth: 1)
        )
    }
}

// MARK: - Visual Menu Bar Tile (Zero-Conflict Tap + Drag + Drop for Hidden / Always Hidden / Offline)

private struct VisualMenuBarTile: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: MenuBarItemViewModel
    let index: Int
    let totalCount: Int
    let section: MenuBarSection
    let language: AppLanguageMode
    var showSectionTag: Bool = false
    let onMoveSection: (MenuBarSection) -> Void
    let onReorderRelative: (Int) -> Void
    let onDropBefore: (String) -> Bool
    let onRemoveOffline: () -> Void
    let onUnblock: (String) -> Void
    let onUpdateSpacer: (SpacerVisualStyle, Double) -> Void
    let onRemoveSpacer: () -> Void

    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var showInspector: Bool = false

    private var l10n: L10n {
        L10n(language)
    }

    private var isLocked: Bool {
        item.isForceVisibleSystemItem
    }

    private var isSpacer: Bool {
        item.record.isSpacer
    }

    private var hasCapturedSnapshot: Bool {
        !isSpacer && ItemIconCache.shared.snapshotImage(forPath: item.snapshotImagePath) != nil
    }

    private var shortLabel: String {
        MenuBarModuleMetadata.shortTileLabel(for: item.record, language: language)
    }

    var body: some View {
        let tileBody = VStack(spacing: 5) {
            ZStack {
                // Tactile Rounded Squircle Tile
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(tileSurfaceColor)
                    .frame(width: tileBoxWidth, height: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                tileBorderColor,
                                style: isSpacer
                                    ? StrokeStyle(lineWidth: isHovered || showInspector ? 1.4 : 1, dash: [4, 2.5])
                                    : StrokeStyle(lineWidth: isHovered || showInspector ? 1.25 : 0.75)
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.06),
                        radius: isHovered ? 5 : 2,
                        x: 0,
                        y: isHovered ? 2 : 1
                    )

                if isSpacer {
                    MenuBarGlyphPreviewView(
                        item: item,
                        height: 26,
                        isLivePreview: false,
                        maxWidth: 40,
                        language: language
                    )
                } else if hasCapturedSnapshot {
                    MenuBarGlyphPreviewView(
                        item: item,
                        height: 24,
                        isLivePreview: false,
                        maxWidth: tileBoxWidth - 10,
                        language: language
                    )
                } else {
                    ItemIconView(item: item, size: 28)
                }

                // Bottom-right live status dot (non-spacers only)
                if !isSpacer {
                    Circle()
                        .fill(item.isRunning ? NexusTokens.live : NexusTokens.offline)
                        .frame(width: 8, height: 8)
                        .overlay(
                            Circle()
                                .strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 1.4)
                        )
                        .frame(width: tileBoxWidth, height: 44, alignment: .bottomTrailing)
                        .offset(x: 2, y: 2)
                }

                // Top-right subtle badge (Blocked / Locked / Independent Per-Module / Bundle sibling count)
                if !isSpacer {
                    if item.isBlockedByControlCenter {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(NexusTokens.warning)
                            .background(Circle().fill(Color(nsColor: .controlBackgroundColor)).frame(width: 10, height: 10))
                            .frame(width: tileBoxWidth, height: 44, alignment: .topTrailing)
                            .offset(x: 3, y: -3)
                    } else if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(3)
                            .background(Circle().fill(.ultraThinMaterial))
                            .frame(width: tileBoxWidth, height: 44, alignment: .topTrailing)
                            .offset(x: 3, y: -3)
                    } else if MenuBarModuleMetadata.supportsIndependentPerModuleControl(item.record) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(NexusTokens.live)
                            .background(Circle().fill(Color(nsColor: .controlBackgroundColor)).frame(width: 9, height: 9))
                            .frame(width: tileBoxWidth, height: 44, alignment: .topTrailing)
                            .offset(x: 3, y: -3)
                    } else if item.isPartOfMultiItemBundle {
                        Text("\(item.bundleSiblingCount)")
                            .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(NexusTokens.brandPrimary)
                            )
                            .frame(width: tileBoxWidth, height: 44, alignment: .topTrailing)
                            .offset(x: 4, y: -4)
                    }
                }
            }

            // Crisp Label (distinct per-module tag or spacer width + style icon)
            if isSpacer {
                HStack(spacing: 3) {
                    Image(systemName: MenuBarModuleMetadata.spacerStyleIcon(for: item.record.spacerStyle ?? .blank))
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                    Text(shortLabel)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(NexusTokens.brandPrimary)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    Capsule(style: .continuous)
                        .fill(NexusTokens.brandPrimary.opacity(0.14))
                )
            } else {
                VStack(spacing: 1) {
                    Text(shortLabel)
                        .font(.system(size: 10, weight: isHovered ? .semibold : .medium))
                        .foregroundStyle(isLocked ? .secondary : (item.isRunning ? .primary : .secondary))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: max(60, tileBoxWidth + 8))

                    if showSectionTag {
                        Text(l10n.sectionTitle(item.record.section))
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
        .scaleEffect(isHovered ? 1.03 : 1.0)
        .animation(
            reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.22, dampingFraction: 0.8),
            value: isHovered
        )
        .onTapGesture {
            showInspector = true
        }
        .popover(isPresented: $showInspector, arrowEdge: .bottom) {
            MenuBarItemInspectorPopover(
                item: item,
                index: index,
                totalCount: totalCount,
                language: language,
                showSectionTag: showSectionTag,
                onDismiss: { showInspector = false },
                onMoveSection: onMoveSection,
                onReorderRelative: onReorderRelative,
                onRemoveOffline: onRemoveOffline,
                onUnblock: onUnblock,
                onUpdateSpacer: onUpdateSpacer,
                onRemoveSpacer: onRemoveSpacer
            )
        }

        let draggableTile = Group {
            if isLocked {
                tileBody
            } else {
                tileBody.draggable(item.id) {
                    MenuBarItemDragPreview(item: item, language: language)
                }
            }
        }

        HStack(spacing: 3) {
            // Glowing cyan vertical insertion indicator on the left edge during drag-over
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(NexusTokens.brandPrimaryHover)
                .frame(width: isDropTargeted ? 3 : 0, height: 48)
                .shadow(color: NexusTokens.brandPrimaryHover.opacity(0.85), radius: 5, x: 0, y: 0)
                .opacity(isDropTargeted ? 1 : 0)
                .animation(
                    reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.8),
                    value: isDropTargeted
                )

            draggableTile
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropBefore(droppedID)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .help(tooltipText)
    }

    private var tileBoxWidth: CGFloat {
        if isSpacer {
            return 48
        }
        if hasCapturedSnapshot, let liveW = item.liveWidth, liveW > 38 {
            return min(66, max(44, CGFloat(liveW) * 0.85))
        }
        return 44
    }

    private var tileSurfaceColor: Color {
        if showInspector || isDropTargeted {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.24 : 0.15)
        }
        if isSpacer {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.11 : 0.06)
        }
        if isHovered {
            return Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.08)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045)
    }

    private var tileBorderColor: Color {
        if showInspector || isDropTargeted {
            return NexusTokens.brandPrimaryHover.opacity(0.85)
        }
        if isSpacer {
            return NexusTokens.brandPrimary.opacity(isHovered ? 0.85 : 0.50)
        }
        if isHovered {
            return NexusTokens.brandPrimary.opacity(0.55)
        }
        return colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }

    private var tooltipText: String {
        if isSpacer {
            let styleName = l10n.spacerStyleTitle(item.record.spacerStyle ?? .blank)
            let w = Int(round(item.record.spacerWidth ?? 20))
            return l10n.t(
                "间距（\(styleName) · \(w)pt）• 拖拽调整位置或点击自定义",
                "Spacer (\(styleName) · \(w)pt) • Drag to reposition or click to customize"
            )
        }
        var parts = [MenuBarModuleMetadata.cleanDisplayName(for: item.record)]
        parts.append(item.isRunning ? l10n.t("运行中", "Running") : l10n.t("已保存（离线）", "Saved (Offline)"))
        if isLocked {
            parts.append(l10n.t("系统固定", "System Pinned"))
        } else {
            parts.append(l10n.t("拖到上方真实菜单栏预览区或点击查看详情", "Drag up to Real Menu Bar Preview or click to inspect"))
        }
        return parts.joined(separator: " • ")
    }
}

// MARK: - Shared Quick Inspector Popover (Spacer & Item)

private struct MenuBarItemInspectorPopover: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: MenuBarItemViewModel
    let index: Int
    let totalCount: Int
    let language: AppLanguageMode
    let showSectionTag: Bool
    let onDismiss: () -> Void
    let onMoveSection: (MenuBarSection) -> Void
    let onReorderRelative: (Int) -> Void
    let onRemoveOffline: () -> Void
    let onUnblock: (String) -> Void
    let onUpdateSpacer: (SpacerVisualStyle, Double) -> Void
    let onRemoveSpacer: () -> Void

    private var l10n: L10n {
        L10n(language)
    }

    private var isLocked: Bool {
        item.isForceVisibleSystemItem
    }

    private var isSpacer: Bool {
        item.record.isSpacer
    }

    private var hasCapturedSnapshot: Bool {
        !isSpacer && ItemIconCache.shared.snapshotImage(forPath: item.snapshotImagePath) != nil
    }

    var body: some View {
        if isSpacer {
            spacerInspectorPopover
        } else {
            tileInspectorPopover
        }
    }

    // MARK: - Spacer Inspector Popover

    private var spacerInspectorPopover: some View {
        let currentStyle = item.record.spacerStyle ?? .blank
        let currentWidth = max(8, min(64, item.record.spacerWidth ?? 20))

        let widthBinding = Binding<Double>(
            get: { currentWidth },
            set: { newWidth in
                onUpdateSpacer(currentStyle, round(newWidth))
            }
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ItemIconView(item: item, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.t("自定义菜单栏间距", "Custom Menu Bar Spacer"))
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(l10n.spacerStyleTitle(currentStyle)) · \(Int(round(currentWidth)))pt")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            // Live Miniature Preview
            HStack(spacing: 6) {
                Image(systemName: "wifi")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                MenuBarGlyphPreviewView(item: item, height: 22, isLivePreview: true)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                NexusTokens.brandPrimary.opacity(0.35),
                                style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])
                            )
                    )
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
            )

            // Style Picker
            VStack(alignment: .leading, spacing: 6) {
                Text(l10n.t("样式", "Style"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    spacerStyleButton(title: l10n.spacerStyleShort(.blank), style: .blank, currentWidth: currentWidth)
                    spacerStyleButton(title: l10n.spacerStyleShort(.divider), style: .divider, currentWidth: currentWidth)
                    spacerStyleButton(title: l10n.spacerStyleShort(.dot), style: .dot, currentWidth: currentWidth)
                }
            }

            // Width Slider (8–64pt)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(l10n.t("宽度", "Width"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(round(currentWidth))) pt")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(NexusTokens.brandPrimary)
                }
                Slider(value: widthBinding, in: 8...64, step: 2)
                    .tint(NexusTokens.brandPrimary)
            }

            // Move Left / Right
            HStack(spacing: 8) {
                NexusActionButton(
                    l10n.t("左移", "Move Left"),
                    systemImage: "chevron.left",
                    variant: .secondary,
                    size: .compact,
                    fullWidth: true
                ) {
                    onReorderRelative(-1)
                }
                .disabled(index == 0)

                NexusActionButton(
                    l10n.t("右移", "Move Right"),
                    systemImage: "chevron.right",
                    variant: .secondary,
                    size: .compact,
                    fullWidth: true
                ) {
                    onReorderRelative(1)
                }
                .disabled(index >= totalCount - 1)
            }

            Divider().opacity(0.5)

            HStack {
                Spacer()
                NexusActionButton(
                    l10n.t("移除间距", "Remove Spacer"),
                    systemImage: "trash",
                    variant: .destructive,
                    size: .compact
                ) {
                    onDismiss()
                    onRemoveSpacer()
                }
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private func spacerStyleButton(title: String, style: SpacerVisualStyle, currentWidth: Double) -> some View {
        let isActive = (item.record.spacerStyle ?? .blank) == style
        return Button {
            guard !isActive else { return }
            onUpdateSpacer(style, currentWidth)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? NexusTokens.brandPrimary : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Regular Tile Quick Inspector Popover

    private var tileInspectorPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Identity Header
            HStack(alignment: .top, spacing: 10) {
                ItemIconView(item: item, size: 36)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(MenuBarModuleMetadata.cleanDisplayName(for: item.record))
                            .font(.system(size: 13, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)

                        NexusBadgePill(
                            text: item.isRunning ? l10n.t("运行中", "Live") : l10n.t("离线", "Offline"),
                            tint: item.isRunning ? NexusTokens.live : NexusTokens.offline
                        )
                    }

                    Text(inspectorIdentifierText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 0)
            }

            // Real Captured Glyph Strip if available
            if hasCapturedSnapshot {
                HStack(spacing: 8) {
                    Text(l10n.t("真实菜单栏图标", "Captured Glyph"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    MenuBarGlyphPreviewView(item: item, height: 22, isLivePreview: true, language: language)
                    if let width = item.liveWidth {
                        Text("\(Int(round(width)))pt")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                )
            }

            // Contextual Badges
            let isIndependentPerModule = MenuBarModuleMetadata.supportsIndependentPerModuleControl(item.record)
            if isIndependentPerModule || item.isPartOfMultiItemBundle || item.isBlockedByControlCenter || isLocked || item.runsOutsideApplications {
                HStack(spacing: 5) {
                    if isIndependentPerModule {
                        NexusBadgePill(
                            text: l10n.t("独立模块", "Per-Module"),
                            systemImage: "checkmark.seal.fill",
                            tint: NexusTokens.live
                        )
                    } else if item.isPartOfMultiItemBundle {
                        NexusBadgePill(
                            text: l10n.t("\(item.bundleSiblingCount) 个同应用图标", "\(item.bundleSiblingCount) Bundle Icons"),
                            systemImage: "square.stack.3d.up.fill",
                            tint: NexusTokens.brandPrimary
                        )
                    }
                    if item.isBlockedByControlCenter {
                        NexusBadgePill(
                            text: l10n.t("已拦截", "Blocked"),
                            systemImage: "hand.raised.fill",
                            tint: NexusTokens.warning
                        )
                    }
                    if isLocked {
                        NexusBadgePill(
                            text: l10n.t("系统固定", "System Pinned"),
                            systemImage: "lock.fill",
                            tint: .secondary
                        )
                    }
                    if item.runsOutsideApplications {
                        NexusBadgePill(
                            text: l10n.t("非 /Applications 路径", "Outside /Applications"),
                            tint: .blue
                        )
                    }
                }
            }

            // Independent Per-Module or Multi-Item Bundle Clarity Note
            if isIndependentPerModule {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NexusTokens.live)
                        .padding(.top, 1)
                    Text(
                        l10n.t(
                            "已为 iStat Menus 7 启用单模块独立控制（可自由拖至始终显示 / 隐藏区 / 总是隐藏）。",
                            "Independent per-module control enabled for iStat Menus 7 (drag freely to Shown / Hidden / Always Hidden)."
                        )
                    )
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(NexusTokens.live.opacity(colorScheme == .dark ? 0.14 : 0.09))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(NexusTokens.live.opacity(0.28), lineWidth: 0.75)
                )
            } else if item.isPartOfMultiItemBundle {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NexusTokens.brandPrimary)
                        .padding(.top, 1)
                    Text(
                        l10n.t(
                            "拖拽排序按单个图标独立生效；在 macOS 27 上可见性切换会同步影响该应用的全部 \(item.bundleSiblingCount) 个图标。",
                            "Per-item drag & order works individually; visibility hides/shows all \(item.bundleSiblingCount) icons of this app together on macOS 27."
                        )
                    )
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                )
            }

            Divider().opacity(0.5)

            // 1-Click Section Switcher
            VStack(alignment: .leading, spacing: 6) {
                Text(l10n.t("所属分区", "Section"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    inspectorSectionButton(title: l10n.sectionTitle(.shown), target: .shown, tint: NexusTokens.live)
                    inspectorSectionButton(title: l10n.sectionTitle(.hidden), target: .hidden, tint: NexusTokens.brandPrimary)
                    inspectorSectionButton(title: l10n.sectionTitle(.alwaysHidden), target: .alwaysHidden, tint: .purple)
                }
                .disabled(isLocked)
                .opacity(isLocked ? 0.5 : 1.0)
            }

            // Move Left / Move Right Reorder Controls
            HStack(spacing: 8) {
                NexusActionButton(
                    l10n.t("左移", "Move Left"),
                    systemImage: "chevron.left",
                    variant: .secondary,
                    size: .compact,
                    fullWidth: true
                ) {
                    onReorderRelative(-1)
                }
                .disabled(index == 0 || isLocked || showSectionTag)

                NexusActionButton(
                    l10n.t("右移", "Move Right"),
                    systemImage: "chevron.right",
                    variant: .secondary,
                    size: .compact,
                    fullWidth: true
                ) {
                    onReorderRelative(1)
                }
                .disabled(index >= totalCount - 1 || isLocked || showSectionTag)
            }

            // Contextual Unblock / Remove Offline Actions
            if item.isBlockedByControlCenter || !item.isRunning {
                Divider().opacity(0.5)

                HStack(spacing: 8) {
                    if item.isBlockedByControlCenter, let bundleID = item.record.bundleIdentifier {
                        NexusActionButton(
                            l10n.t("解除拦截", "Unblock"),
                            systemImage: "hand.raised.slash.fill",
                            variant: .subtleWarning,
                            size: .compact
                        ) {
                            onUnblock(bundleID)
                            onDismiss()
                        }
                    }

                    Spacer(minLength: 0)

                    if !item.isRunning {
                        NexusActionButton(
                            l10n.t("移除离线记录", "Remove Offline"),
                            systemImage: "trash",
                            variant: .destructive,
                            size: .compact
                        ) {
                            onDismiss()
                            onRemoveOffline()
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func inspectorSectionButton(title: String, target: MenuBarSection, tint: Color) -> some View {
        let isActive = item.record.section == target
        return Button {
            guard !isLocked, !isActive else { return }
            onMoveSection(target)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? tint : Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                )
        }
        .buttonStyle(.plain)
    }

    private var inspectorIdentifierText: String {
        if let autosave = item.record.autosaveName, !autosave.isEmpty {
            if let bundleID = item.record.bundleIdentifier {
                return "\(bundleID) · \(autosave)"
            }
            return "\(item.record.id) · \(autosave)"
        }
        return item.record.bundleIdentifier ?? item.record.id
    }
}

// MARK: - Individual List Row (Detailed List Mode)

private struct LayoutItemRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: MenuBarItemViewModel
    let index: Int
    let totalCount: Int
    let language: AppLanguageMode
    let onMoveSection: (MenuBarSection) -> Void
    let onReorder: (Int) -> Void
    let onDropItemBefore: (String) -> Bool
    let onRemoveOffline: () -> Void
    let onRemoveSpacer: () -> Void
    let onUnblock: (String) -> Void

    @State private var isDropTargeted: Bool = false
    @State private var isHovered: Bool = false

    private var l10n: L10n {
        L10n(language)
    }

    private var isLocked: Bool {
        item.isForceVisibleSystemItem
    }

    private var isSpacer: Bool {
        item.record.isSpacer
    }

    var body: some View {
        let row = HStack(spacing: 10) {
            // Drag Handle
            Image(systemName: isLocked ? "lock.fill" : "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isLocked ? Color.secondary.opacity(0.6) : Color.secondary.opacity(isHovered ? 0.9 : 0.45))
                .frame(width: 14)

            // Symmetric 28x28 Icon + Live Dot
            ZStack(alignment: .bottomTrailing) {
                ItemIconView(item: item, size: 28)
                if !isSpacer {
                    Circle()
                        .fill(item.isRunning ? NexusTokens.live : NexusTokens.offline)
                        .frame(width: 7.5, height: 7.5)
                        .overlay(
                            Circle()
                                .strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 1.2)
                        )
                        .offset(x: 2, y: 2)
                }
            }

            // Title + Metadata Badges
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(MenuBarModuleMetadata.cleanDisplayName(for: item.record))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isLocked ? .secondary : ((item.isRunning || isSpacer) ? .primary : .secondary))
                        .lineLimit(1)

                    if isSpacer {
                        let styleName = l10n.spacerStyleTitle(item.record.spacerStyle ?? .blank)
                        let w = Int(round(item.record.spacerWidth ?? 20))
                        NexusBadgePill(text: "\(l10n.t("间距", "Spacer")) · \(styleName) · \(w)pt", tint: NexusTokens.brandPrimary)
                    } else if !item.isRunning {
                        NexusBadgePill(text: l10n.t("已保存（离线）", "Saved (Offline)"), tint: NexusTokens.offline)
                    }

                    if !isSpacer && MenuBarModuleMetadata.supportsIndependentPerModuleControl(item.record) {
                        NexusBadgePill(
                            text: l10n.t("独立模块", "Per-Module"),
                            systemImage: "checkmark.seal.fill",
                            tint: NexusTokens.live
                        )
                        .help(l10n.t("已为 iStat Menus 7 启用单模块独立控制（可自由拖至始终显示 / 隐藏区 / 总是隐藏）。", "Independent per-module control enabled for iStat Menus 7 (drag freely to Shown / Hidden / Always Hidden)."))
                    } else if item.isPartOfMultiItemBundle {
                        NexusBadgePill(
                            text: l10n.t("同应用分组 (\(item.bundleSiblingCount) 个图标)", "Bundle Group (\(item.bundleSiblingCount) icons)"),
                            systemImage: "square.stack.3d.up.fill",
                            tint: NexusTokens.brandPrimary
                        )
                        .help(l10n.t("拖拽排序按单个图标独立生效；在 macOS 27 上可见性切换会同步影响该应用的全部 \(item.bundleSiblingCount) 个图标。", "Per-item drag & order works individually; visibility hides/shows all \(item.bundleSiblingCount) icons of this app together on macOS 27."))
                    }

                    if item.isBlockedByControlCenter {
                        NexusBadgePill(
                            text: l10n.t("已被 macOS 拦截", "Blocked by macOS"),
                            systemImage: "hand.raised.fill",
                            tint: NexusTokens.warning
                        )
                        if let bundleID = item.record.bundleIdentifier {
                            NexusActionButton(
                                l10n.t("解除拦截", "Unblock"),
                                variant: .subtleWarning,
                                size: .mini
                            ) {
                                onUnblock(bundleID)
                            }
                        }
                    }

                    if isLocked {
                        NexusBadgePill(
                            text: l10n.t("系统固定", "System Pinned"),
                            systemImage: "lock.fill",
                            tint: .secondary
                        )
                        .help(l10n.t("macOS 27 要求时钟、控制中心与相机/麦克风指示器始终可见，无法隐藏。", "macOS 27 requires Clock, Control Center, and Camera/Mic to remain visible and prevents hiding them."))
                    }

                    if item.runsOutsideApplications {
                        NexusBadgePill(
                            text: l10n.t("非 /Applications 路径", "Outside /Applications"),
                            systemImage: "folder.badge.questionmark",
                            tint: .blue
                        )
                        .help(l10n.t("该辅助进程运行在 /Applications 之外（例如 ~/Library/Application Support）。原生控制中心模式可稳定控制此类项目。", "Helper runs outside /Applications (e.g. ~/Library/Application Support). Native Control Center mode handles these items reliably."))
                    }
                }

                HStack(spacing: 8) {
                    Text(subtitleText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if isLocked {
                        Text(l10n.t("• macOS 27 强制固定", "• Pinned by macOS 27"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            // Reorder Buttons (Up / Down)
            HStack(spacing: 2) {
                Button {
                    onReorder(max(0, index - 1))
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(index == 0 || isLocked)
                .opacity((index == 0 || isLocked) ? 0.28 : 0.85)
                .help(l10n.t("上移", "Move up"))

                Button {
                    onReorder(min(totalCount - 1, index + 1))
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(index >= totalCount - 1 || isLocked)
                .opacity((index >= totalCount - 1 || isLocked) ? 0.28 : 0.85)
                .help(l10n.t("下移", "Move down"))
            }

            // 1-Click Section Pills (Show / Hide / Always)
            HStack(spacing: 3) {
                sectionPillButton(label: l10n.sectionShortPill(.shown), target: .shown)
                sectionPillButton(label: l10n.sectionShortPill(.hidden), target: .hidden)
                sectionPillButton(label: l10n.sectionShortPill(.alwaysHidden), target: .alwaysHidden)
            }
            .padding(2)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
            )
            .opacity(isLocked ? 0.45 : 1.0)

            // Remove Button (for spacers or offline items)
            if isSpacer {
                Button(action: onRemoveSpacer) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                        )
                }
                .buttonStyle(.plain)
                .help(l10n.t("移除自定义间距", "Remove custom spacer"))
            } else if !item.isRunning {
                Button(action: onRemoveOffline) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                        )
                }
                .buttonStyle(.plain)
                .help(l10n.t("从布局中移除此离线记录", "Remove saved offline item from layout"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowBackgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? NexusTokens.brandPrimary : Color.clear,
                    lineWidth: isDropTargeted ? 1.5 : 0
                )
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let droppedID = droppedIDs.first else { return false }
            return onDropItemBefore(droppedID)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }

        if isLocked {
            row
        } else {
            row.draggable(item.id)
        }
    }

    private func sectionPillButton(label: String, target: MenuBarSection) -> some View {
        let isActive = item.record.section == target
        return Button {
            guard !isLocked, !isActive else { return }
            onMoveSection(target)
        } label: {
            Text(label)
                .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.8))
                .background(
                    Capsule(style: .continuous)
                        .fill(isActive ? pillActiveColor(for: target) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .help(
            isLocked
                ? l10n.t("由 macOS 27 系统固定，无法隐藏", "Pinned by macOS 27 — cannot be hidden")
                : l10n.t("移至\(l10n.sectionTitle(target))", "Move to \(l10n.sectionTitle(target))")
        )
    }

    private func pillActiveColor(for section: MenuBarSection) -> Color {
        switch section {
        case .shown: return NexusTokens.live
        case .hidden: return NexusTokens.brandPrimary
        case .alwaysHidden: return Color.purple
        }
    }

    private var rowBackgroundColor: Color {
        if isDropTargeted {
            return NexusTokens.brandPrimary.opacity(0.14)
        }
        if isHovered {
            return Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.035 : 0.025)
    }

    private var subtitleText: String {
        if let bundleID = item.record.bundleIdentifier {
            if let autosave = item.record.autosaveName, !autosave.isEmpty, autosave != "Item-0" {
                return "\(bundleID) · \(autosave)"
            }
            return bundleID
        }
        return item.record.id
    }
}
