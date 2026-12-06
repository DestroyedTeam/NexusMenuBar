# Bartender 7 现状审计与 macOS 27.3 菜单栏生态对照报告

> 审计环境：macOS 27.3 (`Build 26C5056a`, arm64) · Xcode 27.0 · Swift 6.4 · 实测 Bartender 7.0.2 (`700009`, PID `2564`)

## 一、为什么你本机的 Bartender 7 这么难用？（实测 6 大根因）

1. **为什么 `iStat Menus`（Status 图标）无法单独隐藏/配置？**
   - macOS 27 把所有菜单栏图标合并到了单一的 `/System/Library/CoreServices/MenuBarAgent.app` 统一窗口，`CGWindowListCopyWindowInfo` 不再暴露单个第三方图标窗口，旧版 `NSStatusItem.length = 10000` 推挤法也已失效。
   - Bartender 7 默认使用苹果私有框架 `MenuBarClientCore.framework` 的 `MBAssessmentModeAssertion`，该接口**只能按整个 Bundle ID 放行/隐藏**，不支持按单个 `NSStatusItem` 隐藏。
   - 你本机的 `iStat Menus`（`com.bjango.istatmenus.status`）同时拥有 3 个活跃图标（`sensors`、`weather`、`combined`），全部共享同一个 Bundle ID，所以 Bartender 7 根本无法只隐藏其中 1 个；同时 `iStat Menus 7` 的 helper 位于 `~/Library/Application Support/iStat Menus 7/`（不在 `/Applications`），更容易触发 Assessment Mode 异常。
2. **为什么有些图标压根看不到/管理不了？**
   - `Proxyman`（`com.proxyman.NSProxy`，PID `48261`）和企业微信（`com.tencent.WeWorkMac`）在系统 `group.com.apple.controlcenter.plist` 的 `trackedApplications` 中被标记为 `isAllowed = false`，被 macOS 直接拦截，Bartender 7 标准模式无法覆盖也不做清晰提示。
   - `UU远程`（`com.netease.uuremote`）、`BetterDisplay`（`pro.betterdisplay.BetterDisplay`）、`AlDente Pro`（`com.apphousekitchen.aldente-pro`）在 `MenuBarAgent` 中暴露的 `AXIdentifier`/`AXTitle`/`AXDescription`/`AXLabel`/`AXHelp` **全部为空**；`iShotHelper`（`cn.better365.iShotHelper`）则是裸 `AXImage` 而非 `AXButton`，导致 Bartender 退化到脆弱的位置下标键（`slot:...:1`）。
3. **为什么重启或注销重新登录后配置就失效/乱跳？**
   - Bartender 7 的冷启动目录 `GoldenGateColdStartCatalogV1` 仅缓存了 24 条记录，你隐藏列表中的 5 个应用（`codex`、`claudefordesktop`、`bilibiliPC`、`gamemac`、`quark`）以及活跃的 `BetterDisplay`、`iShotHelper`、`UU远程` 均不在冷启动目录中。
   - 部分身份键直接拼接动态文案（如 `NMS●`、`Wi‑Fi, connected, 3 bars`）或易变槽位（`slot:...:1`），状态一变就匹配失败。
   - `DualSenseTouchMouse` 因 `adhocBinary` 映射产生**双键冲突**：`status:DualSenseTouchMouse::Item-0`（Shown）与 `status:com.vincent.dualsense-touch-mouse::Item-0`（Hidden）互相打架。
   - 当前安装的 Bartender 7 处于非官方签名/补丁态，日志中记录了 **31 次 `"Quitting and trial ended"` 异常退出**，且 `GoldenGateMoveFailureLedgerV1` 仍残留旧系统 `27.2` 签名；外加 `MBAssessmentModeAssertion` 在休眠唤醒、注销重登或 `MenuBarAgent` 重启后会掉落。

## 二、2025–2026 主流 macOS 菜单栏管理器横向对照

| 工具 | 协议/授权 | macOS 27.3 支持 | 核心隐藏机制 | 优点 | 致命短板 / 不适合直接 Fork 的原因 |
|---|---|---|---|---|---|
| **Bartender 7** | 闭源收费 | 支持但问题多 | `MBAssessmentModeAssertion` + `MenuBar.plist` | 功能最全 | 界面臃肿、冷启动掉配置、多图标/无 AX 图标失控、多键冲突、商业遥测争议 |
| **Ice** (`jordanbaird/Ice`) | **GPL-3.0** | `main` 已坏，仅 PR #995 实验支持 | 旧 `CGWindowList`/占位法为主 | 曾是开源标杆 | 大量 macOS ≤26 遗留包袱、27 不支持排序、GPL 传染 |
| **Thaw 3** (`thaw-app/Thaw`) | **GPL-3.0 + 闭源例外** | 3.0-rc 支持 | 闭源二进制 `prk-bin` + `MenuBar.plist` | 27 适配最积极 | **27 核心引擎 `prk-bin` 闭源且 1 年内禁止外部复用**（法律阻塞） |
| **CapyBar** (`stepn1k/CapyBar`) | **MIT** | 原生 27 | `MBAssessmentModeAssertion` + `RestrictionKeeper` | 极简纯 Swift 6、免录屏、时钟点击桥接稳 | 不支持排序、无 Always Hidden、无 Control Center 修复 |
| **Bar27** (`ATTILA-KRB/bar27`) | **GPL-3.0** | 原生 27 | Native `trackedApplications` + Assertion 兜底 | 兼容 iStat Menus 等非 `/Applications` 进程 | 不支持排序、GPL-3.0 |
| **Hidden Bar** (`consolelabs/hidden`) | **MIT** | 仅直装版 | 27 改用 Native Engine | 极轻量 | MAS 版失效、无三分区管理与排序 |
| **Nexus Menu Bar（本项目）** | **原生独立 Swift 6** | **专为 macOS 27.3 打造** | **双引擎（Standard Assertion + 可选 Native ControlCenter）+ `MenuBar.plist` 整数排序** | 零臃肿、三分区永久持久化、1 键导入 Bartender 7、自动去重与冲突修复、本地稳定证书签名不掉权限 | 受 macOS 27 系统限制，同 Bundle 多图标（如 iStat Menus）仅支持单图标独立排序 + 组级隐藏（UI 明确标注，不静默失效） |
