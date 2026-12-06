import Foundation

/// Waits for the iCloud container to settle before data is read or written
/// from outside the normal UI flow (Siri, Shortcuts, notification planning).
///
/// Until `CloudContainer.resolveAsync()` finishes, the stores point at the
/// LOCAL fallback folder. A write there could later lose to the cloud copy
/// when the two are merged, and a read there may miss every project.
enum CloudReadiness {
    enum Outcome: Equatable {
        /// The iCloud container is resolved; the stores use it.
        case cloud
        /// iCloud isn't in use (signed out, iCloud Drive off for the app, or
        /// UI-test scratch data), so local storage is the real store.
        case local
        /// Still resolving when the timeout ran out.
        case timedOut
    }

    static func waitUntilSettled(timeout: Duration = .seconds(6)) async -> Outcome {
        // UI tests keep everything in their scratch folder and never use iCloud.
        if UITestSupport.isActive { return .local }
        // Starts resolution if nothing has yet (for example when the system
        // launched the app only to run an intent). No-op otherwise.
        CloudContainer.resolveAsync()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if CloudContainer.isAvailable { return .cloud }
            if !CloudContainer.isResolving { return .local }
            if clock.now >= deadline { return .timedOut }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
