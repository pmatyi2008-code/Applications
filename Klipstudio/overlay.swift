import AppKit

struct Frame: Decodable {
    let path: String
    let caption: String
    let accent: Bool
    let highlight: String?
    let shortStyle: Bool?
    let headline: String?
}

let frames = try JSONDecoder().decode([Frame].self,
    from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let width = 1080
let height = 1920
let textCenter = CGFloat(width) / 2
let maxTextWidth: CGFloat = 596

func drawCaption(_ text: String, accent: Bool, highlight: String, shortStyle: Bool) {
    guard !text.isEmpty else { return }
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineSpacing = 3
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
    shadow.shadowBlurRadius = 9
    shadow.shadowOffset = NSSize(width: 0, height: -3)
    let emphasis = NSColor(srgbRed: 1.0, green: 0.9, blue: 0.60, alpha: 1)
    let content = NSMutableAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: shortStyle ? 58 : 64, weight: shortStyle ? .bold : .heavy),
        .foregroundColor: accent ? emphasis : NSColor.white,
        .strokeWidth: shortStyle ? -6.0 : -7.0,
        .strokeColor: NSColor.black,
        .paragraphStyle: style,
        .shadow: shadow,
    ])
    let highlighted = (text as NSString).range(of: highlight, options: .caseInsensitive)
    if !highlight.isEmpty && highlighted.location != NSNotFound {
        content.addAttribute(.foregroundColor, value: emphasis, range: highlighted)
    }
    let bounds = content.boundingRect(with: NSSize(width: maxTextWidth, height: 300),
                                      options: [.usesLineFragmentOrigin, .usesFontLeading])
    let textHeight = ceil(bounds.height) + 10
    let rect = NSRect(x: textCenter - maxTextWidth / 2, y: shortStyle ? 591 : 573,
                      width: maxTextWidth, height: textHeight)
    content.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    let fill = NSMutableAttributedString(attributedString: content)
    let range = NSRange(location: 0, length: fill.length)
    fill.removeAttribute(.strokeWidth, range: range)
    fill.removeAttribute(.strokeColor, range: range)
    fill.removeAttribute(.shadow, range: range)
    fill.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
}

func label(_ text: String, top: CGFloat, size: CGFloat, title: Bool) {
    var point = size
    var line: NSAttributedString
    repeat {
        line = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: point, weight: title ? .heavy : .semibold),
            .foregroundColor: title ? NSColor.black : NSColor.white
        ])
        point -= 1
    } while line.size().width > 770 && point > 20
    let size = line.size()
    let box = NSRect(x: (1080 - size.width)/2, y: 1920 - top - size.height,
                     width: size.width, height: size.height)
    (title ? NSColor.white : NSColor.black.withAlphaComponent(0.76)).setFill()
    NSBezierPath(roundedRect: box.insetBy(dx: -23, dy: -9), xRadius: 13, yRadius: 13).fill()
    line.draw(at: box.origin)
}

for frame in frames {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.clear(CGRect(x: 0, y: 0, width: width, height: height))
    if let headline = frame.headline {
        for (i, line) in headline.split(separator: "\n").enumerated() {
            label(String(line), top: 169 + CGFloat(i)*69, size: 53, title: true)
        }
        label("", top: 1378, size: 34, title: false)
    }
    drawCaption(frame.caption, accent: frame.accent, highlight: frame.highlight ?? "",
                shortStyle: frame.shortStyle ?? false)
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: frame.path))
}
