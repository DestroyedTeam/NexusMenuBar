import AppKit
import Foundation

/// Owns the real status items used for user-created menu bar spacers.
@MainActor
public final class MenuBarSpacerManager {
    private var statusItems: [String: NSStatusItem] = [:]
    private var fingerprints: [String: String] = [:]

    public init() {}

    public func sync(spacers: [MenuBarItemRecord], safePreviewMode: Bool) {
        guard !safePreviewMode else {
            tearDown()
            return
        }

        let desired = Dictionary(uniqueKeysWithValues: spacers
            .filter { $0.isSpacer && $0.section == .shown }
            .compactMap { record -> (String, MenuBarItemRecord)? in
                guard let autosave = record.autosaveName, !autosave.isEmpty else { return nil }
                return (record.id, record)
            })

        for id in Array(statusItems.keys) where desired[id] == nil {
            if let item = statusItems.removeValue(forKey: id) {
                NSStatusBar.system.removeStatusItem(item)
            }
            fingerprints.removeValue(forKey: id)
        }

        for (id, record) in desired {
            let width = Self.clampWidth(record.spacerWidth ?? 18)
            let style = record.spacerStyle ?? .blank
            let fingerprint = "\(width)-\(style.rawValue)-\(record.autosaveName ?? "")"
            let item: NSStatusItem
            if let existing = statusItems[id] {
                item = existing
            } else {
                item = NSStatusBar.system.statusItem(withLength: CGFloat(width))
                item.autosaveName = record.autosaveName
                statusItems[id] = item
            }
            if fingerprints[id] != fingerprint {
                item.length = CGFloat(width)
                configureButton(item.button, style: style)
                fingerprints[id] = fingerprint
            }
        }
    }

    public func tearDown() {
        for item in statusItems.values {
            NSStatusBar.system.removeStatusItem(item)
        }
        statusItems.removeAll()
        fingerprints.removeAll()
    }

    private static func clampWidth(_ width: Double) -> Double {
        min(64, max(8, width.isFinite ? width : 18))
    }

    private func configureButton(_ button: NSStatusBarButton?, style: SpacerVisualStyle) {
        guard let button else { return }
        button.title = ""
        button.toolTip = nil
        button.imagePosition = .imageOnly
        switch style {
        case .blank:
            button.image = nil
        case .divider:
            button.image = Self.templateImage(size: NSSize(width: 1, height: 13), alpha: 0.38)
        case .dot:
            button.image = Self.templateImage(size: NSSize(width: 4, height: 4), alpha: 0.45)
        }
    }

    private static func templateImage(size: NSSize, alpha: CGFloat) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        if size.width <= 1.5 {
            NSRect(x: 0, y: 0, width: size.width, height: size.height).fill()
        } else {
            NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: size.width, height: size.height)).fill()
        }
        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
