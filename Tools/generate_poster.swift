// Turns a plain app capture into a store poster: the icon's blue background,
// a headline, and the real screen in a simple device frame.
//
//   iphone  1320 × 2868   (6.9" slot)
//   ipad    2064 × 2752   (13" slot)
//   mac     2880 × 1800
//
//   swift Tools/generate_poster.swift iphone|ipad|mac <capture.png> "<headline>" "<subline>" <out.png>
//
// The capture is a simulator screenshot (iphone, ipad) or a window capture
// from `screencapture -o -l <id>` (mac). Use "|" in the headline for a line
// break. Pass "" for no subline.
import AppKit

let args = CommandLine.arguments
guard args.count == 6, ["iphone", "ipad", "mac"].contains(args[1]),
      let capture = NSImage(contentsOfFile: args[2]) else {
    print("usage: generate_poster.swift iphone|ipad|mac <capture.png> \"<headline>\" \"<subline>\" <out.png>")
    exit(1)
}
let kind = args[1]
let headline = args[3].replacingOccurrences(of: "|", with: "\n")
let subline = args[4]

struct Layout {
    var size: NSSize
    var headlineSize: CGFloat, sublineSize: CGFloat
    var textTop: CGFloat          // distance from the top edge to the headline
    var textWidth: CGFloat
    var deviceWidth: CGFloat      // width of the framed screen
    var deviceTop: CGFloat        // distance from the top edge to the device
    var bezel: CGFloat, corner: CGFloat
}

let layout: Layout
switch kind {
case "iphone":
    layout = Layout(size: NSSize(width: 1320, height: 2868), headlineSize: 112, sublineSize: 50,
                    textTop: 170, textWidth: 1120, deviceWidth: 1010, deviceTop: 640, bezel: 22, corner: 130)
case "ipad":
    layout = Layout(size: NSSize(width: 2064, height: 2752), headlineSize: 132, sublineSize: 60,
                    textTop: 170, textWidth: 1700, deviceWidth: 1560, deviceTop: 600, bezel: 30, corner: 90)
default:
    layout = Layout(size: NSSize(width: 2880, height: 1800), headlineSize: 104, sublineSize: 50,
                    textTop: 100, textWidth: 2400, deviceWidth: 2000, deviceTop: 400, bezel: 0, corner: 24)
}
let W = layout.size.width, H = layout.size.height

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Background: the same blue as the app icon and the product-page header.
NSGradient(starting: rgb(76, 111, 255), ending: rgb(36, 52, 170))!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -55)

// Headline and subline, centred. AppKit's origin is bottom-left.
let para = NSMutableParagraphStyle()
para.alignment = .center
para.lineHeightMultiple = 0.95
let head = NSAttributedString(string: headline, attributes: [
    .font: NSFont.systemFont(ofSize: layout.headlineSize, weight: .bold),
    .foregroundColor: NSColor.white,
    .paragraphStyle: para,
    .kern: -1.5,
])
let textX = (W - layout.textWidth) / 2
let headBounds = head.boundingRect(with: NSSize(width: layout.textWidth, height: 2000),
                                   options: [.usesLineFragmentOrigin, .usesFontLeading])
var cursor = H - layout.textTop - ceil(headBounds.height)
head.draw(with: NSRect(x: textX, y: cursor, width: layout.textWidth, height: ceil(headBounds.height)),
          options: [.usesLineFragmentOrigin, .usesFontLeading])

if !subline.isEmpty {
    let sub = NSAttributedString(string: subline, attributes: [
        .font: NSFont.systemFont(ofSize: layout.sublineSize, weight: .medium),
        .foregroundColor: rgb(255, 255, 255, 0.82),
        .paragraphStyle: para,
    ])
    let subBounds = sub.boundingRect(with: NSSize(width: layout.textWidth, height: 1000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
    cursor -= ceil(subBounds.height) + layout.headlineSize * 0.28
    sub.draw(with: NSRect(x: textX, y: cursor, width: layout.textWidth, height: ceil(subBounds.height)),
             options: [.usesLineFragmentOrigin, .usesFontLeading])
}

// The device: a dark rounded frame with the capture clipped inside it. On
// the phone and tablet it runs off the bottom edge; the Mac window is shown whole.
let screenW = layout.deviceWidth
let screenH = screenW * capture.size.height / capture.size.width
var deviceTop = layout.deviceTop
if kind == "mac" {
    // Fit the whole window under the text.
    let available = H - deviceTop - 90
    if screenH > available {
        let s = available / screenH
        let w = screenW * s
        drawDevice(width: w, height: available, top: deviceTop)
    } else {
        drawDevice(width: screenW, height: screenH, top: deviceTop)
    }
} else {
    drawDevice(width: screenW, height: screenH, top: deviceTop)
}

func drawDevice(width: CGFloat, height: CGFloat, top: CGFloat) {
    let b = layout.bezel
    let frame = NSRect(x: (W - width) / 2 - b, y: H - top - height - b, width: width + 2 * b, height: height + 2 * b)
    let screen = frame.insetBy(dx: b, dy: b)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.38)
    shadow.shadowBlurRadius = 70
    shadow.shadowOffset = NSSize(width: 0, height: -26)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    (b > 0 ? rgb(16, 18, 28) : NSColor.white).setFill()
    NSBezierPath(roundedRect: frame, xRadius: layout.corner + b, yRadius: layout.corner + b).fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: screen, xRadius: layout.corner, yRadius: layout.corner).addClip()
    capture.draw(in: screen, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[5]))
print("wrote \(args[5])")
