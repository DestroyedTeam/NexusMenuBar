import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Reasserts the private framework assertion after wake, user-switch, display change,
/// or MenuBarAgent restart so hiding never silently drops.
public final class RestrictionKeeper: @unchecked Sendable {
    private let pidProvider: () -> Int32?
    private var reassert: () -> Void
    private var workspaceTokens: [NSObjectProtocol] = []
    private var defaultTokens: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var backoffTimer: Timer?
    private var lastPID: Int32?

    public init(pidProvider: @escaping () -> Int32?, reassert: @escaping () -> Void) {
        self.pidProvider = pidProvider
        self.reassert = reassert
    }

    public func setReassert(_ action: @escaping () -> Void) {
        reassert = action
    }

    public func start() {
        stop()
        lastPID = pidProvider()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ] {
            workspaceTokens.append(
                wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.scheduleBackoffReassert()
                }
            )
        }

        let appCenter = NotificationCenter.default
        defaultTokens.append(
            appCenter.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleBackoffReassert()
            }
        )

        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let pid = self.pidProvider()
            if pid != self.lastPID {
                self.lastPID = pid
                if pid != nil {
                    self.scheduleBackoffReassert()
                }
            }
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        backoffTimer?.invalidate()
        backoffTimer = nil
        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens { wsCenter.removeObserver(token) }
        workspaceTokens.removeAll()
        let appCenter = NotificationCenter.default
        for token in defaultTokens { appCenter.removeObserver(token) }
        defaultTokens.removeAll()
    }

    private func scheduleBackoffReassert() {
        backoffTimer?.invalidate()
        backoffTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.reassert()
        }
    }
}

/// Bridges left-clicks on the macOS 27 Clock while an MBAssessmentModeAssertion is active.
/// Releases the assertion briefly (~100ms), replays the click so Notification Center opens,
/// and lets AssessmentModeBackend reassert afterward.
public final class ClockClickBridge: @unchecked Sendable {
    private static let syntheticMagicTag: Int64 = 0x4E584D42 // "NXMB"
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var frameProvider: (() -> CGRect?)?
    private var onClick: ((CGPoint) -> Void)?
    public private(set) var isActive = false

    public init() {}

