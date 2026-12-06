import SwiftUI

// MARK: - Layout maths (pure, unit tested)

/// Where every stage sits on a shared day axis.
///
/// Everything works in whole calendar days. A stage due on day D occupies
/// the whole of day D, so its bar ends where day D + 1 begins. A bar starts
/// the day after the previous dated stage was due (or on the day the project
/// was created, for the first one) and is at least one day long, so stages
/// that share a date, or whose dates run backwards, still get a visible bar.
struct StageTimelineLayout {
    struct Bar: Identifiable, Equatable {
        var id: UUID { stageID }
        let stageID: UUID
        /// Position of the stage in the project, counting from 1.
        let number: Int
        let title: String
        /// First day of the bar (start of day).
        let start: Date
        /// The day the stage is due (start of day). The bar covers it.
        let end: Date
        let status: StageStatus
        let isDone: Bool
        let completedAt: Date?
    }

    struct Undated: Identifiable, Equatable {
        var id: UUID { stageID }
        let stageID: UUID
        let number: Int
        let title: String
        let status: StageStatus
    }

    /// Narrowest a day may get before the chart scrolls instead.
    static let minPointsPerDay: CGFloat = 6
    /// Empty days shown before the first and after the last thing on the axis.
    static let paddingDays = 3

    let calendar: Calendar
    let today: Date
    let bars: [Bar]
    let undated: [Undated]
    /// First day on the axis (start of day).
    let axisStart: Date
    /// Number of days on the axis.
    let dayCount: Int
    let pointsPerDay: CGFloat

    var hasDeadlines: Bool { !bars.isEmpty }
    var width: CGFloat { CGFloat(dayCount) * pointsPerDay }

    init(project: Project,
         records: ProjectRecords,
         daysEarly: Int,
         today: Date,
         availableWidth: CGFloat,
         calendar: Calendar = .current) {
        self.calendar = calendar
        self.today = calendar.startOfDay(for: today)

        var bars: [Bar] = []
        var undated: [Undated] = []
        // Day the next bar starts on.
        var nextStart = calendar.startOfDay(for: project.createdAt)
        for (index, stage) in project.definition.stages.enumerated() {
            let done = project.isStageDone(stage)
            let status = stage.status(done: done, daysEarly: daysEarly, today: today)
            guard let deadline = stage.deadlineDate else {
                undated.append(Undated(stageID: stage.id, number: index + 1, title: stage.title, status: status))
                continue
            }
            let end = calendar.startOfDay(for: deadline)
            let start = min(nextStart, end)
            bars.append(Bar(stageID: stage.id, number: index + 1, title: stage.title,
                            start: start, end: end, status: status, isDone: done,
                            completedAt: done ? records.completionDate(for: stage.id) : nil))
            nextStart = calendar.date(byAdding: .day, value: 1, to: end) ?? end
        }
        self.bars = bars
        self.undated = undated

        // The axis covers every bar, every completion mark and today.
        var first = self.today
        var last = self.today
        for bar in bars {
            first = min(first, bar.start)
            last = max(last, bar.end)
            if let done = bar.completedAt {
                let day = calendar.startOfDay(for: done)
                first = min(first, day)
                last = max(last, day)
            }
        }
        let pad = Self.paddingDays
        let start = calendar.date(byAdding: .day, value: -pad, to: first) ?? first
        self.axisStart = start
        let span = calendar.dateComponents([.day], from: first, to: last).day ?? 0
        self.dayCount = span + 1 + 2 * pad
        self.pointsPerDay = max(Self.minPointsPerDay, availableWidth / CGFloat(max(dayCount, 1)))
    }

