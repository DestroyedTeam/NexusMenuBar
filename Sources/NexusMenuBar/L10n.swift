import Foundation
import NexusMenuBarCore

/// Zero-dependency reactive bilingual localization helper (简体中文 / English + System auto-follow).
/// Passing `engine.settings.language` inside SwiftUI view bodies guarantees instant live updates
/// across all windows, tabs, buttons, popovers, tooltips, and menus without restarting the app.
struct L10n: Sendable, Hashable {
    let language: AppLanguageMode
    let isZh: Bool

    init(_ language: AppLanguageMode) {
        self.language = language
        self.isZh = language.resolvesToChinese
    }

    static func t(_ language: AppLanguageMode, zh: String, en: String) -> String {
        language.resolvesToChinese ? zh : en
    }

    func t(_ zh: String, _ en: String) -> String {
        isZh ? zh : en
    }

    // MARK: - Core Enum Localizations

    func sectionTitle(_ section: MenuBarSection) -> String {
        switch section {
        case .shown: return t("始终显示", "Shown")
        case .hidden: return t("隐藏区", "Hidden")
        case .alwaysHidden: return t("总是隐藏", "Always Hidden")
        }
    }

    func sectionShortPill(_ section: MenuBarSection) -> String {
        switch section {
        case .shown: return t("显示", "Show")
        case .hidden: return t("隐藏", "Hide")
        case .alwaysHidden: return t("总是", "Always")
        }
    }

    func sectionSubtitle(_ section: MenuBarSection) -> String {
        switch section {
        case .shown: return t("始终显示在顶部菜单栏", "Always visible in menu bar")
        case .hidden: return t("点击触发图标时展开", "Revealed on click")
        case .alwaysHidden: return t("仅 Option-点击或悬浮栏可见", "Option-click or Floating Bar only")
        }
    }

    func appearanceTitle(_ mode: AppAppearanceMode) -> String {
        switch mode {
        case .system: return t("跟随系统", "System")
        case .light: return t("浅色", "Light")
        case .dark: return t("深色", "Dark")
        }
    }

    func languageOptionTitle(_ mode: AppLanguageMode) -> String {
        switch mode {
        case .system: return t("跟随系统", "System")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    func revealModeTitle(_ mode: RevealPresentationMode) -> String {
        switch mode {
        case .inlineMenuBar: return t("顶栏内联展开", "Inline Menu Bar")
        case .floatingPanel: return t("Nexus 悬浮栏", "Floating Nexus Bar")
        }
    }

    func revealModeCaption(_ mode: RevealPresentationMode) -> String {
        switch mode {
        case .inlineMenuBar:
            return t(
                "点击后直接在 macOS 顶部菜单栏中临时展开隐藏图标。",
                "Temporarily reveals hidden icons directly inside the macOS menu bar."
            )
        case .floatingPanel:
            return t(
                "在菜单栏下方弹出液态玻璃悬浮图标网格，无刘海溢出干扰。",
                "Opens a calm Liquid Glass floating icon grid right below the menu bar."
            )
        }
    }

    func hidingEngineTitle(_ mode: HidingEngineMode) -> String {
        switch mode {
        case .standardAssessment: return t("标准模式（免 FDA）", "Standard (Zero-FDA)")
        case .nativeControlCenter: return t("原生模式（控制中心）", "Native (Control Center)")
        }
    }

    func hidingEngineDetail(_ mode: HidingEngineMode) -> String {
        switch mode {
        case .standardAssessment:
            return t(
                "使用 macOS 27 MenuBarClientCore 评估模式。仅需辅助功能权限；暂停或退出时自动恢复显示。",
                "Uses macOS 27 MenuBarClientCore Assessment Mode. Needs only Accessibility; fails open automatically when paused or quit."
            )
        case .nativeControlCenter:
            return t(
                "使用 macOS 系统设置 → 菜单栏白名单并带自动回滚日志。适合 /Applications 之外的辅助进程（如 iStat Menus 7）。",
                "Uses macOS System Settings -> Menu Bar allowlist with an automatic rollback journal. Best for helpers outside /Applications (e.g. iStat Menus 7)."
            )
        }
    }

    func densityTitle(_ density: FloatingBarDensity) -> String {
        switch density {
        case .compact: return t("紧凑", "Compact")
        case .standard: return t("均衡", "Balanced")
        case .airy: return t("宽松", "Airy")
        }
    }

    func triggerIconTitle(_ style: TriggerIconStyle) -> String {
        switch style {
        case .chevron: return t("尖括号", "Chevron")
        case .ellipsis: return t("省略号", "Ellipsis")
        case .sliders: return t("筛选", "Filter")
        case .minimalDot: return t("极简圆点", "Minimal Dot")
        case .nexusMark: return t("Nexus 星标", "Nexus Spark")
        }
    }

    func spacerStyleTitle(_ style: SpacerVisualStyle) -> String {
        switch style {
        case .blank: return t("空白间距", "Blank Gap")
        case .divider: return t("竖线分隔", "Vertical Line")
        case .dot: return t("圆点分隔", "Subtle Dot")
        }
    }

    func spacerStyleShort(_ style: SpacerVisualStyle) -> String {
        switch style {
        case .blank: return t("空白", "Blank")
        case .divider: return t("竖线 |", "Divider |")
        case .dot: return t("圆点 •", "Dot •")
        }
    }
}
