import AppKit
import NexusMenuBarCore
import SwiftUI

/// High-throughput `@MainActor` icon, LaunchServices URL, and ScreenCaptureKit glyph snapshot cache
/// so 1:1 Live Menu Bar previews, visual drag-and-drop, and scrolling stay locked at 120fps.
@MainActor
final class ItemIconCache {
    static let shared = ItemIconCache()

    private static let iconNSCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    private static let snapshotNSCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    private static var bundleURLCache: [String: URL] = [:]
    private static var bundleURLMisses: Set<String> = []
    private static var resolvedPathCache: [String: String] = [:]
    private static var iconMissKeys: Set<String> = []

    private init() {}

    func appURL(forBundleIdentifier bundleID: String) -> URL? {
        if let cached = Self.bundleURLCache[bundleID] {
            return cached
        }
        if Self.bundleURLMisses.contains(bundleID) {
            return nil
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Self.bundleURLCache[bundleID] = url
            return url
        }
        Self.bundleURLMisses.insert(bundleID)
        return nil
    }

    func appIcon(for record: MenuBarItemRecord) -> NSImage? {
        guard !record.isSpacer else { return nil }

        let lookupKey = record.appBundlePath ?? record.bundleIdentifier ?? record.id
        let nsKey = lookupKey as NSString

        if let cached = Self.iconNSCache.object(forKey: nsKey) {
            return cached
        }
        if Self.iconMissKeys.contains(lookupKey) {
            return nil
        }

        let validPath: String?
        if let cachedPath = Self.resolvedPathCache[lookupKey] {
            validPath = cachedPath
        } else if let path = record.appBundlePath, FileManager.default.fileExists(atPath: path) {
            Self.resolvedPathCache[lookupKey] = path
            validPath = path
        } else if let bundleID = record.bundleIdentifier,
                  let url = appURL(forBundleIdentifier: bundleID) {
            Self.resolvedPathCache[lookupKey] = url.path
            validPath = url.path
        } else {
            validPath = nil
        }

        guard let resolvedPath = validPath else {
            Self.iconMissKeys.insert(lookupKey)
            return nil
        }

        let icon = NSWorkspace.shared.icon(forFile: resolvedPath)
        icon.size = NSSize(width: 64, height: 64)
        Self.iconNSCache.setObject(icon, forKey: nsKey)
        return icon
    }

    /// Loads a ScreenCaptureKit menu bar glyph PNG cached by `path + file modification timestamp`.
    func snapshotImage(forPath path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
            return nil
        }

        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let cacheKey = "\(path)|\(mtime)" as NSString

        if let cached = Self.snapshotNSCache.object(forKey: cacheKey) {
            return cached
        }

        guard let image = NSImage(contentsOfFile: path),
              image.size.width > 0,
              image.size.height > 0,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              MenuBarSnapshotCapturer.hasVisibleGlyphContent(cgImage) else {
            return nil
        }

        Self.snapshotNSCache.setObject(image, forKey: cacheKey)
        return image
    }

    func clearCache() {
        Self.iconNSCache.removeAllObjects()
        Self.snapshotNSCache.removeAllObjects()
        Self.bundleURLCache.removeAll()
        Self.bundleURLMisses.removeAll()
        Self.resolvedPathCache.removeAll()
        Self.iconMissKeys.removeAll()
    }
}

/// Smart per-module glyph & short-label metadata so multi-icon apps like iStat Menus
/// (`Sensors`, `Weather`, `Combined`, `CPU`, `Network`, etc.) are immediately visually distinguishable
/// even before Screen Recording snapshots are captured.
enum MenuBarModuleMetadata {
    struct ModuleGlyph {
        let symbol: String
        let tint: Color
        let shortTag: String
        let appDisplayName: String
    }

