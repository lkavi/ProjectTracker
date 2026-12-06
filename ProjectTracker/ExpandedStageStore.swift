import Foundation

/// Which stage cards are expanded, remembered per project.
///
/// Older versions kept one flat list of expanded stage ids under
/// `fyp-expanded-stages-v2`. It is still read (and kept up to date for the
/// project on screen) so nobody loses their state when updating.
enum ExpandedStageStore {
    static let legacyKey = "fyp-expanded-stages-v2"
    static let perProjectKey = "fyp-expanded-stages-by-project-v1"

    /// A project nobody has expanded or collapsed anything in yet opens with
    /// its unfinished stages expanded and finished ones folded away.
    static func defaultExpanded(for project: Project) -> Set<UUID> {
        Set(project.definition.stages.filter { !project.isStageDone($0) }.map(\.id))
    }

    static func load(for project: Project, defaults: UserDefaults = .standard) -> Set<UUID> {
        if let saved = loadMap(defaults)[project.id.uuidString] {
            return Set(saved.compactMap(UUID.init(uuidString:)))
        }
        // The old flat list belonged to whichever project was last on screen.
        let stageIDs = Set(project.definition.stages.map(\.id))
        if let legacy = defaults.array(forKey: legacyKey) as? [String] {
            let mine = Set(legacy.compactMap(UUID.init(uuidString:))).intersection(stageIDs)
            if !mine.isEmpty { return mine }
        }
        return defaultExpanded(for: project)
    }

    static func save(_ expanded: Set<UUID>, for projectID: UUID, defaults: UserDefaults = .standard) {
        var map = loadMap(defaults)
        let ids = expanded.map(\.uuidString).sorted()
        map[projectID.uuidString] = ids
        defaults.set(map, forKey: perProjectKey)
        defaults.set(ids, forKey: legacyKey)
    }

    /// Forgets a deleted project's state.
    static func remove(projectID: UUID, defaults: UserDefaults = .standard) {
        var map = loadMap(defaults)
        guard map.removeValue(forKey: projectID.uuidString) != nil else { return }
        defaults.set(map, forKey: perProjectKey)
    }

    private static func loadMap(_ defaults: UserDefaults) -> [String: [String]] {
        defaults.dictionary(forKey: perProjectKey) as? [String: [String]] ?? [:]
    }
}
