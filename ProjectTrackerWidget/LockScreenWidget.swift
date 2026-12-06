#if os(iOS)
import WidgetKit
import SwiftUI

// MARK: - Lock Screen widgets (iOS only)
//
// Same snapshot and the same per-project configuration as the Home Screen
// widget: circular (days to the next deadline), rectangular (stage, due text,
// tasks done) and inline ("Lit review · 5 days").

struct ProjectTrackerLockScreenWidget: Widget {
    let kind: String = "ProjectTrackerLockScreenWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind,
                               intent: SelectProjectIntent.self,
                               provider: Provider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Next Deadline")
        .description("Your next stage and how long until it's due.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenWidgetView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:    circular
            case .accessoryRectangular: rectangular
            default:                    inline
            }
        }
        .widgetURL(URL(string: "projecttracker://open"))
    }

    private var snapshot: WidgetSnapshot? { entry.snapshot }

    /// Whole days from the entry's date to the deadline; nil without one.
    private var daysLeft: Int? {
        guard let deadline = snapshot?.deadline else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: entry.date),
                                  to: cal.startOfDay(for: deadline)).day
    }

    private var dueLine: String {
        guard let snapshot else { return "" }
        if snapshot.isDone { return "All stages done" }
        return dueTextWithTime(for: snapshot.deadline, time: snapshot.dueTime, from: entry.date)
    }

    /// "5 days", "tomorrow", "today", "2 days late".
    private var shortDays: String? {
        guard let days = daysLeft else { return nil }
        switch days {
        case ..<(-1): return "\(-days) days late"
        case -1:      return "1 day late"
        case 0:       return "today"
        case 1:       return "tomorrow"
        default:      return "\(days) days"
        }
    }

    // MARK: Circular

    @ViewBuilder
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let snapshot, snapshot.isDone {
                Image(systemName: "checkmark")
                    .font(.title2.weight(.semibold))
            } else if let days = daysLeft {
                VStack(spacing: -2) {
                    Text(days == 0 ? "!" : "\(abs(days))")
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .widgetAccentable()
                    Text(days == 0 ? "today" : days < 0 ? "late" : days == 1 ? "day" : "days")
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(4)
            } else {
                Image(systemName: "checklist")
                    .font(.title3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(circularLabel)
    }

    private var circularLabel: String {
        guard let snapshot else { return "No project yet" }
        if snapshot.isDone { return "\(snapshot.projectName): all stages done" }
        return "\(snapshot.stageTitle), \(dueLine)"
    }

    // MARK: Rectangular

    @ViewBuilder
    private var rectangular: some View {
        if let snapshot {
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.stageTitle)
                    .font(titleFont(for: snapshot.stageTitle))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Text(dueLine)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !snapshot.tasks.isEmpty {
                    Text("\(snapshot.tasks.filter(\.done).count) of \(snapshot.tasks.count) tasks done")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("Open Project Tracker to set up a project")
                .font(.caption)
                .lineLimit(3)
        }
    }

    /// Steps the title font down for long single words, which would otherwise
    /// be hyphenated across lines in this narrow space.
    private func titleFont(for title: String) -> Font {
        let longestWord = title
            .split(whereSeparator: { $0.isWhitespace || "/-–—".contains($0) })
            .map(\.count).max() ?? 0
        switch longestWord {
        case ..<12: return .headline
        default:    return .subheadline.weight(.semibold)
        }
    }

    // MARK: Inline

    @ViewBuilder
    private var inline: some View {
        if let snapshot {
            if snapshot.isDone {
                Text("\(snapshot.projectName) · done")
            } else if let shortDays {
                // Shorter versions when the full title doesn't fit, cut at a
                // whole word rather than mid-word.
                ViewThatFits {
                    Text("\(snapshot.stageTitle) · \(shortDays)")
                    Text("\(shortTitle(snapshot.stageTitle, maxLength: 18)) · \(shortDays)")
                    Text("\(shortTitle(snapshot.stageTitle, maxLength: 10)) · \(shortDays)")
                    Text("Due \(shortDays)")
                }
            } else {
                Text(snapshot.stageTitle)
            }
        } else {
            Text("No project yet")
        }
    }

    /// The first words of `title` that fit in `maxLength` characters, with an
    /// ellipsis when anything was left out.
    private func shortTitle(_ title: String, maxLength: Int) -> String {
        guard title.count > maxLength else { return title }
        var result = ""
        for word in title.split(separator: " ") {
            let next = result.isEmpty ? String(word) : result + " " + word
            if next.count > maxLength { break }
            result = next
        }
        return (result.isEmpty ? String(title.prefix(maxLength)) : result) + "…"
    }
}

#Preview(as: .accessoryRectangular) {
    ProjectTrackerLockScreenWidget()
} timeline: {
    StageEntry(date: .now, snapshot: .sample, bufferDays: 3)
}
#endif
