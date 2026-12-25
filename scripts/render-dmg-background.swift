#!/usr/bin/env swift
// @elyx .scratch/phase7-3-dmg-installer/dmg-installer-option-a.elyx#optionAPaper

import AppKit
import CoreGraphics
import CoreText
import Foundation

// MARK: - CLI Arguments

struct Config {
    var png1xPath: String?
    var png2xPath: String?
    var tiffPath: String?
    var canvasWidth: CGFloat = 580
    var canvasHeight: CGFloat = 354
}

func printUsage() {
    let usage = """
    Usage: render-dmg-background.swift [--png-1x <path>] [--png-2x <path>] [--tiff <path>] [--height <pt>]

    Renders the Glossa DMG Finder background (warm paper focus-sentence card + coreference dashed arc).
    Canvas default size: 580 x 354 pt (1x: 580x354 px @ 72 DPI, 2x: 1160x708 px @ 144 DPI).
    At least one output flag (--png-1x, --png-2x, --tiff) must be specified.
    """
    FileHandle.standardError.write(Data((usage + "\n").utf8))
}

func parseArgs() -> Config {
    var config = Config()
    let args = Array(CommandLine.arguments.dropFirst())
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--png-1x":
            i += 1
            guard i < args.count else {
                FileHandle.standardError.write(Data("Error: --png-1x requires a path\n".utf8))
                exit(1)
            }
            config.png1xPath = args[i]
        case "--png-2x":
            i += 1
            guard i < args.count else {
                FileHandle.standardError.write(Data("Error: --png-2x requires a path\n".utf8))
                exit(1)
            }
            config.png2xPath = args[i]
        case "--tiff":
            i += 1
            guard i < args.count else {
                FileHandle.standardError.write(Data("Error: --tiff requires a path\n".utf8))
                exit(1)
            }
            config.tiffPath = args[i]
        case "--height":
            i += 1
            guard i < args.count, let value = Double(args[i]), value >= 340 else {
                FileHandle.standardError.write(Data("Error: --height requires a numeric value >= 340\n".utf8))
                exit(1)
            }
            config.canvasHeight = CGFloat(value)
        case "-h", "--help":
            printUsage()
            exit(0)
        default:
            FileHandle.standardError.write(Data("Error: unknown argument '\(arg)'\n".utf8))
            printUsage()
            exit(1)
        }
        i += 1
    }

    if config.png1xPath == nil && config.png2xPath == nil && config.tiffPath == nil {
        printUsage()
        exit(1)
    }
    return config
}

// MARK: - Color Helpers (sRGB)

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

enum Palette {
    static let paperBg       = srgb(250, 247, 240)       // #FAF7F0
    static let cardFill      = srgb(255, 255, 255)       // #FFFFFF
    static let borderHair    = srgb(229, 222, 208)       // #E5DED0
    static let cardShadow    = srgb(0, 0, 0, 0.06)       // rgba(0,0,0,0.06)
    static let inkPrimary    = srgb(35, 30, 26)          // #231E1A
    static let inkSecondary  = srgb(91, 83, 75)          // #5B534B
    static let accent        = srgb(140, 74, 39)         // #8C4A27

    static let hiYellow      = srgb(250, 236, 205)       // Glossa pill
    static let hiPink        = srgb(251, 228, 230)       // Applications pill
    static let hiMint        = srgb(231, 243, 236)       // reading pill
    static let dashPink      = srgb(218, 39, 119)        // #DA2777

    static let btnTransFill  = srgb(243, 232, 223)       // 翻譯 button bg
    static let btnSpeakFill  = srgb(242, 242, 240)       // 朗讀 button bg

    static let corefTeal     = srgb(23, 92, 102)         // #175C66
    static let corefHalo     = srgb(137, 190, 197, 0.78) // #89BEC5 @ 0.78
}

// MARK: - Vector Icon Drawing (Exact SVG Paths)