    /// Whole days from the start of the axis to the day containing `date`.
    func dayIndex(of date: Date) -> Int {
        calendar.dateComponents([.day], from: axisStart, to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// Horizontal position of the start of the day containing `date`.
    func x(for date: Date) -> CGFloat {
        CGFloat(dayIndex(of: date)) * pointsPerDay
    }

    /// Horizontal position of the middle of the day containing `date`.
    func midX(for date: Date) -> CGFloat {
        x(for: date) + pointsPerDay / 2
    }

    /// Left edge and width of a bar: from the start of its first day to the
    /// end of the day it is due.
    func frame(of bar: Bar) -> (x: CGFloat, width: CGFloat) {
        let x0 = x(for: bar.start)
        return (x0, x(for: bar.end) + pointsPerDay - x0)
    }

    var todayX: CGFloat { midX(for: today) }

    /// The first day of every month that falls inside the axis (after its first day).
    var monthTicks: [Date] {
        var ticks: [Date] = []
        let comps = calendar.dateComponents([.year, .month], from: axisStart)
        guard var month = calendar.date(from: comps) else { return [] }
        let end = calendar.date(byAdding: .day, value: dayCount, to: axisStart) ?? axisStart
        while month < end {
            if month > axisStart { ticks.append(month) }
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return ticks
    }

    /// Short label for a month tick: "Feb", or "Jan 2027" for January and the first tick.
    func monthLabel(for tick: Date, isFirst: Bool) -> String {
        let month = calendar.component(.month, from: tick)
        if isFirst || month == 1 {
            return tick.formatted(.dateTime.month(.abbreviated).year())
        }
        return tick.formatted(.dateTime.month(.abbreviated))
    }
}

// MARK: - Placement layout

private nonisolated struct TimelineXKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

private extension View {
    /// Where this child of a `TimelineXLayout` starts horizontally.
    func timelineX(_ x: CGFloat) -> some View { layoutValue(key: TimelineXKey.self, value: x) }
}

/// Places each child at its own x position, vertically centred, keeping it
/// inside the bounds (a label near the right edge slides left rather than
/// running off the chart, and wraps if it is wider than the chart).
private struct TimelineXLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let child = ProposedViewSize(width: width > 0 ? width : nil, height: nil)
        let height = subviews.map { $0.sizeThatFits(child).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let w = min(size.width, bounds.width)
            let x = min(max(0, subview[TimelineXKey.self]), max(0, bounds.width - w))
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.midY),
                          anchor: .leading,
                          proposal: ProposedViewSize(width: w, height: size.height))
        }
    }
}

// MARK: - Chart view

/// The active project's stages as bars on a shared date axis.
struct StageTimelineChart: View {
    @Environment(ProjectsModel.self) private var model
    let project: Project
    let daysEarly: Int
    let today: Date
    /// False draws the whole chart at the given width without a scroll
    /// view (for rendering it to an image).
    var scrollable = true

    @State private var availableWidth: CGFloat = 0

    private var layout: StageTimelineLayout {
        StageTimelineLayout(project: project,
                            records: model.records(for: project.id),
                            daysEarly: daysEarly,
                            today: today,
                            availableWidth: max(availableWidth - 28, 280))
    }

