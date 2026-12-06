<p align="center">
  <img src="assets/icon.png" width="112" height="112" alt="Nexus Menu Bar">
</p>

<h1 align="center">Nexus Menu Bar</h1>

<p align="center">
  Native Swift 6 macOS 27 (27.3+) menu bar manager with Tahoe Liquid Glass UI, Floating Nexus Bar, and a bundled 13-tool stdio MCP server.
</p>

---

## Features

- **Interactive 3-Section Organization & Live Menu Bar Preview**:
  - Drag-and-drop **Shown**, **Hidden**, and **Always Hidden** sections with an interactive top-bar preview, Notch overflow width meter, real draggable spacers (`blank` / `divider` / `dot`), and macOS menu bar icon spacing controls.
- **Floating Nexus Bar (Auto-Open Menu + Inactive Apps Section)**:
  - Clicking a hidden app in the Floating Nexus Bar immediately promotes it to the real top menu bar, wakes macOS's auto-hidden menu bar (`_HIHideMenuBar`) if enabled, clicks it to open its native dropdown menu/popover in place, and automatically returns it to its saved section after the configurable duration (default `30s`) without mutating your persisted layout.
  - Unlaunched / inactive menu bar apps are cleanly separated into a collapsible **Inactive Apps** (`未激活应用`) section at the bottom so everyday clicks stay focused while still allowing 1-click launch.
- **Reboot-Proof Canonical Identity & Dual Hiding Engine**:
  - Atomic JSON persistence at `~/Library/Application Support/Nexus Menu Bar/layout.json` keyed by canonical plist/bundle identifiers.
  - **Standard Mode (Zero-FDA)**: Dynamic `MenuBarClientCore` (`MBAssessmentModeAssertion`) with `RestrictionKeeper` auto-reassertion and `ClockClickBridge` for Notification Center, fail-open on pause/quit.
  - **Native Control Center Mode**: Optional `trackedApplications` management with automatic rollback journal and 1-click unblocking of macOS-blocked apps.
  - **True Per-Module Control for `iStat Menus 7`**: Hide/show `Sensors`, `Weather`, `Combined`, etc. independently without dragging sibling modules.
- **Bilingual & macOS System Appearance**:
  - Live **简体中文 / English / Follow System** language switching and **System / Light / Dark** appearance auto-follow (`AppleInterfaceThemeChangedNotification`).
- **1-Click Bartender 7 Migration**:
  - Read-only importer from `com.surteesstudios.Bartender.plist`.
- **Bundled 13-Tool MCP Server (`nexus-menubar-mcp`)**:
  - Headless stdio JSON-RPC 2.0 server (`menubar_get_status`, `menubar_list_items`, `menubar_set_section`, `menubar_reorder_section`, `menubar_update_settings`, `menubar_set_spacing`, `menubar_reveal`, `menubar_import_bartender`, `menubar_unblock_app`, `menubar_backup`, `menubar_add_spacer`, `menubar_remove_spacer`, `menubar_capture_snapshots`) syncing live with the running GUI app via `DistributedNotificationCenter`.

## Build, Test & Install

```bash
# Run unit tests
swift test

# Build Release arm64, sign locally, install to /Applications/Nexus Menu Bar.app,
# and symlink ~/.local/bin/nexus-menubar-mcp
./scripts/build-and-install.sh

# Assemble without installing (used by GitHub Actions CI & Release)
./scripts/build-and-install.sh --no-install --version=0.0.0.1
```

See [docs/BARTENDER7_AUDIT_AND_COMPARISON.md](docs/BARTENDER7_AUDIT_AND_COMPARISON.md) for the live macOS 27.3 audit and ecosystem comparison.
