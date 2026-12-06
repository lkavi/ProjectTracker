import Foundation
import UserNotifications

struct StageNotificationPref: Codable, Equatable, Identifiable {
    var id: UUID            // stage id
    var isEnabled: Bool = false
    var hour: Int = 9
    var minute: Int = 0
    // Calendar weekday integers: 1=Sun, 2=Mon, 3=Tue, 4=Wed, 5=Thu, 6=Fri, 7=Sat
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]   // Mon–Fri default
}

/// Reminder and deadline-alert preferences, and keeping the pending local
/// notifications in step with every project.
///
/// Reminder preferences are keyed by stage UUID so they survive renames and
/// re-imports. What gets scheduled is decided by `NotificationPlanner` from
/// the latest projects and records handed over by `ProjectsModel`; this type
/// only stores preferences and talks to UNUserNotificationCenter.
enum NotificationStore {
    private static let key = "fyp-notifications-v2"
    private static let deadlineAlertsKey = "fyp-deadline-alerts-v1"

    // MARK: - Reminder preferences

    /// Prefs for the given stages: saved values where they exist, defaults otherwise.
    static func load(for stages: [ProjectStage]) -> [StageNotificationPref] {
        let saved = loadMap()
        return stages.map { saved[$0.id] ?? StageNotificationPref(id: $0.id) }
    }

    static func save(_ prefs: [StageNotificationPref], stages: [ProjectStage]) {
        var map = loadMap()
        for p in prefs { map[p.id] = p }
        if let data = try? JSONEncoder().encode(Array(map.values)) {
            UserDefaults.standard.set(data, forKey: key)
        }
        refresh()
    }

    static func loadMap() -> [UUID: StageNotificationPref] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([StageNotificationPref].self, from: data)
        else { return [:] }
        var map: [UUID: StageNotificationPref] = [:]
        for p in saved { map[p.id] = p }
        return map
    }

    // MARK: - Deadline alerts preference

    /// The person's own choice, or nil when they have never touched the switch.
    static var deadlineAlertsChoice: Bool? {
        get { UserDefaults.standard.object(forKey: deadlineAlertsKey) as? Bool }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: deadlineAlertsKey) }
            else { UserDefaults.standard.removeObject(forKey: deadlineAlertsKey) }
        }
    }

    /// Deadline alerts are on by default only once notifications are allowed;
    /// the app never asks for permission by itself.
    static func deadlineAlertsEnabled(authorized: Bool) -> Bool {
        deadlineAlertsChoice ?? authorized
    }

    static func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional: return true
        #if os(iOS)
        case .ephemeral: return true
        #endif
        default: return false
        }
    }

    // MARK: - Scheduling

    private static var latestProjects: [Project] = []
    private static var latestRecords: [UUID: ProjectRecords] = [:]
    private static var hasProjectData = false
    private static var debounce: Task<Void, Never>?
    private static var applying: Task<Void, Never>?

    /// How many notifications the last plan had to leave out to stay within
    /// the system limit (shown in Settings).
    private(set) static var lastDroppedCount = 0

    /// Hands over the current projects and records and re-plans the pending
    /// notifications. Called by ProjectsModel on load, on every project or
    /// due-time change, and on add and delete. Cheap to call often: rapid
    /// calls are coalesced and only the differences reach the system.
    static func update(projects: [Project], records: [UUID: ProjectRecords]) {
        latestProjects = projects
        latestRecords = records
        hasProjectData = true
        refresh()
    }

    /// Re-plans from the last data handed over (after a preference changes or
    /// permission is granted).
    static func refresh() {
        guard hasProjectData else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let previous = applying
            applying = Task {
                await previous?.value
                await apply()
            }
        }
    }

    private static func apply() async {
        // Until iCloud has resolved, the stores read the local fallback, which
        // may hold none of the projects; planning from that would clear every
        // reminder. Wait for the container (the reload it triggers re-plans).
        _ = await CloudReadiness.waitUntilSettled(timeout: .seconds(20))

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let authorized = isAuthorized(settings.authorizationStatus)
        let plan = NotificationPlanner.plan(
            projects: latestProjects,
            prefs: loadMap(),
            records: latestRecords,
            deadlineAlerts: deadlineAlertsEnabled(authorized: authorized))
        lastDroppedCount = plan.droppedCount
        if plan.droppedCount > 0 {
            print("[ProjectTracker] \(plan.droppedCount) notifications left out to stay within the limit of \(NotificationPlanner.pendingLimit).")
        }

        let wanted = Set(plan.requests.map(\.id))
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier)
            .filter { NotificationPlanner.isOwnIdentifier($0) && !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        // Without permission the requests would be rejected anyway.
        guard authorized else { return }
        for item in plan.requests {
            // Adding with an existing identifier replaces that request.
            do {
                try await center.add(request(for: item))
            } catch {
                print("[ProjectTracker] Couldn't schedule \(item.id): \(error.localizedDescription)")
            }
        }
    }

    private static func request(for item: PlannedNotification) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        if !item.subtitle.isEmpty { content.subtitle = item.subtitle }
        content.body = item.body
        content.sound = .default
        content.threadIdentifier = item.projectID.uuidString

        let trigger: UNCalendarNotificationTrigger
        switch item.trigger {
        case .weekly(let weekday, let hour, let minute):
            var comps = DateComponents()
            comps.weekday = weekday
            comps.hour = hour
            comps.minute = minute
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        case .once(let comps):
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        }
        return UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
    }

    // MARK: - Permission

    static func requestPermission(completion: @escaping (Bool) -> Void = { _ in }) {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
    }

    static func checkPermission(completion: @escaping (UNAuthorizationStatus) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async { completion(settings.authorizationStatus) }
        }
    }
}
