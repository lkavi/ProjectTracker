import SwiftUI

/// Sheet for sharing progress: a picture card and a one-page PDF report.
struct ShareProgressView: View {
    @Environment(ProjectsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project

    @State private var pictureURL: URL?
    @State private var pdfURL: URL?
    @State private var preview: CGImage?
    @State private var failed = false

    /// The latest copy of the project, in case it changed while the sheet was open.
    private var current: Project {
        model.projects.first { $0.id == project.id } ?? project
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 18) {
                    cardPreview
                    buttons
                    Text("The PDF report lists every stage with its deadline, status, finish date, weight and mark.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
        }
        .background(Color.appWindowBackground)
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 580, minHeight: 620, idealHeight: 760)
        #endif
        .task { makeFiles() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-progress-sheet")
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Share Progress")
                    .font(.title2.bold())
                Text("Send a picture or a PDF report to your supervisor.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("Done") { dismiss() }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("share-progress-done-button")
        }
        .padding(20)
    }

    @ViewBuilder
    private var cardPreview: some View {
        if let preview {
            Image(decorative: preview, scale: 2)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 420)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                .accessibilityElement()
                .accessibilityLabel("Progress picture for \(current.definition.name)")
                .accessibilityIdentifier("progress-card-preview")
        } else if failed {
            Text("The picture and report couldn't be made. Close this sheet and try again.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: 420)
                .card()
        } else {
            ProgressView()
                .frame(maxWidth: 420, minHeight: 200)
        }
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { pictureButton; pdfButton }
            VStack(spacing: 10) {
                pictureButton.frame(maxWidth: .infinity)
                pdfButton.frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 420)
        }
    }

    @ViewBuilder
    private var pictureButton: some View {
        if let pictureURL, let preview {
            ShareLink(item: pictureURL,
                      preview: SharePreview("\(current.definition.name) progress",
                                            image: Image(decorative: preview, scale: 2))) {
                Text("Share picture").frame(minWidth: 150)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("share-picture-button")
        } else {
            Button {} label: { Text("Share picture").frame(minWidth: 150) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(true)
                .accessibilityIdentifier("share-picture-button")
        }
    }

    @ViewBuilder
    private var pdfButton: some View {
        if let pdfURL {
            ShareLink(item: pdfURL,
                      preview: SharePreview("\(current.definition.name) progress report")) {
                Text("Share PDF report").frame(minWidth: 150)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("share-pdf-button")
        } else {
            Button {} label: { Text("Share PDF report").frame(minWidth: 150) }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(true)
                .accessibilityIdentifier("share-pdf-button")
        }
    }

    private func makeFiles() {
        let report = ProgressReport(project: current,
                                    records: model.records(for: project.id),
                                    daysEarly: ProgressStore.loadBufferDays())
        do {
            let picture = try ProgressCardImage.writeFile(for: report)
            preview = picture.image
            pictureURL = picture.url
            pdfURL = try ProgressReportPDF.writeFile(for: report)
        } catch {
            failed = true
        }
    }
}
