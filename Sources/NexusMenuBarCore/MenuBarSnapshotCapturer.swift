@preconcurrency import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

/// Captures real menu bar glyphs off the main actor while strictly rejecting
/// blank, transparent, or flat-wallpaper crops (such as macOS 27's empty MenuBarAgent backdrop).
public final class MenuBarSnapshotCapturer: @unchecked Sendable {
    private let fileManager: FileManager
    private let directoryURL: URL
    private let validationLock = NSLock()
    private var validatedPaths: [String: Bool] = [:]

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.directoryURL = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Nexus Menu Bar/snapshots", isDirectory: true)
        purgeInvalidCachedSnapshots()
    }

    /// Returns true only when `image` contains real, visible glyph pixels (not 100% transparent
    /// and not a flat solid wallpaper patch).
    public static func hasVisibleGlyphContent(_ image: CGImage) -> Bool {
        let width = min(image.width, 160)
        let height = min(image.height, 64)
        guard width > 0, height > 0 else { return false }

        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return false
        }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let totalPixels = width * height
        var opaqueCount = 0
        var minLum = 255
        var maxLum = 0

        for idx in stride(from: 0, to: buffer.count, by: 4) {
            let alpha = Int(buffer[idx + 3])
            if alpha > 20 {
                opaqueCount += 1
                let r = Int(buffer[idx])
                let g = Int(buffer[idx + 1])
                let b = Int(buffer[idx + 2])
                let lum = (r * 299 + g * 587 + b * 114) / 1000
                if lum < minLum { minLum = lum }
                if lum > maxLum { maxLum = lum }
            }
        }

        let opaqueRatio = Double(opaqueCount) / Double(totalPixels)
        // Reject completely transparent captures AND opaque solid/wallpaper strips (e.g. display captures
        // where macOS 27's protected MenuBarAgent layer is absent and only wallpaper/window edges appear).
        guard opaqueRatio >= 0.008 && opaqueRatio <= 0.85 else { return false }
        if (maxLum - minLum) < 20 && opaqueRatio > 0.60 {
            return false
        }
        return true
    }

    public static func isValidSnapshotFile(atPath path: String) -> Bool {
        guard let image = NSImage(contentsOfFile: path),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return false
        }
        return hasVisibleGlyphContent(cgImage)
    }

    public func cachedSnapshotPath(for itemID: String) -> String? {
        let url = directoryURL.appendingPathComponent(Self.safeFilename(for: itemID)).appendingPathExtension("png")
        let path = url.path
        guard fileManager.fileExists(atPath: path) else { return nil }

        validationLock.lock()
        if let cached = validatedPaths[path] {
            validationLock.unlock()
            return cached ? path : nil
        }
        validationLock.unlock()

        let valid = Self.isValidSnapshotFile(atPath: path)
        validationLock.lock()
        validatedPaths[path] = valid
        validationLock.unlock()

        if !valid {
            try? fileManager.removeItem(at: url)
            return nil
        }
        return path
    }

    public func captureLiveItems(_ liveItems: [LiveMenuBarItem]) async -> [String: String] {
        var result = Dictionary(uniqueKeysWithValues: liveItems.compactMap { item -> (String, String)? in
            guard let path = cachedSnapshotPath(for: item.id) else { return nil }
            return (item.id, path)
        })
        guard CGPreflightScreenCaptureAccess(), !liveItems.isEmpty else { return result }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let scale = 2.0

            // Strategy 1: Capture per-display top menu bar band with includeMenuBar enabled when supported.
            for display in content.displays {
                let matchingItems = liveItems.filter { item in
                    guard let frame = item.frame else { return false }
                    return frame.minX >= display.frame.minX - 2
                        && frame.maxX <= display.frame.maxX + 2
                        && frame.minY >= display.frame.minY - 2
                        && frame.minY <= display.frame.minY + 52
                }
                guard !matchingItems.isEmpty else { continue }

                let stripHeight: CGFloat = 44
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let includeMenuBarSel = NSSelectorFromString("setIncludeMenuBar:")
                let filterObj = filter as NSObject
                if filterObj.responds(to: includeMenuBarSel) {
                    filterObj.setValue(true, forKey: "includeMenuBar")
                }

                let configuration = SCStreamConfiguration()
                configuration.showsCursor = false
                configuration.capturesAudio = false
                configuration.sourceRect = CGRect(x: 0, y: 0, width: display.frame.width, height: stripHeight)
                configuration.width = max(1, Int(display.frame.width * scale))
                configuration.height = max(1, Int(stripHeight * scale))

                if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
                    for item in matchingItems {
                        guard let frame = item.frame else { continue }
                        let x = Int(round((frame.minX - display.frame.minX) * scale))
                        let y = Int(round((frame.minY - display.frame.minY) * scale))
                        let width = Int(round(frame.width * scale))
                        let height = Int(round(frame.height * scale))
                        guard let crop = Self.crop(image, x: x, y: y, width: width, height: height),
                              Self.hasVisibleGlyphContent(crop),
                              let data = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]) else {
                            continue
                        }
                        let url = directoryURL.appendingPathComponent(Self.safeFilename(for: item.id)).appendingPathExtension("png")
                        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
                        try data.write(to: url, options: .atomic)
                        markValidated(path: url.path, valid: true)
                        result[item.id] = url.path
                    }
                }
            }

            // Strategy 2: Fallback to MenuBarAgent layer-25 window for any remaining items (validated strictly).
            let missingItems = liveItems.filter { result[$0.id] == nil }
            if !missingItems.isEmpty {
                let windows = content.windows.filter {
                    $0.windowLayer == 25
                        && $0.owningApplication?.bundleIdentifier == "com.apple.MenuBarAgent"
                        && $0.frame.height <= 50
                        && $0.frame.width > 0
                }
                for window in windows {
                    let inWindow = missingItems.filter { item in
                        guard let frame = item.frame else { return false }
                        return window.frame.intersects(frame)
                    }
                    guard !inWindow.isEmpty else { continue }

                    let configuration = SCStreamConfiguration()
                    configuration.showsCursor = false
                    configuration.capturesAudio = false
                    let ignoreShadowsSelector = NSSelectorFromString("setIgnoreShadows:")
                    let object = configuration as NSObject
                    if object.responds(to: ignoreShadowsSelector) {
                        object.setValue(true, forKey: "ignoreShadows")
                    }
                    configuration.width = max(1, Int(window.frame.width * scale))
                    configuration.height = max(1, Int(window.frame.height * scale))
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else {
                        continue
                    }

                    for item in inWindow {
                        guard let frame = item.frame else { continue }
                        let x = Int(round((frame.minX - window.frame.minX) * scale))
                        let y = Int(round((frame.minY - window.frame.minY) * scale))
                        let width = Int(round(frame.width * scale))
                        let height = Int(round(frame.height * scale))
                        guard let crop = Self.crop(image, x: x, y: y, width: width, height: height),
                              Self.hasVisibleGlyphContent(crop),
                              let data = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]) else {
                            continue
                        }
                        let url = directoryURL.appendingPathComponent(Self.safeFilename(for: item.id)).appendingPathExtension("png")
                        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
                        try data.write(to: url, options: .atomic)
                        markValidated(path: url.path, valid: true)
                        result[item.id] = url.path
                    }
                }
            }

            return result
        } catch {
            return result
        }
    }

    private func purgeInvalidCachedSnapshots() {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        for url in urls where url.pathExtension.lowercased() == "png" {
            let valid = Self.isValidSnapshotFile(atPath: url.path)
            if !valid {
                try? fileManager.removeItem(at: url)
            } else {
                markValidated(path: url.path, valid: true)
            }
        }
    }

    private func markValidated(path: String, valid: Bool) {
        validationLock.lock()
        validatedPaths[path] = valid
        validationLock.unlock()
    }

    private static func safeFilename(for itemID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let sanitized = itemID.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
        let value = String(sanitized)
        return value.isEmpty ? "item" : value
    }

    private static func crop(_ image: CGImage, x: Int, y: Int, width: Int, height: Int) -> CGImage? {
        let originX = max(0, x)
        let originY = max(0, y)
        let maxX = min(image.width, x + width)
        let maxY = min(image.height, y + height)
        guard maxX > originX, maxY > originY else { return nil }
        return image.cropping(to: CGRect(x: originX, y: originY, width: maxX - originX, height: maxY - originY))
    }
}
