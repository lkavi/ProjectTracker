import Foundation
#if os(macOS)
import AppKit
#endif

/// Hooks used only when the UI tests launch the app.
///
/// `--ui-testing` keeps every file in a scratch folder and skips iCloud, so
/// tests never touch real data. `--ui-testing-reset` additionally wipes that
/// folder and the app's preferences at launch, giving each test the same
/// first-run state. Both are no-ops in normal use.
enum UITestSupport {
    static let isActive = ProcessInfo.processInfo.arguments.contains("--ui-testing")
    private static let shouldReset = ProcessInfo.processInfo.arguments.contains("--ui-testing-reset")

    /// Apple Intelligence is off under UI tests so they don't depend on the
    /// device's model; `--ui-testing-ai` keeps it on for the on-device check.
    static let blocksAppleIntelligence = isActive
        && !ProcessInfo.processInfo.arguments.contains("--ui-testing-ai")

    /// Replaces the iCloud / Documents data folder while testing.
    static var dataRoot: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ProjectTrackerUITests", isDirectory: true)
    }

    /// `--open-tab=library` (or `pipeline`) chooses the tab shown at launch.
    /// Used by UI tests and for screenshots; ignored without `--ui-testing`.
    static var initialTab: AppTab? {
        guard isActive else { return nil }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--open-tab=") {
            switch arg.dropFirst("--open-tab=".count) {
            case "library":  return .library
            case "pipeline": return .pipeline
            case "overview": return .overview
            case "meetings": return .meetings
            default:         return nil
            }
        }
        return nil
    }

    /// `--open-settings` presents the Settings sheet right after launch.
    static var opensSettingsAtLaunch: Bool {
        isActive && ProcessInfo.processInfo.arguments.contains("--open-settings")
    }

    /// `--open-paste=<file>` opens the new-project paste sheet filled with that
    /// file's text. Used for store screenshots; ignored without `--ui-testing`.
    static var pasteTextAtLaunch: String? {
        guard isActive else { return nil }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--open-paste=") {
            return try? String(contentsOfFile: String(arg.dropFirst("--open-paste=".count)), encoding: .utf8)
        }
        return nil
    }

    /// `--window-size=1240x1000` sets the Mac window's content size at launch,
    /// for store screenshots; ignored without `--ui-testing`.
    static var windowSizeAtLaunch: CGSize? {
        guard isActive else { return nil }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--window-size=") {
            let parts = arg.dropFirst("--window-size=".count).split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { return CGSize(width: parts[0], height: parts[1]) }
        }
        return nil
    }

    /// `--scene=<name>` opens one particular screen right after launch, for
    /// store screenshots: `grades`, `writing`, `share`, `submissions` or
    /// `stage` (only the in-progress stage expanded, scrolled into view).
    /// Ignored without `--ui-testing`.
    static var scene: String? {
        guard isActive else { return nil }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--scene=") {
            return String(arg.dropFirst("--scene=".count))
        }
        return nil
    }

    #if os(macOS)
    /// `--capture-window=<file.png>` makes the Mac app draw its own window
    /// (and any sheet on it) into a PNG a few seconds after launch and then
    /// quit. Drawing in-process needs no screen recording permission.
    /// Ignored without `--ui-testing`.
    static var captureWindowPath: String? {
        guard isActive else { return nil }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--capture-window=") {
            return String(arg.dropFirst("--capture-window=".count))
        }
        return nil
    }

    /// `--appearance=light` (or `dark`) fixes the Mac app's appearance, so
    /// captures don't depend on the system setting. Ignored without `--ui-testing`.
    @MainActor
    static func applyAppearanceIfAsked() {
        guard isActive else { return }
        for arg in ProcessInfo.processInfo.arguments where arg.hasPrefix("--appearance=") {
            NSApp.appearance = NSAppearance(named: arg.hasSuffix("dark") ? .darkAqua : .aqua)
        }
    }

    @MainActor
    static func captureWindowIfAsked(after delay: TimeInterval = 4) {
        guard let path = captureWindowPath else { return }
        note("will capture to \(path)")
        // The toolbar strip is kept from before any scene scrolls, because content
        // scrolled under the toolbar draws straight through it in this kind of capture.
        var toolbarStrip: NSImage?
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let window = NSApp.windows.first(where: { $0.sheetParent == nil && $0.contentView != nil }) {
                toolbarStrip = render(window)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            defer { NSApp.terminate(nil) }
            let candidates = NSApp.windows.filter { $0.sheetParent == nil && $0.contentView != nil }
            if candidates.isEmpty { note("no windows (\(NSApp.windows.count) total)") }
            guard let window = candidates.first(where: { $0.isVisible }) ?? candidates.first,
                  let image = render(window) else { note("nothing to render"); return }
            let scale = window.backingScaleFactor
            let size = window.frame.size
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                       pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                       bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(origin: .zero, size: size))
            if let toolbarStrip, toolbarStrip.size == image.size {
                let strip = NSRect(x: 0, y: size.height - 52, width: size.width, height: 52)
                toolbarStrip.draw(in: strip, from: strip, operation: .copy, fraction: 1)
            }
            if let sheet = window.attachedSheet, let sheetImage = render(sheet) {
                NSColor(white: 0, alpha: 0.25).setFill()
                NSRect(origin: .zero, size: size).fill(using: .sourceOver)
                let origin = NSPoint(x: sheet.frame.minX - window.frame.minX, y: sheet.frame.minY - window.frame.minY)
                sheetImage.draw(in: NSRect(origin: origin, size: sheet.frame.size))
            }
            drawSelectedTabTitle(windowSize: size)
            NSGraphicsContext.restoreGraphicsState()
            do {
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            } catch {
                note("could not write \(path): \(error)")
            }
        }
    }

    /// Drawing the window in-process leaves the selected tab's pill empty
    /// (its label sits in a layer `cacheDisplay` doesn't reach), so the title
    /// is drawn back in at the pill's position in the tab bar.
    @MainActor
    private static func drawSelectedTabTitle(windowSize: NSSize) {
        let tabs: [(AppTab, String, CGFloat)] = [
            (.pipeline, "Stages", -115.5), (.overview, "Overview", -39), (.meetings, "Meetings", 39.5), (.library, "Library", 115),
        ]
        let selected = initialTab ?? .pipeline
        guard let (_, title, offset) = tabs.first(where: { $0.0 == selected }) else { return }
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: windowSize.width / 2 + offset - size.width / 2,
                              y: windowSize.height - 26 - size.height / 2))
    }

    /// Capture problems go to a small log in the temporary folder.
    private static func note(_ text: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ProjectTrackerCapture.log")
        let line = Data((text + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(line); try? handle.close()
        } else {
            try? line.write(to: url)
        }
    }

    @MainActor
    private static func render(_ window: NSWindow) -> NSImage? {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }
    #endif

    /// Call once at launch, before anything reads preferences or files.
    static func resetIfNeeded() {
        guard isActive, shouldReset else { return }
        try? FileManager.default.removeItem(at: dataRoot)
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        ProgressStore.defaults?.removePersistentDomain(forName: ProgressStore.appGroupID)
    }
}
