// SPDX-License-Identifier: GPL-3.0-or-later
// From the repository root: swift -O tool/render_app_icons.swift [preview-directory]
import AppKit
import ImageIO
import UniformTypeIdentifiers

let app = URL(fileURLWithPath: "apps/goldpins", isDirectory: true)
let branding = app.appendingPathComponent("branding", isDirectory: true)
let iconBundle = branding.appendingPathComponent("AppIcon.icon", isDirectory: true)
let assets = iconBundle.appendingPathComponent("Assets", isDirectory: true)
let android = app.appendingPathComponent("android/app/src/main/res", isDirectory: true)
let previews = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }

try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
if let previews {
    try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let alphaInfo = CGImageAlphaInfo.premultipliedLast

// MARK: - Graphics Helpers

func smoothBitmap(_ width: Int, _ height: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: width * 4, space: sRGB, bitmapInfo: alphaInfo.rawValue)!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255,
            alpha: alpha)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    let colors = stops.map { $0.1 } as CFArray
    let locations = stops.map { $0.0 }
    return CGGradient(colorsSpace: sRGB, colors: colors, locations: locations)!
}

func png(_ image: CGImage) -> Data {
    let data = NSMutableData()
    let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, image, nil)
    precondition(CGImageDestinationFinalize(output), "PNG encoding failed")
    return data as Data
}

func save(_ image: CGImage, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png(image).write(to: url, options: .atomic)
}

func roundBox(_ rect: CGRect, radius: CGFloat) -> CGPath {
    let r = min(radius, min(rect.width, rect.height) / 2)
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

func withTopLeft(_ ctx: CGContext, height: CGFloat, _ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: height)
    ctx.scaleBy(x: 1, y: -1)
    body()
    ctx.restoreGState()
}

// MARK: - Option A: Tactile Industrial Titanium Cartridge + 4 Brushed-Gold Pins

enum LayerKind {
    case all
    case cartridgeBody
    case goldPins
}

enum IconAppearance {
    case light
    case dark
    case appleMono
    case androidMono
}

/// 45-degree chamfered precision cartridge outline inside `rect` (top-left coordinates).
func cartridgePath(in rect: CGRect) -> CGPath {
    let x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX, y1 = rect.maxY
    let w = rect.width
    let r = w * 0.048
    let chamfer = w * 0.235
    let cr = w * 0.032

    let p = CGMutablePath()
    // Top-left corner
    p.move(to: CGPoint(x: x0 + r, y: y0))
    // Top edge to top-right 45-degree chamfer
    p.addLine(to: CGPoint(x: x1 - chamfer - cr, y: y0))
    p.addQuadCurve(to: CGPoint(x: x1 - chamfer + cr * 0.7, y: y0 + cr * 0.7),
                   control: CGPoint(x: x1 - chamfer, y: y0))
    // 45-degree chamfer down to right edge
    p.addLine(to: CGPoint(x: x1 - cr * 0.7, y: y0 + chamfer - cr * 0.7))
    p.addQuadCurve(to: CGPoint(x: x1, y: y0 + chamfer + cr),
                   control: CGPoint(x: x1, y: y0 + chamfer))
    // Right edge to bottom-right corner
    p.addLine(to: CGPoint(x: x1, y: y1 - r))
    p.addQuadCurve(to: CGPoint(x: x1 - r, y: y1), control: CGPoint(x: x1, y: y1))
    // Bottom edge to bottom-left corner
    p.addLine(to: CGPoint(x: x0 + r, y: y1))
    p.addQuadCurve(to: CGPoint(x: x0, y: y1 - r), control: CGPoint(x: x0, y: y1))
    // Left edge back to top-left corner
    p.addLine(to: CGPoint(x: x0, y: y0 + r))
    p.addQuadCurve(to: CGPoint(x: x0 + r, y: y0), control: CGPoint(x: x0, y: y0))
    p.closeSubpath()
    return p
}

/// Recessed pin bay rect at bottom center of cartridge.
func pinBayRect(in cardRect: CGRect) -> CGRect {
    let sideMargin = cardRect.width * 0.115
    let bayH = cardRect.height * 0.295
    return CGRect(x: cardRect.minX + sideMargin,
                  y: cardRect.maxY - bayH,
                  width: cardRect.width - sideMargin * 2,
                  height: bayH)
}

