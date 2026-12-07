import SwiftUI
import CoreText

// MARK: - Report data

/// Everything the progress card and the PDF report show, worked out once
/// from a project and its records.
struct ProgressReport {
    struct Row: Identifiable, Equatable {
        var id: UUID { stageID }
        let stageID: UUID
        let number: Int
        let title: String
        let deadline: Date?
        /// "HH:mm" when the stage has a due time.
        let dueTime: String?
        let status: StageStatus
        let isDone: Bool
        let finishedAt: Date?
        let weight: String?
        /// Mark as a percentage 0...100, when one is recorded.
        let mark: Double?
    }

    let projectName: String
    let topic: String?
    let generatedAt: Date
    let doneCount: Int
    let totalCount: Int
    let nextStageTitle: String?
    let nextStageDueText: String?
    let nextStageStatus: StageStatus?
    let rows: [Row]
    let gradeTarget: Double?
    /// Weighted grade so far, 0...100. Filled in by the grade maths; drawn only when set.
    var overallGrade: Double? = nil
    /// Points scored out of the points marked so far, of 100: "27.4 / 40".
    var gradeScore: String? = nil

    init(project: Project, records: ProjectRecords, daysEarly: Int, today: Date = Date()) {
        projectName = project.definition.name
        let topic = project.definition.topic?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.topic = (topic?.isEmpty ?? true) ? nil : topic
        generatedAt = today
        doneCount = project.passedStageCount
        totalCount = project.definition.stages.count
        gradeTarget = records.gradeTarget

        rows = project.definition.stages.enumerated().map { index, stage in
            let done = project.isStageDone(stage)
            let weight = stage.weight?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Row(stageID: stage.id,
                       number: index + 1,
                       title: stage.title,
                       deadline: stage.deadlineDate,
                       dueTime: records.dueTime(for: stage.id),
                       status: stage.status(done: done, daysEarly: daysEarly, today: today),
                       isDone: done,
                       finishedAt: done ? records.completionDate(for: stage.id) : nil,
                       weight: (weight?.isEmpty ?? true) ? nil : weight,
                       mark: records.mark(for: stage.id))
        }

        if let next = project.definition.stages.first(where: { !project.isStageDone($0) }) {
            nextStageTitle = next.title
            nextStageDueText = next.dueText(from: today)
            nextStageStatus = next.status(done: false, daysEarly: daysEarly, today: today)
        } else {
            nextStageTitle = nil
            nextStageDueText = nil
            nextStageStatus = nil
        }

        let grades = GradeMath.summary(for: project, records: records)
        overallGrade = grades?.averageSoFar
        gradeScore = grades?.scoreText
    }

    var allDone: Bool { totalCount > 0 && doneCount == totalCount }

    var fractionDone: Double { totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount) }

    /// "3 of 8 stages done"
    var progressText: String {
        "\(doneCount) of \(totalCount) \(totalCount == 1 ? "stage" : "stages") done"
    }

    /// "3 of 8 stages done. Next: Literature review, due in 5 days."
    var summaryLine: String {
        if totalCount == 0 { return "No stages yet." }
        if allDone { return "All \(totalCount) \(totalCount == 1 ? "stage is" : "stages are") done." }
        guard let title = nextStageTitle, let due = nextStageDueText else { return progressText + "." }
        return "\(progressText). Next: \(title), \(due.prefix(1).lowercased() + due.dropFirst())."
    }

    static func percentText(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + "%"
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// File name safe version of the project name.
    var fileStem: String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let cleaned = projectName.components(separatedBy: bad).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Project" : String(cleaned.prefix(80))
    }
}

// MARK: - Files

enum ProgressShareFiles {
    /// Folder in the temporary directory that holds the files being shared.
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ProgressShare", isDirectory: true)
    }

    static func url(named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        return url
    }
}

// MARK: - PDF

/// A4 progress report drawn with Core Graphics and Core Text, so the same
/// code runs on iOS and macOS. Continues onto more pages when the stage
/// table does not fit on one.
enum ProgressReportPDF {
    static let pageSize = CGSize(width: 595.28, height: 841.89)
    static let margin: CGFloat = 48
    private static let footerHeight: CGFloat = 24
    private static let cellPadding: CGFloat = 6

