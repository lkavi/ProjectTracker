import SwiftUI
import UniformTypeIdentifiers

// MARK: - Library tab (references and submissions)

enum LibrarySegment: String, CaseIterable, Identifiable {
    case references, submissions
    var id: String { rawValue }
    var label: String { self == .references ? "References" : "Submissions" }
}

extension UTType {
    /// BibTeX files. Not a system type, so it is made from the extension.
    static var bibTeX: UTType { UTType(filenameExtension: "bib", conformingTo: .plainText) ?? .plainText }
}

struct ResearchView: View {
    @Environment(ProjectsModel.self) private var model
    @State private var items: [ResearchItem]
    @State private var lastSaved: [ResearchItem]
    @State private var pendingSave: Task<Void, Never>?
    @State private var showingAdd = false
    @State private var segment: LibrarySegment = UITestSupport.scene == "submissions" ? .submissions : .references
    @State private var filter = LibraryFilter()
    @State private var showingImport = false
    @State private var addingSubmission = false
    @State private var editingDetails: ResearchItem?
    @State private var pendingDelete: ResearchItem?
    #if os(iOS)
    @State private var exportFile: ExportFile?
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let loaded = ResearchStore.load()
        _items = State(initialValue: loaded)
        _lastSaved = State(initialValue: loaded)
    }

    // MARK: Derived

    /// Per-project filtering only makes sense with more than one project.
    private var showsProjects: Bool { model.projects.count > 1 }

    private var effectiveFilter: LibraryFilter {
        var f = filter
        if !showsProjects { f.scope = .allProjects }
        return f
    }

    private var filteredItems: [ResearchItem] {
        effectiveFilter.apply(to: items, activeProjectID: model.active?.id)
    }

    private var allTags: [String] { LibraryFilter.allTags(in: items) }

    private var countText: String {
        let total = "\(items.count) reference\(items.count == 1 ? "" : "s")"
        guard effectiveFilter.isActive else { return total }
        return "\(filteredItems.count) of \(total)"
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            macHeader
            #endif

            Picker("Show", selection: $segment) {
                ForEach(LibrarySegment.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("library-segment")
            .padding(.horizontal, contentPadding)
            .padding(.top, segmentTopPadding)
            .padding(.bottom, 8)

            switch segment {
            case .references:
                if items.isEmpty { emptyState } else { referenceList }
            case .submissions:
                SubmissionsView(addRequested: $addingSubmission)
            }
        }
        .background(Color.appWindowBackground)
        #if os(iOS)
        .navigationTitle("Library")
        .toolbar {
            if segment == .references {
                ToolbarItem(placement: .topBarTrailing) { bibTeXMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Reference")
                    .accessibilityIdentifier("add-reference-menu-button")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addingSubmission = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Submission")
                    .accessibilityIdentifier("add-submission-button")
                    .disabled(model.active == nil)
                }
            }
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
        }
        #endif
        .onChange(of: items) { scheduleSave() }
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
        .sheet(isPresented: $showingAdd) {
            AddResearchItemSheet { newItem in
                var item = newItem
                item.projectID = model.active?.id
                items.insert(item, at: 0)
                saveNow()
            }
        }
        .sheet(isPresented: $showingImport) {
            BibTeXImportSheet(existing: items, projectID: model.active?.id) { imported in
                items.insert(contentsOf: imported, at: 0)
                saveNow()
            }
        }
        .sheet(item: $editingDetails) { item in
            ResearchItemDetailsSheet(item: binding(for: item),
                                     projects: showsProjects ? model.projects : [])
        }
        .confirmationDialog(
            "Delete this reference?",
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { item in
            Button("Delete", role: .destructive) { deleteItem(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.filename == nil
                 ? "\"\(item.name)\" will be removed from your library."
                 : "\"\(item.name)\" and its PDF will be removed from your library.")
        }
    }

    // MARK: - Reference list

    /// On iOS a `List`, so rows get swipe actions; on macOS the original
    /// scroll view of cards, which handles editable rows of varying height
    /// better than a table.
    @ViewBuilder
    private var referenceList: some View {
        #if os(iOS)
        List {
            listRows
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        #else
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                listRows
            }
            .padding(.horizontal, contentPadding)
            .padding(.bottom, contentPadding)
        }
        #endif
    }

    @ViewBuilder
    private var listRows: some View {
        filterControls
            .libraryRow(top: 0)
        Text(countText)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .libraryRow(top: 2)
        if filteredItems.isEmpty {
            VStack(spacing: 8) {
                Text("Nothing matches")
                    .font(.headline)
                Text("Try a different search or filter.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Clear Filters") { filter = LibraryFilter() }
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .libraryRow()
        }
        ForEach(filteredItems) { item in
            ResearchItemCard(
                item: binding(for: item),
                allTags: allTags,
                projectName: projectName(for: item),
                onFilterTag: { filter.tag = $0 },
                onDelete: { pendingDelete = item },
                onEditDetails: { editingDetails = item }
            )
            .contextMenu { itemActions(item) }
            #if os(iOS)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { pendingDelete = item } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if item.status == .read {
                    Button { setStatus(.toRead, for: item) } label: {
                        Label("Mark To Read", systemImage: "book.closed")
                    }
                    .tint(.blue)
                } else {
                    Button { setStatus(.read, for: item) } label: {
                        Label("Mark Read", systemImage: "checkmark")
                    }
                    .tint(.green)
                }
            }
            #endif
            .libraryRow()
        }
    }

    @ViewBuilder
    private func itemActions(_ item: ResearchItem) -> some View {
        let b = binding(for: item)
        Picker("Status", selection: b.status) {
            ForEach(ReadingStatus.allCases) { Text($0.label).tag($0) }
        }
        if showsProjects {
            Picker("Project", selection: b.projectID) {
                Text("No project").tag(UUID?.none)
                ForEach(model.projects) { project in
                    Text(project.definition.name).tag(UUID?.some(project.id))
                }
            }
        }
        Button("Edit Details…") { editingDetails = item }
        Divider()
        Button("Delete", role: .destructive) { pendingDelete = item }
    }

    // MARK: - Filters

    private var filterControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchField
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    statusSegmented
                    Spacer(minLength: 0)
                    secondaryFilters
                }
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        statusSegmented
                        statusMenu
                    }
                    HStack(spacing: 12) { secondaryFilters }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search titles, authors, notes, tags", text: $filter.search)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .accessibilityIdentifier("library-search-field")
            if !filter.search.isEmpty {
                Button { filter.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.appControlBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var statusSegmented: some View {
        Picker("Status", selection: $filter.status) {
            Text("All").tag(ReadingStatus?.none)
            ForEach(ReadingStatus.allCases) { Text($0.label).tag(ReadingStatus?.some($0)) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("library-status-filter")
    }

    private var statusMenu: some View {
        Picker("Status", selection: $filter.status) {
            Text("All statuses").tag(ReadingStatus?.none)
            ForEach(ReadingStatus.allCases) { Text($0.label).tag(ReadingStatus?.some($0)) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("library-status-filter")
    }

    @ViewBuilder
    private var secondaryFilters: some View {
        if showsProjects {
            Picker("Projects", selection: $filter.scope) {
                ForEach(LibraryFilter.Scope.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("library-project-filter")
        }
        if !allTags.isEmpty || filter.tag != nil {
            Picker("Tag", selection: $filter.tag) {
                Text("Any tag").tag(String?.none)
                ForEach(allTags, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("library-tag-filter")
        }
    }

    // MARK: - BibTeX

    private var bibTeXMenu: some View {
        Menu {
            Button("Import BibTeX…") { showingImport = true }
                .accessibilityIdentifier("import-bibtex-button")
            Button(filter.isActive ? "Export Shown as BibTeX…" : "Export as BibTeX…") { exportBibTeX() }
                .disabled(filteredItems.isEmpty)
                .accessibilityIdentifier("export-bibtex-button")
        } label: {
            #if os(iOS)
            Image(systemName: "ellipsis.circle")
            #else
            Text("BibTeX")
            #endif
        }
        .accessibilityLabel("BibTeX import and export")
        .accessibilityIdentifier("bibtex-menu")
    }

    private func exportBibTeX() {
        let text = BibTeX.export(filteredItems)
        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.bibTeX]
        panel.nameFieldStringValue = "Library.bib"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                StorageErrors.shared.report("export the library", error: error)
            }
        }
        #else
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Library.bib")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportFile = ExportFile(url: url)
        } catch {
            StorageErrors.shared.report("export the library", error: error)
        }
        #endif
    }

    // MARK: - Helpers

    private func binding(for item: ResearchItem) -> Binding<ResearchItem> {
        Binding(
            get: { items.first { $0.id == item.id } ?? item },
            set: { newValue in
                guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
                items[idx] = newValue
            }
        )
    }

    private func setStatus(_ status: ReadingStatus, for item: ResearchItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].status = status
    }

    private func projectName(for item: ResearchItem) -> String? {
        guard showsProjects, let id = item.projectID else { return nil }
        return model.projects.first { $0.id == id }?.definition.name
    }

    /// Refreshes the list once the iCloud container resolves or synced files
    /// change (e.g. an item added on the Mac arriving on the iPhone). Local
    /// edits are flushed first so a synced copy never overwrites unsaved typing.
    private func reloadFromCloud() {
        saveNow()
        let fresh = ResearchStore.load()
        if fresh != items {
            lastSaved = fresh
            items = fresh
        }
    }

    // MARK: - Saving (debounced)

    /// Title, link and note edits save after a one-second pause instead of on
    /// every keystroke, so the index isn't rewritten in iCloud Drive per key.
    /// Structural changes (add, delete) and leaving the tab save immediately.
    private func scheduleSave() {
        guard items != lastSaved else { return }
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
        guard items != lastSaved else { return }
        lastSaved = items
        ResearchStore.save(items)
    }

    private var contentPadding: CGFloat {
        #if os(macOS)
        return 26
        #else
        return 16
        #endif
    }

    private var segmentTopPadding: CGFloat {
        #if os(macOS)
        return 0
        #else
        return 8
        #endif
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Library")
                    .font(.largeTitle.bold())
                Text(segment == .references
                     ? "\(items.count) reference\(items.count == 1 ? "" : "s")"
                     : (model.active.map { "Submissions for \($0.definition.name)" } ?? "Submissions"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if segment == .references {
                bibTeXMenu
                    .fixedSize()
                Button { showingAdd = true } label: {
                    Label("Add", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("add-reference-menu-button")
            } else {
                Button { addingSubmission = true } label: {
                    Label("Add", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.active == nil)
                .accessibilityIdentifier("add-submission-button")
            }
        }
        .padding(contentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.system(size: 44))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("No references yet")
                .font(.title3.bold())
            Text("Add papers, links, and notes to build your reference library.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Add First Reference") { showingAdd = true }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
            Button("Import BibTeX…") { showingImport = true }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("empty-import-bibtex-button")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func deleteItem(_ item: ResearchItem) {
        if let fn = item.filename { ResearchStore.deleteFile(filename: fn) }
        items.removeAll { $0.id == item.id }
        saveNow()
    }
}

#if os(iOS)
private struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}
#endif

private extension View {
    /// List row chrome on iOS (clear background, no separators, card spacing).
    /// Nothing on macOS, where rows sit in a stack.
    @ViewBuilder
    func libraryRow(top: CGFloat = 6) -> some View {
        #if os(iOS)
        self
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 6, trailing: 16))
        #else
        self
        #endif
    }
}

// MARK: - Research item card

extension ReadingStatus {
    var tint: Color {
        switch self {
        case .toRead:  return .blue
        case .reading: return .orange
        case .read:    return .green
        }
    }
}

struct ResearchItemCard: View {
    @Binding var item: ResearchItem
    var allTags: [String] = []
    /// Shown in the meta line when the library spans several projects.
    var projectName: String? = nil
    var onFilterTag: (String) -> Void = { _ in }
    let onDelete: () -> Void
    var onEditDetails: () -> Void = {}
    @Environment(\.openURL) private var openURL
    @State private var showFilePicker = false
    @State private var showNewTag = false
    @State private var newTag = ""

    private var metaLine: String {
        var parts = ["Added \(item.addedAt.formatted(date: .abbreviated, time: .omitted))"]
        if let projectName { parts.append(projectName) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title row
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    TextField("Title", text: $item.name, axis: .vertical)
                        .font(.title3.bold())
                        .textFieldStyle(.plain)
                        .lineLimit(1...4)
                    if !item.byline.isEmpty {
                        Text(item.byline)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text(metaLine)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                actionsMenu
            }

            LibraryTagFlow(spacing: 6) {
                statusMenu
                ForEach(item.tags, id: \.self) { tag in
                    Menu {
                        Button("Show Only \"\(tag)\"") { onFilterTag(tag) }
                        Button("Remove Tag", role: .destructive) { item.removeTag(tag) }
                    } label: {
                        TagCapsule(text: tag)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Tag \(tag)")
                }
                addTagControl
            }

            // Link row
            HStack(spacing: 8) {
                Image(systemName: "link").foregroundStyle(.secondary).font(.callout).frame(width: 18)
                    .accessibilityHidden(true)
                TextField("https://…", text: $item.link)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                if !item.link.isEmpty, let url = URL(string: item.link) {
                    Button("Open") { openURL(url) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // PDF row
            if let fn = item.filename {
                let pdfURL = ResearchStore.fileURL(filename: fn)
                HStack(spacing: 8) {
                    Image(systemName: "doc.text").foregroundStyle(.secondary).font(.callout)
                        .accessibilityHidden(true)
                    Text(item.fileDisplayName ?? "PDF")
                        .font(.callout).lineLimit(1)
                    Spacer()
                    openPDFControl(url: pdfURL)
                    Button(role: .destructive) {
                        ResearchStore.deleteFile(filename: fn)
                        item.filename = nil
                        item.fileDisplayName = nil
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityLabel("Remove PDF")
                }
                .padding(10)
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Button { showFilePicker = true } label: {
                    Label("Attach PDF", systemImage: "doc.badge.plus")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }

            // Notes
            InlineNotesEditor(text: $item.notes, placeholder: "Add notes…",
                              minHeight: 60, maxHeight: 160)
        }
        .padding(16)
        .background(Color.appControlBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf]) { result in
            guard let url = try? result.get() else { return }
            _ = url.startAccessingSecurityScopedResource()
            defer { url.stopAccessingSecurityScopedResource() }
            item.filename = ResearchStore.addFile(from: url)
            item.fileDisplayName = item.filename == nil
                ? nil : url.deletingPathExtension().lastPathComponent
        }
        .alert("New Tag", isPresented: $showNewTag) {
            TextField("Tag", text: $newTag)
                .accessibilityIdentifier("new-tag-field")
            Button("Add") {
                item.addTag(newTag)
                newTag = ""
            }
            Button("Cancel", role: .cancel) { newTag = "" }
        }
    }

    private var statusMenu: some View {
        Menu {
            Picker("Status", selection: $item.status) {
                ForEach(ReadingStatus.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            TagCapsule(text: item.status.label, tint: item.status.tint)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Reading status, \(item.status.label)")
        .accessibilityIdentifier("reference-status-menu")
    }

    @ViewBuilder
    private var addTagControl: some View {
        let others = allTags.filter { tag in
            !item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }
        let label = Text("Add Tag")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        if others.isEmpty {
            Button { showNewTag = true } label: { label }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("add-tag-button")
        } else {
            Menu {
                ForEach(others, id: \.self) { tag in
                    Button(tag) { item.addTag(tag) }
                }
                Divider()
                Button("New Tag…") { showNewTag = true }
            } label: { label }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityIdentifier("add-tag-button")
        }
    }

    private var actionsMenu: some View {
        Menu {
            Button("Edit Details…", action: onEditDetails)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(.secondary)
                .font(.title3)
                .padding(2)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More actions for \(item.name)")
        .accessibilityIdentifier("reference-actions-menu")
    }

    @ViewBuilder
    private func openPDFControl(url: URL) -> some View {
        #if os(macOS)
        Button("Open PDF") { NSWorkspace.shared.open(url) }
            .buttonStyle(.borderless).font(.caption)
        #else
        ShareLink(item: url) {
            Text("Share PDF").font(.caption)
        }
        .buttonStyle(.borderless)
        #endif
    }
}

/// Lays out tags left to right, wrapping onto new lines as needed.
struct LibraryTagFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, maxWidth: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews: subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, maxWidth)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > maxWidth && !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

// MARK: - Details sheet

/// Authors, year, citation details and project for one reference. Edits go
/// straight to the item (and through the library's debounced save).
struct ResearchItemDetailsSheet: View {
    @Binding var item: ResearchItem
    /// Empty when there is only one project, which hides the project picker.
    let projects: [Project]
    @Environment(\.dismiss) private var dismiss

    private var yearText: Binding<String> {
        Binding(
            get: { item.year.map(String.init) ?? "" },
            set: { text in
                let digits = text.filter(\.isNumber).prefix(4)
                item.year = Int(String(digits))
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $item.name, axis: .vertical)
                    TextField("Authors", text: $item.authors, axis: .vertical)
                        .accessibilityIdentifier("reference-authors-field")
                    TextField("Year", text: yearText)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .accessibilityIdentifier("reference-year-field")
                } footer: {
                    Text("Separate several authors with commas.")
                }
                Section("Citation") {
                    TextField("Citation key", text: $item.citationKey)
                        .autocorrectionDisabled()
                    TextField("Entry type, such as article", text: $item.entryType)
                        .autocorrectionDisabled()
                    TextField("DOI", text: $item.doi)
                        .autocorrectionDisabled()
                }
                if !projects.isEmpty {
                    Section("Project") {
                        Picker("Project", selection: $item.projectID) {
                            Text("No project").tag(UUID?.none)
                            ForEach(projects) { project in
                                Text(project.definition.name).tag(UUID?.some(project.id))
                            }
                        }
                        .accessibilityIdentifier("reference-project-picker")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("reference-details-done-button")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

// MARK: - BibTeX import sheet

struct BibTeXImportSheet: View {
    let existing: [ResearchItem]
    let projectID: UUID?
    let onImport: ([ResearchItem]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var outcome: BibTeX.ImportOutcome?
    @State private var importedSoFar: [ResearchItem] = []
    @State private var showFilePicker = false
    @State private var readError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Import BibTeX")
                    .font(.title2.bold())
                Text("Choose a .bib file or paste entries below. A reference with the same title and year as one already in your library is left out.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Choose .bib File…") { showFilePicker = true }
                    .accessibilityIdentifier("choose-bib-file-button")

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Paste BibTeX here")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $text)
                        .font(.callout)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .frame(minHeight: 160, maxHeight: 260)
                        .scrollContentBackground(.hidden)
                        .accessibilityIdentifier("bibtex-text-field")
                }
                .padding(6)
                .background(Color.appTextBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.10), lineWidth: 1))

                if let message = readError ?? outcome?.summary {
                    Text(message)
                        .font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("bibtex-import-result")
                }

                HStack {
                    Button(outcome == nil ? "Cancel" : "Done") { dismiss() }
                    Spacer()
                    Button("Import") { run(text) }
                        .buttonStyle(.borderedProminent)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("bibtex-import-confirm-button")
                }
            }
            .padding(28)
        }
        #if os(macOS)
        .frame(width: 520, height: 520)
        #endif
        .keyboardDismissToolbar()
        .fileImporter(isPresented: $showFilePicker,
                      allowedContentTypes: [.bibTeX, .plainText, .text]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url),
                  let contents = String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1) else {
                readError = "That file could not be read."
                return
            }
            run(contents)
        }
    }

    private func run(_ source: String) {
        readError = nil
        let result = BibTeX.importItems(from: source, existing: existing + importedSoFar,
                                        projectID: projectID)
        outcome = result
        if !result.added.isEmpty {
            importedSoFar += result.added
            onImport(result.added)
            text = ""
        }
    }
}

// MARK: - Add item sheet

struct AddResearchItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (ResearchItem) -> Void

    @State private var name = ""
    @State private var link = ""
    @State private var notes = ""
    // PDF is copied immediately in fileImporter (security scope only valid there).
    // We keep the stored filename and a display name separately.
    @State private var pendingFilename: String?       // UUID filename in ResearchStore
    @State private var pendingDisplayName = ""        // original name shown in UI
    @State private var showFilePicker = false
    @State private var didCommit = false              // true when Add was tapped

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Add Reference")
                .font(.title2.bold())

            Grid(alignment: .leading, verticalSpacing: 14) {
                GridRow {
                    Text("Title").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    TextField("Paper or resource name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("reference-title-field")
                }
                GridRow {
                    Text("Link").foregroundStyle(.secondary)
                    TextField("https://…", text: $link).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("PDF").foregroundStyle(.secondary)
                    HStack {
                        if !pendingDisplayName.isEmpty {
                            Image(systemName: "doc.text").foregroundStyle(.secondary)
                            Text(pendingDisplayName).font(.callout).lineLimit(1)
                            Spacer()
                            Button("Remove") {
                                if let fn = pendingFilename { ResearchStore.deleteFile(filename: fn) }
                                pendingFilename = nil
                                pendingDisplayName = ""
                            }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                        } else {
                            Button("Choose PDF…") { showFilePicker = true }
                            Spacer()
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Notes").foregroundStyle(.secondary)
                ZStack(alignment: .topLeading) {
                    if notes.isEmpty {
                        Text("Optional notes…").foregroundStyle(.tertiary)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $notes)
                        .frame(height: 100)
                        .scrollContentBackground(.hidden)
                }
                .padding(6)
                .background(Color.appTextBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.10), lineWidth: 1))
            }

            HStack {
                Button("Cancel", role: .cancel) {
                    // Remove any PDF copied during this session.
                    if let fn = pendingFilename { ResearchStore.deleteFile(filename: fn) }
                    dismiss()
                }
                Spacer()
                Button("Add") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    var newItem = ResearchItem(
                        name: trimmed.isEmpty ? "Untitled" : trimmed,
                        link: link, notes: notes
                    )
                    newItem.filename = pendingFilename
                    newItem.fileDisplayName = pendingDisplayName.isEmpty ? nil : pendingDisplayName
                    didCommit = true
                    onAdd(newItem)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("add-reference-button")
            }
        }
        .padding(28)
        #if os(macOS)
        .frame(width: 480)
        #endif
        .keyboardDismissToolbar()
        .onDisappear {
            // Swipe-to-dismiss path: clean up PDF if Add was never tapped.
            if !didCommit, let fn = pendingFilename { ResearchStore.deleteFile(filename: fn) }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf]) { result in
            guard let url = try? result.get() else { return }
            // Security scope is only valid inside this callback; copy the file now.
            _ = url.startAccessingSecurityScopedResource()
            defer { url.stopAccessingSecurityScopedResource() }
            if let fn = pendingFilename { ResearchStore.deleteFile(filename: fn) } // replace prev pick
            pendingDisplayName = url.deletingPathExtension().lastPathComponent
            pendingFilename = ResearchStore.addFile(from: url)
        }
    }
}