    static func moduleGlyph(for record: MenuBarItemRecord) -> ModuleGlyph? {
        guard !record.isSpacer else { return nil }

        let bundleLower = (record.bundleIdentifier ?? "").lowercased()
        let idLower = record.id.lowercased()
        let displayLower = record.displayName.lowercased()

        let isIStatMenus = bundleLower.contains("istatmenus")
            || idLower.contains("istatmenus")
            || displayLower.contains("istat")

        guard isIStatMenus else { return nil }

        let haystack = [
            record.autosaveName,
            record.axIdentifier,
            record.id,
            record.displayName
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: " ")

        if haystack.contains("sensor") || haystack.contains("temp") {
            return ModuleGlyph(
                symbol: "thermometer.medium",
                tint: Color(red: 0.94, green: 0.44, blue: 0.16),
                shortTag: "Sensors",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("weather") {
            return ModuleGlyph(
                symbol: "cloud.sun.fill",
                tint: Color(red: 0.14, green: 0.60, blue: 0.95),
                shortTag: "Weather",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("combined") {
            return ModuleGlyph(
                symbol: "gauge.with.dots.needle.67percent",
                tint: NexusTokens.brandPrimary,
                shortTag: "Combined",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("cpu") {
            return ModuleGlyph(
                symbol: "cpu",
                tint: Color(red: 0.25, green: 0.48, blue: 0.94),
                shortTag: "CPU",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("network") || haystack.contains(".net") {
            return ModuleGlyph(
                symbol: "arrow.up.arrow.down",
                tint: Color(red: 0.12, green: 0.68, blue: 0.46),
                shortTag: "Network",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("memory") || haystack.contains("ram") {
            return ModuleGlyph(
                symbol: "memorychip",
                tint: Color(red: 0.56, green: 0.36, blue: 0.88),
                shortTag: "Memory",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("disk") || haystack.contains("storage") {
            return ModuleGlyph(
                symbol: "internaldrive.fill",
                tint: Color(red: 0.84, green: 0.54, blue: 0.14),
                shortTag: "Disks",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("battery") || haystack.contains("power") {
            return ModuleGlyph(
                symbol: "bolt.batteryblock.fill",
                tint: Color(red: 0.18, green: 0.72, blue: 0.38),
                shortTag: "Power",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("gpu") {
            return ModuleGlyph(
                symbol: "rectangle.3.group.fill",
                tint: Color(red: 0.86, green: 0.28, blue: 0.52),
                shortTag: "GPU",
                appDisplayName: "iStat Menus"
            )
        }
        if haystack.contains("time") || haystack.contains("clock") {
            return ModuleGlyph(
                symbol: "clock.badge.checkmark",
                tint: Color(red: 0.32, green: 0.44, blue: 0.64),
                shortTag: "Time",
                appDisplayName: "iStat Menus"
            )
        }

        let fallbackTag = derivedSubmoduleName(for: record) ?? "iStat"
        return ModuleGlyph(
            symbol: "gauge.with.dots.needle.67percent",
            tint: NexusTokens.brandPrimary,
            shortTag: fallbackTag,
            appDisplayName: "iStat Menus"
        )
    }

    /// Returns a crisp, unambiguous label for compact visual tiles (e.g. `Sensors`, `Weather`, `Combined`
    /// instead of truncating every iStat Menus tile to `"iStat Men..."`, and `"NightOwl"` / `"Parallels"`
    /// instead of generic `"Item-1"` status slot suffixes).
    static func shortTileLabel(for record: MenuBarItemRecord, language: AppLanguageMode = .en) -> String {
        if record.isSpacer {
            let width = Int(round(record.spacerWidth ?? 20))
            return "\(width)pt"
        }
        if let module = moduleGlyph(for: record) {
            return localizedModuleTag(module.shortTag, language: language)
        }
        if let submodule = derivedSubmoduleName(for: record) {
            return submodule
        }
        return cleanDisplayName(for: record)
    }

    /// Strips generic macOS status-item suffixes like `" · Item-1"` or `"Item-1"` so apps such as
    /// NightOwl or Parallels always show their clean app name instead of `"Item-1"`.
    static func cleanDisplayName(for record: MenuBarItemRecord) -> String {
        let trimmed = record.displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        if let range = trimmed.range(of: " · ") {
            let prefix = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let suffix = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if isGenericItemSlotName(suffix), !prefix.isEmpty {
                return prefix
            }
        }

        if !trimmed.isEmpty, !isGenericItemSlotName(trimmed) {
            return trimmed
        }

        if let path = record.appBundlePath, !path.isEmpty {
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            if !name.isEmpty {
                return name
            }
        }

        if let bundleID = record.bundleIdentifier,
           let last = bundleID.split(separator: ".").last,
           !last.isEmpty {
            return String(last)
        }

        return trimmed
    }

    /// Optional secondary app hint when `shortTileLabel` shows a submodule suffix.
    static func parentAppHint(for record: MenuBarItemRecord) -> String? {
        guard !record.isSpacer else { return nil }
        if let module = moduleGlyph(for: record) {
            return module.appDisplayName
        }
        if let range = record.displayName.range(of: " · ") {
            let prefix = String(record.displayName[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let suffix = String(record.displayName[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if isGenericItemSlotName(suffix) {
                return nil
            }
            return prefix.isEmpty ? nil : prefix
        }
        return nil
    }

    static func spacerStyleIcon(for style: SpacerVisualStyle) -> String {
        switch style {
        case .blank: return "arrow.left.and.right"
        case .divider: return "line.diagonal"
        case .dot: return "circle.fill"
        }
    }

    /// True when this record belongs to iStat Menus 7 (`com.bjango.istatmenus.status`),
    /// which supports true independent per-module hiding/showing on macOS 27.
    static func supportsIndependentPerModuleControl(_ record: MenuBarItemRecord) -> Bool {
        if record.bundleIdentifier == IStatMenusPerModuleController.bundleIdentifier {
            return true
        }
        return IStatMenusPerModuleController.supports(record)
    }

    private static func localizedModuleTag(_ tag: String, language: AppLanguageMode) -> String {
        guard language.resolvesToChinese else { return tag }
        switch tag {
        case "Sensors": return "传感器"
        case "Weather": return "天气"
        case "Combined": return "组合"
        case "Network": return "网络"
        case "Memory": return "内存"
        case "Disks": return "磁盘"
        case "Power": return "电源"
        case "Time": return "时间"
        default: return tag
        }
    }

    private static func isGenericItemSlotName(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty || lower == "item" {
            return true
        }
        if lower.hasPrefix("item-") || lower.hasPrefix("item_") || lower.hasPrefix("item ") {
            return true
        }
        if lower.hasPrefix("statusitem") || lower.hasPrefix("nsstatusitem") {
            return true
        }
        if lower.hasPrefix("item"), lower.dropFirst(4).allSatisfy(\.isNumber) {
            return true
        }
        return false
    }

    private static func derivedSubmoduleName(for record: MenuBarItemRecord) -> String? {
        if let range = record.displayName.range(of: " · ") {
            let suffix = String(record.displayName[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !suffix.isEmpty, !isGenericItemSlotName(suffix) {
                return suffix
            }
        }
        if let autosave = record.autosaveName,
           !autosave.isEmpty,
           !isGenericItemSlotName(autosave) {
            let cleaned = autosave
                .replacingOccurrences(of: "com.bjango.istatmenus.", with: "")
                .replacingOccurrences(of: "istatmenus.", with: "")
                .split(separator: ".")
                .last
                .map { String($0).capitalized }
            if let cleaned, !cleaned.isEmpty, !isGenericItemSlotName(cleaned) {
                return cleaned
            }
        }
        return nil
    }
}

/// Renders an item's true 1:1 macOS menu bar appearance for the Live Menu Bar Preview strip
/// AND compact visual drag tiles:
/// 1. Custom Spacers -> exact `.blank` gap, crisp `.divider` bar, or centered `.dot`
/// 2. ScreenCaptureKit snapshot -> actual real menu bar pixels scaled to fit `height`
/// 3. Per-module smart fallback -> distinct SF Symbol + short tag (e.g. iStat Menus Sensors/Weather/Combined)
/// 4. System modules & apps -> crisp macOS menu bar symbols, cached app icons, or monogram
struct MenuBarGlyphPreviewView: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: MenuBarItemViewModel
    var height: CGFloat = 22
    var isLivePreview: Bool = true
    var maxWidth: CGFloat? = nil
    var language: AppLanguageMode = .en

    var body: some View {
        Group {
            if item.record.isSpacer {
                spacerPreview
            } else if let snapshot = ItemIconCache.shared.snapshotImage(forPath: item.snapshotImagePath) {
                snapshotPreview(snapshot)
            } else if let module = MenuBarModuleMetadata.moduleGlyph(for: item.record) {
                moduleFallbackPreview(module)
            } else if let systemModule = item.record.systemModule {
                systemFallbackPreview(systemModule)
            } else if let appIcon = ItemIconCache.shared.appIcon(for: item.record) {
                appIconFallbackPreview(appIcon)
            } else {
                monogramFallbackPreview
            }
        }
        .opacity(item.record.isSpacer || item.isRunning ? 1.0 : 0.58)
        .accessibilityHidden(true)
    }

    // MARK: - Spacer Rendering

    @ViewBuilder
    private var spacerPreview: some View {
        let style = item.record.spacerStyle ?? .blank
        let rawWidth = max(8, CGFloat(item.record.spacerWidth ?? 20))

        if isLivePreview {
            ZStack {
                switch style {
                case .blank:
                    Color.clear
                case .divider:
                    RoundedRectangle(cornerRadius: 0.5, style: .continuous)
                        .fill(liveBarForeground.opacity(0.42))
                        .frame(width: 1, height: min(13, height * 0.62))
                case .dot:
                    Circle()
                        .fill(liveBarForeground.opacity(0.58))
                        .frame(width: 4, height: 4)
                }
            }
            .frame(width: rawWidth, height: height)
        } else {
            let editorWidth = max(24, min(rawWidth, maxWidth ?? 40))
            ZStack {
                switch style {
                case .blank:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.14 : 0.09))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    NexusTokens.brandPrimary.opacity(0.72),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])
                                )
                        )
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: min(10, height * 0.42), weight: .semibold))
                        .foregroundStyle(NexusTokens.brandPrimary)
                case .divider:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    RoundedRectangle(cornerRadius: 0.75, style: .continuous)
                        .fill(NexusTokens.brandPrimary)
                        .frame(width: 1.5, height: min(15, height * 0.68))
                case .dot:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    Circle()
                        .fill(NexusTokens.brandPrimary)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(width: editorWidth, height: height)
        }
    }

    // MARK: - Captured Real Menu Bar Pixels

    private func snapshotPreview(_ snapshot: NSImage) -> some View {
        let img = Image(nsImage: snapshot)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(height: height)

        return Group {
            if let maxWidth {
                img.frame(maxWidth: maxWidth)
            } else {
                img
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Smart Per-Module Fallback (e.g. iStat Menus Sensors / Weather / Combined)

    @ViewBuilder
    private func moduleFallbackPreview(_ module: MenuBarModuleMetadata.ModuleGlyph) -> some View {
        if isLivePreview {
            HStack(spacing: 3) {
                Image(systemName: module.symbol)
                    .font(.system(size: max(10, height * 0.50), weight: .semibold))
                    .foregroundStyle(module.tint)
                Text(MenuBarModuleMetadata.shortTileLabel(for: item.record, language: language))
                    .font(.system(size: max(9, height * 0.43), weight: .semibold, design: .rounded))
                    .foregroundStyle(liveBarForeground.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 5)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(liveBarForeground.opacity(colorScheme == .dark ? 0.10 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(module.tint.opacity(0.38), lineWidth: 0.6)
            )
            .fixedSize()
        } else {
            ItemIconView(item: item, size: height)
        }
    }

    // MARK: - System Module & App Fallbacks

    @ViewBuilder
    private func systemFallbackPreview(_ module: SystemMenuBarModule) -> some View {
        if isLivePreview {
            Image(systemName: ItemIconView.systemSymbolName(for: module))
                .font(.system(size: max(11, height * 0.60), weight: .medium))
                .foregroundStyle(liveBarForeground.opacity(0.92))
                .frame(minWidth: max(18, height * 0.88))
                .frame(height: height)
        } else {
            ItemIconView(item: item, size: height)
        }
    }

    @ViewBuilder
    private func appIconFallbackPreview(_ image: NSImage) -> some View {
        if isLivePreview {
            let iconDim = round(height * 0.80)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconDim, height: iconDim)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .frame(height: height)
        } else {
            ItemIconView(item: item, size: height)
        }
    }

    @ViewBuilder
    private var monogramFallbackPreview: some View {
        if isLivePreview {
            ItemIconView(item: item, size: round(height * 0.78))
                .frame(height: height)
        } else {
            ItemIconView(item: item, size: height)
        }
    }

    private var liveBarForeground: Color {
        colorScheme == .dark ? Color.white : Color.black
    }
}

/// 100% symmetric icon view for any menu bar item:
/// 1. Custom Spacers -> crisp cyan-tinted spacer badge
/// 2. Multi-item app modules (e.g. iStat Menus Sensors/Weather/Combined/CPU/Network) -> distinct SF Symbol squircle
/// 3. System modules -> crisp tinted SF Symbol squircle
/// 4. Apps with resolved bundle path -> real macOS app icon in continuous squircle frame
/// 5. Fallback -> deterministic geometric monogram tile (zero blank/generic icons!)
struct ItemIconView: View, Equatable {
    let record: MenuBarItemRecord
    var size: CGFloat = 28
    var isDimmed: Bool = false

    nonisolated static func == (lhs: ItemIconView, rhs: ItemIconView) -> Bool {
        lhs.record.id == rhs.record.id
            && lhs.record.displayName == rhs.record.displayName
            && lhs.record.autosaveName == rhs.record.autosaveName
            && lhs.record.appBundlePath == rhs.record.appBundlePath
            && lhs.record.bundleIdentifier == rhs.record.bundleIdentifier
            && lhs.record.systemModule == rhs.record.systemModule
            && lhs.record.isSpacer == rhs.record.isSpacer
            && lhs.record.spacerStyle == rhs.record.spacerStyle
            && lhs.record.spacerWidth == rhs.record.spacerWidth
            && lhs.size == rhs.size
            && lhs.isDimmed == rhs.isDimmed
    }

    init(record: MenuBarItemRecord, size: CGFloat = 28, isDimmed: Bool = false) {
        self.record = record
        self.size = size
        self.isDimmed = isDimmed
    }

    init(item: MenuBarItemViewModel, size: CGFloat = 28) {
        self.record = item.record
        self.size = size
        self.isDimmed = !item.record.isSpacer && !item.isRunning
    }

    private var cornerRadius: CGFloat {
        max(6, round(size * 0.25))
    }

    var body: some View {
        Group {
            if record.isSpacer {
                spacerTile
            } else if let module = MenuBarModuleMetadata.moduleGlyph(for: record) {
                moduleBadgeTile(module)
            } else if let systemModule = record.systemModule {
                systemModuleTile(for: systemModule)
            } else if let appIcon = ItemIconCache.shared.appIcon(for: record) {
                appIconTile(image: appIcon)
            } else {
                monogramTile
            }
        }
        .frame(width: size, height: size)
        .opacity(isDimmed ? 0.62 : 1.0)
        .accessibilityHidden(true)
    }

    private var spacerTile: some View {
        let style = record.spacerStyle ?? .blank
        return ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(NexusTokens.brandPrimary.opacity(0.16))

            switch style {
            case .blank:
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        NexusTokens.brandPrimary.opacity(0.72),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                    )
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(NexusTokens.brandPrimary)
            case .divider:
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(NexusTokens.brandPrimary.opacity(0.35), lineWidth: 0.75)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(NexusTokens.brandPrimary)
                    .frame(width: max(1.5, size * 0.08), height: size * 0.54)
            case .dot:
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(NexusTokens.brandPrimary.opacity(0.35), lineWidth: 0.75)
                Circle()
                    .fill(NexusTokens.brandPrimary)
                    .frame(width: max(4.5, size * 0.22), height: max(4.5, size * 0.22))
            }
        }
    }

    private func moduleBadgeTile(_ module: MenuBarModuleMetadata.ModuleGlyph) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [module.tint.opacity(0.95), module.tint.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: module.symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
        )
    }

    private func systemModuleTile(for module: SystemMenuBarModule) -> some View {
        let style = Self.systemStyle(for: module)
        return ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [style.tint.opacity(0.92), style.tint.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: style.symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func appIconTile(image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }

    private var monogramTile: some View {
        let palette = Self.monogramPalette(for: record.id)
        let initials = Self.monogramInitials(from: MenuBarModuleMetadata.cleanDisplayName(for: record))
        return ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [palette.top, palette.bottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text(initials)
                .font(.system(size: size * 0.40, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
        )
    }

    private struct SystemSymbolStyle {
        let symbol: String
        let tint: Color
    }

    static func systemSymbolName(for module: SystemMenuBarModule) -> String {
        systemStyle(for: module).symbol
    }

    private static func systemStyle(for module: SystemMenuBarModule) -> SystemSymbolStyle {
        switch module {
        case .wifi:
            return SystemSymbolStyle(symbol: "wifi", tint: Color(red: 0.05, green: 0.52, blue: 0.94))
        case .sound:
            return SystemSymbolStyle(symbol: "speaker.wave.2.fill", tint: Color(red: 0.92, green: 0.34, blue: 0.42))
        case .clock:
            return SystemSymbolStyle(symbol: "clock.fill", tint: Color(red: 0.24, green: 0.30, blue: 0.40))
        case .controlCenter:
            return SystemSymbolStyle(symbol: "switch.2", tint: Color(red: 0.36, green: 0.42, blue: 0.54))
        case .textInput:
            return SystemSymbolStyle(symbol: "keyboard", tint: Color(red: 0.48, green: 0.38, blue: 0.86))
        case .battery:
            return SystemSymbolStyle(symbol: "battery.100", tint: Color(red: 0.16, green: 0.72, blue: 0.38))
        case .bluetooth:
            return SystemSymbolStyle(symbol: "dot.radiowaves.left.and.right", tint: Color(red: 0.12, green: 0.44, blue: 0.92))
        case .spotlight:
            return SystemSymbolStyle(symbol: "magnifyingglass", tint: Color(red: 0.32, green: 0.44, blue: 0.62))
        case .focus:
            return SystemSymbolStyle(symbol: "moon.fill", tint: Color(red: 0.42, green: 0.32, blue: 0.86))
        case .screenMirroring:
            return SystemSymbolStyle(symbol: "rectangle.on.rectangle", tint: Color(red: 0.08, green: 0.56, blue: 0.72))
        case .display:
            return SystemSymbolStyle(symbol: "sun.max.fill", tint: Color(red: 0.92, green: 0.58, blue: 0.12))
        case .nowPlaying:
            return SystemSymbolStyle(symbol: "music.note", tint: Color(red: 0.90, green: 0.24, blue: 0.46))
        case .audioVideo:
            return SystemSymbolStyle(symbol: "video.fill", tint: Color(red: 0.18, green: 0.70, blue: 0.36))
        }
    }

    private struct MonogramPalette {
        let top: Color
        let bottom: Color
    }

    private static let palettes: [MonogramPalette] = [
        MonogramPalette(top: Color(red: 0.05, green: 0.62, blue: 0.76), bottom: Color(red: 0.04, green: 0.44, blue: 0.56)),
        MonogramPalette(top: Color(red: 0.18, green: 0.52, blue: 0.88), bottom: Color(red: 0.12, green: 0.36, blue: 0.68)),
        MonogramPalette(top: Color(red: 0.36, green: 0.42, blue: 0.86), bottom: Color(red: 0.25, green: 0.28, blue: 0.66)),
        MonogramPalette(top: Color(red: 0.14, green: 0.66, blue: 0.52), bottom: Color(red: 0.08, green: 0.48, blue: 0.38)),
        MonogramPalette(top: Color(red: 0.82, green: 0.48, blue: 0.16), bottom: Color(red: 0.66, green: 0.34, blue: 0.10)),
        MonogramPalette(top: Color(red: 0.78, green: 0.30, blue: 0.46), bottom: Color(red: 0.58, green: 0.18, blue: 0.34)),
        MonogramPalette(top: Color(red: 0.54, green: 0.34, blue: 0.80), bottom: Color(red: 0.38, green: 0.22, blue: 0.62)),
        MonogramPalette(top: Color(red: 0.30, green: 0.50, blue: 0.62), bottom: Color(red: 0.20, green: 0.36, blue: 0.46))
    ]

    private static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    private static func monogramPalette(for id: String) -> MonogramPalette {
        let index = Int(stableHash(id) % UInt64(palettes.count))
        return palettes[index]
    }

    private static func monogramInitials(from displayName: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "MB" }

        let words = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" || $0 == "." })
        if words.count >= 2,
           let first = words[0].first,
           let second = words[1].first {
            return String([first, second]).uppercased()
        }

        let chars = Array(trimmed)
        if chars.count >= 2 {
            return String(chars.prefix(2)).uppercased()
        }
        return String(chars[0]).uppercased()
    }
}
