// SPDX-License-Identifier: GPL-3.0-or-later
// Exports Google Play 512px store icon and all Android launcher icons from
// apps/goldpins/branding/AndroidIconMaster.png using native CoreGraphics.
//
// Usage (from repository root):
//   swift -O tool/export_android_icons.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let branding = root.appendingPathComponent("apps/goldpins/branding", isDirectory: true)
let masterURL = branding.appendingPathComponent("AndroidIconMaster.png")
let androidRes = root.appendingPathComponent("apps/goldpins/android/app/src/main/res", isDirectory: true)
let storeAssets = ProcessInfo.processInfo.environment["STORE_ASSETS_DIR"].map {
    URL(fileURLWithPath: $0, isDirectory: true)
}

guard let src = CGImageSourceCreateWithURL(masterURL as CFURL, nil),
      let master = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("ERROR: could not load \(masterURL.path)\n", stderr)
    exit(1)
}

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func makeContext(_ width: Int, _ height: Int) -> CGContext {
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: srgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func savePNG(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "export_android_icons", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create \(url.path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "export_android_icons", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to write \(url.path)"])
    }
}

func renderFullBleed(size: Int) -> CGImage {
    let ctx = makeContext(size, size)
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))
    return ctx.makeImage()!
}

/// Adaptive icon foreground (108dp canvas, 72dp visible viewport, 66dp circular safe zone):
/// Places the master centered at 62% of the 108dp canvas (~44dp cartridge subject, corners inside
/// the 33dp safe-zone radius) with a soft radial fade over ic_launcher_background.xml.
func renderAdaptiveForeground(size: Int) -> CGImage {
    let s = CGFloat(size)
    // Build a smooth radial grayscale mask (white inside safe zone, fading cleanly to black at outer edge).
    let gray = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!
    let maskCtx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    maskCtx.setFillColor(gray: 0, alpha: 1)
    maskCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    let maskGrad = CGGradient(
        colorSpace: gray,
        colorComponents: [1.0, 1.0, 1.0, 1.0, 0.0, 1.0],
        locations: [0.0, 0.62, 1.0],
        count: 3
    )!
    let center = CGPoint(x: s / 2, y: s / 2)
    maskCtx.drawRadialGradient(maskGrad, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.36, options: [])
    let maskImg = maskCtx.makeImage()!

    let ctx = makeContext(size, size)
    ctx.clip(to: CGRect(x: 0, y: 0, width: size, height: size), mask: maskImg)
    let inner = s * 0.62
    let offset = (s - inner) / 2
    ctx.draw(master, in: CGRect(x: offset, y: offset, width: inner, height: inner))
    return ctx.makeImage()!
}

func renderLegacyIcon(size: Int) -> CGImage {
    let ctx = makeContext(size, size)
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let radius = CGFloat(size) * 0.22
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.clip()
    ctx.draw(master, in: rect)
    return ctx.makeImage()!
}

// 1. Google Play 512x512 store icon
let playIcon = renderFullBleed(size: 512)
try savePNG(playIcon, to: branding.appendingPathComponent("GooglePlay.png"))
if let storeAssets, FileManager.default.fileExists(atPath: storeAssets.path) {
    try savePNG(playIcon, to: storeAssets.appendingPathComponent("google-play-icon-512.png"))
}

// 2. Android adaptive foreground & legacy mipmap icons across all 5 densities
let densities: [(String, Int, Int)] = [
    ("mdpi", 108, 48),
    ("hdpi", 162, 72),
    ("xhdpi", 216, 96),
    ("xxhdpi", 324, 144),
    ("xxxhdpi", 432, 192),
]

for (density, fgSize, legacySize) in densities {
    let fg = renderAdaptiveForeground(size: fgSize)
    try savePNG(fg, to: androidRes.appendingPathComponent("drawable-\(density)/ic_launcher_foreground.png"))

    let legacy = renderLegacyIcon(size: legacySize)
    try savePNG(legacy, to: androidRes.appendingPathComponent("mipmap-\(density)/ic_launcher.png"))
}

print("Exported Google Play 512x512 + 5-density Android icons from \(masterURL.lastPathComponent)")
