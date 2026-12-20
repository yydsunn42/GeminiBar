import AppKit
import CoreGraphics
import Foundation

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func makeBitmapContext(width: Int, height: Int) -> CGContext {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    return ctx
}

func writePNG(image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: url)
}

func fourPointStarPath(center: CGPoint, radius r: CGFloat, waistFactor: CGFloat = 0.22) -> CGPath {
    let p = CGMutablePath()
    let c = r * waistFactor
    p.move(to: CGPoint(x: center.x, y: center.y + r))
    p.addCurve(
        to: CGPoint(x: center.x + r, y: center.y),
        control1: CGPoint(x: center.x + c * 0.25, y: center.y + r * 0.36),
        control2: CGPoint(x: center.x + r * 0.36, y: center.y + c * 0.25)
    )
    p.addCurve(
        to: CGPoint(x: center.x, y: center.y - r),
        control1: CGPoint(x: center.x + r * 0.36, y: center.y - c * 0.25),
        control2: CGPoint(x: center.x + c * 0.25, y: center.y - r * 0.36)
    )
    p.addCurve(
        to: CGPoint(x: center.x - r, y: center.y),
        control1: CGPoint(x: center.x - c * 0.25, y: center.y - r * 0.36),
        control2: CGPoint(x: center.x - r * 0.36, y: center.y - c * 0.25)
    )
    p.addCurve(
        to: CGPoint(x: center.x, y: center.y + r),
        control1: CGPoint(x: center.x - r * 0.36, y: center.y + c * 0.25),
        control2: CGPoint(x: center.x - c * 0.25, y: center.y + r * 0.36)
    )
    p.closeSubpath()
    return p
}

func drawGeminiBarIcon(in ctx: CGContext, size: CGFloat) {
    let s = size / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: s, y: s)

    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = CGPath(roundedRect: squircleRect, cornerWidth: 185.4, cornerHeight: 185.4, transform: nil)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    // Outer ambient shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgba(0x0A0D22, 0.32))
    ctx.addPath(squirclePath)
    ctx.setFillColor(rgba(0x1E204E))
    ctx.fillPath()
    ctx.restoreGState()

    // Interior
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Twilight indigo-violet diagonal gradient (top-left -> bottom-right)
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0x192446), rgba(0x212554), rgba(0x2E1E54)] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 140, y: 900), end: CGPoint(x: 900, y: 120), options: [])

    // Soft sky-blue bloom upper-left
    let blueBloom = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0x60A5FA, 0.28), rgba(0x212554, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(blueBloom, startCenter: CGPoint(x: 270, y: 770), startRadius: 0, endCenter: CGPoint(x: 270, y: 770), endRadius: 540, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // Soft warm orchid bloom lower-right
    let orchidBloom = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xF472B6, 0.24), rgba(0x2E1E54, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(orchidBloom, startCenter: CGPoint(x: 780, y: 270), startRadius: 0, endCenter: CGPoint(x: 780, y: 270), endRadius: 500, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // Floating frosted glass panel card
    let cardRect = CGRect(x: 266, y: 246, width: 492, height: 532)
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 112, cornerHeight: 112, transform: nil)

    // Soft card elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: rgba(0x070B20, 0.38))
    ctx.addPath(cardPath)
    ctx.setFillColor(rgba(0x2B2F68, 0.65))
    ctx.fillPath()
    ctx.restoreGState()

    // Glass card fill gradient
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let cardGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xFFFFFF, 0.20), rgba(0xDDE8FF, 0.10), rgba(0xFFFFFF, 0.05)] as CFArray,
        locations: [0.0, 0.50, 1.0]
    )!
    ctx.drawLinearGradient(cardGrad, start: CGPoint(x: 512, y: 778), end: CGPoint(x: 512, y: 246), options: [])

    // Subtle glass top sheen
    let sheenGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xFFFFFF, 0.16), rgba(0xFFFFFF, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(sheenGrad, startCenter: CGPoint(x: 380, y: 760), startRadius: 0, endCenter: CGPoint(x: 380, y: 760), endRadius: 340, options: [.drawsAfterEndLocation])
    ctx.restoreGState()

    // Delicate top-strong glass edge highlight
    ctx.saveGState()
    let cardRim = CGPath(roundedRect: cardRect.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 110.5, cornerHeight: 110.5, transform: nil)
    let cardRimStroke = cardRim.copy(strokingWithWidth: 3.0, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addPath(cardRimStroke)
    ctx.clip()
    let cardRimGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xFFFFFF, 0.44), rgba(0xFFFFFF, 0.16), rgba(0xFFFFFF, 0.10)] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(cardRimGrad, start: CGPoint(x: 512, y: 778), end: CGPoint(x: 512, y: 246), options: [])
    ctx.restoreGState()

    // Main sculpted 4-point Gemini star
    let mainStar = fourPointStarPath(center: CGPoint(x: 498, y: 506), radius: 172, waistFactor: 0.28)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: rgba(0x60A5FA, 0.36))
    ctx.addPath(mainStar)
    ctx.setFillColor(rgba(0x60A5FA, 0.45))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(mainStar)
    ctx.clip()
    let starGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0x7DD3FC), rgba(0x60A5FA), rgba(0xA78BFA), rgba(0xF472B6)] as CFArray,
        locations: [0.0, 0.34, 0.70, 1.0]
    )!
    ctx.drawLinearGradient(
        starGrad,
        start: CGPoint(x: 340, y: 660),
        end: CGPoint(x: 665, y: 345),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    // Soft warm-white inner highlight core for subtle luminosity
    let coreGlow = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xFFFFFF, 0.55), rgba(0xFFFFFF, 0.14), rgba(0xFFFFFF, 0.0)] as CFArray,
        locations: [0.0, 0.48, 1.0]
    )!
    ctx.drawRadialGradient(
        coreGlow,
        startCenter: CGPoint(x: 486, y: 522),
        startRadius: 0,
        endCenter: CGPoint(x: 498, y: 506),
        endRadius: 108,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()

    // Companion upper-right mini spark
    let miniStar = fourPointStarPath(center: CGPoint(x: 650, y: 632), radius: 52, waistFactor: 0.28)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: rgba(0xFFFFFF, 0.40))
    ctx.addPath(miniStar)
    ctx.setFillColor(rgba(0xFFFFFF, 0.92))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState() // End squircle clip

    // Crisp glass outer rim highlight
    ctx.saveGState()
    let rimPath = CGPath(roundedRect: squircleRect.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil)
    let rimStroke = rimPath.copy(strokingWithWidth: 3.0, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addPath(rimStroke)
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0xFFFFFF, 0.34), rgba(0xFFFFFF, 0.12), rgba(0xFFFFFF, 0.06)] as CFArray,
        locations: [0.0, 0.48, 1.0]
    )!
    ctx.drawLinearGradient(rimGrad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    ctx.restoreGState()
}

