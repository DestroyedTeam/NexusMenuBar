import AppKit
import ApplicationServices
import Foundation

public struct LiveMenuBarItem: Sendable, Hashable {
    public var id: String
    public var bundleIdentifier: String?
    public var autosaveName: String?
    public var axIdentifier: String?
    public var systemModule: SystemMenuBarModule?
    public var displayName: String
    public var frame: CGRect?
    public var pid: Int32?

    public init(
        id: String,
        bundleIdentifier: String? = nil,
        autosaveName: String? = nil,
        axIdentifier: String? = nil,
        systemModule: SystemMenuBarModule? = nil,
        displayName: String,
        frame: CGRect? = nil,
        pid: Int32? = nil
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.autosaveName = autosaveName
        self.axIdentifier = axIdentifier
        self.systemModule = systemModule
        self.displayName = displayName
        self.frame = frame
        self.pid = pid
    }
}

public final class MenuBarScanner: @unchecked Sendable {
    private static let excludedBundleIDs: Set<String> = [
        "dev.nexus.menubar",
        "com.surteesstudios.Bartender"
    ]

    public init() {}

    public func menuBarAgentPID() -> Int32? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
            .first?.processIdentifier
    }

    public func scan(
        knownPositions: [String: Double] = [:],
        adhocBinaryToBundle: [String: String] = [:]
    ) -> [LiveMenuBarItem] {
        guard let pid = menuBarAgentPID(), AXIsProcessTrusted() else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windowArray = windowsRef as? [AXUIElement] else {
            return []
        }

        // Index known plist keys by bundleIdentifier so apps without AXIdentifier
        // (e.g. NightOwl::Item-1, MacsFanControl::MacsFanControlMenuBarIcon) resolve cleanly.
        var plistKeysByBundle: [String: [String]] = [:]
        for rawKey in knownPositions.keys {
            let key = CanonicalIdentity.normalizePlistKey(rawKey)
            let parsed = CanonicalIdentity.parseKey(key, adhocBinaryToBundle: adhocBinaryToBundle)
            if let b = parsed.bundleID {
                plistKeysByBundle[b, default: []].append(key)
            }
        }

        var output = [LiveMenuBarItem]()
        var seenIDs = Set<String>()
        for window in windowArray {
            scan(
                element: window,
                plistKeysByBundle: plistKeysByBundle,
                adhocBinaryToBundle: adhocBinaryToBundle,
                seenIDs: &seenIDs,
                output: &output
            )
        }
        return output.sorted { ($0.frame?.minX ?? .greatestFiniteMagnitude) < ($1.frame?.minX ?? .greatestFiniteMagnitude) }
    }

    /// Directly locates a live status item's exact on-screen slot frame inside macOS 27 `MenuBarAgent`
    /// by matching `AXGroup` slot containers and their child owning PID / bundle / AXIdentifier / system module.
    /// Works reliably even for apps whose status item exposes `AXUnknown` or has an empty `AXIdentifier`.
    public func findLiveSlotFrame(
        for record: MenuBarItemRecord,
        adhocBinaryToBundle: [String: String] = [:]
    ) -> CGRect? {
        guard let mbPID = menuBarAgentPID(), AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(mbPID)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return nil
        }

        let targetBundle: String? = {
            if let b = record.bundleIdentifier {
                return adhocBinaryToBundle[b] ?? b
            }
            return nil
        }()

        var bestMatch: (score: Int, frame: CGRect)?

        func axString(_ el: AXUIElement, _ key: String) -> String? {
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success else { return nil }
            let s = v as? String
            return (s?.isEmpty == false) ? s : nil
        }

        func axRect(_ el: AXUIElement) -> CGRect? {
            var pRef: CFTypeRef?
            var sRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pRef) == .success,
                  AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sRef) == .success,
                  let pVal = pRef, let sVal = sRef else { return nil }
            var pt = CGPoint.zero
            var sz = CGSize.zero
            guard AXValueGetValue(pVal as! AXValue, .cgPoint, &pt),
                  AXValueGetValue(sVal as! AXValue, .cgSize, &sz),
                  sz.width >= 6, sz.width <= 360,
                  sz.height >= 12, sz.height <= 50,
                  pt.y >= -4, pt.y <= 52 else { return nil }
            return CGRect(origin: pt, size: sz)
        }

        func inspect(_ el: AXUIElement, parentSlotFrame: CGRect?, depth: Int) {
            guard depth <= 6 else { return }
            AXUIElementSetMessagingTimeout(el, 0.12)
            let role = axString(el, kAXRoleAttribute) ?? ""
            let myFrame = axRect(el)
            let slotFrame = (role == (kAXGroupRole as String) && myFrame != nil) ? myFrame : (parentSlotFrame ?? myFrame)

            if let effectiveFrame = myFrame ?? slotFrame {
                let axID = axString(el, kAXIdentifierAttribute)
                let module = axID.flatMap(SystemMenuBarModule.from(axIdentifier:))

                var ownerPID: pid_t = 0
                _ = AXUIElementGetPid(el, &ownerPID)
                let ownerBundle = ownerPID != 0 ? NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier : nil
                let normalizedOwnerBundle = ownerBundle.flatMap { $0 == "com.apple.MenuBarAgent" ? nil : (adhocBinaryToBundle[$0] ?? $0) }

                var score = 0
                if let targetMod = record.systemModule, let module, targetMod == module {
                    score = 100
                } else if let targetAX = record.axIdentifier, !targetAX.isEmpty, let axID, axID == targetAX {
                    score = 95
                } else if let targetAuto = record.autosaveName, !targetAuto.isEmpty, let axID, axID == targetAuto {
                    score = 90
                } else if let targetBundle, let normalizedOwnerBundle, targetBundle == normalizedOwnerBundle {
                    score = 70
                    if let targetAuto = record.autosaveName, let axID, axID.localizedCaseInsensitiveContains(targetAuto) {
                        score = 88
                    }
                }

                if score > 0 {
                    // Prefer the outer slot frame if valid (covers full 39pt menu bar hit target), else element frame.
                    let hitFrame = slotFrame ?? effectiveFrame
                    if bestMatch == nil || score > bestMatch!.score {
                        bestMatch = (score, hitFrame)
                    }
                }
            }

            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
               let children = childrenRef as? [AXUIElement] {
                for child in children {
                    inspect(child, parentSlotFrame: slotFrame, depth: depth + 1)
                }
            }
        }

        for window in windows {
            inspect(window, parentSlotFrame: nil, depth: 0)
        }
        return bestMatch?.frame
    }

    private func scan(
        element: AXUIElement,
        plistKeysByBundle: [String: [String]],
        adhocBinaryToBundle: [String: String],
        seenIDs: inout Set<String>,
        output: inout [LiveMenuBarItem],
        depth: Int = 0
    ) {
        guard depth <= 6 else { return }
        AXUIElementSetMessagingTimeout(element, 0.15)
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success else { return }
        let role = roleRef as? String ?? ""

        let isCandidate = role == (kAXButtonRole as String)
            || role == (kAXImageRole as String)
            || role == (kAXMenuBarItemRole as String)
            || role == (kAXUnknownRole as String)

        if isCandidate {
            var idRef: CFTypeRef?
            var descRef: CFTypeRef?
            var titleRef: CFTypeRef?
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &idRef)
            _ = AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &descRef)
            _ = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef)
            _ = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
            _ = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)

            let rawAXID = (idRef as? String).flatMap { $0.isEmpty ? nil : $0 }
            // Ignore internal AppKit auto-generated subview IDs like "_NS:433".
            if let rawAXID, rawAXID.hasPrefix("_NS:") {
                return
            }
            let axID = rawAXID
            let module = axID.flatMap(SystemMenuBarModule.from(axIdentifier:))

            var frame: CGRect?
            if let pos = posRef, let size = sizeRef {
                var p = CGPoint.zero
                var s = CGSize.zero
                if AXValueGetValue(pos as! AXValue, .cgPoint, &p),
                   AXValueGetValue(size as! AXValue, .cgSize, &s),
                   s.width >= 4, s.width <= 320,
                   s.height >= 12, s.height <= 48,
                   p.y >= -4, p.y <= 52 {
                    frame = CGRect(origin: p, size: s)
                }
            }
            // Only accept elements that actually live in the top menu bar band.
            guard frame != nil else { return }

            var ownerPID: pid_t = 0
            _ = AXUIElementGetPid(element, &ownerPID)
            let runningApp = ownerPID != 0 ? NSRunningApplication(processIdentifier: ownerPID) : nil
            let rawBundleID = runningApp?.bundleIdentifier
            let bundleID: String? = {
                if let b = rawBundleID, b != "com.apple.MenuBarAgent" { return b }
                if module == .textInput { return "com.apple.TextInputMenuAgent" }
                return nil
            }()

            if let b = bundleID, Self.excludedBundleIDs.contains(b) {
                return
            }

            // Skip bare MenuBarAgent chrome images that are not status items or modules.
            if module == nil && bundleID == nil {
                // Continue descending only if not a leaf
                return
            }

            let resolvedKey: String
            let resolvedAutosave: String?
            if let module {
                resolvedKey = module.plistKey
                resolvedAutosave = nil
            } else if let b = bundleID {
                if let axID {
                    resolvedKey = CanonicalIdentity.canonicalKey(bundleIdentifier: b, autosaveName: axID)
                    resolvedAutosave = axID
                } else if let candidates = plistKeysByBundle[b], candidates.count == 1, let only = candidates.first {
                    resolvedKey = only
                    resolvedAutosave = CanonicalIdentity.parseKey(only, adhocBinaryToBundle: adhocBinaryToBundle).autosave
                } else if let candidates = plistKeysByBundle[b], candidates.count > 1, !candidates.contains(where: { $0.hasSuffix("::Item-0") }) {
                    // Multi-item bundle (e.g. iStat Menus) with explicit named plist keys:
                    // skip anonymous sub-elements instead of synthesizing a phantom ::Item-0.
                    return
                } else {
                    resolvedKey = CanonicalIdentity.canonicalKey(bundleIdentifier: b, autosaveName: "Item-0")
                    resolvedAutosave = "Item-0"
                }
            } else {
                return
            }

            // Nexus owns these status items. Keep the trigger out of the model and
            // never synthesize a second record for a persisted spacer during AX scan.
            if resolvedKey == MenuBarPositionEditor.triggerPlistKey
                || resolvedAutosave?.hasPrefix("NexusSpacer-") == true {
                return
            }

            if !seenIDs.contains(resolvedKey) {
                seenIDs.insert(resolvedKey)
                let fallbackLabel = runningApp?.localizedName
                    ?? (descRef as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? (titleRef as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? bundleID
                    ?? resolvedKey
                let tempRecord = MenuBarItemRecord(
                    id: resolvedKey,
                    bundleIdentifier: bundleID,
                    autosaveName: resolvedAutosave,
                    axIdentifier: axID,
                    systemModule: module,
                    displayName: module?.displayName ?? fallbackLabel
                )
                let friendly = CanonicalIdentity.friendlyDisplayName(for: tempRecord)
                output.append(
                    LiveMenuBarItem(
                        id: resolvedKey,
                        bundleIdentifier: bundleID,
                        autosaveName: resolvedAutosave,
                        axIdentifier: axID,
                        systemModule: module,
                        displayName: friendly,
                        frame: frame,
                        pid: ownerPID == 0 ? nil : Int32(ownerPID)
                    )
                )
            }
            // Do not recurse into children of an already matched status button/item.
            return
        }

        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let array = childrenRef as? [AXUIElement] {
            for child in array {
                scan(
                    element: child,
                    plistKeysByBundle: plistKeysByBundle,
                    adhocBinaryToBundle: adhocBinaryToBundle,
                    seenIDs: &seenIDs,
                    output: &output,
                    depth: depth + 1
                )
            }
        }
    }

    @discardableResult
    public func performAXPress(on liveFrame: CGRect, pid: Int32? = nil, axIdentifier: String? = nil) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let searchPIDs = [menuBarAgentPID(), pid].compactMap { $0 }
        for targetPID in searchPIDs {
            let app = AXUIElementCreateApplication(targetPID)
            var windowsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let windows = windowsRef as? [AXUIElement] else {
                continue
            }

            func find(_ e: AXUIElement) -> AXUIElement? {
                var p: CFTypeRef?
                var s: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p)
                _ = AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s)
                if let p, let s {
                    var point = CGPoint.zero
                    var size = CGSize.zero
                    if AXValueGetValue(p as! AXValue, .cgPoint, &point),
                       AXValueGetValue(s as! AXValue, .cgSize, &size),
                       size.width > 1, size.height > 1,
                       CGRect(origin: point, size: size).intersects(liveFrame) {
                        var roleRef: CFTypeRef?
                        _ = AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &roleRef)
                        let role = roleRef as? String ?? ""
                        if role == (kAXButtonRole as String) || role == (kAXMenuBarItemRole as String) || role == (kAXImageRole as String) {
                            if let axIdentifier {
                                var i: CFTypeRef?
                                _ = AXUIElementCopyAttributeValue(e, kAXIdentifierAttribute as CFString, &i)
                                if (i as? String) == axIdentifier { return e }
                            } else {
                                return e
                            }
                        }
                    }
                }
                var c: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &c)
                return (c as? [AXUIElement])?.compactMap(find).first
            }

            if let target = windows.compactMap(find).first {
                if AXUIElementPerformAction(target, kAXPressAction as CFString) == .success {
                    return true
                }
            }
        }
        return false
    }
}
