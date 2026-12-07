import SwiftUI
import UniformTypeIdentifiers

struct StageNotesView: View {
    let stageKey: String
    @State private var record: StageRecord
    @State private var lastSaved: StageRecord
    @State private var pendingSave: Task<Void, Never>?
    @State private var showFilePicker = false
    @State private var pendingPickIsFinal = false
    @Environment(\.scenePhase) private var scenePhase

    init(stageKey: String) {
        self.stageKey = stageKey
        let loaded = ArtifactsStore.load(stageKey: stageKey)
        _record = State(initialValue: loaded)
        _lastSaved = State(initialValue: loaded)
    }

    private var drafts: [StageFile] { record.files.filter { !$0.isFinal } }
    private var finals: [StageFile] { record.files.filter { $0.isFinal } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider().padding(.vertical, 2)

            sectionLabel("Notes")
            notesEditor

            HStack(alignment: .firstTextBaseline) {
                sectionLabel("PDFs")
                Spacer(minLength: 8)
                addFileMenu
            }
            ForEach(finals) { file in fileRow(file: file, isFinal: true) }
            ForEach(drafts) { file in fileRow(file: file, isFinal: false) }
        }
        .padding(.top, 6)
        .onAppear { reloadFromCloud() }
        .onDisappear { saveNow() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveNow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .iCloudContainerReady)) { _ in
            reloadFromCloud()
        }
        .onReceive(NotificationCenter.default.publisher(for: .iCloudFilesChanged)) { _ in
            reloadFromCloud()
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf]) { result in
            guard let url = try? result.get() else { return }
            _ = url.startAccessingSecurityScopedResource()
            defer { url.stopAccessingSecurityScopedResource() }
            let name = url.deletingPathExtension().lastPathComponent
            if let file = ArtifactsStore.addFile(from: url, name: name,
                                                   isFinal: pendingPickIsFinal,
                                                   stageKey: stageKey) {
                record.files.append(file)
                saveNow()
            }
        }
    }

    // MARK: - Saving (debounced)

    /// Typing saves after a one-second pause instead of on every keystroke.
    /// Each save writes the notes file to iCloud Drive and rebuilds the widget
    /// snapshots, and WidgetKit's daily refresh budget is small. Pending edits
    /// are flushed when the view goes away, the app leaves the foreground, or
    /// a synced copy is about to be merged in.
    private func scheduleSave() {
        guard record != lastSaved else { return }
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            pendingSave = nil
            saveNow()
        }
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard record != lastSaved else { return }
        lastSaved = record
        ArtifactsStore.save(record)
    }

    /// Refreshes from iCloud when synced data arrives. Local edits are flushed
    /// first so a remote copy never overwrites unsaved typing (last writer wins).
    private func reloadFromCloud() {
        saveNow()
        let fresh = ArtifactsStore.load(stageKey: stageKey, forceReload: true)
        if fresh != record {
            lastSaved = fresh
            record = fresh
        }
    }

    // MARK: - Sub-views

    private var notesEditor: some View {
        InlineNotesEditor(
            text: $record.notes,
            placeholder: "Add notes for this stage…",
            onEdit: { scheduleSave() },
            onCommit: { saveNow() }
        )
    }

    private func fileRow(file: StageFile, isFinal: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isFinal ? "doc.text.fill" : "doc.text")
                .foregroundStyle(isFinal ? Color.green : Color.secondary)
                .font(.callout)

            TextField("Name", text: nameBinding(for: file))
                .textFieldStyle(.plain)
                .font(.callout)

            if isFinal {
                Text("Final")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Spacer()

            openFileControl(file: file)

            Button(role: .destructive) { deleteFile(file) } label: {
                Image(systemName: "trash").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.appWindowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder
    private func openFileControl(file: StageFile) -> some View {
        #if os(macOS)
        Button("Open") { openFile(file) }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .font(.caption)
        #else
        ShareLink(item: ArtifactsStore.fileURL(stageKey: stageKey, filename: file.filename)) {
            Text("Share")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        #endif
    }

    /// One Add control for both kinds of PDF. The final submission is
    /// offered only while the stage has none.
    private var addFileMenu: some View {
        Menu {
            Button { pickPDF(isFinal: false) } label: { Label("Draft PDF", systemImage: "doc.text") }
            if finals.isEmpty {
                Button { pickPDF(isFinal: true) } label: { Label("Final Submission PDF", systemImage: "doc.text.fill") }
            }
        } label: {
            Label("Add", systemImage: "plus")
                .font(.caption.weight(.semibold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Add a PDF")
        .accessibilityIdentifier("add-pdf-menu")
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.appLabelBold)
            .foregroundStyle(.secondary)
    }

    // MARK: - Helpers

    private func nameBinding(for file: StageFile) -> Binding<String> {
        Binding(
            get: { file.name },
            set: { newName in
                guard let idx = record.files.firstIndex(where: { $0.id == file.id }) else { return }
                record.files[idx].name = newName
                scheduleSave()
            }
        )
    }

    private func pickPDF(isFinal: Bool) {
        pendingPickIsFinal = isFinal
        showFilePicker = true
    }

    #if os(macOS)
    private func openFile(_ file: StageFile) {
        NSWorkspace.shared.open(ArtifactsStore.fileURL(stageKey: stageKey, filename: file.filename))
    }
    #endif

    private func deleteFile(_ file: StageFile) {
        ArtifactsStore.deleteFile(file, stageKey: stageKey)
        record.files.removeAll { $0.id == file.id }
        saveNow()
    }
}
