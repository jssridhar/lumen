import AppKit
import CoreGraphics
import Foundation

// Usage: make_icon <output.icns> [--export-assets <assets-dir>]
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon <output.icns> [--export-assets <assets-dir>]\n", stderr)
    exit(2)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
var exportAssetsDir: URL? = nil
if CommandLine.arguments.count >= 4 && CommandLine.arguments[2] == "--export-assets" {
    exportAssetsDir = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
}

let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("DiskPulse.iconset")
try? FileManager.default.removeItem(at: tmpDir)
try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)

/// Approximates Apple's continuous-curvature macOS app icon squircle.
func squirclePath(in rect: CGRect, radius r: CGFloat) -> CGPath {
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let k = r * 1.18 // extended bezier reach for continuous corner feel
    let p = CGMutablePath()
    p.move(to: CGPoint(x: minX + k, y: maxY))
    p.addLine(to: CGPoint(x: maxX - k, y: maxY))
    p.addCurve(to: CGPoint(x: maxX, y: maxY - k),
               control1: CGPoint(x: maxX - k * 0.36, y: maxY),
               control2: CGPoint(x: maxX, y: maxY - k * 0.36))
    p.addLine(to: CGPoint(x: maxX, y: minY + k))
    p.addCurve(to: CGPoint(x: maxX - k, y: minY),
               control1: CGPoint(x: maxX, y: minY + k * 0.36),
               control2: CGPoint(x: maxX - k * 0.36, y: minY))
    p.addLine(to: CGPoint(x: minX + k, y: minY))
    p.addCurve(to: CGPoint(x: minX, y: minY + k),
               control1: CGPoint(x: minX + k * 0.36, y: minY),
               control2: CGPoint(x: minX, y: minY + k * 0.36))
    p.addLine(to: CGPoint(x: minX, y: maxY - k))
    p.addCurve(to: CGPoint(x: minX + k, y: maxY),
               control1: CGPoint(x: minX, y: maxY - k * 0.36),
               control2: CGPoint(x: minX + k * 0.36, y: maxY))
    p.closeSubpath()
    return p
}

func makeRGB(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
}

