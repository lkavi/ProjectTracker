// Renders the App Store creative assets in the same bold style as the store
// posters: the icon, name and headline in the middle, and around them real
// pieces of the app, each labelled with the feature it shows.
//
//   header  5244 × 2950  universal asset (product-page header and hero placements)
//   search  3840 × 2560  search results asset
//
// The App Store crops these differently on every device, so everything that
// must stay readable sits inside Apple's art safe area, a small box in the
// middle (header 1402 × 962 at 1921,660; search 2168 × 1030 at 836,765).
// The feature cards are background art and may be cut off.
//
//   swift Tools/generate_header.swift header|search <icon.png> <captures-dir> <out.png> [--guides]
//
// <captures-dir> holds 1320 × 2868 iPhone captures on sample data:
// pipeline.png, overview.png, grades.png, paste.png, meetings.png.
// --guides outlines the safe area, for checking a layout. Never upload that one.
import AppKit

let args = CommandLine.arguments
guard args.count >= 5, ["header", "search"].contains(args[1]),
      let icon = NSImage(contentsOfFile: args[2]) else {
    print("usage: generate_header.swift header|search <icon.png> <captures-dir> <out.png> [--guides]")
    exit(1)
}
let capturesDir = args[3], outPath = args[4]
let showGuides = args.contains("--guides")

/// One labelled piece of a capture. `crop` is in capture pixels from the top-left.
struct Card {
    var file: String, crop: NSRect, label: String
    var x: CGFloat, y: CGFloat, width: CGFloat, angle: CGFloat
}
let nextUp = NSRect(x: 49, y: 673, width: 1222, height: 735)
let grade = NSRect(x: 60, y: 534, width: 1200, height: 522)
let paste = NSRect(x: 45, y: 825, width: 1230, height: 700)
let week = NSRect(x: 49, y: 551, width: 1222, height: 598)
let meeting = NSRect(x: 45, y: 384, width: 1230, height: 1050)

struct Layout {
    var W: CGFloat, H: CGFloat
    var safe: NSRect                       // top-left origin
    var iconSize: CGFloat, nameSize: CGFloat
    var headSize: CGFloat, subSize: CGFloat, labelSize: CGFloat
    var cards: [Card]
}
let L: Layout = args[1] == "header"
    ? Layout(W: 5244, H: 2950, safe: NSRect(x: 1921, y: 660, width: 1402, height: 962),
             iconSize: 170, nameSize: 88, headSize: 158, subSize: 54, labelSize: 58,
             cards: [
                Card(file: "paste", crop: paste, label: "Paste your deadlines email", x: 250, y: 380, width: 1330, angle: -0.035),
                Card(file: "pipeline", crop: nextUp, label: "Always know what is next", x: 330, y: 1640, width: 1330, angle: 0.03),
                Card(file: "grades", crop: grade, label: "See the mark you need", x: 3650, y: 300, width: 1330, angle: 0.035),
                Card(file: "meetings", crop: meeting, label: "Meeting notes and actions", x: 3600, y: 1330, width: 1330, angle: -0.03),
                Card(file: "overview", crop: week, label: "Every deadline this week", x: 1957, y: 1960, width: 1330, angle: -0.015),
             ])
    : Layout(W: 3840, H: 2560, safe: NSRect(x: 836, y: 765, width: 2168, height: 1030),
             iconSize: 190, nameSize: 96, headSize: 222, subSize: 74, labelSize: 54,
             cards: [
                Card(file: "paste", crop: paste, label: "Paste your deadlines email", x: 170, y: 130, width: 1160, angle: -0.035),
                Card(file: "grades", crop: grade, label: "See the mark you need", x: 2500, y: 150, width: 1160, angle: 0.035),
                Card(file: "pipeline", crop: nextUp, label: "Always know what is next", x: 180, y: 1960, width: 1160, angle: 0.03),
                Card(file: "overview", crop: week, label: "Every deadline this week", x: 2500, y: 1990, width: 1160, angle: -0.03),
                Card(file: "meetings", crop: meeting, label: "Meeting notes and actions", x: 1340, y: 2080, width: 1130, angle: 0.012),
             ])
let W = L.W, H = L.H

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
let top = rgb(58, 48, 214), bottom = rgb(18, 12, 92), glowColor = rgb(140, 110, 255)
let accent = rgb(198, 255, 77), accentInk = rgb(16, 20, 40)

// No alpha channel: the App Store rejects images with transparency.
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 32)!
rep.size = NSSize(width: W, height: H)
let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
// Top-left origin from here on.
cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