    enum PDFError: Error { case couldNotCreateContext }

    /// Writes the report to a PDF in the temporary directory and returns its URL.
    static func writeFile(for report: ProgressReport) throws -> URL {
        let url = try ProgressShareFiles.url(named: "\(report.fileStem) progress report.pdf")
        try data(for: report).write(to: url, options: .atomic)
        return url
    }

    static func data(for report: ProgressReport) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw PDFError.couldNotCreateContext
        }
        let plan = paginate(report)
        for (pageIndex, rowRange) in plan.pages.enumerated() {
            ctx.beginPDFPage(nil)
            var top = margin
            if pageIndex == 0 {
                top = drawHeader(report, in: ctx, top: top)
            } else {
                top += draw(Style.text("\(report.projectName) (continued)", .heading), in: ctx,
                            x: margin, top: top, width: contentWidth) + 12
            }
            top = drawTableHeader(in: ctx, top: top)
            for index in rowRange {
                top = drawRow(report.rows[index], height: plan.rowHeights[index], in: ctx, top: top)
            }
            drawFooter(page: pageIndex + 1, of: plan.pages.count, in: ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    /// Number of pages the report takes.
    static func pageCount(for report: ProgressReport) -> Int { paginate(report).pages.count }

    // MARK: Layout

    private static var contentWidth: CGFloat { pageSize.width - 2 * margin }
    private static var bottomLimit: CGFloat { pageSize.height - margin - footerHeight }

    private struct Column {
        let title: String
        let width: CGFloat
    }

    /// Stage, Deadline, Status, Finished, Weight, Mark. Widths add up to the content width.
    private static var columns: [Column] {
        let fixed: [CGFloat] = [80, 84, 76, 44, 40]
        let stage = contentWidth - fixed.reduce(0, +)
        return [Column(title: "Stage", width: stage),
                Column(title: "Deadline", width: fixed[0]),
                Column(title: "Status", width: fixed[1]),
                Column(title: "Finished", width: fixed[2]),
                Column(title: "Weight", width: fixed[3]),
                Column(title: "Mark", width: fixed[4])]
    }

    private static func cells(for row: ProgressReport.Row) -> [String] {
        var deadline = row.deadline.map { ProgressReport.shortDate($0) } ?? "No deadline"
        if row.deadline != nil, let time = row.dueTime { deadline += ", \(time)" }
        return ["\(row.number). \(row.title)",
                deadline,
                row.status.label,
                row.finishedAt.map { ProgressReport.shortDate($0) } ?? "",
                row.weight ?? "",
                row.mark.map { ProgressReport.percentText($0) } ?? ""]
    }

    private static func rowHeight(_ row: ProgressReport.Row) -> CGFloat {
        let cols = columns
        var tallest: CGFloat = 0
        for (i, text) in cells(for: row).enumerated() {
            let style: Style = i == 0 ? .cellStrong : .cell
            let indent: CGFloat = i == 2 ? 11 : 0   // room for the status dot
            tallest = max(tallest, height(Style.text(text, style), width: cols[i].width - 2 * cellPadding - indent))
        }
        return tallest + 2 * cellPadding
    }

    private struct Plan {
        var pages: [Range<Int>]
        var rowHeights: [CGFloat]
    }

    private static func paginate(_ report: ProgressReport) -> Plan {
        let heights = report.rows.map { rowHeight($0) }
        let tableHeader = tableHeaderHeight
        let firstTop = margin + headerHeight(report) + tableHeader
        let laterTop = margin + height(Style.text("\(report.projectName) (continued)", .heading), width: contentWidth)
            + 12 + tableHeader

        var pages: [Range<Int>] = []
        var start = 0
        var y = firstTop
        for (i, h) in heights.enumerated() {
            // A row taller than a whole page still goes on its own page.
            if y + h > bottomLimit && i > start {
                pages.append(start..<i)
                start = i
                y = laterTop
            }
            y += h
        }
        pages.append(start..<heights.count)
        return Plan(pages: pages, rowHeights: heights)
    }

    // MARK: Drawing

    private static func headerLines(_ report: ProgressReport) -> [(String, Style, CGFloat)] {
        var lines: [(String, Style, CGFloat)] = []
        lines.append((report.projectName, .title, 4))
        if let topic = report.topic { lines.append((topic, .body, 4)) }
        lines.append(("Progress report, \(report.generatedAt.formatted(date: .long, time: .omitted))", .secondary, 14))
        lines.append((report.summaryLine, .bodyStrong, 4))
        if let score = report.gradeScore {
            lines.append(("Scored so far: \(score), out of 100", .body, 4))
        }
        if let target = report.gradeTarget {
            lines.append(("Aiming for: \(ProgressReport.percentText(target))", .body, 4))
        }
        return lines
    }

    private static let progressBarHeight: CGFloat = 8

    private static func headerHeight(_ report: ProgressReport) -> CGFloat {
        var total: CGFloat = 0
        for (text, style, gap) in headerLines(report) {
            total += height(Style.text(text, style), width: contentWidth) + gap
        }
        return total + 6 + progressBarHeight + 22
    }

    private static func drawHeader(_ report: ProgressReport, in ctx: CGContext, top: CGFloat) -> CGFloat {
        var y = top
        for (text, style, gap) in headerLines(report) {
            y += draw(Style.text(text, style), in: ctx, x: margin, top: y, width: contentWidth) + gap
        }
        y += 6
        // Progress bar.
        let track = rect(x: margin, top: y, width: contentWidth, height: progressBarHeight)
        ctx.setFillColor(Palette.track)
        ctx.addPath(CGPath(roundedRect: track, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.fillPath()
        if report.fractionDone > 0 {
            let fill = rect(x: margin, top: y, width: contentWidth * report.fractionDone, height: progressBarHeight)
            ctx.setFillColor(Palette.green)
            ctx.addPath(CGPath(roundedRect: fill, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.fillPath()
        }
        return y + progressBarHeight + 22
    }

    private static var tableHeaderHeight: CGFloat {
        height(Style.text("Stage", .columnHeader), width: 100) + 2 * cellPadding
    }

    private static func drawTableHeader(in ctx: CGContext, top: CGFloat) -> CGFloat {
        let h = tableHeaderHeight
        ctx.setFillColor(Palette.headerFill)
        ctx.fill(rect(x: margin, top: top, width: contentWidth, height: h))
        var x = margin
        for column in columns {
            draw(Style.text(column.title, .columnHeader), in: ctx,
                 x: x + cellPadding, top: top + cellPadding, width: column.width - 2 * cellPadding)
            x += column.width
        }
        return top + h
    }

    private static func drawRow(_ row: ProgressReport.Row, height h: CGFloat, in ctx: CGContext, top: CGFloat) -> CGFloat {
        var x = margin
        for (i, text) in cells(for: row).enumerated() {
            let width = columns[i].width
            var textX = x + cellPadding
            if i == 2 {
                // Status dot in the status colour.
                let font = Style.status.font
                let lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font)
                let dot = rect(x: textX, top: top + cellPadding + lineHeight / 2 - 3, width: 6, height: 6)
                ctx.setFillColor(Palette.color(for: row.status))
                ctx.fillEllipse(in: dot)
                textX += 11
            }
            let style: Style = i == 0 ? .cellStrong : (i == 2 ? .status : .cell)
            draw(Style.text(text, style), in: ctx, x: textX, top: top + cellPadding,
                 width: width - (textX - x) - cellPadding)
            x += width
        }
        // Row divider.
        ctx.setStrokeColor(Palette.rule)
        ctx.setLineWidth(0.5)
        let y = pageSize.height - (top + h)
        ctx.move(to: CGPoint(x: margin, y: y))
        ctx.addLine(to: CGPoint(x: margin + contentWidth, y: y))
        ctx.strokePath()
        return top + h
    }

    private static func drawFooter(page: Int, of total: Int, in ctx: CGContext) {
        let top = pageSize.height - margin - 12
        draw(Style.text("Made with Project Tracker", .footer), in: ctx, x: margin, top: top, width: contentWidth / 2)
        let pageText = Style.text("Page \(page) of \(total)", .footer, alignment: .right)
        draw(pageText, in: ctx, x: margin + contentWidth / 2, top: top, width: contentWidth / 2)
    }

    // MARK: Core Text helpers (all positions measured from the top of the page)

    private static func rect(x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: x, y: pageSize.height - top - height, width: width, height: height)
    }

    private static func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        guard text.length > 0 else { return 0 }
        let setter = CTFramesetterCreateWithAttributedString(text as CFAttributedString)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(location: 0, length: 0), nil,
            CGSize(width: max(width, 1), height: .greatestFiniteMagnitude), nil)
        return ceil(size.height)
    }

    /// Draws wrapped text with its top-left corner at (x, top). Returns the height used.
    @discardableResult
    private static func draw(_ text: NSAttributedString, in ctx: CGContext,
                             x: CGFloat, top: CGFloat, width: CGFloat) -> CGFloat {
        let h = height(text, width: width)
        guard h > 0 else { return 0 }
        let setter = CTFramesetterCreateWithAttributedString(text as CFAttributedString)
        let path = CGPath(rect: rect(x: x, top: top, width: width, height: h + 1), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
        return h
    }

    // MARK: Styles

    private enum Style {
        case title, heading, body, bodyStrong, secondary, columnHeader, cell, cellStrong, status, footer

        var font: CTFont {
            switch self {
            case .title:        return font(.emphasizedSystem, 22)
            case .heading:      return font(.emphasizedSystem, 15)
            case .body:         return font(.system, 11.5)
            case .bodyStrong:   return font(.emphasizedSystem, 11.5)
            case .secondary:    return font(.system, 10.5)
            case .columnHeader: return font(.emphasizedSystem, 9.5)
            case .cell:         return font(.system, 9.5)
            case .cellStrong:   return font(.emphasizedSystem, 9.5)
            case .status:       return font(.system, 9.5)
            case .footer:       return font(.system, 8.5)
            }
        }

        var color: CGColor {
            switch self {
            case .secondary, .columnHeader, .footer: return Palette.secondaryText
            default: return Palette.text
            }
        }

        private func font(_ type: CTFontUIFontType, _ size: CGFloat) -> CTFont {
            CTFontCreateUIFontForLanguage(type, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        }

        static func text(_ string: String, _ style: Style, alignment: CTTextAlignment = .left) -> NSAttributedString {
            var align = alignment
            let paragraph = withUnsafeBytes(of: &align) { raw -> CTParagraphStyle in
                var setting = CTParagraphStyleSetting(spec: .alignment,
                                                      valueSize: MemoryLayout<CTTextAlignment>.size,
                                                      value: raw.baseAddress!)
                return CTParagraphStyleCreate(&setting, 1)
            }
            return NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): style.font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): style.color,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
            ])
        }
    }

    private enum Palette {
        static let text = CGColor(gray: 0.1, alpha: 1)
        static let secondaryText = CGColor(gray: 0.42, alpha: 1)
        static let rule = CGColor(gray: 0.82, alpha: 1)
        static let headerFill = CGColor(gray: 0.95, alpha: 1)
        static let track = CGColor(gray: 0.9, alpha: 1)
        static let green = CGColor(red: 0.20, green: 0.66, blue: 0.33, alpha: 1)
        static let orange = CGColor(red: 0.95, green: 0.55, blue: 0.05, alpha: 1)
        static let red = CGColor(red: 0.86, green: 0.20, blue: 0.18, alpha: 1)
        static let gray = CGColor(gray: 0.6, alpha: 1)

        static func color(for status: StageStatus) -> CGColor {
            switch status {
            case .passed:  return green
            case .running: return orange
            case .blocked: return red
            case .queued:  return gray
            }
        }
    }
}
