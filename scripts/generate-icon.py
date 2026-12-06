#!/usr/bin/env python3
"""Generate macOS Tahoe Liquid Glass squircle app icon (`assets/NexusMenuBar.icns`).

Uses macOS built-in CoreGraphics via `swift` (zero external Python packages needed)
plus `/usr/bin/iconutil` to emit a crisp, multi-resolution `.icns` bundle.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SWIFT_RENDERER = r"""
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: render <output-dir>\n", stderr)
    exit(2)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func continuousSquirclePath(in rect: CGRect, cornerRadius r: CGFloat) -> CGPath {
    // Smooth macOS-style superellipse approximation via NSBezierPath continuous curves
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let c = r * 1.28 // superellipse control extension
    let k = r * 0.52

    path.move(to: CGPoint(x: minX + c, y: minY))
    path.addLine(to: CGPoint(x: maxX - c, y: minY))
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + c),
        control1: CGPoint(x: maxX - k, y: minY),
        control2: CGPoint(x: maxX, y: minY + k)
    )
    path.addLine(to: CGPoint(x: maxX, y: maxY - c))
    path.addCurve(
        to: CGPoint(x: maxX - c, y: maxY),
        control1: CGPoint(x: maxX, y: maxY - k),
        control2: CGPoint(x: maxX - k, y: maxY)
    )
    path.addLine(to: CGPoint(x: minX + c, y: maxY))
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - c),
        control1: CGPoint(x: minX + k, y: maxY),
        control2: CGPoint(x: minX, y: maxY - k)
    )
    path.addLine(to: CGPoint(x: minX, y: minY + c))
    path.addCurve(
        to: CGPoint(x: minX + c, y: minY),
        control1: CGPoint(x: minX, y: minY + k),
        control2: CGPoint(x: minX + k, y: minY)
    )
    path.closeSubpath()
    return path
}

func renderIcon(pixelSize: Int) -> CGImage {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS HIG icon canvas margins (~9.7% inset on each side)
    let inset = s * 0.097
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = cardRect.width * 0.225
    let squircle = continuousSquirclePath(in: cardRect, cornerRadius: radius)

    // 1. Soft Ambient Elevation Drop Shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.045,
        color: CGColor(colorSpace: colorSpace, components: [0.02, 0.14, 0.20, 0.34])!
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.031, 0.569, 0.698, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clipped Squircle Tahoe Cyan-to-Deep-Teal Glass Fill (#06B6D4 -> #0891B2 -> #0E7490)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let baseColors = [
        CGColor(colorSpace: colorSpace, components: [0.024, 0.714, 0.831, 1.0])!, // #06B6D4
        CGColor(colorSpace: colorSpace, components: [0.031, 0.569, 0.698, 1.0])!, // #0891B2
        CGColor(colorSpace: colorSpace, components: [0.055, 0.455, 0.565, 1.0])!, // #0E7490
        CGColor(colorSpace: colorSpace, components: [0.043, 0.310, 0.420, 1.0])!  // Deep oceanic teal
    ] as CFArray
    let baseLocations: [CGFloat] = [0.0, 0.38, 0.76, 1.0]
    let baseGradient = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: baseLocations)!
    ctx.drawLinearGradient(
        baseGradient,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )

    // 3. Top-Left Specular Liquid Glass Radial Glow
    let sheenColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.34])!,
        CGColor(colorSpace: colorSpace, components: [0.75, 0.96, 1.0, 0.10])!,
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.0])!
    ] as CFArray
    let sheenLocations: [CGFloat] = [0.0, 0.48, 1.0]
    let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: sheenLocations)!
    ctx.drawRadialGradient(
        sheenGradient,
        startCenter: CGPoint(x: cardRect.minX + cardRect.width * 0.28, y: cardRect.maxY - cardRect.height * 0.16),
        startRadius: 0,
        endCenter: CGPoint(x: cardRect.minX + cardRect.width * 0.32, y: cardRect.maxY - cardRect.height * 0.22),
        endRadius: cardRect.width * 0.72,
        options: [.drawsAfterEndLocation]
    )

    // 4. Lower Ambient Liquid Glass Reflection
    let lowerGlowColors = [
        CGColor(colorSpace: colorSpace, components: [0.22, 0.92, 0.98, 0.22])!,
        CGColor(colorSpace: colorSpace, components: [0.22, 0.92, 0.98, 0.0])!
    ] as CFArray
    let lowerGlow = CGGradient(colorsSpace: colorSpace, colors: lowerGlowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        lowerGlow,
        startCenter: CGPoint(x: cardRect.midX, y: cardRect.minY + cardRect.height * 0.08),
        startRadius: 0,
        endCenter: CGPoint(x: cardRect.midX, y: cardRect.minY + cardRect.height * 0.08),
        endRadius: cardRect.width * 0.56,
        options: []
    )

    // 5. Minimal Luminous macOS Menu Bar Capsule
    let barWidth = cardRect.width * 0.76
    let barHeight = cardRect.height * 0.215
    let barRect = CGRect(
        x: cardRect.midX - barWidth / 2.0,
        y: cardRect.midY + cardRect.height * 0.055,
        width: barWidth,
        height: barHeight
    )
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barHeight * 0.48, cornerHeight: barHeight * 0.48, transform: nil)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.025,
        color: CGColor(colorSpace: colorSpace, components: [0.01, 0.14, 0.22, 0.28])!
    )
    ctx.addPath(barPath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.24])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp specular edge on menu bar capsule
    ctx.addPath(barPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.62])!)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    // 6. Three Luminous Status Dots inside Menu Bar + Expanding Pill Segment
    let dotRadius = barHeight * 0.215
    let dotY = barRect.midY
    let firstDotX = barRect.minX + barHeight * 0.62
    let dotSpacing = barHeight * 0.64

    let dotAlphas: [CGFloat] = [0.98, 0.80, 0.58]
    for (idx, alpha) in dotAlphas.enumerated() {
        let cx = firstDotX + CGFloat(idx) * dotSpacing
        let dotRect = CGRect(x: cx - dotRadius, y: dotY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, alpha])!)
        ctx.fillEllipse(in: dotRect)
    }

    // Active Pill on Right Side of Menu Bar Capsule
    let rightPillW = barWidth * 0.26
    let rightPillH = barHeight * 0.44
    let rightPillRect = CGRect(
        x: barRect.maxX - rightPillW - barHeight * 0.34,
        y: dotY - rightPillH / 2.0,
        width: rightPillW,
        height: rightPillH
    )
    let rightPillPath = CGPath(roundedRect: rightPillRect, cornerWidth: rightPillH / 2, cornerHeight: rightPillH / 2, transform: nil)
    ctx.addPath(rightPillPath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.96])!)
    ctx.fillPath()

    // 7. Luminous Reveal Chevron + Floating Pill Below Menu Bar
    let trayW = cardRect.width * 0.56
    let trayH = cardRect.height * 0.22
    let trayRect = CGRect(
        x: cardRect.midX - trayW / 2.0,
        y: cardRect.midY - cardRect.height * 0.285,
        width: trayW,
        height: trayH
    )
    let trayPath = CGPath(roundedRect: trayRect, cornerWidth: trayH * 0.44, cornerHeight: trayH * 0.44, transform: nil)
    ctx.addPath(trayPath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.16])!)
    ctx.fillPath()
    ctx.addPath(trayPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.44])!)
    ctx.setLineWidth(max(1.0, s * 0.006))
    ctx.strokePath()

    // Clean chevron arrow inside floating reveal pill
    let chevSize = trayH * 0.36
    let chevCX = trayRect.midX
    let chevCY = trayRect.midY
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.96])!)
    ctx.setLineWidth(max(1.5, s * 0.024))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: chevCX - chevSize * 0.95, y: chevCY + chevSize * 0.38))
    ctx.addLine(to: CGPoint(x: chevCX, y: chevCY - chevSize * 0.48))
    ctx.addLine(to: CGPoint(x: chevCX + chevSize * 0.95, y: chevCY + chevSize * 0.38))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()

    // 8. Outer Specular Glass Rim Stroke on Squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.42])!)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

func savePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: url, options: .atomic)
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, size) in specs {
    let img = renderIcon(pixelSize: size)
    let dest = outputDir.appendingPathComponent(filename)
    try savePNG(img, to: dest)
}
"""


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    assets_dir = repo_root / "assets"
    assets_dir.mkdir(parents=True, exist_ok=True)
    icns_path = assets_dir / "NexusMenuBar.icns"

    iconutil_bin = shutil.which("iconutil") or "/usr/bin/iconutil"
    if not Path(iconutil_bin).exists():
        print("Error: iconutil not found.", file=sys.stderr)
        return 1

    swift_bin = shutil.which("swift") or "/usr/bin/swift"
    if not Path(swift_bin).exists():
        print("Error: swift not found for CoreGraphics icon rendering.", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory(prefix="nexus-menubar-icon-") as tmp_dir:
        tmp_path = Path(tmp_dir)
        iconset_dir = tmp_path / "NexusMenuBar.iconset"
        iconset_dir.mkdir(parents=True, exist_ok=True)
        script_path = tmp_path / "render_icon.swift"
        script_path.write_text(SWIFT_RENDERER, encoding="utf-8")

        subprocess.run(
            [swift_bin, str(script_path), str(iconset_dir)],
            check=True,
        )

        tmp_icns = tmp_path / "NexusMenuBar.icns"
        subprocess.run(
            [iconutil_bin, "-c", "icns", str(iconset_dir), "-o", str(tmp_icns)],
            check=True,
        )

        # Atomic replace into assets/NexusMenuBar.icns
        staging_icns = assets_dir / f".NexusMenuBar.icns.tmp.{os.getpid()}"
        shutil.copy2(tmp_icns, staging_icns)
        os.replace(staging_icns, icns_path)

    size_bytes = icns_path.stat().st_size
    if size_bytes <= 0:
        print("Error: generated .icns file is empty.", file=sys.stderr)
        return 1

    print(f"Generated {icns_path} ({size_bytes:,} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
