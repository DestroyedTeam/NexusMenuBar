import AppKit
import CoreFoundation
import Foundation

/// Reads and writes the current-host global menu bar spacing preferences.
public final class MenuBarSpacingController {
    public static let spacingKey = "NSStatusItemSpacing"
    public static let selectionPaddingKey = "NSStatusItemSelectionPadding"
    public static let allowedRange = 0...100

    private let safePreviewMode: Bool

    public init(safePreviewMode: Bool = false) {
        self.safePreviewMode = safePreviewMode
    }

    public func readSpacing() -> (spacing: Int?, selectionPadding: Int?) {
        (
            read(Self.spacingKey),
            read(Self.selectionPaddingKey)
        )
    }

    public func apply(
        spacing: Int?,
        selectionPadding: Int?,
        restartMenuBarAgent: Bool
    ) throws {
        set(spacing.map(Self.clamp), for: Self.spacingKey)
        set(selectionPadding.map(Self.clamp), for: Self.selectionPaddingKey)
        guard CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) else {
            throw SpacingError.preferencesSynchronizeFailed
        }
        if restartMenuBarAgent && !safePreviewMode {
            restartMenuBarProcesses()
        }
    }

    public func reset(restartMenuBarAgent: Bool) throws {
        try apply(spacing: nil, selectionPadding: nil, restartMenuBarAgent: restartMenuBarAgent)
    }

    public static func clamp(_ value: Int) -> Int {
        min(max(value, allowedRange.lowerBound), allowedRange.upperBound)
    }

    private func read(_ key: String) -> Int? {
        guard let value = CFPreferencesCopyValue(
            key as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) else { return nil }
        return (value as? NSNumber)?.intValue
    }

    private func set(_ value: Int?, for key: String) {
        CFPreferencesSetValue(
            key as CFString,
            value.map { NSNumber(value: $0) },
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )
    }

    private func restartMenuBarProcesses() {
        for bundleID in ["com.apple.controlcenter", "com.apple.MenuBarAgent"] {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach {
                _ = $0.terminate()
            }
        }
    }
}

public enum SpacingError: Error, LocalizedError {
    case preferencesSynchronizeFailed

    public var errorDescription: String? {
        switch self {
        case .preferencesSynchronizeFailed:
            return "macOS did not synchronize the menu bar spacing preferences."
        }
    }
}
