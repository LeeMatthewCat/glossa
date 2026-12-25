#!/usr/bin/env swift
// 單一來源圖標同步腳本（免第三方工具）：
// 1. 讀取 Resources/AppIconSource/ 內的分層向量 SVG
// 2. 產出 macOS 26+ 用的 Liquid Glass 分層套件 Resources/AppIcon.icon（供 Xcode 26.2 actool 編譯為 Assets.car）
// 3. 產出 macOS 15 及以前用的平面柔和陰影圖標 Resources/AppIcon.icns（10 種標準解析度）

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let fileManager = FileManager.default
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let sourceDir = rootDir.appendingPathComponent("Resources/AppIconSource", isDirectory: true)
let iconBundleDir = rootDir.appendingPathComponent("Resources/AppIcon.icon", isDirectory: true)
let iconAssetsDir = iconBundleDir.appendingPathComponent("Assets", isDirectory: true)
let icnsOutputURL = rootDir.appendingPathComponent("Resources/AppIcon.icns")

let requiredLayers = [
    "book-cover.svg",
    "book-pages-light.svg",
    "book-pages-dark.svg",
    "marks-lines.svg",
    "marks-highlights-color.svg",
    "marks-highlights-mono.svg",
    "marks-aa-light.svg",
    "marks-aa-bright.svg"
]

func fail(_ message: String) -> Never {
    fputs("Error: \(message)\n", stderr)
    exit(1)
}

for filename in requiredLayers {
    let url = sourceDir.appendingPathComponent(filename)
    guard fileManager.fileExists(atPath: url.path) else {
        fail("Missing source layer: \(url.path)")
    }
}

// MARK: - Track A: Generate macOS 26+ Icon Composer (.icon) bundle

do {
    if fileManager.fileExists(atPath: iconBundleDir.path) {
        try fileManager.removeItem(at: iconBundleDir)
    }
    try fileManager.createDirectory(at: iconAssetsDir, withIntermediateDirectories: true)

    for filename in requiredLayers {
        try fileManager.copyItem(
            at: sourceDir.appendingPathComponent(filename),
            to: iconAssetsDir.appendingPathComponent(filename)
        )
    }

    // Xcode 26.2 Icon Composer schema:
    // - 3 groups (within Apple's 4-group limit), ordered front-to-back.
    // - Uses only verified Xcode 26.2 Icon Composer keys.
    // - Default: warm parchment base + saddle-leather book + espresso Aa + red/yellow/green highlights.
    // - Dark: warm deep charcoal base + softened dark pages + bright Aa + vivid highlights.
    // - Clear / Tinted (Mono): system glass base + luminous white Aa + 3-step brightness highlight bars.
    let iconDocument: [String: Any] = [
        "fill-specializations": [
            [
                "value": [
                    "automatic-gradient": "srgb:0.94902,0.92549,0.87843,1.00000"
                ]
            ],
            [
                "appearance": "dark",
                "value": [
                    "automatic-gradient": "srgb:0.13725,0.12157,0.10980,1.00000"
                ]
            ]
        ],
        "groups": [
            [
                "name": "LearningMarks",
                "lighting": "individual",
                "specular": true,
                "shadow": [
                    "kind": "neutral",
                    "opacity": 0.30
                ],
                "translucency": [
                    "enabled": true,
                    "value": 0.25
                ],
                "layers": [
                    [
                        "name": "aa-light",
                        "image-name": "marks-aa-light.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": false],
                            ["appearance": "dark", "value": true],
                            ["appearance": "tinted", "value": true]
                        ]
                    ],
                    [
                        "name": "aa-bright",
                        "image-name": "marks-aa-bright.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": true],
                            ["appearance": "dark", "value": false],
                            ["appearance": "tinted", "value": false]
                        ]
                    ],
                    [
                        "name": "highlights-color",
                        "image-name": "marks-highlights-color.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": false],
                            ["appearance": "tinted", "value": true]
                        ]
                    ],
                    [
                        "name": "highlights-mono",
                        "image-name": "marks-highlights-mono.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": true],
                            ["appearance": "tinted", "value": false]
                        ]
                    ],
                    [
                        "name": "reading-lines",
                        "image-name": "marks-lines.svg",
                        "glass": false
                    ]
                ]
            ],
            [
                "name": "BookPages",
                "specular": true,
                "shadow": [
                    "kind": "neutral",
                    "opacity": 0.35
                ],
                "translucency": [
                    "enabled": true,
                    "value": 0.20
                ],
                "layers": [
                    [
                        "name": "pages-light",
                        "image-name": "book-pages-light.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": false],
                            ["appearance": "dark", "value": true],
                            ["appearance": "tinted", "value": true]
                        ]
                    ],
                    [
                        "name": "pages-dark",
                        "image-name": "book-pages-dark.svg",
                        "glass": true,
                        "hidden-specializations": [
                            ["value": true],
                            ["appearance": "dark", "value": false],
                            ["appearance": "tinted", "value": false]
                        ]
                    ]
                ]
            ],
            [
                "name": "BookCover",
                "specular": true,
                "shadow": [
                    "kind": "neutral",
                    "opacity": 0.45
                ],
                "translucency": [
                    "enabled": true,
                    "value": 0.15
                ],
                "layers": [
                    [
                        "name": "cover",
                        "image-name": "book-cover.svg",
                        "glass": true
                    ]
                ]
            ]
        ],
        "supported-platforms": [
            "squares": "shared"
        ]
    ]

    let jsonData = try JSONSerialization.data(
        withJSONObject: iconDocument,
        options: [.prettyPrinted, .sortedKeys]
    )
    try jsonData.write(to: iconBundleDir.appendingPathComponent("icon.json"), options: .atomic)
    print("Generated macOS 26+ layered bundle: \(iconBundleDir.path)")
} catch {
    fail("Failed generating AppIcon.icon: \(error)")
}