/// Four evenly spaced brushed-gold contact pin rects inside the pin bay.
func goldPinRects(in cardRect: CGRect) -> [CGRect] {
    let bay = pinBayRect(in: cardRect)
    let padX = bay.width * 0.068
    let padTop = bay.height * 0.075
    let padBot = bay.height * 0.065
    let gap = bay.width * 0.062
    let innerW = bay.width - padX * 2
    let pinW = (innerW - gap * 3) / 4.0
    let pinH = bay.height - padTop - padBot
    return (0..<4).map { i in
        CGRect(x: bay.minX + padX + CGFloat(i) * (pinW + gap),
               y: bay.minY + padTop,
               width: pinW,
               height: pinH)
    }
}

/// Subtle top-bevel highlight path along the top and 45-degree chamfer edge.
func topEdgeHighlightPath(in rect: CGRect) -> CGPath {
    let x0 = rect.minX, y0 = rect.minY, x1 = rect.maxX
    let w = rect.width
    let r = w * 0.048
    let chamfer = w * 0.235
    let inset = max(1.0, w * 0.012)

    let p = CGMutablePath()
    p.move(to: CGPoint(x: x0 + r * 0.7, y: y0 + inset))
    p.addLine(to: CGPoint(x: x1 - chamfer, y: y0 + inset))
    p.addLine(to: CGPoint(x: x1 - inset, y: y0 + chamfer))
    return p
}

// MARK: - Drawing Routines

