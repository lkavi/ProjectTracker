import SwiftUI

/// Word count target and progress for a stage, on its card.
///
/// Kept cheap because it's built for every expanded stage: plain text and a
/// progress bar only. Number fields and the chart live in sheets.
struct StageWritingRow: View {
    @Environment(ProjectsModel.self) private var model
    let stage: ProjectStage
    /// Set by the card's More menu to open the target sheet.
    @Binding var targetRequested: Bool

    private enum Sheet: String, Identifiable {
        case setTarget, logWords, log
        var id: String { rawValue }
    }

    @State private var sheet: Sheet?
    /// Read once when the filled block appears, not on every render.
    @State private var bufferDays: Int?

    var body: some View {
        let records = model.activeRecords
        let target = records.wordTarget(for: stage.id)
        Group {
            if let target, target > 0 {
                filled(target: target, entries: records.wordEntries(for: stage.id))
            }
        }
        .onChange(of: targetRequested) { _, requested in
            guard requested else { return }
            targetRequested = false
            sheet = .setTarget
        }
        .onAppear {
            // Store screenshots: open the writing log of the stage being written.
            if UITestSupport.scene == "writing", let target, target > 0,
               model.active?.isStageDone(stage) == false,
               !records.wordEntries(for: stage.id).isEmpty {
                sheet = .log
            }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .setTarget:
                WordNumberSheet(
                    title: "Word Target",
                    fieldLabel: "Words",
                    footer: "How many words this stage should come to, for example 8000 for a chapter.",
                    initial: target,
                    onSave: { value in
                        model.mutateActiveRecords { $0.setWordTarget(value > 0 ? value : nil, for: stage.id) }
                    }
                )
            case .logWords:
                WordNumberSheet(
                    title: "Log Words",
                    fieldLabel: "Total words",
                    footer: "The stage's total so far, not just today's words. A lower number than last time is fine if you cut text.",
                    saveTitle: "Log",
                    initial: records.wordEntries(for: stage.id).last?.count,
                    onSave: { value in
                        model.mutateActiveRecords { $0.logWords(value, for: stage.id) }
                    }
                )
            case .log:
                WritingLogView(stage: stage, bufferDays: bufferDays ?? ProgressStore.loadBufferDays())
            }
        }
    }

    private func filled(target: Int, entries: [WordEntry]) -> some View {
        let words = entries.last?.count ?? 0
        let fraction = WritingMath.progress(words: words, target: target)
        let summary = entries.isEmpty
            ? "Nothing logged yet · Target \(WritingMath.words(target))"
            : "\(words.formatted()) of \(WritingMath.words(target))"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button { sheet = .log } label: {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the word log and target")
                .accessibilityIdentifier("word-log-open-button")
                Spacer(minLength: 4)
                Button("Log words") { sheet = .logWords }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("log-words-button")
            }
            ProgressView(value: fraction)
                .tint(fraction >= 1 ? .green : .accentColor)
                .accessibilityLabel("Words written")
                .accessibilityValue("\(words.formatted()) of \(target.formatted())")
                .accessibilityIdentifier("word-progress")
            if let bufferDays {
                Text(guidanceSentence(words: words, target: target, bufferDays: bufferDays))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
        .onAppear {
            if bufferDays == nil { bufferDays = ProgressStore.loadBufferDays() }
        }
    }

    private func guidanceSentence(words: Int, target: Int, bufferDays: Int) -> String {
        WritingMath.sentence(for: WritingMath.guidance(
            words: words, target: target,
            targetDate: stage.targetDate(daysEarly: bufferDays),
            deadline: stage.deadlineDate,
            today: Date()
        ))
    }
}