/// Draws `.scratch/phase7-3-dmg-installer/assets/icon-translate.svg` inside `rect` (11x11 pt from 12x12 viewBox).
func drawTranslateIcon(in ctx: CGContext, rect: CGRect, color: NSColor) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    let sx = rect.width / 12.0
    let sy = rect.height / 12.0
    ctx.scaleBy(x: sx, y: sy)

    ctx.setStrokeColor(color.cgColor)

    // <rect x="2" y="1.5" width="8" height="9" rx="1.4" stroke-width="1.1"/>
    let outer = CGPath(roundedRect: CGRect(x: 2, y: 1.5, width: 8, height: 9), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
    ctx.addPath(outer)
    ctx.setLineWidth(1.1)
    ctx.setLineCap(.butt)
    ctx.setLineJoin(.miter)
    ctx.strokePath()

    // <path d="M4.2 4.5H7.8M6 3.5V4.5M4.7 4.5C4.7 6 5.6 7.1 7.4 7.7M7.1 4.5C6.8 5.9 5.9 7 4.3 7.7" stroke-width="0.95" round/>
    let glyph = CGMutablePath()
    glyph.move(to: CGPoint(x: 4.2, y: 4.5))
    glyph.addLine(to: CGPoint(x: 7.8, y: 4.5))
    glyph.move(to: CGPoint(x: 6.0, y: 3.5))
    glyph.addLine(to: CGPoint(x: 6.0, y: 4.5))
    glyph.move(to: CGPoint(x: 4.7, y: 4.5))
    glyph.addCurve(to: CGPoint(x: 7.4, y: 7.7), control1: CGPoint(x: 4.7, y: 6.0), control2: CGPoint(x: 5.6, y: 7.1))
    glyph.move(to: CGPoint(x: 7.1, y: 4.5))
    glyph.addCurve(to: CGPoint(x: 4.3, y: 7.7), control1: CGPoint(x: 6.8, y: 5.9), control2: CGPoint(x: 5.9, y: 7.0))
    ctx.addPath(glyph)
    ctx.setLineWidth(0.95)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // <line x1="3.6" y1="9" x2="8.4" y2="9" stroke-width="0.9" round/>
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 3.6, y: 9.0))
    ctx.addLine(to: CGPoint(x: 8.4, y: 9.0))
    ctx.setLineWidth(0.9)
    ctx.setLineCap(.round)
    ctx.strokePath()

    ctx.restoreGState()
}

/// Draws `.scratch/phase7-3-dmg-installer/assets/icon-speaker.svg` inside `rect` (11x11 pt from 12x12 viewBox).
func drawSpeakerIcon(in ctx: CGContext, rect: CGRect, color: NSColor) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    let sx = rect.width / 12.0
    let sy = rect.height / 12.0
    ctx.scaleBy(x: sx, y: sy)

    ctx.setStrokeColor(color.cgColor)
    ctx.setLineWidth(1.05)

    // <path d="M2 4.6H3.8L6.3 2.5V9.5L3.8 7.4H2C1.7 7.4 1.5 7.2 1.5 6.9V5.1C1.5 4.8 1.7 4.6 2 4.6Z" stroke-linejoin="round"/>
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 2.0, y: 4.6))
    body.addLine(to: CGPoint(x: 3.8, y: 4.6))
    body.addLine(to: CGPoint(x: 6.3, y: 2.5))
    body.addLine(to: CGPoint(x: 6.3, y: 9.5))
    body.addLine(to: CGPoint(x: 3.8, y: 7.4))
    body.addLine(to: CGPoint(x: 2.0, y: 7.4))
    body.addCurve(to: CGPoint(x: 1.5, y: 6.9), control1: CGPoint(x: 1.7, y: 7.4), control2: CGPoint(x: 1.5, y: 7.2))
    body.addLine(to: CGPoint(x: 1.5, y: 5.1))
    body.addCurve(to: CGPoint(x: 2.0, y: 4.6), control1: CGPoint(x: 1.5, y: 4.8), control2: CGPoint(x: 1.7, y: 4.6))
    body.closeSubpath()
    ctx.addPath(body)
    ctx.setLineCap(.butt)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // Sound wave arcs
    let waves = CGMutablePath()
    waves.move(to: CGPoint(x: 8.1, y: 4.3))
    waves.addCurve(to: CGPoint(x: 8.1, y: 7.7), control1: CGPoint(x: 8.7, y: 4.9), control2: CGPoint(x: 8.7, y: 7.1))
    waves.move(to: CGPoint(x: 9.6, y: 3.1))
    waves.addCurve(to: CGPoint(x: 9.6, y: 8.9), control1: CGPoint(x: 10.7, y: 4.3), control2: CGPoint(x: 10.7, y: 7.7))
    ctx.addPath(waves)
    ctx.setLineCap(.round)
    ctx.strokePath()

    ctx.restoreGState()
}