func drawBackdropGradient(_ ctx: CGContext, size: CGFloat, dark: Bool) {
    let grad: CGGradient
    if dark {
        grad = gradient([
            (0.0, rgba(0x1E2025)),
            (1.0, rgba(0x0E1013)),
        ])
    } else {
        // Deep charcoal-graphite matte backdrop matching Option A
        grad = gradient([
            (0.0, rgba(0x2C3037)),
            (1.0, rgba(0x16181C)),
        ])
    }
    ctx.drawLinearGradient(grad,
                           start: CGPoint(x: size * 0.5, y: size),
                           end: CGPoint(x: size * 0.5, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func drawStudioMatteLight(_ ctx: CGContext, size: CGFloat, appearance: IconAppearance) {
    guard appearance != .appleMono && appearance != .androidMono else { return }
    let center = CGPoint(x: size * 0.48, y: size * 0.28)
    let color = appearance == .dark ? rgba(0xFFFFFF, 0.05) : rgba(0xFFFFFF, 0.075)
    let grad = gradient([
        (0.0, color),
        (1.0, rgba(0xFFFFFF, 0.0)),
    ])
    ctx.drawRadialGradient(grad,
                           startCenter: center, startRadius: 0,
                           endCenter: center, endRadius: size * 0.62,
                           options: [])
}

func drawGoldpinsSubject(_ ctx: CGContext, in targetBox: CGRect, layer: LayerKind, appearance: IconAppearance, includeDropShadow: Bool) {
    // Cartridge proportions: 0.85 aspect ratio centered in targetBox
    let cardH = targetBox.height
    let cardW = cardH * 0.855
    let cardRect = CGRect(x: targetBox.midX - cardW * 0.5,
                          y: targetBox.midY - cardH * 0.5,
                          width: cardW,
                          height: cardH)
    let card = cartridgePath(in: cardRect)
    let bay = pinBayRect(in: cardRect)
    let pins = goldPinRects(in: cardRect)

    if appearance == .androidMono {
        // Strictly RGB(255,255,255) with transparent bay cutout separating cartridge and 4 pins
        ctx.saveGState()
        if layer == .all || layer == .cartridgeBody {
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.addPath(card)
            ctx.setFillColor(rgba(0xFFFFFF, 0.96))
            ctx.fillPath()

            // Clear the pin bay recess
            ctx.setBlendMode(.clear)
            let bayPath = roundBox(CGRect(x: bay.minX, y: bay.minY, width: bay.width, height: bay.height + cardW * 0.04),
                                   radius: cardW * 0.032)
            ctx.addPath(bayPath)
            ctx.fillPath()
            ctx.endTransparencyLayer()
        }
        if layer == .all || layer == .goldPins {
            for pin in pins {
                ctx.addPath(roundBox(pin, radius: pin.width * 0.14))
                ctx.setFillColor(rgba(0xFFFFFF, 1.0))
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
        return
    }

    let isDark = (appearance == .dark)
    let isMono = (appearance == .appleMono)

    // LAYER 1: Machined dark titanium chamfered cartridge body + recessed pin bay
    if layer == .all || layer == .cartridgeBody {
        ctx.saveGState()
        if includeDropShadow {
            let shadowCol = isMono ? rgba(0x000000, 0.36) : rgba(0x000000, 0.58)
            ctx.setShadow(offset: CGSize(width: 0, height: cardH * 0.048), blur: cardH * 0.082, color: shadowCol)
            ctx.addPath(card)
            ctx.setFillColor(rgba(0x2B2E34))
            ctx.fillPath()
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(card)
        ctx.clip()

        // Main dark titanium gradient
        let bodyGrad = gradient([
            (0.0, isMono ? rgba(0x9A9A9A) : (isDark ? rgba(0x5B606B) : rgba(0x555A64))),
            (0.45, isMono ? rgba(0x747474) : (isDark ? rgba(0x41454E) : rgba(0x3E424A))),
            (1.0, isMono ? rgba(0x4C4C4C) : (isDark ? rgba(0x2A2D34) : rgba(0x272A30))),
        ])
        ctx.drawLinearGradient(bodyGrad,
                               start: CGPoint(x: cardRect.midX, y: cardRect.minY),
                               end: CGPoint(x: cardRect.midX, y: cardRect.maxY),
                               options: [])

        // Subtle satin metallic sheen from top-left
        let sheenGrad = gradient([
            (0.0, rgba(0xFFFFFF, isMono ? 0.18 : 0.12)),
            (0.6, rgba(0xFFFFFF, 0.0)),
        ])
        ctx.drawRadialGradient(sheenGrad,
                               startCenter: CGPoint(x: cardRect.minX + cardW * 0.22, y: cardRect.minY + cardH * 0.12),
                               startRadius: 0,
                               endCenter: CGPoint(x: cardRect.minX + cardW * 0.30, y: cardRect.minY + cardH * 0.25),
                               endRadius: cardH * 0.70,
                               options: [])

        // Inner machined recess surface (clean subtle industrial step on upper card face)
        let insetMargin = cardW * 0.045
        let faceRect = CGRect(x: cardRect.minX + insetMargin,
                              y: cardRect.minY + insetMargin,
                              width: cardRect.width - insetMargin * 2,
                              height: cardRect.height - bay.height - insetMargin * 1.4)
        let facePath = cartridgePath(in: CGRect(x: faceRect.minX, y: faceRect.minY,
                                                width: faceRect.width, height: cardRect.height - insetMargin * 2))
        ctx.saveGState()
        ctx.clip(to: faceRect)
        ctx.addPath(facePath)
        ctx.setFillColor(rgba(0x000000, isMono ? 0.06 : 0.08))
        ctx.fillPath()
        ctx.restoreGState()

        // Crisp machined specular rim along top & 45-degree chamfer
        ctx.saveGState()
        ctx.addPath(topEdgeHighlightPath(in: cardRect))
        ctx.setStrokeColor(rgba(0xFFFFFF, isMono ? 0.55 : 0.36))
        ctx.setLineWidth(max(1.2, cardW * 0.015))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        // Subtle outer chamfer border for tactile titanium edge
        ctx.addPath(card)
        ctx.setStrokeColor(rgba(0xFFFFFF, isMono ? 0.25 : 0.14))
        ctx.setLineWidth(max(1.0, cardW * 0.014))
        ctx.strokePath()

        // Bottom inner dark bevel
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -cardH * 0.025), blur: cardH * 0.035, color: rgba(0x000000, 0.55))
        ctx.addPath(card)
        ctx.setStrokeColor(rgba(0x000000, 0.45))
        ctx.setLineWidth(cardW * 0.022)
        ctx.strokePath()
        ctx.restoreGState()

        // Deep recessed pin bay at bottom
        let bayClipRect = CGRect(x: bay.minX, y: bay.minY, width: bay.width, height: bay.height + cardW * 0.05)
        let bayPath = roundBox(bayClipRect, radius: cardW * 0.036)

        // Subtle machined flange rim above pin bay
        ctx.saveGState()
        ctx.addPath(bayPath)
        ctx.setFillColor(isMono ? rgba(0x202020) : rgba(0x111317))
        ctx.fillPath()

        // Inner top shadow inside bay cavity
        ctx.addPath(bayPath)
        ctx.clip()
        let cavityGrad = gradient([
            (0.0, rgba(0x050608, 0.95)),
            (0.28, rgba(0x14171D, 0.85)),
            (1.0, rgba(0x1D2129, 0.90)),
        ])
        ctx.drawLinearGradient(cavityGrad,
                               start: CGPoint(x: bay.midX, y: bay.minY),
                               end: CGPoint(x: bay.midX, y: bay.maxY),
                               options: [])
        ctx.restoreGState()

        // Crisp bevel around left/top/right walls of the pin bay
        ctx.saveGState()
        ctx.addPath(bayPath)
        ctx.setStrokeColor(rgba(0xFFFFFF, isMono ? 0.22 : 0.12))
        ctx.setLineWidth(max(1.0, cardW * 0.010))
        ctx.strokePath()
        ctx.restoreGState()

        ctx.restoreGState() // end card clip
    }

    // LAYER 2: 4 Brushed-Gold Contact Pins
    if layer == .all || layer == .goldPins {
        for pin in pins {
            let pinRadius = pin.width * 0.12
            let pinPath = roundBox(pin, radius: pinRadius)

            // Subtle drop shadow inside cavity
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: pin.height * 0.04), blur: pin.width * 0.14, color: rgba(0x000000, 0.65))
            ctx.addPath(pinPath)
            ctx.setFillColor(isMono ? rgba(0xDCDCDC) : rgba(0xD8A838))
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(pinPath)
            ctx.clip()

            // Rich brushed metallic gold multi-stop vertical gradient
            let goldGrad: CGGradient
            if isMono {
                goldGrad = gradient([
                    (0.0, rgba(0xFFFFFF)),
                    (0.22, rgba(0xEDEDED)),
                    (0.65, rgba(0xC8C8C8)),
                    (1.0, rgba(0x9E9E9E)),
                ])
            } else {
                goldGrad = gradient([
                    (0.0, rgba(0xFFF0A6)),
                    (0.16, rgba(0xF3CB58)),
                    (0.54, rgba(0xD9A332)),
                    (0.84, rgba(0xB8821D)),
                    (1.0, rgba(0x946312)),
                ])
            }
            ctx.drawLinearGradient(goldGrad,
                                   start: CGPoint(x: pin.midX, y: pin.minY),
                                   end: CGPoint(x: pin.midX, y: pin.maxY),
                                   options: [])

            // Horizontal metallic cylinder sheen across each pin
            let metalAcross = gradient([
                (0.0, rgba(0x000000, 0.18)),
                (0.22, rgba(0xFFFFFF, isMono ? 0.22 : 0.24)),
                (0.50, rgba(0xFFFFFF, 0.04)),
                (0.80, rgba(0xFFFFFF, isMono ? 0.12 : 0.10)),
                (1.0, rgba(0x000000, 0.24)),
            ])
            ctx.drawLinearGradient(metalAcross,
                                   start: CGPoint(x: pin.minX, y: pin.midY),
                                   end: CGPoint(x: pin.maxX, y: pin.midY),
                                   options: [])

            // Fine vertical brushed texture lines (visible at high res, smoothly blends at small sizes)
            if pin.width >= 14 {
                ctx.setLineWidth(max(0.6, pin.width * 0.025))
                for step in stride(from: 0.16, through: 0.86, by: 0.14) {
                    let bx = pin.minX + pin.width * CGFloat(step)
                    ctx.setStrokeColor(rgba(0xFFFFFF, 0.07))
                    ctx.move(to: CGPoint(x: bx, y: pin.minY))
                    ctx.addLine(to: CGPoint(x: bx, y: pin.maxY))
                    ctx.strokePath()
                }
            }

            // Razor-sharp top specular catchlight on each pin
            ctx.setFillColor(rgba(0xFFFFFF, isMono ? 0.72 : 0.58))
            ctx.fill(CGRect(x: pin.minX, y: pin.minY, width: pin.width, height: max(1.0, pin.height * 0.055)))

            ctx.restoreGState()
        }
    }
}

func renderFlatIcon(size: Int, dark: Bool, subjectFraction: CGFloat) -> CGImage {
    let s = CGFloat(size)
    let ctx = smoothBitmap(size, size)
    drawBackdropGradient(ctx, size: s, dark: dark)
    withTopLeft(ctx, height: s) {
        drawStudioMatteLight(ctx, size: s, appearance: dark ? .dark : .light)
        let boxSize = s * subjectFraction
        let rect = CGRect(x: (s - boxSize) * 0.5, y: (s - boxSize) * 0.5, width: boxSize, height: boxSize)
        drawGoldpinsSubject(ctx, in: rect, layer: .all, appearance: dark ? .dark : .light, includeDropShadow: true)
    }
    return ctx.makeImage()!
}

// MARK: - 1. Apple Icon Composer Bundle (1024x1024 layered)

let appleSize = 1024
let appleBoxSize = CGFloat(appleSize) * 0.64
let appleSubjectRect = CGRect(x: (CGFloat(appleSize) - appleBoxSize) * 0.5,
                              y: (CGFloat(appleSize) - appleBoxSize) * 0.5,
                              width: appleBoxSize, height: appleBoxSize)

if let existing = try? FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil) {
    for item in existing { try? FileManager.default.removeItem(at: item) }
}

let appleVariants: [(String, IconAppearance)] = [
    ("", .light),
    ("-Dark", .dark),
    ("-Mono", .appleMono),
]

for (suffix, appearance) in appleVariants {
    // Layer 01: Subtle studio matte light
    let lightCtx = smoothBitmap(appleSize, appleSize)
    withTopLeft(lightCtx, height: CGFloat(appleSize)) {
        drawStudioMatteLight(lightCtx, size: CGFloat(appleSize), appearance: appearance)
    }
    try save(lightCtx.makeImage()!, assets.appendingPathComponent("StudioLight\(suffix).png"))

    // Layer 02: Dark titanium chamfered cartridge body
    let bodyCtx = smoothBitmap(appleSize, appleSize)
    withTopLeft(bodyCtx, height: CGFloat(appleSize)) {
        drawGoldpinsSubject(bodyCtx, in: appleSubjectRect, layer: .cartridgeBody, appearance: appearance, includeDropShadow: false)
    }
    try save(bodyCtx.makeImage()!, assets.appendingPathComponent("CartridgeBody\(suffix).png"))

    // Layer 03: 4 Brushed-Gold Contact Pins
    let pinsCtx = smoothBitmap(appleSize, appleSize)
    withTopLeft(pinsCtx, height: CGFloat(appleSize)) {
        drawGoldpinsSubject(pinsCtx, in: appleSubjectRect, layer: .goldPins, appearance: appearance, includeDropShadow: false)
    }
    try save(pinsCtx.makeImage()!, assets.appendingPathComponent("GoldPins\(suffix).png"))
}

let iconJSON = """
{
  "fill-specializations": [
    {
      "value": {
        "linear-gradient": [
          "extended-srgb:0.17255,0.18824,0.21569,1.00000",
          "extended-srgb:0.08627,0.09412,0.10980,1.00000"
        ]
      }
    },
    {
      "appearance": "dark",
      "value": {
        "linear-gradient": [
          "extended-srgb:0.11765,0.12549,0.14510,1.00000",
          "extended-srgb:0.05490,0.06275,0.07451,1.00000"
        ]
      }
    }
  ],
  "groups": [
    {
      "name": "03 · Brushed Gold Pins",
      "layers": [
        {
          "name": "Four brushed gold contact pins",
          "glass": true,
          "image-name-specializations": [
            { "value": "GoldPins.png" },
            { "appearance": "dark", "value": "GoldPins-Dark.png" },
            { "appearance": "tinted", "value": "GoldPins-Mono.png" }
          ]
        }
      ],
      "shadow": { "kind": "neutral", "opacity": 0.16 },
      "specular": true
    },
    {
      "name": "02 · Titanium Cartridge",
      "layers": [
        {
          "name": "Chamfered dark titanium memory cartridge",
          "glass": true,
          "image-name-specializations": [
            { "value": "CartridgeBody.png" },
            { "appearance": "dark", "value": "CartridgeBody-Dark.png" },
            { "appearance": "tinted", "value": "CartridgeBody-Mono.png" }
          ]
        }
      ],
      "shadow": { "kind": "neutral", "opacity": 0.42 },
      "specular": true
    },
    {
      "name": "01 · Studio Matte Light",
      "layers": [
        {
          "name": "Subtle studio radial sheen",
          "glass": false,
          "hidden-specializations": [
            { "appearance": "tinted", "value": true }
          ],
          "image-name-specializations": [
            { "value": "StudioLight.png" },
            { "appearance": "dark", "value": "StudioLight-Dark.png" },
            { "appearance": "tinted", "value": "StudioLight-Mono.png" }
          ]
        }
      ],
      "specular": false
    }
  ],
  "supported-platforms": {
    "squares": "shared"
  }
}
"""
try iconJSON.write(to: iconBundle.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

// MARK: - 2. Android Adaptive & Legacy Icons + Google Play 512px

let bgXML = """
<?xml version="1.0" encoding="utf-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0 0H108V108H0Z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="54"
                android:startY="0"
                android:endX="54"
                android:endY="108"
                android:startColor="#2C3037"
                android:endColor="#16181C" />
        </aapt:attr>
    </path>
</vector>
"""
try bgXML.write(to: android.appendingPathComponent("drawable/ic_launcher_background.xml"), atomically: true, encoding: .utf8)

try? FileManager.default.removeItem(at: android.appendingPathComponent("drawable/ic_launcher_monochrome.xml"))

func renderAndroidForeground(size: Int, themed: Bool) -> CGImage {
    let ctx = smoothBitmap(size, size)
    let s = CGFloat(size)
    // Visible Android launcher viewport is 72/108dp; inset 0.295 yields ~44.3dp (~61.5% of 72dp),
    // matching the breathing room of the Apple icon.
    let inset = s * (themed ? 0.300 : 0.295)
    withTopLeft(ctx, height: s) {
        drawGoldpinsSubject(ctx, in: CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2),
                            layer: .all, appearance: themed ? .androidMono : .light, includeDropShadow: !themed)
    }
    return ctx.makeImage()!
}

func renderAndroidLegacy(foregroundLayer: CGImage, size: Int) -> CGImage {
    let ctx = smoothBitmap(size, size)
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    ctx.addPath(roundBox(bounds, radius: CGFloat(size) * 0.22))
    ctx.clip()

    let visible = CGFloat(size)
    let adaptive = visible * 1.5
    ctx.translateBy(x: -visible / 4, y: -visible / 4)

    ctx.saveGState()
    drawBackdropGradient(ctx, size: adaptive, dark: false)
    ctx.restoreGState()

    ctx.draw(foregroundLayer, in: CGRect(x: 0, y: 0, width: adaptive, height: adaptive))
    return ctx.makeImage()!
}

let densities = [("mdpi", 108, 48), ("hdpi", 162, 72), ("xhdpi", 216, 96),
                 ("xxhdpi", 324, 144), ("xxxhdpi", 432, 192)]

for (density, layerSize, legacySize) in densities {
    let drawables = android.appendingPathComponent("drawable-\(density)", isDirectory: true)
    let fg = renderAndroidForeground(size: layerSize, themed: false)
    let mono = renderAndroidForeground(size: layerSize, themed: true)
    try save(fg, drawables.appendingPathComponent("ic_launcher_foreground.png"))
    try save(mono, drawables.appendingPathComponent("ic_launcher_monochrome.png"))

    let legacyFg = renderAndroidForeground(size: legacySize * 3, themed: false)
    let legacy = renderAndroidLegacy(foregroundLayer: legacyFg, size: legacySize)
    try save(legacy, android.appendingPathComponent("mipmap-\(density)/ic_launcher.png"))
}

// Google Play 512x512 store icon
try save(renderFlatIcon(size: 512, dark: false, subjectFraction: 0.65),
         branding.appendingPathComponent("GooglePlay.png"))

// MARK: - 3. Windows ICO (11 frames: 16..256)

func maskedWindowsIcon(_ image: CGImage, size: Int, inset: CGFloat, radius: CGFloat) -> CGImage {
    let ctx = smoothBitmap(size, size)
    let area = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: inset, dy: inset)
    let path = roundBox(area, radius: radius)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.draw(image, in: area)
    ctx.restoreGState()

    ctx.addPath(roundBox(area.insetBy(dx: max(0.5, CGFloat(size) * 0.008), dy: max(0.5, CGFloat(size) * 0.008)),
                         radius: max(1, radius - CGFloat(size) * 0.008)))
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.14))
    ctx.setLineWidth(max(1.0, CGFloat(size) * 0.015))
    ctx.strokePath()
    return ctx.makeImage()!
}

