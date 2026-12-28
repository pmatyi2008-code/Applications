import AppKit
import CoreGraphics

let destination = URL(fileURLWithPath: CommandLine.arguments[1])

func icon(_ size: Int) -> Data {
    let space = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    ctx.scaleBy(x: scale, y: scale)
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: a)
    }
    let body = CGPath(roundedRect: CGRect(x: 76, y: 76, width: 872, height: 872),
                      cornerWidth: 205, cornerHeight: 205, transform: nil)
    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space,
                              colors: [color(0.19, 0.34, 0.94), color(0.48, 0.27, 0.89)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 100, y: 920), end: CGPoint(x: 930, y: 90), options: [])
    ctx.setFillColor(color(1, 1, 1, 0.07))
    ctx.fillEllipse(in: CGRect(x: -270, y: 520, width: 900, height: 900))
    ctx.restoreGState()
    let panes: [(CGRect, CGFloat)] = [
        (CGRect(x: 245, y: 552, width: 247, height: 211), 0.96),
        (CGRect(x: 535, y: 552, width: 273, height: 211), 0.75),
        (CGRect(x: 245, y: 259, width: 247, height: 211), 0.75),
        (CGRect(x: 535, y: 259, width: 273, height: 211), 0.96)
    ]
    for (rect, opacity) in panes {
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: color(0.08, 0.10, 0.35, 0.22))
        ctx.setFillColor(color(1, 1, 1, opacity))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 38, cornerHeight: 38, transform: nil))
        ctx.fillPath()
    }
    let image = ctx.makeImage()!
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

func number(_ value: UInt32) -> Data {
    var bigEndian = value.bigEndian
    return withUnsafeBytes(of: &bigEndian) { Data($0) }
}
let sizes = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
             ("ic08", 256), ("ic09", 512), ("ic10", 1024), ("ic11", 32),
             ("ic12", 64), ("ic13", 256), ("ic14", 512)]
var chunks = Data()
for (type, size) in sizes {
    let png = icon(size)
    chunks.append(contentsOf: type.utf8)
    chunks.append(number(UInt32(png.count + 8)))
    chunks.append(png)
}
var result = Data("icns".utf8)
result.append(number(UInt32(chunks.count + 8)))
result.append(chunks)
try result.write(to: destination)