    public func start(
        safePreviewMode: Bool,
        frameProvider: @escaping () -> CGRect?,
        onClick: @escaping (CGPoint) -> Void
    ) {
        guard !safePreviewMode, !isActive, AXIsProcessTrusted() else { return }
        self.frameProvider = frameProvider
        self.onClick = onClick
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: tap, enable: true)
        isActive = true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        tap = nil
        frameProvider = nil
        onClick = nil
        isActive = false
    }

    public static func postSyntheticClick(at point: CGPoint, restoreCursorTo originalPoint: CGPoint? = nil) {
        if let move = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ) {
            move.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
            move.post(tap: .cghidEventTap)
        }
        guard let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ),
        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { return }
        down.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
        down.post(tap: .cghidEventTap)
        usleep(35_000)
        up.post(tap: .cghidEventTap)
        if let originalPoint,
           let back = CGEvent(
               mouseEventSource: nil,
               mouseType: .mouseMoved,
               mouseCursorPosition: originalPoint,
               mouseButton: .left
           ) {
            back.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
            back.post(tap: .cghidEventTap)
        }
    }

    /// Returns true if macOS "Automatically hide and show the menu bar" (`_HIHideMenuBar`) is currently enabled.
    public static func isSystemMenuBarAutoHideEnabled() -> Bool {
        if let value = CFPreferencesCopyAppValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication) {
            if let boolVal = value as? Bool { return boolVal }
            if let numVal = value as? NSNumber { return numVal.boolValue }
        }
        return false
    }

    /// Gently pushes the pointer to the top edge (`y = 0`) above `x` so macOS wakes an auto-hidden menu bar
    /// and begins sliding it down before we click the status item.
    public static func wakeAutoHiddenMenuBar(atX x: CGFloat, topY: CGFloat = 0) {
        let source = CGEventSource(stateID: .hidSystemState)
        let approachPoints: [(CGFloat, Int64)] = [
            (topY + 12, -10),
            (topY + 2, -10),
            (topY, -4)
        ]
        for (y, dy) in approachPoints {
            let p = CGPoint(x: x, y: y)
            CGWarpMouseCursorPosition(p)
            if let move = CGEvent(
                mouseEventSource: source,
                mouseType: .mouseMoved,
                mouseCursorPosition: p,
                mouseButton: .left
            ) {
                move.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
                move.setIntegerValueField(.mouseEventDeltaY, value: dy)
                move.post(tap: .cghidEventTap)
            }
            usleep(20_000)
        }
    }

    /// Warps the hardware cursor directly onto a macOS 27 MenuBarAgent status item and posts a real
    /// left or right click so the app opens its native dropdown menu / popover in place.
    /// Automatically waits for macOS's auto-hide menu bar slide-down animation when `_HIHideMenuBar` is enabled.
    /// Leaves the pointer positioned on the status item so the user can interact with the opened menu immediately.
    public static func postStatusItemClick(
        at point: CGPoint,
        rightClick: Bool = false,
        autoHideDelayMs: Int? = nil,
        alreadyWokeAutoHide: Bool = false
    ) {
        let source = CGEventSource(stateID: .hidSystemState)
        let isAutoHide = isSystemMenuBarAutoHideEnabled()

        if isAutoHide && !alreadyWokeAutoHide {
            // Wake the top edge first and let macOS finish sliding the auto-hidden menu bar completely down
            // so the subsequent click never fires prematurely into empty space.
            let topEdgeY = max(0, point.y - 19)
            wakeAutoHiddenMenuBar(atX: point.x, topY: topEdgeY)
            let waitMs = max(200, autoHideDelayMs ?? 450)
            let firstHalfMs = waitMs * 2 / 3
            let secondHalfMs = waitMs - firstHalfMs
            usleep(useconds_t(firstHalfMs * 1_000))

            CGWarpMouseCursorPosition(point)
            if let hover = CGEvent(
                mouseEventSource: source,
                mouseType: .mouseMoved,
                mouseCursorPosition: point,
                mouseButton: .left
            ) {
                hover.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
                hover.post(tap: .cghidEventTap)
            }
            usleep(useconds_t(secondHalfMs * 1_000))
        } else {
            CGWarpMouseCursorPosition(point)
            if let move = CGEvent(
                mouseEventSource: source,
                mouseType: .mouseMoved,
                mouseCursorPosition: point,
                mouseButton: .left
            ) {
                move.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
                move.post(tap: .cghidEventTap)
            }
            let hoverMs = (isAutoHide && alreadyWokeAutoHide) ? max(120, autoHideDelayMs ?? 160) : 65
            usleep(useconds_t(hoverMs * 1_000))
        }

        let downType: CGEventType = rightClick ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightClick ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightClick ? .right : .left

        guard let down = CGEvent(
            mouseEventSource: source,
            mouseType: downType,
            mouseCursorPosition: point,
            mouseButton: button
        ),
        let up = CGEvent(
            mouseEventSource: source,
            mouseType: upType,
            mouseCursorPosition: point,
            mouseButton: button
        ) else { return }

        down.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticMagicTag)
        down.post(tap: .cghidEventTap)
        usleep(55_000)
        up.post(tap: .cghidEventTap)
    }

    private static let eventCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let bridge = Unmanaged<ClockClickBridge>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = bridge.tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .leftMouseDown else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.eventSourceUserData) == syntheticMagicTag {
            return Unmanaged.passUnretained(event)
        }
        let location = event.location
        if let frame = bridge.frameProvider?(), frame.contains(location) {
            bridge.onClick?(location)
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
}

public final class AssessmentModeBackend: @unchecked Sendable {
    public let bridge: MenuBarClientCoreBridge
    public let scanner: MenuBarScanner
    public let restrictionKeeper: RestrictionKeeper
    public let clockClickBridge: ClockClickBridge

    private var restoreTimer: Timer?
    private var replayTimer: Timer?
    private(set) public var active = false
    private var safePreviewMode = false
    private var isPaused = false
    private var lastHiddenModules: Set<SystemMenuBarModule> = []
    private var lastAllowedBundleIDs: Set<String> = []
    private var hasConfiguredPolicy = false
    private let cachedClockFrameLock = NSLock()
    private var cachedClockFrame: CGRect?
    private var allKnownBundlesAllowed = false

    public init(
        scanner: MenuBarScanner = MenuBarScanner(),
        bridge: MenuBarClientCoreBridge = MenuBarClientCoreBridge()
    ) {
        self.scanner = scanner
        self.bridge = bridge
        self.restrictionKeeper = RestrictionKeeper(
            pidProvider: { scanner.menuBarAgentPID() },
            reassert: {}
        )
        self.clockClickBridge = ClockClickBridge()
        self.restrictionKeeper.setReassert { [weak self] in
            self?.reassertLast()
        }
    }

