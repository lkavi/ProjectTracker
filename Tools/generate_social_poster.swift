// Renders a bold, social-style App Store poster. The size follows the capture:
// iPhone 1320 × 2868, iPad 2064 × 2752, Mac 2880 × 1800. Each has
// a tag, a heavy headline with one highlighted phrase, a tilted app window that
// bleeds off the edge, and an optional zoomed call-out of one part of the screen.
//
//   swift Tools/generate_social_poster.swift <capture.png> <theme> "<TAG>" \
//       "<headline, | for a line break, *stars* round the highlighted words>" \
//       "<subline>" <out.png> [zoom x,y,w,h as fractions of the capture]
//
// Themes: indigo, night, coral, teal, plum, sun.
// The capture is a real window capture of the app on sample data.

import AppKit

let args = CommandLine.arguments
guard args.count >= 7, let capture = NSImage(contentsOfFile: args[1]) else {
    print("usage: generate_social_poster.swift <capture.png> <theme> \"<TAG>\" \"<headline>\" \"<subline>\" <out.png> [x,y,w,h]")
    exit(1)
}
let themeName = args[2], tag = args[3], headline = args[4], subline = args[5], outPath = args[6]
let zoom: [CGFloat]? = args.count > 7 ? args[7].split(separator: ",").compactMap { Double($0).map { CGFloat($0) } } : nil

struct Theme { let top, bottom, glow, accent, accentInk: NSColor }
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
let themes: [String: Theme] = [
    "indigo": Theme(top: rgb(58, 48, 214), bottom: rgb(18, 12, 92), glow: rgb(140, 110, 255), accent: rgb(198, 255, 77), accentInk: rgb(16, 20, 40)),
    "night": Theme(top: rgb(16, 20, 44), bottom: rgb(4, 6, 18), glow: rgb(60, 110, 255), accent: rgb(255, 214, 64), accentInk: rgb(16, 16, 20)),
    "coral": Theme(top: rgb(255, 104, 86), bottom: rgb(196, 36, 120), glow: rgb(255, 176, 120), accent: rgb(255, 255, 255), accentInk: rgb(190, 40, 90)),
    "teal": Theme(top: rgb(0, 150, 136), bottom: rgb(6, 50, 82), glow: rgb(90, 240, 200), accent: rgb(255, 236, 110), accentInk: rgb(8, 44, 60)),
    "plum": Theme(top: rgb(120, 40, 190), bottom: rgb(40, 8, 84), glow: rgb(255, 110, 200), accent: rgb(120, 255, 214), accentInk: rgb(36, 10, 70)),
    "sun": Theme(top: rgb(255, 184, 48), bottom: rgb(240, 96, 40), glow: rgb(255, 232, 150), accent: rgb(22, 22, 36), accentInk: rgb(255, 220, 110)),
]
let theme = themes[themeName] ?? themes["indigo"]!
let ink = themeName == "sun" ? rgb(26, 20, 16) : NSColor.white

struct Layout {
    var W: CGFloat, H: CGFloat, left: CGFloat, top: CGFloat
    var headSize: CGFloat, headLimit: CGFloat, subSize: CGFloat, subWidth: CGFloat
    var device: NSRect, radius: CGFloat, bezel: CGFloat, angle: CGFloat
    var cardX: CGFloat, cardWidth: CGFloat, cardBottom: CGFloat, wordmark: Bool
}
let pixels = capture.representations.first.map { CGFloat($0.pixelsWide) } ?? capture.size.width
let aspect = capture.size.height / capture.size.width
let L: Layout
if pixels == 1320 || (aspect > 2 && pixels < 1500) {
    L = Layout(W: 1320, H: 2868, left: 90, top: 150, headSize: 128, headLimit: 1140, subSize: 50, subWidth: 1140,
               device: NSRect(x: 210, y: 880, width: 1000, height: 1000 * aspect), radius: 112, bezel: 20, angle: -0.035,
               cardX: 60, cardWidth: 1060, cardBottom: 330, wordmark: false)
} else if aspect > 1 {
    L = Layout(W: 2064, H: 2752, left: 130, top: 150, headSize: 150, headLimit: 1800, subSize: 60, subWidth: 1700,
               device: NSRect(x: 270, y: 900, width: 1640, height: 1640 * aspect), radius: 70, bezel: 26, angle: -0.03,
               cardX: 100, cardWidth: 1500, cardBottom: 300, wordmark: false)
} else {
    L = Layout(W: 2880, H: 1800, left: 170, top: 190, headSize: 146, headLimit: 1150, subSize: 58, subWidth: 1050,
               device: NSRect(x: 1390, y: 250, width: 1900, height: 1900 * aspect), radius: 34, bezel: 0, angle: -0.05,
               cardX: 980, cardWidth: 1180, cardBottom: 150, wordmark: true)
}
let W = L.W, H = L.H
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
let base = NSGraphicsContext(bitmapImageRep: rep)!
let cg = base.cgContext
// Top-left origin from here on.
cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

