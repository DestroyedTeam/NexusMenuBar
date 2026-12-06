import Foundation
import CoreGraphics

/// Which visibility bucket an item belongs to in Nexus Menu Bar.
public enum MenuBarSection: String, Codable, CaseIterable, Sendable, Identifiable {
    case shown
    case hidden
    case alwaysHidden

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .shown: return "Shown"
        case .hidden: return "Hidden"
        case .alwaysHidden: return "Always Hidden"
        }
    }

    public var chineseTitle: String {
        switch self {
        case .shown: return "始终显示"
        case .hidden: return "隐藏区"
        case .alwaysHidden: return "总是隐藏"
        }
    }
}

/// Supported macOS 27 hiding engines.
public enum HidingEngineMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Zero-FDA MBAssessmentModeAssertion via MenuBarClientCore (fail-open on quit).
    case standardAssessment
    /// Native Control Center trackedApplications toggle (requires FDA / file access).
    case nativeControlCenter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standardAssessment: return "Standard (Zero-FDA)"
        case .nativeControlCenter: return "Native (Control Center)"
        }
    }

    public var detail: String {
        switch self {
        case .standardAssessment:
            return "Uses macOS 27 MenuBarClientCore Assessment Mode. Needs only Accessibility; fails open automatically when paused or quit."
        case .nativeControlCenter:
            return "Uses macOS System Settings -> Menu Bar allowlist with an automatic rollback journal. Best for helpers outside /Applications (e.g. iStat Menus 7)."
        }
    }
}

/// How hidden items are revealed when clicking the Nexus Menu Bar icon.
public enum RevealPresentationMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case inlineMenuBar
    case floatingPanel

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .inlineMenuBar: return "Inline Menu Bar"
        case .floatingPanel: return "Floating Nexus Bar"
        }
    }
}

/// 3-mode OS appearance following UIOS invariant.
public enum AppAppearanceMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// UI language preference (follows macOS language by default, with live zh-Hans / en override).
public enum AppLanguageMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case zhHans
    case en

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System / 跟随系统"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    public var resolvesToChinese: Bool {
        switch self {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }
}

/// Known macOS 27 MenuBarAgent system items & their MBAssessmentModeSystemItem raw values.
public enum SystemMenuBarModule: Int, Codable, CaseIterable, Sendable {
    case clock = 2
    case textInput = 4
    case sound = 5
    case wifi = 6
    case controlCenter = 8
    case bluetooth = 1
    case battery = 3
    case spotlight = 7
    case focus = 9
    case screenMirroring = 10
    case display = 11
    case nowPlaying = 12
    case audioVideo = 13

    public var plistKey: String {
        switch self {
        case .clock: return "module:Clock"
        case .textInput: return "status:com.apple.TextInputMenuAgent::Item-0"
        case .sound: return "module:Sound"
        case .wifi: return "module:WiFi"
        case .controlCenter: return "module:BentoBox-0"
        case .bluetooth: return "module:Bluetooth"
        case .battery: return "module:Battery"
        case .spotlight: return "module:Spotlight"
        case .focus: return "module:FocusModes"
        case .screenMirroring: return "module:ScreenMirroring"
        case .display: return "module:Display"
        case .nowPlaying: return "module:NowPlaying"
        case .audioVideo: return "module:AudioVideoModule"
        }
    }

    public var displayName: String {
        switch self {
        case .clock: return "Clock"
        case .textInput: return "Input Source"
        case .sound: return "Sound"
        case .wifi: return "Wi-Fi"
        case .controlCenter: return "Control Center"
        case .bluetooth: return "Bluetooth"
        case .battery: return "Battery"
        case .spotlight: return "Spotlight"
        case .focus: return "Focus"
        case .screenMirroring: return "Screen Mirroring"
        case .display: return "Display"
        case .nowPlaying: return "Now Playing"
        case .audioVideo: return "Camera / Mic"
        }
    }

    /// Force-visible system items that macOS 27 refuses to hide.
    public var isForceVisible: Bool {
        switch self {
        case .clock, .controlCenter, .audioVideo:
            return true
        default:
            return false
        }
    }