    public func start(safePreviewMode: Bool) {
        self.safePreviewMode = safePreviewMode
        guard !safePreviewMode else { return }
        restrictionKeeper.start()
        if hasConfiguredPolicy && !isPaused {
            reassertLast()
        }
    }

    public func stop() {
        restoreTimer?.invalidate()
        restoreTimer = nil
        replayTimer?.invalidate()
        replayTimer = nil
        restrictionKeeper.stop()
        clockClickBridge.stop()
        bridge.invalidate()
        active = false
        updateCachedClockFrame(nil)
    }

    /// Updates the clock hit-test geometry without performing any Accessibility IPC.
    /// The event-tap callback only takes this lock, copies the value, and releases it.
    public func updateCachedClockFrame(_ frame: CGRect?) {
        cachedClockFrameLock.lock()
        cachedClockFrame = frame
        cachedClockFrameLock.unlock()
    }

    /// Fast, side-effect-free hit test used by the event tap and by Core tests.
    public func isCachedClockFrameHit(at point: CGPoint) -> Bool {
        cachedClockFrameLock.lock()
        defer { cachedClockFrameLock.unlock() }
        return cachedClockFrame?.contains(point) ?? false
    }

    /// Fail-open while every known item is intentionally visible.
    public func temporarilyRevealAll() {
        allKnownBundlesAllowed = true
        clockClickBridge.stop()
        bridge.invalidate()
        active = false
    }

    public func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            restoreTimer?.invalidate()
            restoreTimer = nil
            clockClickBridge.stop()
            bridge.invalidate()
            active = false
        } else if hasConfiguredPolicy {
            reassertLast()
        }
    }

    public func reassert(
        hiding hidden: Set<SystemMenuBarModule>,
        allowedBundleIdentifiers: Set<String>
    ) {
        isPaused = false
        lastHiddenModules = hidden
        lastAllowedBundleIDs = allowedBundleIdentifiers
        hasConfiguredPolicy = true
        if hidden.isEmpty && allKnownBundlesAllowed {
            clockClickBridge.stop()
            bridge.invalidate()
            active = false
            return
        }
        allKnownBundlesAllowed = false
        reassertLast()
    }

    /// Kept for source compatibility with earlier callers.
    public func reassert(
        allowing hidden: Set<SystemMenuBarModule> = [],
        allowedBundleIdentifiers: Set<String> = []
    ) {
        reassert(hiding: hidden, allowedBundleIdentifiers: allowedBundleIdentifiers)
    }

    public func reassertLast() {
        guard !safePreviewMode, !isPaused, hasConfiguredPolicy else { return }
        bridge.invalidate()

        // Always allow force-visible system items + unknown system IDs in 0...255
        // except the explicitly hidden system modules.
        let safeHiddenRaw = Set(
            lastHiddenModules
                .filter { !$0.isForceVisible }
                .map(\.rawValue)
        )
        let allowedSystem = (0...255).filter { !safeHiddenRaw.contains($0) }

        var bundles = lastAllowedBundleIDs
        bundles.insert(Bundle.main.bundleIdentifier ?? "dev.nexus.menubar")
        active = bridge.activate(
            allowedSystemItems: allowedSystem,
            allowedBundleIdentifiers: Array(bundles).sorted()
        )

        if active {
            clockClickBridge.start(
                safePreviewMode: false,
                frameProvider: { [weak self] in
                    guard let self else { return nil }
                    self.cachedClockFrameLock.lock()
                    defer { self.cachedClockFrameLock.unlock() }
                    return self.cachedClockFrame
                },
                onClick: { [weak self] point in
                    self?.handleClockClick(at: point)
                }
            )
        } else {
            clockClickBridge.stop()
        }
    }

    private func handleClockClick(at point: CGPoint) {
        guard active, !safePreviewMode else { return }
        bridge.invalidate()
        active = false
        replayTimer?.invalidate()
        restoreTimer?.invalidate()

        // Allow >= 100ms for MenuBarAgent to release assertion before replaying clock click.
        replayTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: false) { _ in
            ClockClickBridge.postSyntheticClick(at: point)
        }
        restoreTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            self?.reassertLast()
        }
    }

    public func temporarilyInvalidate(for seconds: TimeInterval = 0.2) {
        guard active, !safePreviewMode else { return }
        bridge.invalidate()
        active = false
        restoreTimer?.invalidate()
        restoreTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.reassertLast()
        }
    }
}
