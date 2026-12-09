// Renders the App Store creative assets in the same bold style as the store
// posters: the icon, name and headline in the middle, a tilted phone on each side.
//
//   header  5244 × 2950  universal asset (product-page header and hero placements)
//   search  3840 × 2560  search results asset
//
// The App Store crops these differently on every device, so everything that
// must stay readable sits inside Apple's art safe area, a small box in the
// middle (header 1402 × 962 at 1921,660; search 2168 × 1030 at 836,765).
// The phones are background art and may be cut off.
//
//   swift Tools/generate_header.swift header|search <icon.png> <left-screen.png> <right-screen.png> <out.png> [--guides]
//
// --guides outlines the safe area, for checking a layout. Never upload that one.
import AppKit

let args = CommandLine.arguments
guard args.count >= 6, ["header", "search"].contains(args[1]),
      let icon = NSImage(contentsOfFile: args[2]),
      let leftScreen = NSImage(contentsOfFile: args[3]),
      let rightScreen = NSImage(contentsOfFile: args[4]) else {
    print("usage: generate_header.swift header|search <icon.png> <left-screen.png> <right-screen.png> <out.png> [--guides]")
    exit(1)
}
let showGuides = args.contains("--guides")

struct Layout {
    var W: CGFloat, H: CGFloat
    var safe: NSRect                       // top-left origin
    var iconSize: CGFloat, nameSize: CGFloat
    var headSize: CGFloat, subSize: CGFloat
    var phoneWidth: CGFloat
    var leftCentre: CGPoint, rightCentre: CGPoint
}
let L: Layout = args[1] == "header"
    ? Layout(W: 5244, H: 2950, safe: NSRect(x: 1921, y: 660, width: 1402, height: 962),
             iconSize: 170, nameSize: 88, headSize: 158, subSize: 54, phoneWidth: 1080,
             leftCentre: CGPoint(x: 900, y: 1650), rightCentre: CGPoint(x: 4344, y: 1650))
    : Layout(W: 3840, H: 2560, safe: NSRect(x: 836, y: 765, width: 2168, height: 1030),
             iconSize: 190, nameSize: 96, headSize: 222, subSize: 74, phoneWidth: 820,
             leftCentre: CGPoint(x: 250, y: 1480), rightCentre: CGPoint(x: 3590, y: 1480))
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

// MARK: Phones, behind the text

func phone(_ screen: NSImage, centre: CGPoint, angle: CGFloat) {
    let width = L.phoneWidth
    let height = width * screen.size.height / screen.size.width
    let rect = NSRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
    let radius = width * 0.125, bezel = width * 0.022
    cg.saveGState()
    cg.translateBy(x: rect.midX, y: rect.midY); cg.rotate(by: angle); cg.translateBy(x: -rect.midX, y: -rect.midY)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -width * 0.05), blur: width * 0.13,
                 color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor(white: 0.07, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect.insetBy(dx: -bezel, dy: -bezel), xRadius: radius + bezel, yRadius: radius + bezel).fill()
    cg.restoreGState()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
    screen.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high])
    cg.restoreGState()
}
phone(leftScreen, centre: L.leftCentre, angle: -0.07)
phone(rightScreen, centre: L.rightCentre, angle: 0.07)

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
try! png.write(to: URL(fileURLWithPath: args[5]))
print("wrote \(args[5]) (\(Int(W)) × \(Int(H)))")