func scaledSmooth(_ image: CGImage, to size: Int) -> CGImage {
    let ctx = smoothBitmap(size, size)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return ctx.makeImage()!
}

func append16(_ value: Int, to data: inout Data) {
    data.append(UInt8(truncatingIfNeeded: value))
    data.append(UInt8(truncatingIfNeeded: value >> 8))
}
func append32(_ value: Int, to data: inout Data) {
    append16(value, to: &data)
    append16(value >> 16, to: &data)
}

func dib(_ image: CGImage) -> Data {
    let size = image.width
    let ctx = smoothBitmap(size, size)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let maskStride = ((size + 31) / 32) * 4
    var mask = [UInt8](repeating: 0, count: size * maskStride)
    var data = Data()
    for value in [40, size, 2 * size] { append32(value, to: &data) }
    append16(1, to: &data)
    append16(32, to: &data)
    for value in [0, size * size * 4, 0, 0, 0, 0] { append32(value, to: &data) }
    for row in 0..<size {
        for x in 0..<size {
            let offset = ((size - 1 - row) * size + x) * 4
            let alpha = Int(pixels[offset + 3])
            if alpha == 0 {
                mask[row * maskStride + x / 8] |= 1 << (7 - x % 8)
                data.append(contentsOf: [0, 0, 0, 0])
            } else {
                for channel in [2, 1, 0] {
                    data.append(UInt8(min(255, (Int(pixels[offset + channel]) * 255 + alpha / 2) / alpha)))
                }
                data.append(UInt8(alpha))
            }
        }
    }
    data.append(contentsOf: mask)
    return data
}

