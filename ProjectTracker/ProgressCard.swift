import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// The picture shared from the Share Progress sheet. Always drawn light, at
/// a fixed width and text size, so it looks the same whichever device made it.
struct ProgressCardView: View {
    let report: ProgressReport

    /// Width of the card in points; the PNG is rendered at twice this.
    static let width: CGFloat = 540
    /// Longest stage list on the card; the rest are summed up in one line.
    static let maxStages = 10

    private let ink = Color(white: 0.1)
    private let muted = Color(white: 0.42)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(report.projectName)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let topic = report.topic {
                    Text(topic)
                        .font(.system(size: 15))
                        .foregroundStyle(muted)
                        .lineLimit(2)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(report.progressText)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ink)
                    Spacer()
                    if let grade = report.overallGrade {
                        Text("Grade so far \(ProgressReport.percentText(grade))")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(ink)
                    }
                }
                progressBar
            }

            nextUp

            VStack(alignment: .leading, spacing: 9) {
                ForEach(report.rows.prefix(Self.maxStages)) { row in
                    stageLine(row)
                }
                if report.rows.count > Self.maxStages {
                    let more = report.rows.count - Self.maxStages
                    Text("and \(more) more \(more == 1 ? "stage" : "stages")")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                }
            }
            .padding(.top, 2)

            Text("Updated \(report.generatedAt.formatted(date: .long, time: .omitted))")
                .font(.system(size: 12))
                .foregroundStyle(muted)
                .padding(.top, 4)
        }
        .padding(30)
        .frame(width: Self.width, alignment: .leading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.9))
                Capsule().fill(Color.green)
                    .frame(width: geo.size.width * report.fractionDone)
            }
        }
        .frame(height: 10)
    }

    @ViewBuilder
    private var nextUp: some View {
        if let title = report.nextStageTitle {
            VStack(alignment: .leading, spacing: 4) {
                Text("Next up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(muted)
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let due = report.nextStageDueText {
                    Text(due)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(statusColor(report.nextStageStatus ?? .queued))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if report.allDone {
            Text("Every stage is done.")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ink)
        }
    }

    private func stageLine(_ row: ProgressReport.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(statusColor(row.status))
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(row.title)
                .font(.system(size: 14, weight: row.isDone ? .regular : .medium))
                .foregroundStyle(row.isDone ? muted : ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(trailingText(row))
                .font(.system(size: 13))
                .foregroundStyle(row.status == .blocked ? statusColor(.blocked) : muted)
                .fixedSize()
        }
    }

    private func trailingText(_ row: ProgressReport.Row) -> String {
        if row.isDone { return "Done" }
        guard let deadline = row.deadline else { return row.status.label }
        let date = deadline.formatted(.dateTime.day().month(.abbreviated))
        return row.status == .blocked ? "Overdue, \(date)" : date
    }

    private func statusColor(_ status: StageStatus) -> Color {
        switch status {
        case .passed:  return Color(red: 0.20, green: 0.62, blue: 0.32)
        case .running: return Color(red: 0.90, green: 0.50, blue: 0.0)
        case .blocked: return Color(red: 0.84, green: 0.18, blue: 0.16)
        case .queued:  return Color(white: 0.62)
        }
    }
}

enum ProgressCardImage {
    enum ImageError: Error { case couldNotRender, couldNotWrite }

    /// Renders the card at 2x into a CGImage.
    static func render(_ report: ProgressReport) -> CGImage? {
        let renderer = ImageRenderer(content:
            ProgressCardView(report: report)
                .environment(\.dynamicTypeSize, .large)
        )
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(width: ProgressCardView.width, height: nil)
        renderer.isOpaque = true
        return renderer.cgImage
    }

    /// Renders the card to a PNG in the temporary directory and returns its URL.
    static func writeFile(for report: ProgressReport) throws -> (url: URL, image: CGImage) {
        guard let image = render(report) else { throw ImageError.couldNotRender }
        let url = try ProgressShareFiles.url(named: "\(report.fileStem) progress.png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw ImageError.couldNotWrite }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ImageError.couldNotWrite }
        return (url, image)
    }
}