    public static func from(plistKey: String) -> SystemMenuBarModule? {
        let normalized = plistKey.lowercased()
        for mod in Self.allCases where mod.plistKey.lowercased() == normalized {
            return mod
        }
        if normalized.contains("textinputmenuagent") { return .textInput }
        if normalized.hasSuffix(":clock") { return .clock }
        if normalized.hasSuffix(":bentobox-0") || normalized.contains("controlcenter") { return .controlCenter }
        if normalized.hasSuffix(":sound") { return .sound }
        if normalized.hasSuffix(":wifi") { return .wifi }
        if normalized.hasSuffix(":bluetooth") { return .bluetooth }
        if normalized.hasSuffix(":battery") { return .battery }
        if normalized.hasSuffix(":spotlight") { return .spotlight }
        if normalized.hasSuffix(":screenmirroring") { return .screenMirroring }
        if normalized.hasSuffix(":audiovideomodule") { return .audioVideo }
        if normalized.hasSuffix(":nowplaying") { return .nowPlaying }
        if normalized.hasSuffix(":display") { return .display }
        return nil
    }

    public static func from(axIdentifier: String) -> SystemMenuBarModule? {
        let lower = axIdentifier.lowercased()
        if lower.contains("clock") { return .clock }
        if lower.contains("controlcenter") || lower.contains("bentobox") { return .controlCenter }
        if lower.contains("sound") { return .sound }
        if lower.contains("wifi") { return .wifi }
        if lower.contains("bluetooth") { return .bluetooth }
        if lower.contains("battery") { return .battery }
        if lower.contains("spotlight") || lower.contains("campo") { return .spotlight }
        if lower.contains("focus") { return .focus }
        if lower.contains("screenmirror") { return .screenMirroring }
        if lower.contains("audiovideo") || lower.contains("av-module") { return .audioVideo }
        if lower.contains("nowplaying") { return .nowPlaying }
        if lower.contains("display") { return .display }
        return nil
    }
}

/// Visual appearance of a user-created draggable menu bar spacer item.
public enum SpacerVisualStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case blank
    case divider
    case dot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blank: return "Blank Gap"
        case .divider: return "Vertical Line"
        case .dot: return "Subtle Dot"
        }
    }
}

/// Canonical, reboot-proof menu bar item record persisted across launches.
public struct MenuBarItemRecord: Codable, Identifiable, Hashable, Sendable {
    /// Canonical key: e.g. "status:com.bjango.istatmenus.status::com.bjango.istatmenus.sensors" or "module:WiFi".
    public var id: String
    /// Owning app bundle ID (nil for pure MenuBarAgent system modules).
    public var bundleIdentifier: String?
    /// Exact autosave suffix (e.g. "Item-0", "com.bjango.istatmenus.sensors", or "NexusSpacer-<uuid>").
    public var autosaveName: String?
    /// Optional AXIdentifier if provided by the app.
    public var axIdentifier: String?
    /// System module enum if this is a macOS system item.
    public var systemModule: SystemMenuBarModule?
    /// Stable human-friendly display name (never overwritten by volatile status text like "NMS●" or "Wi-Fi 3 bars").
    public var displayName: String
    /// Optional app bundle path for crisp icon rendering even when the app is stopped.
    public var appBundlePath: String?
    /// User-authored section.
    public var section: MenuBarSection
    /// User-authored left-to-right order index within the section (0 = leftmost).
    public var orderIndex: Int
    /// Last known TrailingItemPreferredPositions numeric value from com.apple.MenuBar.plist.
    public var lastKnownPreferredPosition: Double?
    /// Timestamp when last seen live.
    public var lastSeenAt: Date
    /// Optional alias keys (e.g. adhocBinary duplicate keys like "status:DualSenseTouchMouse::Item-0") collapsed into this canonical record.
    public var aliasKeys: [String]
    /// True if this record is a custom draggable Nexus spacer/divider NSStatusItem.
    public var isSpacer: Bool
    /// Width in points when `isSpacer == true` (e.g. 12, 24, 36).
    public var spacerWidth: Double?
    /// Visual style when `isSpacer == true`.
    public var spacerStyle: SpacerVisualStyle?

