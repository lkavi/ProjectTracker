import SwiftUI
import Charts

/// Word target, chart, log entries and writing streak for one stage.
/// Changes are kept in a draft and written when the person taps Done.
struct WritingLogView: View {
    @Environment(ProjectsModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let stage: ProjectStage
    let bufferDays: Int

    @State private var targetText: String = ""
    @State private var entries: [WordEntry] = []
    @State private var deletedIDs: Set<UUID> = []
    @State private var loaded = false

    private var target: Int? {
        guard let value = WordNumberSheet.parse(targetText), value > 0 else { return nil }
        return value
    }

    private var currentWords: Int { entries.last?.count ?? 0 }

    private var streak: Int {
        let all = model.activeRecords.wordLog.filter { !deletedIDs.contains($0.id) }
        return WritingMath.streak(entries: all, today: Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                targetSection
                progressSection
                entriesSection
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Writing")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .accessibilityIdentifier("writing-log-done-button")
                }
            }
            .keyboardDismissToolbar()
        }
        .onAppear(perform: load)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    // MARK: Sections

    private var targetSection: some View {
        Section {
            HStack {
                TextField("Word target", text: $targetText)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .accessibilityIdentifier("word-target-field")
                Text("words").foregroundStyle(.secondary)
            }
            if !targetText.isEmpty {
                Button("Remove target", role: .destructive) { targetText = "" }
                    .accessibilityIdentifier("remove-word-target-button")
            }
        } header: {
            Text(stage.title)
        } footer: {
            Text("Removing the target keeps the log below.")
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        if !entries.isEmpty || target != nil {
            Section("Progress") {
                if let target {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(currentWords.formatted()) of \(WritingMath.words(target))")
                            .font(.subheadline)
                        ProgressView(value: WritingMath.progress(words: currentWords, target: target))
                            .tint(currentWords >= target ? .green : .accentColor)
                        Text(WritingMath.sentence(for: WritingMath.guidance(
                            words: currentWords, target: target,
                            targetDate: stage.targetDate(daysEarly: bufferDays),
                            deadline: stage.deadlineDate, today: Date())))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                if entries.count >= 2 {
                    chart
                }
                if let text = WritingMath.streakText(streak) {
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("writing-streak")
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(entries) { entry in
                LineMark(x: .value("Date", entry.date, unit: .day),
                         y: .value("Words", entry.count))
                PointMark(x: .value("Date", entry.date, unit: .day),
                          y: .value("Words", entry.count))
                    .symbolSize(24)
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .frame(height: 160)
        .padding(.vertical, 6)
        .accessibilityIdentifier("word-chart")
    }

    @ViewBuilder
    private var entriesSection: some View {
        Section {
            if entries.isEmpty {
                Text("Nothing logged yet. Use Log words on the stage card to record your total.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(entries.enumerated().reversed()), id: \.element.id) { index, entry in
                    entryRow(entry, previous: index > 0 ? entries[index - 1].count : nil)
                }
                .onDelete { offsets in
                    // Rows are shown newest first.
                    let shown = Array(entries.reversed())
                    for offset in offsets { delete(shown[offset]) }
                }
            }
        } header: {
            Text("Log")
        } footer: {
            if !entries.isEmpty {
                Text("Each entry is the stage's total on that day.")
            }
        }
    }

    private func entryRow(_ entry: WordEntry, previous: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
            Spacer(minLength: 8)
            if let previous, previous != entry.count {
                let change = entry.count - previous
                Text(change > 0 ? "+\(change.formatted())" : change.formatted())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(WritingMath.words(entry.count))
                .monospacedDigit()
            #if os(macOS)
            Button { delete(entry) } label: {
                Image(systemName: "trash").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete entry")
            #endif
        }
        .contextMenu {
            Button("Delete Entry", role: .destructive) { delete(entry) }
        }
    }

    // MARK: Draft

    private func load() {
        guard !loaded else { return }
        loaded = true
        let records = model.activeRecords
        targetText = records.wordTarget(for: stage.id).map(String.init) ?? ""
        entries = records.wordEntries(for: stage.id)
    }

    private func delete(_ entry: WordEntry) {
        deletedIDs.insert(entry.id)
        entries.removeAll { $0.id == entry.id }
    }

    private func save() {
        let newTarget = target
        let removed = deletedIDs
        model.mutateActiveRecords { records in
            records.setWordTarget(newTarget, for: stage.id)
            if !removed.isEmpty { records.wordLog.removeAll { removed.contains($0.id) } }
        }
        dismiss()
    }
}
