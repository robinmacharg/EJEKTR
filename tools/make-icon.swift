// Draws the app icon and writes every size into App/Assets.xcassets.
// Run from the repo root: swift tools/make-icon.swift
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func gradient(_ top: Int, _ bottom: Int) -> CGGradient {
    CGGradient(colorsSpace: space, colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
}

/// Drawn on a 1024-point canvas with the origin at the bottom left.
func draw(_ c: CGContext) {
    func fill(_ path: CGPath, _ g: CGGradient, from: CGFloat, to: CGFloat) {
        c.saveGState(); c.addPath(path); c.clip()
        c.drawLinearGradient(g, start: CGPoint(x: 512, y: from), end: CGPoint(x: 512, y: to), options: [])
        c.restoreGState()
    }
    func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    // Tile, on Apple's 824-point grid.
    let tile = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
    c.addPath(tile); c.setFillColor(rgb(0xE8421C)); c.fillPath()
    c.restoreGState()
    fill(tile, gradient(0xFFA12B, 0xE0301E), from: 924, to: 100)

    // Drive: the bar of the eject symbol.
    let drive = rounded(CGRect(x: 252, y: 236, width: 520, height: 148), 44)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: rgb(0x6B0F08, 0.45))
    c.addPath(drive); c.setFillColor(rgb(0x2B2F3A)); c.fillPath()
    c.restoreGState()
    fill(drive, gradient(0x4A5060, 0x232732), from: 384, to: 236)
    c.setFillColor(rgb(0x7CF5A5)); c.fillEllipse(in: CGRect(x: 676, y: 292, width: 36, height: 36))
    c.addPath(rounded(CGRect(x: 312, y: 299, width: 220, height: 22), 11)); c.setFillColor(rgb(0xFFFFFF, 0.22)); c.fillPath()

    // Thrust, between the drive and the triangle leaving it.
    for (x, h) in [(382.0, 52.0), (512.0, 84.0), (642.0, 52.0)] {
        c.addPath(rounded(CGRect(x: x - 17, y: 494 - h, width: 34, height: h), 17))
        c.setFillColor(rgb(0xFFE9A8, 0.95)); c.fillPath()
    }

    // Triangle, corners rounded by a matching stroke.
    let t = CGMutablePath()
    t.addLines(between: [CGPoint(x: 300, y: 560), CGPoint(x: 724, y: 560), CGPoint(x: 512, y: 790)])
    t.closeSubpath()
    let round = t.union(t.copy(strokingWithWidth: 60, lineCap: .round, lineJoin: .round, miterLimit: 10))
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: rgb(0x6B0F08, 0.45))
    c.addPath(round); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
    c.restoreGState()
    fill(round, gradient(0xFFFFFF, 0xFFE8DA), from: 820, to: 530)
}

func png(_ size: Int) -> Data {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw(c)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let catalog = URL(fileURLWithPath: "App/Assets.xcassets")
let set = catalog.appendingPathComponent("AppIcon.appiconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)@\(scale)x.png"
        try png(points * scale).write(to: set.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let info: [String: Any] = ["version": 1, "author": "xcode"]
func write(_ json: [String: Any], _ url: URL) throws {
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url)
}
try write(["info": info], catalog.appendingPathComponent("Contents.json"))
try write(["info": info, "images": images], set.appendingPathComponent("Contents.json"))