    public init(
        id: String,
        bundleIdentifier: String? = nil,
        autosaveName: String? = nil,
        axIdentifier: String? = nil,
        systemModule: SystemMenuBarModule? = nil,
        displayName: String,
        appBundlePath: String? = nil,
        section: MenuBarSection = .shown,
        orderIndex: Int = 0,
        lastKnownPreferredPosition: Double? = nil,
        lastSeenAt: Date = Date(),
        aliasKeys: [String] = [],
        isSpacer: Bool = false,
        spacerWidth: Double? = nil,
        spacerStyle: SpacerVisualStyle? = nil
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.autosaveName = autosaveName
        self.axIdentifier = axIdentifier
        self.systemModule = systemModule
        self.displayName = displayName
        self.appBundlePath = appBundlePath
        self.section = section
        self.orderIndex = orderIndex
        self.lastKnownPreferredPosition = lastKnownPreferredPosition
        self.lastSeenAt = lastSeenAt
        self.aliasKeys = aliasKeys
        self.isSpacer = isSpacer
        self.spacerWidth = spacerWidth
        self.spacerStyle = spacerStyle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        autosaveName = try c.decodeIfPresent(String.self, forKey: .autosaveName)
        axIdentifier = try c.decodeIfPresent(String.self, forKey: .axIdentifier)
        systemModule = try c.decodeIfPresent(SystemMenuBarModule.self, forKey: .systemModule)
        displayName = try c.decode(String.self, forKey: .displayName)
        appBundlePath = try c.decodeIfPresent(String.self, forKey: .appBundlePath)
        section = try c.decodeIfPresent(MenuBarSection.self, forKey: .section) ?? .shown
        orderIndex = try c.decodeIfPresent(Int.self, forKey: .orderIndex) ?? 0
        lastKnownPreferredPosition = try c.decodeIfPresent(Double.self, forKey: .lastKnownPreferredPosition)
        lastSeenAt = try c.decodeIfPresent(Date.self, forKey: .lastSeenAt) ?? Date()
        aliasKeys = try c.decodeIfPresent([String].self, forKey: .aliasKeys) ?? []
        isSpacer = try c.decodeIfPresent(Bool.self, forKey: .isSpacer) ?? false
        spacerWidth = try c.decodeIfPresent(Double.self, forKey: .spacerWidth)
        spacerStyle = try c.decodeIfPresent(SpacerVisualStyle.self, forKey: .spacerStyle)
    }
}

/// Live runtime observation fused with a persisted MenuBarItemRecord for UI rendering.
public struct MenuBarItemViewModel: Identifiable, Hashable, Sendable {
    public var id: String { record.id }
    public var record: MenuBarItemRecord
    /// True if owning process is currently running (or system module is present).
    public var isRunning: Bool
    /// True if currently rendered in MenuBarAgent's AX tree.
    public var isCurrentlyVisibleInMenuBar: Bool
    /// True if macOS Control Center trackedApplications has isAllowed == false.
    public var isBlockedByControlCenter: Bool
    /// True if this item's bundle owns >= 2 distinct status items (e.g. iStat Menus).
    public var isPartOfMultiItemBundle: Bool
    /// Total item count sharing the same bundleIdentifier.
    public var bundleSiblingCount: Int
    /// True if macOS 27 prevents hiding this system item (Clock, Control Center, Camera/Mic).
    public var isForceVisibleSystemItem: Bool
    /// True if this item's binary runs outside /Applications (e.g. ~/Library/Application Support/iStat Menus 7/).
    public var runsOutsideApplications: Bool
    /// Live AX frame in screen coordinates, if currently visible.
    public var liveFrame: CGRect?
    /// Live owning PID, if running.
    public var pid: Int32?
    /// Path to cached real menu bar glyph PNG captured via ScreenCaptureKit, if available.
    public var snapshotImagePath: String?
    /// Measured live width in points (from AX frame or spacerWidth), for 1:1 menu bar preview.
    public var liveWidth: Double?

    public init(
        record: MenuBarItemRecord,
        isRunning: Bool = false,
        isCurrentlyVisibleInMenuBar: Bool = false,
        isBlockedByControlCenter: Bool = false,
        isPartOfMultiItemBundle: Bool = false,
        bundleSiblingCount: Int = 1,
        isForceVisibleSystemItem: Bool = false,
        runsOutsideApplications: Bool = false,
        liveFrame: CGRect? = nil,
        pid: Int32? = nil,
        snapshotImagePath: String? = nil,
        liveWidth: Double? = nil
    ) {
        self.record = record
        self.isRunning = isRunning
        self.isCurrentlyVisibleInMenuBar = isCurrentlyVisibleInMenuBar
        self.isBlockedByControlCenter = isBlockedByControlCenter
        self.isPartOfMultiItemBundle = isPartOfMultiItemBundle
        self.bundleSiblingCount = bundleSiblingCount
        self.isForceVisibleSystemItem = isForceVisibleSystemItem
        self.runsOutsideApplications = runsOutsideApplications
        self.liveFrame = liveFrame
        self.pid = pid
        self.snapshotImagePath = snapshotImagePath
        self.liveWidth = liveWidth ?? (record.isSpacer ? (record.spacerWidth ?? 18) : liveFrame.map { Double($0.width) })
    }
}