func renderPreview(to path: String) throws {
    let w = 1280
    let h = 640
    let pCtx = makeBitmapContext(width: w, height: h)

    pCtx.setFillColor(rgba(0xF2F4F8))
    pCtx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
    pCtx.setFillColor(rgba(0x141720))
    pCtx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h))

    pCtx.saveGState()
    pCtx.translateBy(x: 140, y: 205)
    drawGeminiBarIcon(in: pCtx, size: 360)
    pCtx.restoreGState()

    pCtx.saveGState()
    pCtx.translateBy(x: CGFloat(w / 2 + 140), y: 205)
    drawGeminiBarIcon(in: pCtx, size: 360)
    pCtx.restoreGState()

    for baseX in [190, w / 2 + 190] {
        var cx = CGFloat(baseX)
        for sz in [CGFloat(64), CGFloat(32), CGFloat(16)] {
            pCtx.saveGState()
            pCtx.translateBy(x: cx, y: 95 - sz / 2)
            drawGeminiBarIcon(in: pCtx, size: sz)
            pCtx.restoreGState()
            cx += sz + 44
        }
    }

    guard let cgImg = pCtx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to make preview image"])
    }
    try writePNG(image: cgImg, to: URL(fileURLWithPath: path))
}

func generateICNS(to outPath: String) throws {
    let entries: [(String, Int)] = [
        ("icp4", 16),
        ("icp5", 32),
        ("ic11", 32),
        ("icp6", 64),
        ("ic12", 64),
        ("ic07", 128),
        ("ic13", 256),
        ("ic08", 256),
        ("ic14", 512),
        ("ic09", 512),
        ("ic10", 1024)
    ]

    var pngCache: [Int: Data] = [:]
    var bodyData = Data()
    for (osType, px) in entries {
        let png: Data
        if let cached = pngCache[px] {
            png = cached
        } else {
            let ctx = makeBitmapContext(width: px, height: px)
            drawGeminiBarIcon(in: ctx, size: CGFloat(px))
            guard let img = ctx.makeImage() else { continue }
            let rep = NSBitmapImageRep(cgImage: img)
            guard let encoded = rep.representation(using: .png, properties: [:]) else { continue }
            png = encoded
            pngCache[px] = encoded
        }
        bodyData.append(contentsOf: osType.utf8)
        var chunkLen = UInt32(8 + png.count).bigEndian
        withUnsafeBytes(of: &chunkLen) { bodyData.append(contentsOf: $0) }
        bodyData.append(png)
    }

    var icnsData = Data("icns".utf8)
    var totalLen = UInt32(8 + bodyData.count).bigEndian
    withUnsafeBytes(of: &totalLen) { icnsData.append(contentsOf: $0) }
    icnsData.append(bodyData)
    try icnsData.write(to: URL(fileURLWithPath: outPath))
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty {
    fputs("Usage: generate_icon.swift <output.icns> [--preview <preview.png>]\n", stderr)
    exit(1)
}
let outICNS = args[0]
try generateICNS(to: outICNS)

if let idx = args.firstIndex(of: "--preview"), idx + 1 < args.count {
    try renderPreview(to: args[idx + 1])
}
print("Generated \(outICNS)")
