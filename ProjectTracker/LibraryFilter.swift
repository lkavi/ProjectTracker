import Foundation

/// What the Library list is narrowed to. Pure so it can be unit tested.
struct LibraryFilter: Equatable {
    enum Scope: String, CaseIterable, Identifiable {
        case allProjects, thisProject
        var id: String { rawValue }
        var label: String {
            switch self {
            case .allProjects: return "All projects"
            case .thisProject: return "This project"
            }
        }
    }

    var search: String = ""
    /// nil means every status.
    var status: ReadingStatus? = nil
    /// nil means any tag.
    var tag: String? = nil
    var scope: Scope = .allProjects

    var isActive: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
            || status != nil || tag != nil || scope != .allProjects
    }

    /// Items that pass every part of the filter, in their stored order.
    /// "This project" with no active project shows everything.
    func apply(to items: [ResearchItem], activeProjectID: UUID?) -> [ResearchItem] {
        let words = search
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        return items.filter { item in
            if let status, item.status != status { return false }
            if let tag, !item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                return false
            }
            if scope == .thisProject, let activeProjectID, item.projectID != activeProjectID {
                return false
            }
            if words.isEmpty { return true }
            let haystack = Self.searchText(for: item)
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    /// Title, authors, notes, tags and link, lowercased, for matching.
    static func searchText(for item: ResearchItem) -> String {
        ([item.name, item.authors, item.notes, item.link, item.doi]
            + item.tags
            + (item.year.map { [String($0)] } ?? []))
            .joined(separator: "\n")
            .lowercased()
    }

    /// Every tag in use, case-insensitively unique, sorted for menus.
    static func allTags(in items: [ResearchItem]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for tag in items.flatMap(\.tags) where seen.insert(tag.lowercased()).inserted {
            result.append(tag)
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

extension ResearchItem {
    /// Adds a tag unless the item already has it (ignoring case). Returns
    /// false when nothing changed.
    @discardableResult
    mutating func addTag(_ raw: String) -> Bool {
        let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty,
              !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame })
        else { return false }
        tags.append(tag)
        return true
    }

    mutating func removeTag(_ tag: String) {
        tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// "Ada Lovelace, 2021" style line under the title; empty when unknown.
    var byline: String {
        [authors.trimmingCharacters(in: .whitespaces), year.map(String.init) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}