// MARK: - Track B: Render flat macOS 15 squircle AppIcon.icns from the same SVG layers

func loadSVGImage(_ filename: String) -> NSImage {
    let url = sourceDir.appendingPathComponent(filename)
    guard let image = NSImage(contentsOf: url) else {
        fail("Failed to load SVG via AppKit: \(url.path)")
    }
    return image
}

func renderMacOS15Master1024() -> CGImage {
    let size = 1024
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let cg = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fail("Failed to allocate 1024x1024 CGContext")
    }

    let nsCtx = NSGraphicsContext(cgContext: cg, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    cg.interpolationQuality = .high
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS 11-15 HIG squircle geometry (824x824 centered inside 1024x1024, continuous corners)
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // 1. Soft macOS 15 elevation shadow beneath the squircle tile
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 32,
        color: CGColor(srgbRed: 0.14, green: 0.11, blue: 0.08, alpha: 0.24)
    )
    cg.addPath(squircle)
    cg.setFillColor(CGColor(srgbRed: 0.94902, green: 0.92549, blue: 0.87843, alpha: 1.0))
    cg.fillPath()
    cg.restoreGState()

    // 2. Warm parchment (#F2ECE0) flat fill clipped to squircle
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()
    let bgColors = [
        CGColor(srgbRed: 0.94902, green: 0.92549, blue: 0.87843, alpha: 1.0), // #F2ECE0 top
        CGColor(srgbRed: 0.92941, green: 0.90196, blue: 0.84706, alpha: 1.0)  // #EDE6D8 subtle bottom depth
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: 512, y: 924),
            end: CGPoint(x: 512, y: 100),
            options: []
        )
    }

    // Subtle hairline border (classic flat macOS 15 craft)
    cg.addPath(squircle)
    cg.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.36, blue: 0.28, alpha: 0.14))
    cg.setLineWidth(3)
    cg.strokePath()

    // 3. Composite the exact same single-source SVG layers inside the squircle
    let artSize: CGFloat = 1024.0 * 0.90
    let artOrigin: CGFloat = (1024.0 - artSize) / 2.0
    let artRect = NSRect(x: artOrigin, y: artOrigin, width: artSize, height: artSize)

    // Book cover with soft natural contact shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 24,
        color: CGColor(srgbRed: 0.18, green: 0.11, blue: 0.06, alpha: 0.28)
    )
    loadSVGImage("book-cover.svg").draw(in: artRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    cg.restoreGState()

    // Light pages, red/yellow/green highlighters, reading lines, and espresso Aa
    loadSVGImage("book-pages-light.svg").draw(in: artRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    loadSVGImage("marks-lines.svg").draw(in: artRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    loadSVGImage("marks-highlights-color.svg").draw(in: artRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    loadSVGImage("marks-aa-light.svg").draw(in: artRect, from: .zero, operation: .sourceOver, fraction: 1.0)

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    guard let image = cg.makeImage() else {
        fail("Failed to create 1024x1024 CGImage")
    }
    return image
}

func encodeResizedPNG(from master: CGImage, pixels: Int) -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fail("Failed to allocate \(pixels)x\(pixels) CGContext")
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))

    let mutableData = NSMutableData()
    guard let cgImage = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
        fail("Failed to create PNG destination for \(pixels)px")
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    guard CGImageDestinationFinalize(dest) else {
        fail("Failed to finalize PNG for \(pixels)px")
    }
    return mutableData as Data
}

