import Charts
import SwiftUI

struct StatisticsPage: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var period = StatisticsPeriod.week
    @State private var referenceDate = Date()
    @State private var selection = StatMetric.focus
    @State private var hovered: Date?

    var body: some View {
        let interval = period.interval(containing: referenceDate)
        let analytics = store.analytics
        let metrics = availableMetrics
        let activeDays = analytics.activeDays(where: selection.includes)
        let streak = analytics.streaks(from: activeDays, now: .now)
        let bestDay = activeDays.values.max() ?? 0
        let buckets = chartBuckets(in: interval, analytics: analytics)
        PageHeader(title: "Statistics", subtitle: "Explore your time, habits, and consistency.") {
            Picker("Metric", selection: $selection) { ForEach(metrics) { Text($0.title).tag($0) } }
                .labelsHidden().fixedSize()
        }
        Surface {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Picker("Period", selection: $period) {
                        ForEach(StatisticsPeriod.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 253)
                    Spacer()
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(ActionStyle(compact: true)).accessibilityLabel("Previous period")
                    Text(intervalTitle(interval)).font(.callout.monospacedDigit()).foregroundStyle(Palette.ink)
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(ActionStyle(compact: true)).accessibilityLabel("Next period")
                        .disabled(interval.end > .now)
                }
                HStack {
                    SectionTitle(title: selection.title)
                    Spacer()
                    if let hovered, let bucket = buckets.first(where: {
                        hovered >= $0.interval.start && hovered < $0.interval.end
                    }) {
                        Text("\(bucket.interval.start.formatted(period == .day ? .dateTime.hour().minute() : .dateTime.month().day())) · \(selection.display(bucket.amount))")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                }
                Chart(buckets) { bucket in
                    BarMark(x: .value("Time", bucket.interval.start, unit: period.bucketUnit),
                            y: .value(selection.axisLabel, selection.visualAmount(bucket.amount)))
                        .foregroundStyle(selection.color.gradient)
                        .cornerRadius(3)
                        .accessibilityLabel(bucket.interval.start.formatted(.dateTime.month().day().hour()))
                        .accessibilityValue(selection.display(bucket.amount))
                }
                .chartXSelection(value: $hovered)
                .chartYScale(domain: 0...max(1, (buckets.map { selection.visualAmount($0.amount) }.max() ?? 0) * 1.12))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 7)) }
                .frame(height: 205)
            }
        }
        HStack(spacing: 12) {
            Metric(title: "Period total", value: selection.display(analytics.total(in: interval, where: selection.includes)),
                   detail: selection.title, icon: selection.icon, tint: selection.color)
            Metric(title: "Current streak", value: "\(streak.current) days", detail: "Best: \(streak.longest) days",
                   icon: "flame", tint: Palette.gold, soft: Palette.goldSoft)
            Metric(title: "Personal record", value: selection.display(bestDay), detail: "Best day",
                   icon: "trophy", tint: Palette.learning, soft: Palette.learningSoft)
        }
        if selection == .focus {
            HStack(spacing: 12) {
                let weekly = store.preferences.focusWeeklyMinutes * 60
                let week = StatisticsPeriod.week.interval(containing: referenceDate)
                Metric(title: "Weekly focus goal", value: Display.duration(analytics.focus(in: week)),
                       detail: "of \(Display.duration(Double(weekly))) goal", icon: "target",
                       progress: analytics.focus(in: week) / Double(weekly))
                Metric(title: "Focus sessions", value: analytics.sessions(in: interval).formatted(), detail: "Completed",
                       icon: "checkmark.circle", tint: Palette.gold, soft: Palette.goldSoft)
                Metric(title: "Work time", value: Display.duration(analytics.work(in: interval)), detail: "Work category", icon: "briefcase")
            }
        }
        Heatmap(days: activeDays, metric: selection, endingAt: min(referenceDate, .now))
    }

    private var availableMetrics: [StatMetric] {
        let base: [StatMetric] = [.focus, .work, .learning]
        return base + store.state.activities.map(StatMetric.activity) + (store.preferences.fastingEnabled ? [.fasting] : [])
    }

    private func move(_ direction: Int) {
        if let date = Calendar.current.date(byAdding: period.calendarUnit, value: direction, to: referenceDate) {
            referenceDate = min(date, .now)
        }
    }

    private func intervalTitle(_ interval: DateInterval) -> String {
        switch period {
        case .day: interval.start.formatted(.dateTime.month(.abbreviated).day().year())
        case .month: interval.start.formatted(.dateTime.month(.wide).year())
        case .year: interval.start.formatted(.dateTime.year())
        case .week:
            interval.start.formatted(.dateTime.month(.abbreviated).day()) + " – " +
                interval.end.addingTimeInterval(-1).formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private func chartBuckets(in interval: DateInterval, analytics: Analytics) -> [ChartBucket] {
        var date = interval.start
        var buckets: [ChartBucket] = []
        let calendar = Calendar.current
        while date < interval.end, let end = calendar.date(byAdding: period.bucketUnit, value: 1, to: date), end > date {
            let bucket = DateInterval(start: date, end: min(end, interval.end))
            let value = analytics.total(in: bucket, where: selection.includes)
            buckets.append(.init(interval: bucket, amount: value))
            date = end
        }
        return buckets
    }
}

private struct ChartBucket: Identifiable {
    var interval: DateInterval
    var amount: Double
    var id: Date { interval.start }
}

private enum StatMetric: Hashable, Identifiable {
    case focus, work, learning, fasting, activity(ActivityType)

    var id: String {
        switch self {
        case .focus: "focus-time"
        case .work: "work-time"
        case .learning: "learning-time"
        case .fasting: "fasting-time"
        case .activity(let activity): activity.id
        }
    }

    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var title: String {
        switch self {
        case .focus: "Focus time"
        case .work: "Work time"
        case .learning: "Learning time"
        case .fasting: "Fasting time"
        case .activity(let activity): activity.name
        }
    }

    var icon: String {
        switch self {
        case .focus: "timer"
        case .work: "briefcase"
        case .learning: "book"
        case .fasting: "hourglass"
        case .activity(let activity): activity.icon
        }
    }

    var color: Color {
        switch self {
        case .learning: Palette.learning
        case .fasting: Palette.gold
        case .activity(let activity) where activity.unit == .milliliters: Palette.water
        default: Palette.accent
        }
    }

    var axisLabel: String {
        if case .activity(let activity) = self { return activity.unit.rawValue }
        return "Minutes"
    }

    func display(_ value: Double) -> String {
        if case .activity(let activity) = self {
            return "\(Display.amount(value)) \(activity.unit.rawValue)"
        }
        return Display.duration(value)
    }

    func visualAmount(_ value: Double) -> Double {
        if case .activity = self { return value }
        return value / 60
    }

    func includes(_ entry: LogEntry) -> Bool {
        switch self {
        case .focus: entry.kind == .focus
        case .work: entry.kind == .focus && entry.category == .work
        case .learning: LearningTracker.includes(entry)
        case .fasting: entry.kind == .fast
        case .activity(let activity): entry.kind == .activity && entry.activityID == activity.id
        }
    }
}

private struct Heatmap: View {
    var days: [Date: Double]
    var metric: StatMetric
    var endingAt: Date

    var body: some View {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: endingAt)
        let lastWeek = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        let first = calendar.date(byAdding: .weekOfYear, value: -51, to: lastWeek) ?? lastWeek
        let peak = days.values.max() ?? 0
        Surface {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    SectionTitle(title: "Consistency calendar")
                    Spacer()
                    Text("52 weeks through \(day.formatted(.dateTime.month(.abbreviated).day().year()))")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 3) {
                        ForEach(0..<52) { week in
                            VStack(spacing: 3) {
                                ForEach(0..<7) { offset in
                                    if let date = calendar.date(byAdding: .day, value: week * 7 + offset, to: first) {
                                        let value = days[date, default: 0]
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(date > day ? .clear : value == 0 ? Palette.soft : metric.color.opacity(0.30 + 0.70 * value / max(1, peak)))
                                            .frame(width: 9, height: 9)
                                            .help("\(date.formatted(date: .abbreviated, time: .omitted)) · \(metric.display(value))")
                                            .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted))
                                            .accessibilityValue(metric.display(value))
                                            .accessibilityHidden(date > day || value == 0)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
