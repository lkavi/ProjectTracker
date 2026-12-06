import SwiftUI

/// What the menu bar commands can do in the focused window. ContentView
/// publishes one with `.focusedSceneValue(\.appCommands, ...)`; with no
/// window open the value is nil and every command is disabled.
struct AppCommandActions {
    /// A project exists, so project commands (Edit Stages) make sense.
    var hasProject: Bool
    /// A sheet is already showing; opening another would be ignored.
    var isBusy: Bool
    var newProject: () -> Void
    var editStages: () -> Void
    var openSettings: () -> Void
    var selectTab: (AppTab) -> Void
}

struct AppCommandActionsKey: FocusedValueKey {
    typealias Value = AppCommandActions
}

extension FocusedValues {
    var appCommands: AppCommandActions? {
        get { self[AppCommandActionsKey.self] }
        set { self[AppCommandActionsKey.self] = newValue }
    }
}

/// Mac menu bar: New Project (Cmd-N, in place of New Window), Edit Stages
/// (Cmd-E), Settings (Cmd-comma) and Cmd-1 to Cmd-4 for the four tabs.
struct AppCommands: Commands {
    @FocusedValue(\.appCommands) private var actions

    private var canAct: Bool { actions.map { !$0.isBusy } ?? false }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project…") { actions?.newProject() }
                .keyboardShortcut("n")
                .disabled(!canAct)
            Button("Edit Stages…") { actions?.editStages() }
                .keyboardShortcut("e")
                .disabled(!canAct || actions?.hasProject != true)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { actions?.openSettings() }
                .keyboardShortcut(",")
                .disabled(!canAct)
        }
        CommandGroup(before: .toolbar) {
            tabButton("Stages", tab: .pipeline, key: "1")
            tabButton("Overview", tab: .overview, key: "2")
            tabButton("Meetings", tab: .meetings, key: "3")
            tabButton("Library", tab: .library, key: "4")
            Divider()
        }
    }

    private func tabButton(_ title: String, tab: AppTab, key: KeyEquivalent) -> some View {
        Button(title) { actions?.selectTab(tab) }
            .keyboardShortcut(key)
            .disabled(!canAct)
    }
}