// Background: diagonal gradient, a glow behind each phone and one behind the text.
let space = CGColorSpaceCreateDeviceRGB()
let bg = CGGradient(colorsSpace: space, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(bg, start: .zero, end: CGPoint(x: W * 0.75, y: H),
                      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
func glow(_ centre: CGPoint, _ radius: CGFloat, _ alpha: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: [glowColor.withAlphaComponent(alpha).cgColor,
                                                    glowColor.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    cg.drawRadialGradient(g, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
}
glow(CGPoint(x: W * 0.84, y: H * 0.2), H * 0.62, 0.55)
glow(CGPoint(x: W * 0.12, y: H * 0.95), H * 0.55, 0.4)
glow(CGPoint(x: W * 0.5, y: H * 0.42), H * 0.5, 0.22)

func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: weight)
    if let rounded = system.fontDescriptor.withDesign(.rounded) { return NSFont(descriptor: rounded, size: size) ?? system }
    return system
}

// MARK: Feature cards, behind the text

func draw(_ card: Card) {
    guard let capture = NSImage(contentsOfFile: "\(capturesDir)/\(card.file).png") else {
        print("can't read \(card.file).png in \(capturesDir)"); exit(1)
    }
    // The capture may report points; crops are given in pixels.
    let scale = capture.size.width / 1320
    let source = NSRect(x: card.crop.minX * scale, y: capture.size.height - card.crop.maxY * scale,
                        width: card.crop.width * scale, height: card.crop.height * scale)
    let height = card.width * card.crop.height / card.crop.width
    let rect = NSRect(x: card.x, y: card.y, width: card.width, height: height)
    let radius = card.width * 0.05
    cg.saveGState()
    cg.translateBy(x: rect.midX, y: rect.midY); cg.rotate(by: card.angle); cg.translateBy(x: -rect.midX, y: -rect.midY)
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -card.width * 0.03), blur: card.width * 0.09,
                 color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor.white.setFill(); path.fill()
    cg.restoreGState()
    cg.saveGState()
    path.addClip()
    capture.draw(in: rect, from: source, operation: .sourceOver, fraction: 1, respectFlipped: true,
                 hints: [.interpolation: NSImageInterpolation.high])
    cg.restoreGState()
    NSColor.white.setStroke()
    let border = NSBezierPath(roundedRect: rect.insetBy(dx: 5, dy: 5), xRadius: radius, yRadius: radius)
    border.lineWidth = 10; border.stroke()

    // Label pill, sitting on the card's top-left corner.
    let text = NSAttributedString(string: card.label, attributes: [
        .font: font(L.labelSize, .heavy), .foregroundColor: accentInk,
    ])
    let size = text.size()
    let pill = NSRect(x: rect.minX + radius * 0.6, y: rect.minY - size.height * 1.25,
                      width: size.width + L.labelSize * 1.2, height: size.height * 1.5)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    accent.setFill()
    NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
    cg.restoreGState()
    text.draw(at: NSPoint(x: pill.minX + L.labelSize * 0.6, y: pill.midY - size.height / 2))
    cg.restoreGState()
}
L.cards.forEach(draw)

// MARK: Text block, centred in the safe area

let headline = ["Your dissertation,", "*one clear plan.*"]
let subline = "Stages, deadlines, grades and meetings in one place."
let name = NSAttributedString(string: "Project Tracker", attributes: [
    .font: font(L.nameSize, .bold), .foregroundColor: NSColor.white,
])
let headFont = font(L.headSize, .black)
func plain(_ line: String) -> String { line.replacingOccurrences(of: "*", with: "") }
func headText(_ line: String) -> NSAttributedString {
    NSAttributedString(string: plain(line), attributes: [
        .font: headFont, .kern: -L.headSize * 0.03,
        .foregroundColor: line.contains("*") ? accentInk : NSColor.white,
    ])
}
let sub = NSAttributedString(string: subline, attributes: [
    .font: font(L.subSize, .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.85),
])

let iconGap = L.iconSize * 0.2
let rowHeight = L.iconSize
let lineStep = L.headSize * 1.1
let gapAfterRow = L.headSize * 0.42, gapAfterHead = L.headSize * 0.42
let blockHeight = rowHeight + gapAfterRow + lineStep * CGFloat(headline.count) + gapAfterHead + sub.size().height
var y = L.safe.midY - blockHeight / 2
let midX = L.safe.midX

// Icon and name on one row.
let rowWidth = L.iconSize + iconGap + name.size().width
let iconRect = NSRect(x: midX - rowWidth / 2, y: y, width: L.iconSize, height: L.iconSize)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 40, color: NSColor.black.withAlphaComponent(0.3).cgColor)
NSColor.white.setFill()
NSBezierPath(roundedRect: iconRect, xRadius: L.iconSize * 0.225, yRadius: L.iconSize * 0.225).fill()
cg.restoreGState()
cg.saveGState()
NSBezierPath(roundedRect: iconRect, xRadius: L.iconSize * 0.225, yRadius: L.iconSize * 0.225).addClip()
icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
cg.restoreGState()
name.draw(at: NSPoint(x: iconRect.maxX + iconGap, y: iconRect.midY - name.size().height / 2))
y += rowHeight + gapAfterRow

// Headline, with the starred line on an accent block.
for line in headline {
    let text = headText(line)
    let size = text.size()
    let x = midX - size.width / 2
    if line.contains("*") {
        let pad = L.headSize * 0.16
        let block = NSRect(x: x - pad, y: y + size.height * 0.1, width: size.width + 2 * pad, height: size.height * 0.86)
        cg.saveGState()
        cg.translateBy(x: block.midX, y: block.midY); cg.rotate(by: -0.02); cg.translateBy(x: -block.midX, y: -block.midY)
        accent.setFill()
        NSBezierPath(roundedRect: block, xRadius: L.headSize * 0.2, yRadius: L.headSize * 0.2).fill()
        cg.restoreGState()
    }
    text.draw(at: NSPoint(x: x, y: y))
    y += lineStep
}
y += gapAfterHead - L.headSize * 0.1
sub.draw(at: NSPoint(x: midX - sub.size().width / 2, y: y))

if showGuides {
    NSColor.red.setStroke()
    let path = NSBezierPath(rect: L.safe); path.lineWidth = 8; path.stroke()
}

NSGraphicsContext.current = nil
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath) (\(Int(W)) × \(Int(H)))")