/// Draws `.scratch/phase7-3-dmg-installer/assets/arrow-coref-refined.svg` at `origin` (156x48 pt).
func drawCorefArrow(in ctx: CGContext, origin: CGPoint) {
    ctx.saveGState()
    ctx.translateBy(x: origin.x, y: origin.y)

    // Left solid dot: cx=16.5, cy=30.44, r=2.8, fill #175C66
    let dotCenter = CGPoint(x: 16.5, y: 30.44)
    ctx.setFillColor(Palette.corefTeal.cgColor)
    ctx.fillEllipse(in: CGRect(x: dotCenter.x - 2.8, y: dotCenter.y - 2.8, width: 5.6, height: 5.6))

    // Left outer ring: cx=16.5, cy=30.44, r=4.9, stroke #89BEC5 @ 0.78, width 1.2
    ctx.setStrokeColor(Palette.corefHalo.cgColor)
    ctx.setLineWidth(1.2)
    ctx.strokeEllipse(in: CGRect(x: dotCenter.x - 4.9, y: dotCenter.y - 4.9, width: 9.8, height: 9.8))

    // Quadratic Bezier: M 25 29.5 Q 78 17.5 131 29.5, stroke #175C66, width 1.75, round cap, dash [6.2, 4.98]
    ctx.saveGState()
    ctx.setStrokeColor(Palette.corefTeal.cgColor)
    ctx.setLineWidth(1.75)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [6.2, 4.98])
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 25.0, y: 29.5))
    ctx.addQuadCurve(to: CGPoint(x: 131.0, y: 29.5), control: CGPoint(x: 78.0, y: 17.5))
    ctx.strokePath()
    ctx.restoreGState()

    // Chevron: M 137.16 25.56 L 142.92 31.96 L 135.00 35.32
    ctx.setStrokeColor(Palette.corefTeal.cgColor)
    ctx.setLineWidth(1.75)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 137.16, y: 25.56))
    ctx.addLine(to: CGPoint(x: 142.92, y: 31.96))
    ctx.addLine(to: CGPoint(x: 135.00, y: 35.32))
    ctx.strokePath()

    ctx.restoreGState()
}

/// Draws `.scratch/phase7-3-dmg-installer/assets/dashed-underline-pink.svg` centered horizontally inside `rect` (39x3 pt).
func drawPinkDashedUnderline(in ctx: CGContext, rect: CGRect) {
    ctx.saveGState()
    ctx.setStrokeColor(Palette.dashPink.cgColor)
    ctx.setLineWidth(1.5)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [3.0, 3.0])
    ctx.beginPath()
    let y = rect.midY
    ctx.move(to: CGPoint(x: rect.minX + 1.0, y: y))
    ctx.addLine(to: CGPoint(x: rect.maxX - 1.0, y: y))
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - Text Drawing Helpers

func measureAttrString(_ text: String, font: NSFont, color: NSColor) -> (NSAttributedString, CGSize) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
    ]
    let attr = NSAttributedString(string: text, attributes: attrs)
    let line = CTLineCreateWithAttributedString(attr)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
    let height = ascent + descent
    return (attr, CGSize(width: ceil(width * 2.0) / 2.0, height: height))
}

