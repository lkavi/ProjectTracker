import WidgetKit
import SwiftUI

@main
struct ProjectTrackerWidgetBundle: WidgetBundle {
    var body: some Widget {
        ProjectTrackerWidget()
        #if os(iOS)
        ProjectTrackerLockScreenWidget()
        #endif
    }
}