// Background: diagonal gradient plus two soft glows.
let space = CGColorSpaceCreateDeviceRGB()
let bg = CGGradient(colorsSpace: space, colors: [theme.top.cgColor, theme.bottom.cgColor] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(bg, start: CGPoint(x: 0, y: 0), end: CGPoint(x: W * 0.7, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
func glow(_ centre: CGPoint, _ radius: CGFloat, _ alpha: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: [theme.glow.withAlphaComponent(alpha).cgColor,
                                                    theme.glow.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    cg.drawRadialGradient(g, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
}
glow(CGPoint(x: W * 0.78, y: H * 0.18), 1100, 0.55)
glow(CGPoint(x: W * 0.08, y: H * 1.02), 900, 0.35)

func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: weight)
    if let rounded = system.fontDescriptor.withDesign(.rounded) { return NSFont(descriptor: rounded, size: size) ?? system }
    return system
}

let left = L.left
var y = L.top

// Tag pill.
if !tag.isEmpty {
    let text = NSAttributedString(string: tag.uppercased(), attributes: [
        .font: font(40, .bold), .foregroundColor: ink, .kern: 5,
    ])
    let size = text.size()
    let pill = NSRect(x: left, y: y, width: size.width + 64, height: 84)
    ink.withAlphaComponent(0.16).setFill()
    NSBezierPath(roundedRect: pill, xRadius: 42, yRadius: 42).fill()
    text.draw(at: NSPoint(x: pill.minX + 32, y: pill.midY - size.height / 2))
    y = pill.maxY + 64
}

// Headline, with *highlighted* runs drawn on an accent block.
// The headline shrinks until its widest line clears the app window.
var headSize = L.headSize
let headLimit = L.headLimit
func lineWidth(_ line: String, _ size: CGFloat) -> CGFloat {
    let plain = line.replacingOccurrences(of: "*", with: "")
    return NSAttributedString(string: plain, attributes: [.font: font(size, .black), .kern: -4]).size().width
        + (line.contains("*") ? 48 : 0)
}
while headSize > 80, headline.components(separatedBy: "|").map({ lineWidth($0, headSize) }).max() ?? 0 > headLimit {
    headSize -= 4
}
let headFont = font(headSize, .black)
for line in headline.components(separatedBy: "|") {
    var x = left
    let parts = line.components(separatedBy: "*")
    for (index, part) in parts.enumerated() where !part.isEmpty {
        let highlighted = index % 2 == 1
        let text = NSAttributedString(string: part, attributes: [
            .font: headFont, .foregroundColor: highlighted ? theme.accentInk : ink, .kern: -4,
        ])
        let size = text.size()
        if highlighted { x += 26 }
        if highlighted {
            let block = NSRect(x: x - 22, y: y + 14, width: size.width + 44, height: size.height - 22)
            cg.saveGState()
            cg.translateBy(x: block.midX, y: block.midY); cg.rotate(by: -0.022); cg.translateBy(x: -block.midX, y: -block.midY)
            theme.accent.setFill()
            NSBezierPath(roundedRect: block, xRadius: 30, yRadius: 30).fill()
            cg.restoreGState()
        }
        text.draw(at: NSPoint(x: x, y: y))
        x += size.width
    }
    y += headSize * 1.08
}
y += 60

// Subline, wrapped in the left column.
if !subline.isEmpty {
    let style = NSMutableParagraphStyle(); style.lineSpacing = 10
    let text = NSAttributedString(string: subline, attributes: [
        .font: font(L.subSize, .medium), .foregroundColor: ink.withAlphaComponent(0.82), .paragraphStyle: style,
    ])
    text.draw(with: NSRect(x: left, y: y, width: L.subWidth, height: 400), options: [.usesLineFragmentOrigin])
}

// Wordmark.
if L.wordmark {
    NSAttributedString(string: "Project Tracker", attributes: [
        .font: font(44, .bold), .foregroundColor: ink.withAlphaComponent(0.7),
    ]).draw(at: NSPoint(x: left, y: H - 150))
}

// The app window: tilted, large, bleeding off the right and bottom edges.
func drawCard(_ image: NSImage, from source: NSRect?, in rect: NSRect, radius: CGFloat, angle: CGFloat, border: CGFloat, bezel: CGFloat = 0) {
    cg.saveGState()
    cg.translateBy(x: rect.midX, y: rect.midY); cg.rotate(by: angle); cg.translateBy(x: -rect.midX, y: -rect.midY)
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -50), blur: 120, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    if bezel > 0 {
        NSColor(white: 0.07, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -bezel, dy: -bezel), xRadius: radius + bezel, yRadius: radius + bezel).fill()
    } else {
        NSColor.white.setFill(); path.fill()
    }
    cg.restoreGState()
    cg.saveGState()
    path.addClip()
    image.draw(in: rect, from: source ?? .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    cg.restoreGState()
    if border > 0 {
        NSColor.white.setStroke()
        let line = NSBezierPath(roundedRect: rect.insetBy(dx: border / 2, dy: border / 2), xRadius: radius, yRadius: radius)
        line.lineWidth = border; line.stroke()
    }
    cg.restoreGState()
}

drawCard(capture, from: nil, in: L.device, radius: L.radius, angle: L.angle, border: 0, bezel: L.bezel)

// Zoomed call-out of one part of the screen, overlapping the window.
if let zoom, zoom.count == 4 {
    // Fractions are measured from the top-left of the capture; NSImage's source rect is bottom-left.
    let source = NSRect(x: zoom[0] * capture.size.width,
                        y: (1 - zoom[1] - zoom[3]) * capture.size.height,
                        width: zoom[2] * capture.size.width, height: zoom[3] * capture.size.height)
    let cardWidth = L.cardWidth
    let cardHeight = cardWidth * source.height / source.width
    let card = NSRect(x: L.cardX, y: H - cardHeight - L.cardBottom, width: cardWidth, height: cardHeight)
    drawCard(capture, from: source, in: card, radius: 44, angle: 0.035, border: 10)
}

NSGraphicsContext.current = nil
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