/// Style of Nexus Menu Bar's own status icon in the menu bar.
public enum TriggerIconStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case chevron
    case ellipsis
    case sliders
    case minimalDot
    case nexusMark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .chevron: return "Chevron"
        case .ellipsis: return "Ellipsis"
        case .sliders: return "Filter"
        case .minimalDot: return "Minimal Dot"
        case .nexusMark: return "Nexus Spark"
        }
    }

    public func sfSymbol(expanded: Bool) -> String {
        switch self {
        case .chevron:
            return expanded ? "chevron.right.circle.fill" : "chevron.left.circle"
        case .ellipsis:
            return expanded ? "ellipsis.circle.fill" : "ellipsis.circle"
        case .sliders:
            return expanded ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
        case .minimalDot:
            return expanded ? "circle.inset.filled" : "circle.fill"
        case .nexusMark:
            return expanded ? "sparkles" : "square.stack.3d.up"
        }
    }
}

/// Visual spacing / tile density inside the Floating Nexus Bar.
public enum FloatingBarDensity: String, Codable, CaseIterable, Sendable, Identifiable {
    case compact
    case standard
    case airy

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact: return "Compact"
        case .standard: return "Balanced"
        case .airy: return "Airy"
        }
    }

    public var tileIconSize: Double {
        switch self {
        case .compact: return 24
        case .standard: return 30
        case .airy: return 36
        }
    }

    public var gridSpacing: Double {
        switch self {
        case .compact: return 6
        case .standard: return 10
        case .airy: return 14
        }
    }
}

/// User preferences persisted alongside the canonical layout.
public struct NexusSettings: Codable, Hashable, Sendable {
    public var engineMode: HidingEngineMode = .standardAssessment
    public var revealMode: RevealPresentationMode = .floatingPanel
    public var appearance: AppAppearanceMode = .system
    public var language: AppLanguageMode = .system
    public var autoHideEnabled: Bool = true
    public var autoHideDelaySeconds: Double = 8.0
    public var ephemeralRevealDurationSeconds: Double = 30.0
    public var launchAtLogin: Bool = false
    public var isHidingPaused: Bool = false
    public var newItemsDefaultSection: MenuBarSection = .shown
    public var allowSystemItemHiding: Bool = true
    public var showOfflineItemsInBoard: Bool = true
    public var triggerIconStyle: TriggerIconStyle = .chevron
    public var itemSpacing: Int? = nil
    public var selectionPadding: Int? = nil
    public var collapseOnOutsideClick: Bool = true
    public var floatingBarDensity: FloatingBarDensity = .standard
    public var preferVisualBoard: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        engineMode = try c.decodeIfPresent(HidingEngineMode.self, forKey: .engineMode) ?? .standardAssessment
        revealMode = try c.decodeIfPresent(RevealPresentationMode.self, forKey: .revealMode) ?? .floatingPanel
        appearance = try c.decodeIfPresent(AppAppearanceMode.self, forKey: .appearance) ?? .system
        language = try c.decodeIfPresent(AppLanguageMode.self, forKey: .language) ?? .system
        autoHideEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoHideEnabled) ?? true
        autoHideDelaySeconds = try c.decodeIfPresent(Double.self, forKey: .autoHideDelaySeconds) ?? 8.0
        ephemeralRevealDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .ephemeralRevealDurationSeconds) ?? 30.0
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        isHidingPaused = try c.decodeIfPresent(Bool.self, forKey: .isHidingPaused) ?? false
        newItemsDefaultSection = try c.decodeIfPresent(MenuBarSection.self, forKey: .newItemsDefaultSection) ?? .shown
        allowSystemItemHiding = try c.decodeIfPresent(Bool.self, forKey: .allowSystemItemHiding) ?? true
        showOfflineItemsInBoard = try c.decodeIfPresent(Bool.self, forKey: .showOfflineItemsInBoard) ?? true
        triggerIconStyle = try c.decodeIfPresent(TriggerIconStyle.self, forKey: .triggerIconStyle) ?? .chevron
        itemSpacing = try c.decodeIfPresent(Int.self, forKey: .itemSpacing)
        selectionPadding = try c.decodeIfPresent(Int.self, forKey: .selectionPadding)
        collapseOnOutsideClick = try c.decodeIfPresent(Bool.self, forKey: .collapseOnOutsideClick) ?? true
        floatingBarDensity = try c.decodeIfPresent(FloatingBarDensity.self, forKey: .floatingBarDensity) ?? .standard
        preferVisualBoard = try c.decodeIfPresent(Bool.self, forKey: .preferVisualBoard) ?? true
    }
}