let windowsSizes = [16, 20, 24, 32, 40, 48, 64, 72, 96, 128, 256]
let windowsLargeFlat = renderFlatIcon(size: 1024, dark: false, subjectFraction: 0.66)
let windowsSmallFlat = renderFlatIcon(size: 512, dark: false, subjectFraction: 0.74)
let windowsLargeMaster = maskedWindowsIcon(windowsLargeFlat, size: 1024, inset: 24, radius: 184)
let windowsSmallMaster = maskedWindowsIcon(windowsSmallFlat, size: 512, inset: 12, radius: 96)

let frames = windowsSizes.map { size -> Data in
    let src = size <= 32 ? windowsSmallMaster : windowsLargeMaster
    let image = scaledSmooth(src, to: size)
    return size == 256 ? png(image) : dib(image)
}
var ico = Data()
for value in [0, 1, frames.count] { append16(value, to: &ico) }
var offset = 6 + 16 * frames.count
for (size, frame) in zip(windowsSizes, frames) {
    let dimension = UInt8(truncatingIfNeeded: size)
    ico.append(contentsOf: [dimension, dimension, 0, 0])
    append16(1, to: &ico)
    append16(32, to: &ico)
    append32(frame.count, to: &ico)
    append32(offset, to: &ico)
    offset += frame.count
}
for frame in frames { ico.append(frame) }
try ico.write(to: app.appendingPathComponent("windows/runner/resources/app_icon.ico"), options: .atomic)

if let previews {
    try save(renderFlatIcon(size: 512, dark: false, subjectFraction: 0.65), previews.appendingPathComponent("apple-light.png"))
    try save(renderFlatIcon(size: 512, dark: true, subjectFraction: 0.65), previews.appendingPathComponent("apple-dark.png"))
    try save(scaledSmooth(windowsLargeMaster, to: 256), previews.appendingPathComponent("windows-256.png"))
    try save(scaledSmooth(windowsSmallMaster, to: 32), previews.appendingPathComponent("windows-32.png"))
}

print("Rendered all Goldpins Option A tactile industrial platform icons cleanly.")