/// Draws `attr` in a flipped coordinate space (top-left origin) vertically centered inside `boxY ..< boxY + boxHeight`.
func drawTextCenteredVertically(_ attr: NSAttributedString, x: CGFloat, boxY: CGFloat, boxHeight: CGFloat, in ctx: CGContext) {
    let line = CTLineCreateWithAttributedString(attr)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
    let textHeight = ascent + descent
    let topY = boxY + (boxHeight - textHeight) / 2.0
    let baselineY = topY + ascent

    ctx.saveGState()
    // Flip text matrix so CoreText draws right-side up in a top-left-origin flipped CGContext.
    ctx.textMatrix = CGAffineTransform(scaleX: 1.0, y: -1.0)
    ctx.textPosition = CGPoint(x: x, y: baselineY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

// MARK: - Scene Rendering

func renderBackground(widthPt: CGFloat, heightPt: CGFloat, scale: CGFloat) -> NSBitmapImageRep {
    let pixelW = Int(round(widthPt * scale))
    let pixelH = Int(round(heightPt * scale))

    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: pixelW,
              height: pixelH,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        fatalError("Failed to create sRGB CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.setAllowsFontSmoothing(true)
    ctx.setShouldSmoothFonts(false)
    ctx.setAllowsFontSubpixelPositioning(true)
    ctx.setShouldSubpixelPositionFonts(true)
    ctx.interpolationQuality = .high

    // Scale to logical point space (widthPt x heightPt) and flip to top-left origin to match Elyx coordinates.
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: 0, y: heightPt)
    ctx.scaleBy(x: 1.0, y: -1.0)

    // 1. Canvas warm paper fill (#FAF7F0)
    ctx.setFillColor(Palette.paperBg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: widthPt, height: heightPt))

    // 2. Top focus sentence card (x=32, y=22, w=516, h=122, r=12)
    let cardRect = CGRect(x: 32, y: 22, width: 516, height: 122)
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 12, cornerHeight: 12, transform: nil)

    // Drop shadow (offset downward 2pt, blur 10pt, rgba(0,0,0,0.06)).
    // CGContext shadow offset/blur are in base device space (bottom-left origin, scaled by `scale`).
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -2.0 * scale),
        blur: 10.0 * scale,
        color: Palette.cardShadow.cgColor
    )
    ctx.setFillColor(Palette.cardFill.cgColor)
    ctx.addPath(cardPath)
    ctx.fillPath()
    ctx.restoreGState()

    // 1pt inside hairline border (#E5DED0)
    let borderRect = cardRect.insetBy(dx: 0.5, dy: 0.5)
    let borderPath = CGPath(roundedRect: borderRect, cornerWidth: 11.5, cornerHeight: 11.5, transform: nil)
    ctx.setStrokeColor(Palette.borderHair.cgColor)
    ctx.setLineWidth(1.0)
    ctx.addPath(borderPath)
    ctx.strokePath()

    // 3. Card interior content (padding: top 15, left 18, right 18, bottom 14)
    let contentLeft: CGFloat = cardRect.minX + 18.0   // 50
    let contentRight: CGFloat = cardRect.maxX - 18.0  // 530
    let contentWidth: CGFloat = contentRight - contentLeft // 480

    let georgiaFont = NSFont(name: "Georgia", size: 18.0) ?? NSFont.systemFont(ofSize: 18.0)
    let zhFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
    let btnBoldFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
    let btnRegFont = NSFont.systemFont(ofSize: 10.5, weight: .regular)

    let itemGap: CGFloat = 5.0
    let pillPadX: CGFloat = 5.0
    let pillHeight: CGFloat = 22.0

    // --- Line 1 (y = 37, row height = 24; pills y = 38, height = 22) ---
    let line1Y: CGFloat = 37.0
    let line1PillY: CGFloat = 38.0

    struct WordToken {
        let text: String
        let highlight: NSColor?
        let pinkUnderline: Bool
    }

    func drawWordRow(_ tokens: [WordToken], startX: CGFloat, pillY: CGFloat) {
        var cursorX = startX
        for token in tokens {
            let (attr, size) = measureAttrString(token.text, font: georgiaFont, color: Palette.inkPrimary)
            if let bg = token.highlight {
                let boxW = size.width + pillPadX * 2.0
                let pillRect = CGRect(x: cursorX, y: pillY, width: boxW, height: pillHeight)
                let path = CGPath(roundedRect: pillRect, cornerWidth: 4.0, cornerHeight: 4.0, transform: nil)
                ctx.setFillColor(bg.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
                drawTextCenteredVertically(attr, x: cursorX + pillPadX, boxY: pillY, boxHeight: pillHeight, in: ctx)
                cursorX += boxW + itemGap
            } else if token.pinkUnderline {
                let wrapW = max(39.0, size.width + 2.0)
                let textX = cursorX + (wrapW - size.width) / 2.0
                drawTextCenteredVertically(attr, x: textX, boxY: pillY, boxHeight: pillHeight, in: ctx)
                let dashRect = CGRect(x: cursorX + (wrapW - 39.0) / 2.0, y: pillY + 19.5, width: 39.0, height: 3.0)
                drawPinkDashedUnderline(in: ctx, rect: dashRect)
                cursorX += wrapW + itemGap
            } else {
                drawTextCenteredVertically(attr, x: cursorX, boxY: pillY, boxHeight: pillHeight, in: ctx)
                cursorX += size.width + itemGap
            }
        }
    }

    drawWordRow([
        WordToken(text: "Drag", highlight: nil, pinkUnderline: false),
        WordToken(text: "Glossa", highlight: Palette.hiYellow, pinkUnderline: false),
        WordToken(text: "into", highlight: nil, pinkUnderline: false),
        WordToken(text: "Applications", highlight: Palette.hiPink, pinkUnderline: false),
    ], startX: contentLeft, pillY: line1PillY)

    // --- Action buttons on Line 1 right (aligned to contentRight = 530, y = 37, h = 24) ---
    let btnHeight: CGFloat = 24.0
    let btnPadX: CGFloat = 8.0
    let btnGap: CGFloat = 4.0
    let btnIconSize: CGFloat = 11.0
    let btnBetweenGap: CGFloat = 5.0

    let (speakAttr, speakSize) = measureAttrString("朗讀", font: btnRegFont, color: Palette.inkSecondary)
    let speakW = max(52.0, ceil(btnPadX * 2 + btnIconSize + btnGap + speakSize.width))
    let speakRect = CGRect(x: contentRight - speakW, y: line1Y, width: speakW, height: btnHeight)

    let (transAttr, transSize) = measureAttrString("翻譯", font: btnBoldFont, color: Palette.accent)
    let transW = max(52.0, ceil(btnPadX * 2 + btnIconSize + btnGap + transSize.width))
    let transRect = CGRect(x: speakRect.minX - btnBetweenGap - transW, y: line1Y, width: transW, height: btnHeight)

    // Draw 翻譯 button
    ctx.setFillColor(Palette.btnTransFill.cgColor)
    ctx.addPath(CGPath(roundedRect: transRect, cornerWidth: 6.0, cornerHeight: 6.0, transform: nil))
    ctx.fillPath()
    let transContentW = btnIconSize + btnGap + transSize.width
    let transStartX = transRect.minX + (transRect.width - transContentW) / 2.0
    drawTranslateIcon(
        in: ctx,
        rect: CGRect(x: transStartX, y: transRect.minY + (btnHeight - btnIconSize) / 2.0, width: btnIconSize, height: btnIconSize),
        color: Palette.accent
    )
    drawTextCenteredVertically(transAttr, x: transStartX + btnIconSize + btnGap, boxY: transRect.minY, boxHeight: btnHeight, in: ctx)

    // Draw 朗讀 button
    ctx.setFillColor(Palette.btnSpeakFill.cgColor)
    ctx.addPath(CGPath(roundedRect: speakRect, cornerWidth: 6.0, cornerHeight: 6.0, transform: nil))
    ctx.fillPath()
    let speakContentW = btnIconSize + btnGap + speakSize.width
    let speakStartX = speakRect.minX + (speakRect.width - speakContentW) / 2.0
    drawSpeakerIcon(
        in: ctx,
        rect: CGRect(x: speakStartX, y: speakRect.minY + (btnHeight - btnIconSize) / 2.0, width: btnIconSize, height: btnIconSize),
        color: Palette.inkSecondary
    )
    drawTextCenteredVertically(speakAttr, x: speakStartX + btnIconSize + btnGap, boxY: speakRect.minY, boxHeight: btnHeight, in: ctx)

    // --- Line 2 (y = 65, pill height = 22) ---
    let line2PillY: CGFloat = 65.0
    drawWordRow([
        WordToken(text: "to", highlight: nil, pinkUnderline: false),
        WordToken(text: "start", highlight: nil, pinkUnderline: true),
        WordToken(text: "your", highlight: nil, pinkUnderline: false),
        WordToken(text: "reading", highlight: Palette.hiMint, pinkUnderline: false),
        WordToken(text: "journey.", highlight: nil, pinkUnderline: false),
    ], startX: contentLeft, pillY: line2PillY)

    // --- 1pt Divider (y = 100, w = 480, h = 1) ---
    ctx.setFillColor(Palette.borderHair.cgColor)
    ctx.fill(CGRect(x: contentLeft, y: 100.0, width: contentWidth, height: 1.0))

    // --- Chinese translation line (y = 112, h = 18) ---
    let (zhAttr, _) = measureAttrString(
        "將 Glossa 拖曳至右側「應用程式」資料夾，即可開始你的英文閱讀旅程。",
        font: zhFont,
        color: Palette.inkSecondary
    )
    drawTextCenteredVertically(zhAttr, x: contentLeft, boxY: 112.0, boxHeight: 18.0, in: ctx)

    // 4. Center coreference dashed arc (x = 212, y = 230, w = 156, h = 48)
    drawCorefArrow(in: ctx, origin: CGPoint(x: 212.0, y: 230.0))

    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to capture CGImage from CGContext")
    }
    let srgbRep = NSBitmapImageRep(cgImage: cgImage)
    srgbRep.size = NSSize(width: widthPt, height: heightPt)
    return srgbRep
}