/// Full on-disk schema for ~/Library/Application Support/Nexus Menu Bar/layout.json.
public struct PersistedLayoutDocument: Codable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var updatedAt: Date
    public var settings: NexusSettings
    public var items: [MenuBarItemRecord]

    public init(
        schemaVersion: Int = PersistedLayoutDocument.currentSchemaVersion,
        updatedAt: Date = Date(),
        settings: NexusSettings = NexusSettings(),
        items: [MenuBarItemRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.settings = settings
        self.items = items
    }
}

/// Live permission and environment health report for Diagnostics & Alerts.
public struct EnvironmentHealthReport: Sendable, Hashable {
    public var hasAccessibilityPermission: Bool
    public var hasMenuBarPlistAccess: Bool
    public var hasControlCenterAccess: Bool
    public var isInstalledInApplications: Bool
    public var isMenuBarClientCoreAvailable: Bool
    public var isBartenderRunning: Bool
    public var conflictingManagers: [String]
    public var blockedBundleIDs: [String]
    public var macOSVersionString: String
    public var activeAssertionSummary: String
    public var liveAXItemCount: Int
    public var needsMacOS27AppControlOverride: Bool
    public var currentItemSpacing: Int?
    public var currentSelectionPadding: Int?
    public var mcpBinaryPath: String?
    public var hasScreenRecordingPermission: Bool
    public var capturedSnapshotCount: Int

    public init(
        hasAccessibilityPermission: Bool = false,
        hasMenuBarPlistAccess: Bool = false,
        hasControlCenterAccess: Bool = false,
        isInstalledInApplications: Bool = false,
        isMenuBarClientCoreAvailable: Bool = false,
        isBartenderRunning: Bool = false,
        conflictingManagers: [String] = [],
        blockedBundleIDs: [String] = [],
        macOSVersionString: String = ProcessInfo.processInfo.operatingSystemVersionString,
        activeAssertionSummary: String = "Inactive",
        liveAXItemCount: Int = 0,
        needsMacOS27AppControlOverride: Bool = false,
        currentItemSpacing: Int? = nil,
        currentSelectionPadding: Int? = nil,
        mcpBinaryPath: String? = nil,
        hasScreenRecordingPermission: Bool = false,
        capturedSnapshotCount: Int = 0
    ) {
        self.hasAccessibilityPermission = hasAccessibilityPermission
        self.hasMenuBarPlistAccess = hasMenuBarPlistAccess
        self.hasControlCenterAccess = hasControlCenterAccess
        self.isInstalledInApplications = isInstalledInApplications
        self.isMenuBarClientCoreAvailable = isMenuBarClientCoreAvailable
        self.isBartenderRunning = isBartenderRunning
        self.conflictingManagers = conflictingManagers
        self.blockedBundleIDs = blockedBundleIDs
        self.macOSVersionString = macOSVersionString
        self.activeAssertionSummary = activeAssertionSummary
        self.liveAXItemCount = liveAXItemCount
        self.needsMacOS27AppControlOverride = needsMacOS27AppControlOverride
        self.currentItemSpacing = currentItemSpacing
        self.currentSelectionPadding = currentSelectionPadding
        self.mcpBinaryPath = mcpBinaryPath
        self.hasScreenRecordingPermission = hasScreenRecordingPermission
        self.capturedSnapshotCount = capturedSnapshotCount
    }
}

/// Preview of what a 1-click Bartender 7 import will migrate.
public struct BartenderImportPreview: Sendable, Hashable {
    public var sourceExists: Bool
    public var shownCount: Int
    public var hiddenItems: [MenuBarItemRecord]
    public var alwaysHiddenItems: [MenuBarItemRecord]
    public var shownItems: [MenuBarItemRecord]
    public var deduplicatedAliases: [String]
    public var blockedByControlCenter: [String]
    public var notes: [String]

    public init(
        sourceExists: Bool = false,
        shownCount: Int = 0,
        hiddenItems: [MenuBarItemRecord] = [],
        alwaysHiddenItems: [MenuBarItemRecord] = [],
        shownItems: [MenuBarItemRecord] = [],
        deduplicatedAliases: [String] = [],
        blockedByControlCenter: [String] = [],
        notes: [String] = []
    ) {
        self.sourceExists = sourceExists
        self.shownCount = shownCount
        self.hiddenItems = hiddenItems
        self.alwaysHiddenItems = alwaysHiddenItems
        self.shownItems = shownItems
        self.deduplicatedAliases = deduplicatedAliases
        self.blockedByControlCenter = blockedByControlCenter
        self.notes = notes
    }
}