func encodeLegacyIcon32AndMask(from master: CGImage, pixels: Int) -> (rgb: Data, mask: Data) {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: pixels * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let rawPtr = ctx.data else {
        fail("Failed to allocate \(pixels)x\(pixels) legacy ICNS CGContext")
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))

    let bytes = rawPtr.bindMemory(to: UInt8.self, capacity: pixels * pixels * 4)
    var xrgb = Data(capacity: pixels * pixels * 4)
    var mask = Data(capacity: pixels * pixels)
    for idx in 0..<(pixels * pixels) {
        let base = idx * 4
        let a = Int(bytes[base + 3])
        let r = a > 0 ? min(255, (Int(bytes[base]) * 255 + a / 2) / a) : 0
        let g = a > 0 ? min(255, (Int(bytes[base + 1]) * 255 + a / 2) / a) : 0
        let b = a > 0 ? min(255, (Int(bytes[base + 2]) * 255 + a / 2) / a) : 0
        xrgb.append(0)
        xrgb.append(UInt8(r))
        xrgb.append(UInt8(g))
        xrgb.append(UInt8(b))
        mask.append(UInt8(a))
    }
    return (xrgb, mask)
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var big = value.bigEndian
    withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
}

func appendICNSChunk(_ fourCC: String, payload: Data, to body: inout Data) {
    body.append(contentsOf: fourCC.utf8)
    appendUInt32BE(UInt32(8 + payload.count), to: &body)
    body.append(payload)
}

do {
    let masterImage = renderMacOS15Master1024()

    var body = Data()
    // Use legacy 32-bit RGB + 8-bit alpha mask for 16px/32px instead of icp4/icp5 PNGs,
    // which macOS 26 IconServices corrupts when decoding DMG volume proxy icons.
    let icon16 = encodeLegacyIcon32AndMask(from: masterImage, pixels: 16)
    appendICNSChunk("is32", payload: icon16.rgb, to: &body)
    appendICNSChunk("s8mk", payload: icon16.mask, to: &body)

    let icon32 = encodeLegacyIcon32AndMask(from: masterImage, pixels: 32)
    appendICNSChunk("il32", payload: icon32.rgb, to: &body)
    appendICNSChunk("l8mk", payload: icon32.mask, to: &body)

    let icnsPNGEntries: [(String, Int)] = [
        ("ic11", 32),   // icon_16x16@2x.png
        ("ic12", 64),   // icon_32x32@2x.png
        ("ic07", 128),  // icon_128x128.png
        ("ic13", 256),  // icon_128x128@2x.png
        ("ic08", 256),  // icon_256x256.png
        ("ic14", 512),  // icon_256x256@2x.png
        ("ic09", 512),  // icon_512x512.png
        ("ic10", 1024)  // icon_512x512@2x.png
    ]

    for (fourCC, px) in icnsPNGEntries {
        appendICNSChunk(fourCC, payload: encodeResizedPNG(from: masterImage, pixels: px), to: &body)
    }

    var icnsData = Data()
    icnsData.append(contentsOf: "icns".utf8)
    appendUInt32BE(UInt32(8 + body.count), to: &icnsData)
    icnsData.append(body)

    try icnsData.write(to: icnsOutputURL, options: .atomic)
    print("Generated macOS 15 flat icon: \(icnsOutputURL.path) (\(icnsData.count) bytes)")
} catch {
    fail("Failed generating AppIcon.icns: \(error)")
}