// MARK: - Output Writing

func writePNG(_ rep: NSBitmapImageRep, to path: String) throws {
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "render-dmg-background", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try pngData.write(to: url)
}

func runTiffutil(png1x: String, png2x: String, outTiff: String) throws {
    let outURL = URL(fileURLWithPath: outTiff)
    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
    proc.arguments = ["-cathidpicheck", png1x, png2x, "-out", outTiff]
    let stderrPipe = Pipe()
    proc.standardError = stderrPipe
    try proc.run()
    proc.waitUntilExit()
    if proc.terminationStatus != 0 {
        let errText = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        throw NSError(
            domain: "render-dmg-background",
            code: Int(proc.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: "tiffutil failed (\(proc.terminationStatus)): \(errText)"]
        )
    }
}

// MARK: - Main

let config = parseArgs()

do {
    let need1x = (config.png1xPath != nil) || (config.tiffPath != nil)
    let need2x = (config.png2xPath != nil) || (config.tiffPath != nil)

    let rep1x = need1x ? renderBackground(widthPt: config.canvasWidth, heightPt: config.canvasHeight, scale: 1.0) : nil
    let rep2x = need2x ? renderBackground(widthPt: config.canvasWidth, heightPt: config.canvasHeight, scale: 2.0) : nil

    if let p1 = config.png1xPath, let r1 = rep1x {
        try writePNG(r1, to: p1)
    }
    if let p2 = config.png2xPath, let r2 = rep2x {
        try writePNG(r2, to: p2)
    }
    if let tiffOut = config.tiffPath, let r1 = rep1x, let r2 = rep2x {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("glossa-dmg-bg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        // IMPORTANT: tiffutil -cathidpicheck relies on the exact `@2x` filename suffix to record
        // 144 DPI (point size 580x354) on the Retina TIFF directory. Always write dedicated
        // `background.png` and `background@2x.png` temp files regardless of --png-1x/--png-2x paths.
        let tmp1x = tmpDir.appendingPathComponent("background.png").path
        let tmp2x = tmpDir.appendingPathComponent("background@2x.png").path
        try writePNG(r1, to: tmp1x)
        try writePNG(r2, to: tmp2x)
        try runTiffutil(png1x: tmp1x, png2x: tmp2x, outTiff: tiffOut)
    }
} catch {
    FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