func drawIcon(size: Int) -> NSBitmapImageRep {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    // macOS HIG icon canvas margin (approx 8.5% each side)
    let inset = s * 0.088
    let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let corner = rect.width * 0.2237
    let bgPath = squirclePath(in: rect, radius: corner)

    // Soft outer ambient shadow (scaled subtly for >=64px)
    if size >= 64 {
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -s * 0.018),
            blur: s * 0.036,
            color: makeRGB(0.02, 0.03, 0.07, 0.42)
        )
        cg.addPath(bgPath)
        cg.setFillColor(makeRGB(0.05, 0.07, 0.12, 1.0))
        cg.fillPath()
        cg.restoreGState()
    }

    // Clipped obsidian-slate body
    cg.saveGState()
    cg.addPath(bgPath)
    cg.clip()

    let bodyGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeRGB(0.043, 0.063, 0.114, 1.0), // #0B101D
            makeRGB(0.071, 0.102, 0.176, 1.0), // #121A2D
            makeRGB(0.094, 0.133, 0.227, 1.0), // #18223A
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    cg.drawLinearGradient(
        bodyGrad,
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Soft jewel ambience behind the ring
    let violetGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeRGB(0.545, 0.361, 0.965, 0.24), makeRGB(0.545, 0.361, 0.965, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawRadialGradient(
        violetGlow,
        startCenter: CGPoint(x: s * 0.30, y: s * 0.68),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.30, y: s * 0.68),
        endRadius: s * 0.42,
        options: []
    )

    let tealGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeRGB(0.078, 0.722, 0.651, 0.22), makeRGB(0.078, 0.722, 0.651, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawRadialGradient(
        tealGlow,
        startCenter: CGPoint(x: s * 0.72, y: s * 0.30),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.72, y: s * 0.30),
        endRadius: s * 0.44,
        options: []
    )

    // Subtle top interior sheen
    let sheenGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeRGB(1, 1, 1, 0.11), makeRGB(1, 1, 1, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: s * 0.5, y: rect.maxY),
        end: CGPoint(x: s * 0.5, y: rect.minY + rect.height * 0.52),
        options: []
    )

    // Very subtle radial center vignette grid circle
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let radius = s * 0.275
    let lineW = s * 0.088

    // Outer recessed groove highlight + dark track
    cg.setLineWidth(lineW + s * 0.022)
    cg.setStrokeColor(makeRGB(1, 1, 1, 0.055))
    cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    cg.strokePath()

    cg.setLineWidth(lineW + s * 0.006)
    cg.setStrokeColor(makeRGB(0.01, 0.02, 0.05, 0.58))
    cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    cg.strokePath()

    cg.setLineWidth(lineW * 0.78)
    cg.setStrokeColor(makeRGB(1, 1, 1, 0.06))
    cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    cg.strokePath()

    // 5 luminous jewel-toned storage segments with crisp uniform gaps (accounting for rounded caps)
    let segments: [(CGFloat, CGFloat, (CGFloat, CGFloat, CGFloat), (CGFloat, CGFloat, CGFloat))] = [
        (0.055, 0.220, (0.545, 0.361, 0.965), (0.715, 0.560, 1.000)), // Violet (Media)
        (0.310, 0.440, (0.231, 0.510, 0.965), (0.420, 0.680, 0.990)), // Cobalt (Work)
        (0.530, 0.650, (0.976, 0.451, 0.086), (0.995, 0.640, 0.300)), // Flame Orange (Dev)
        (0.740, 0.815, (0.961, 0.620, 0.043), (0.998, 0.800, 0.280)), // Amber (Caches)
        (0.905, 0.965, (0.078, 0.722, 0.651), (0.220, 0.900, 0.800)), // Emerald-Teal (Downloads/Free)
    ]

    cg.setLineCap(.round)
    for (startF, endF, baseRGB, hiRGB) in segments {
        let a0 = CGFloat.pi * 0.5 - startF * CGFloat.pi * 2
        let a1 = CGFloat.pi * 0.5 - endF * CGFloat.pi * 2

        // Soft colored outer bloom
        if size >= 48 {
            cg.saveGState()
            cg.setShadow(
                offset: .zero,
                blur: s * 0.028,
                color: makeRGB(baseRGB.0, baseRGB.1, baseRGB.2, 0.60)
            )
            cg.setLineWidth(lineW * 0.90)
            cg.setStrokeColor(makeRGB(baseRGB.0, baseRGB.1, baseRGB.2, 0.95))
            cg.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: true)
            cg.strokePath()
            cg.restoreGState()
        }

        // Main saturated body stroke
        cg.setLineWidth(lineW * 0.88)
        cg.setStrokeColor(makeRGB(baseRGB.0, baseRGB.1, baseRGB.2, 1.0))
        cg.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: true)
        cg.strokePath()

        // Inner luminous bevel highlight
        let pad = (endF - startF) * 0.12
        let ha0 = CGFloat.pi * 0.5 - (startF + pad) * CGFloat.pi * 2
        let ha1 = CGFloat.pi * 0.5 - (endF - pad) * CGFloat.pi * 2
        cg.setLineWidth(lineW * 0.28)
        cg.setStrokeColor(makeRGB(hiRGB.0, hiRGB.1, hiRGB.2, 0.62))
        cg.addArc(center: center, radius: radius + lineW * 0.12, startAngle: ha0, endAngle: ha1, clockwise: true)
        cg.strokePath()
    }

    // Center frosted circular disc
    let discR = s * 0.185
    let discRect = CGRect(x: center.x - discR, y: center.y - discR, width: discR * 2, height: discR * 2)
    let discGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeRGB(0.118, 0.161, 0.263, 0.94),
            makeRGB(0.055, 0.078, 0.137, 0.96),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.saveGState()
    cg.addEllipse(in: discRect)
    cg.clip()
    cg.drawLinearGradient(
        discGrad,
        start: CGPoint(x: center.x, y: center.y + discR),
        end: CGPoint(x: center.x, y: center.y - discR),
        options: []
    )
    cg.restoreGState()

    // Thin hairline rim around inner disc
    cg.setLineWidth(max(1.0, s * 0.005))
    cg.setStrokeColor(makeRGB(1, 1, 1, 0.16))
    cg.addEllipse(in: discRect)
    cg.strokePath()

    // Crisp luminous ECG pulse waveform ("Disk + Pulse")
    let pulsePath = CGMutablePath()
    func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
        CGPoint(x: center.x + nx * discR, y: center.y + ny * discR)
    }
    pulsePath.move(to: pt(-0.74, -0.02))
    pulsePath.addLine(to: pt(-0.34, -0.02))
    pulsePath.addLine(to: pt(-0.20, 0.26))
    pulsePath.addLine(to: pt(-0.04, -0.52))
    pulsePath.addLine(to: pt(0.14, 0.62))
    pulsePath.addLine(to: pt(0.28, -0.18))
    pulsePath.addLine(to: pt(0.40, -0.02))
    pulsePath.addLine(to: pt(0.74, -0.02))

    cg.setLineJoin(.round)
    cg.setLineCap(.round)
    if size >= 48 {
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: s * 0.024, color: makeRGB(0.22, 0.88, 0.90, 0.85))
        cg.setLineWidth(max(1.6, s * 0.030))
        cg.setStrokeColor(makeRGB(0.60, 0.96, 0.96, 0.85))
        cg.addPath(pulsePath)
        cg.strokePath()
        cg.restoreGState()
    }
    cg.setLineWidth(max(1.2, s * 0.024))
    cg.setStrokeColor(makeRGB(0.98, 0.99, 1.0, 0.98))
    cg.addPath(pulsePath)
    cg.strokePath()

    // Peak cyan micro-accent dot nestled softly above the pulse crest
    if size >= 48 {
        let dotR = max(1.2, s * 0.0115)
        let peak = pt(0.14, 0.62)
        cg.setFillColor(makeRGB(0.55, 0.98, 0.96, 0.98))
        cg.fillEllipse(in: CGRect(x: peak.x - dotR, y: peak.y - dotR, width: dotR * 2, height: dotR * 2))
    }

    cg.restoreGState() // end squircle clip

    // Specular beveled outer rim stroke on squircle
    cg.saveGState()
    let strokeW = max(1.0, s * 0.0065)
    cg.addPath(bgPath)
    cg.replacePathWithStrokedPath()
    cg.clip()
    let rimGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeRGB(1, 1, 1, 0.30),
            makeRGB(1, 1, 1, 0.08),
            makeRGB(1, 1, 1, 0.14),
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    cg.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY),
        options: []
    )
    cg.restoreGState()
    _ = strokeW

    NSGraphicsContext.restoreGraphicsState()
    return rep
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

var cached512: Data? = nil
var cached1024: Data? = nil

for (name, px) in specs {
    let rep = drawIcon(size: px)
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: tmpDir.appendingPathComponent(name))
    if px == 512 { cached512 = png }
    if px == 1024 { cached1024 = png }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outputICNS.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    exit(proc.terminationStatus)
}
try? FileManager.default.removeItem(at: tmpDir)
print("Generated \(outputICNS.path)")

if let assetsDir = exportAssetsDir {
    try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
    if let d1024 = cached1024 {
        let p = assetsDir.appendingPathComponent("AppIcon.png")
        try d1024.write(to: p)
        print("Exported \(p.path)")
    }
    if let d512 = cached512 {
        let p = assetsDir.appendingPathComponent("logo.png")
        try d512.write(to: p)
        print("Exported \(p.path)")
    }
}