    var body: some View {
        let layout = layout
        VStack(alignment: .leading, spacing: 12) {
            if project.definition.stages.isEmpty {
                explanation("This project has no stages yet.")
            } else if !layout.hasDeadlines {
                explanation("None of the stages has a deadline yet, so there is nothing to draw. Add dates with Edit Stages on the Stages tab to see them here.")
                    .accessibilityIdentifier("timeline-no-deadlines")
            } else if scrollable {
                chart(layout)
            } else {
                chartContent(layout)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("timeline-chart")
            }
            if !layout.undated.isEmpty {
                undatedList(layout.undated)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Chart

    private func chart(_ layout: StageTimelineLayout) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                chartContent(layout)
            }
            .scrollIndicators(.automatic)
            .task(id: "\(project.id)-\(Int(layout.width))") {
                // Let the new width settle before scrolling.
                try? await Task.sleep(for: .milliseconds(50))
                proxy.scrollTo("today", anchor: .center)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline")
        .accessibilityIdentifier("timeline-chart")
    }

    /// The axis, today marker and bars at their full width.
    private func chartContent(_ layout: StageTimelineLayout) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            monthAxis(layout)
            todayLabel(layout)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(layout.bars) { bar in
                    barRow(bar, layout: layout)
                }
            }
        }
        .frame(width: layout.width, alignment: .leading)
        .padding(.bottom, 6)
        .background(alignment: .topLeading) { grid(layout) }
        .background(alignment: .topLeading) {
            // An invisible anchor at today so the chart can scroll to it.
            HStack(spacing: 0) {
                Color.clear.frame(width: max(0, layout.todayX), height: 1)
                Color.clear.frame(width: 1, height: 1).id("today")
            }
        }
    }

    private func monthAxis(_ layout: StageTimelineLayout) -> some View {
        let ticks = layout.monthTicks
        return TimelineXLayout {
            ForEach(Array(ticks.enumerated()), id: \.element) { index, tick in
                Text(layout.monthLabel(for: tick, isFirst: index == 0))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .timelineX(layout.x(for: tick) + 4)
            }
            // Keeps the row its normal height when no month starts inside the axis.
            Text(" ").font(.caption).timelineX(0).accessibilityHidden(true)
        }
        .frame(width: layout.width)
        .accessibilityHidden(true)
    }

    private func todayLabel(_ layout: StageTimelineLayout) -> some View {
        TimelineXLayout {
            Text("Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.accentColor, in: Capsule())
                .fixedSize()
                .timelineX(layout.todayX - 20)
        }
        .frame(width: layout.width)
        .accessibilityHidden(true)
    }

    private func grid(_ layout: StageTimelineLayout) -> some View {
        Canvas { context, size in
            for tick in layout.monthTicks {
                let x = layout.x(for: tick)
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(.primary.opacity(0.10)), lineWidth: 1)
            }
            var today = Path()
            today.move(to: CGPoint(x: layout.todayX, y: 0))
            today.addLine(to: CGPoint(x: layout.todayX, y: size.height))
            context.stroke(today, with: .color(.accentColor.opacity(0.8)), lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func barRow(_ bar: StageTimelineLayout.Bar, layout: StageTimelineLayout) -> some View {
        let frame = layout.frame(of: bar)
        let barWidth = max(frame.width, 8)
        let dueDay = bar.end.formatted(.dateTime.day().month(.abbreviated))
        return Button {
            model.setActive(project.id)
            model.requestedTab = .pipeline
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                TimelineXLayout {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(bar.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(bar.isDone ? .secondary : .primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(bar.isDone ? "Done" : dueDay)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .timelineX(frame.x)
                }
                .frame(width: layout.width)

                TimelineXLayout {
                    barShape(bar)
                        .frame(width: barWidth, height: 14)
                        .timelineX(frame.x)
                    if let done = bar.completedAt {
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(Color.green, lineWidth: 2))
                            .frame(width: 10, height: 10)
                            .timelineX(layout.midX(for: done) - 5)
                    }
                }
                .frame(width: layout.width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(for: bar))
        .accessibilityHint("Opens the Stages tab")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("timeline-bar-\(bar.number)")
    }

    @ViewBuilder
    private func barShape(_ bar: StageTimelineLayout.Bar) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        if bar.isDone {
            // Done: solid fill.
            shape.fill(Color.green)
        } else {
            // Open: tinted fill with a solid outline in the status colour.
            let tint: Color = bar.status == .queued ? .gray : bar.status.color
            shape.fill(tint.opacity(0.22))
                .overlay(shape.strokeBorder(tint, lineWidth: 1.5))
        }
    }

    private func accessibilityText(for bar: StageTimelineLayout.Bar) -> String {
        let due = bar.end.formatted(date: .long, time: .omitted)
        var text = "Stage \(bar.number), \(bar.title), due \(due), \(bar.status.label)"
        if let done = bar.completedAt {
            text += ", finished \(done.formatted(date: .long, time: .omitted))"
        }
        return text
    }

    // MARK: Undated

    private func undatedList(_ items: [StageTimelineLayout.Undated]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("No deadline")
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(item.number).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(item.title)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusBadge(status: item.status)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline-undated-list")
    }
}
