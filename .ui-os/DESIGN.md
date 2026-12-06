# Nexus Menu Bar — UI Quality OS Design Spec (Express Studio)

- **Route**: `Express Studio` (`studio_express_verified` upon live verification; not a formal cryptographic release-gate run)
- **Product**: **Nexus Menu Bar** (`dev.nexus.menubar`) — Native macOS 27 (27.3+) menu bar manager replacing Bartender 7
- **Style Pack**: `liquid-glass` (macOS Tahoe Liquid Glass + calm high-trust system utility)
- **Target & Framework**: macOS 27.0+ (`Swift 6` / `SwiftUI` + `AppKit`)
- **Appearance Modes**: 3-mode OS auto-follow (`System` default, `Light`, `Dark`) + High Contrast & Reduce Transparency solid fallbacks + `prefers-reduced-motion` opacity-only fallback

## 1. Delete / Merge List (Anti-Bloat Commitment vs Bartender 7)

Before adding a single control, we explicitly **DELETE** Bartender 7 bloat:
- Deleted: Top Shelf / NotchBar widgets / Music controls / RevenueCat paywall / Sparkle telemetry / complex image-pixel triggers / 12-tab Settings maze.
- Merged: All menu bar organization lives in ONE calm 3-zone board (**Shown** / **Hidden** / **Always Hidden**), plus **General** and **Diagnostics & Import** (3 tabs total).

## 2. Information Architecture (One Primary Action per Surface)

1. **Menu Bar Trigger (`NSStatusItem`, `autosaveName = "NexusMenuBarTrigger"`)**:
   - Left-click: Toggle Hidden items (inline expand OR Floating Nexus Reveal Bar).
   - Option-click: Toggle Always Hidden items.
   - Right-click: Compact native menu (`Show Hidden`, `Show Always Hidden`, `Layout & Settings…`, `Import from Bartender 7…`, `Pause Hiding`, `Quit`).
2. **Floating Nexus Reveal Panel (`NSPanel`)**:
   - Non-activating translucent Liquid Glass pill (`NSVisualEffectView` `.hudWindow` / `.popover`, continuous squircle `14pt` radius, `1px` specular hairline border).
   - Top search field (auto-focused on shortcut, optional on click) + compact symmetric icon-tile grid (every item gets real app icon or deterministic colored geometric monogram — 100% visual symmetry).
   - Clicking an item performs ephemeral reveal + `AXPress` click, then auto-re-hides cleanly.
3. **Settings Window (`820 × 580`, `NavigationSplitView` or compact segmented toolbar)**:
   - **Layout** (Primary Workspace):
     - Top live status bar (Hiding Engine pill, Active/Paused switch, Refresh button, Search filter).
     - Inline Health Alert Banner ONLY when actionable issues exist (e.g., `Proxyman` blocked by macOS Control Center → 1-click `[Unblock]`; `Bartender 7` running simultaneously → `[Pause Nexus Hiding]` / `[Quit Bartender 7]`).
     - Three clearly separated zones: **Shown**, **Hidden**, **Always Hidden** with drag-and-drop between zones & reordering within zones, plus 1-click inline bucket pills (`Show` / `Hide` / `Always`).
     - Explicit, unmistakable item badges:
       - Running dot (`#22C55E` live / `#94A3B8` saved-offline — offline apps NEVER vanish!).
       - `Bundle Group` badge for multi-icon apps like `iStat Menus` (clearly stating that visibility applies to the bundle while order is per-icon!).
       - `Blocked by macOS` warning pill with inline `[Unblock]` button.
       - `Pinned System` greyed-out lock state for force-visible Apple items (`Clock`, `Control Center`) with inline reason tooltip.
   - **General**:
     - Hiding Engine (`Standard · Zero-FDA` vs `Native · Control Center`), Reveal Mode (`Inline Menu Bar` vs `Floating Nexus Bar`), Auto-Hide Delay slider, Launch at Login, Appearance (`System` / `Light` / `Dark`), Global Shortcut, Pause Hiding.
   - **Diagnostics & Import**:
     - 4 Live Health Cards (Accessibility, Menu Bar Layout File Bookmark, Control Center / FDA Access, `/Applications` Install Location) with exact status + 1-click repair buttons.
     - **1-Click Import from Bartender 7**: Inspects live `com.surteesstudios.Bartender.plist` read-only, shows real preview counts (Shown / Hidden / Always Hidden / Deduplicated / Blocked), and applies atomically.
     - Config path (`~/Library/Application Support/Nexus Menu Bar/layout.json`), Export/Import JSON backup, Reset.

## 3. Craft & Accessibility Invariants

- **Symmetric Iconography**: SF Symbols (gearshape for Settings, never hamburger) + real `NSWorkspace.shared.icon(forFile:)` + deterministic monogram tile fallback (`28×28` rounded-rect `7pt`).
- **Typography**: Native SF Pro + `PingFang SC` automatic macOS fallback; monospaced digits for positions/counts.
- **Tactile Motion**: Velocity-aware interruptible springs (`response: 0.24, dampingFraction: 0.86`) with `accessibilityReduceMotion` fallback to instant/opacity crossfade.
- **Zero-Crash Fail-Open**: Quitting or pausing Nexus Menu Bar immediately invalidates `MBAssessmentModeAssertion` and restores Control Center journal entries so macOS never gets stuck with missing icons.
