import SwiftUI

struct TodayView: View {
    @Environment(LifeLoopStore.self) private var store
    @Binding var page: Page
    @State private var customize = false
    @State private var quickLog = false

    var body: some View {
        TimerTimeline(running: true, interval: 60) { date in
            VStack(alignment: .leading, spacing: 17) { dashboard(at: date) }
        }
        .sheet(isPresented: $quickLog) { ActivityEntryEditor() }
    }

    @ViewBuilder private func dashboard(at date: Date) -> some View {
        let today = StatisticsPeriod.day.interval(containing: date)
        PageHeader(kicker: date.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                   title: "Today", subtitle: "Focus. Move. Learn. Repeat.") {
            Button { quickLog = true } label: { Label("Quick log", systemImage: "plus") }
                .buttonStyle(ActionStyle(filled: true))
        }
        HStack(alignment: .top, spacing: 16) {
            FocusHero()
                .frame(maxWidth: .infinity)
            VStack(spacing: 12) {
                UpcomingCard(page: $page, now: date)
                QuickActivityCard()
            }
            .frame(width: 266)
        }
        HStack {
            SectionTitle(title: "Today’s progress")
            Spacer()
            Button { customize.toggle() } label: { Label("Customize", systemImage: "slider.horizontal.3") }
                .buttonStyle(ActionStyle(compact: true))
                .popover(isPresented: $customize, arrowEdge: .bottom) { CustomizeCards() }
        }
        let cards = store.preferences.dashboardCards.filter { $0 != .fasting || store.preferences.fastingEnabled }
        if cards.isEmpty {
            Surface { EmptyMessage(icon: "square.grid.2x2", title: "No cards selected", detail: "Choose the metrics you want to see in Customize.") }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 4), spacing: 12) {
                ForEach(cards) { card in metric(card, in: today, now: date) }
            }
        }
        if !store.state.reminders.pending.isEmpty {
            RemindersPanel()
        }
        DailyGoalsView(today: today)
    }

    @ViewBuilder private func metric(_ card: DashboardCard, in interval: DateInterval, now: Date) -> some View {
        let stats = store.analytics
        switch card {
        case .focus:
            let target = Double(store.preferences.focusDailyMinutes * 60)
            Metric(title: card.title, value: Display.duration(stats.focus(in: interval)),
                   detail: "of \(Display.duration(target)) goal", icon: card.icon, progress: stats.focus(in: interval) / target)
        case .work:
            Metric(title: card.title, value: Display.duration(stats.work(in: interval)), detail: "Work category", icon: card.icon)
        case .learning:
            let target = Double(store.preferences.learningDailyMinutes * 60)
            Metric(title: card.title, value: Display.duration(stats.learning(in: interval)),
                   detail: "of \(Display.duration(target)) goal", icon: card.icon, tint: Palette.learning,
                   soft: Palette.learningSoft, progress: stats.learning(in: interval) / target)
        case .sessions:
            let count = stats.sessions(in: interval)
            Metric(title: card.title, value: count.formatted(), detail: "Completed today", icon: card.icon,
                   tint: Palette.gold, soft: Palette.goldSoft)
        case .posture:
            let sitting = Display.amount(stats.activity("sitting", in: interval))
            let standing = Display.amount(stats.activity("standing", in: interval))
            Metric(title: card.title, value: "\(sitting) / \(standing)", detail: "Minutes sitting / standing", icon: card.icon)
        case .exercise:
            let types = store.state.activities.filter { $0.unit == .repetitions }
            let total = types.reduce(0.0) { $0 + stats.activity($1.id, in: interval) }
            Metric(title: card.title, value: Display.amount(total), detail: "Repetitions logged", icon: card.icon,
                   tint: Palette.gold, soft: Palette.goldSoft)
        case .fasting:
            let active = store.fasting.phase == .fasting
            let elapsed = store.fasting.start.map { now.timeIntervalSince($0) } ?? 0
            Metric(title: card.title, value: active ? Display.duration(elapsed) : "—",
                   detail: active ? "Current fast" : (store.fasting.phase == .eating ? "Eating window" : "Ready to start"), icon: card.icon)
        case .water:
            let goal = store.activity("water")?.goal ?? 0
            let total = stats.activity("water", in: interval)
            Metric(title: card.title, value: "\(Display.amount(total)) mL",
                   detail: goal > 0 ? "of \(Display.amount(goal)) mL goal" : "Logged today", icon: card.icon,
                   tint: Palette.water, soft: Palette.waterSoft, progress: goal > 0 ? total / goal : nil)
        }
    }
}

private struct UpcomingCard: View {
    @Environment(LifeLoopStore.self) private var store
    @Binding var page: Page
    var now: Date

    var body: some View {
        Surface(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    SectionTitle(title: "Up next")
                    Spacer()
                    Button { page = .routines } label: { Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)) }
                        .buttonStyle(ActionStyle(compact: true))
                        .help("Open routines")
                        .accessibilityLabel("Open routines")
                }
                if let routine = store.routine.active, let step = store.routine.step {
                    row(step.title(activities: store.state.activities), routine.name, "point.topleft.down.to.point.bottomright.curvepath")
                    if routine.steps.indices.contains(store.routine.index + 1) {
                        let next = routine.steps[store.routine.index + 1]
                        row(next.title(activities: store.state.activities), next.detail(activities: store.state.activities), "arrow.turn.down.right")
                    }
                } else if let scheduled = store.upcomingRoutine(after: now) {
                    row(scheduled.routine.name, scheduled.date.formatted(.dateTime.weekday(.wide).hour().minute()), "calendar")
                } else {
                    row("No routine running", "Choose a routine to begin.", "point.topleft.down.to.point.bottomright.curvepath")
                }
                if let kind = store.state.reminders.pending.first {
                    row(kind.title, "Reminder ready", "bell")
                } else if store.timer.isRunning && store.timer.mode.isFocus && store.routine.active == nil {
                    let focus = store.state.reminders.bankedFocus + store.timer.elapsed(at: now)
                    if let next = store.state.reminders.rules.filter({ $0.enabled }).min(by: {
                        store.state.reminders.threshold(for: $0) < store.state.reminders.threshold(for: $1)
                    }) {
                        let minutes = Int(ceil(max(0, store.state.reminders.threshold(for: next) - focus) / 60))
                        row(next.kind.title, "In \(minutes) min of focus", "bell")
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            IconTile(icon: icon, size: 29)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text(detail).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct QuickActivityCard: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var lastLogged: String?

    var body: some View {
        Surface(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Quick activity")
                HStack(spacing: 6) {
                    ForEach(["water", "squats", "walking"], id: \.self) { id in
                        if let type = store.activity(id) {
                            Button {
                                if store.logActivity(id) { lastLogged = "\(type.name) logged" }
                            } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: type.icon).font(.system(size: 13, weight: .medium))
                                    Text(type.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
                                }
                                .foregroundStyle(id == "water" ? Palette.water : Palette.accent)
                                .frame(maxWidth: .infinity).frame(height: 47)
                                .background(id == "water" ? Palette.waterSoft : Palette.soft, in: .rect(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .help("Log \(Display.amount(type.defaultAmount)) \(type.unit.rawValue) of \(type.name.lowercased())")
                            .accessibilityLabel("Log \(type.name)")
                        }
                    }
                }
                Text(lastLogged ?? "Log your usual amount with one click.")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted)
            }
        }
    }
}

struct CustomizeCards: View {
    @Environment(LifeLoopStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "Dashboard cards", detail: "Choose what appears in Today.")
            ForEach(DashboardCard.allCases.filter { $0 != .fasting || store.preferences.fastingEnabled }) { card in
                Toggle(card.title, isOn: Binding(get: { store.preferences.dashboardCards.contains(card) }, set: { enabled in
                    store.updatePreferences {
                        if enabled { $0.dashboardCards.append(card) } else { $0.dashboardCards.removeAll { $0 == card } }
                    }
                }))
            }
        }
        .padding(15)
        .frame(width: 225)
    }
}

private struct DailyGoalsView: View {
    @Environment(LifeLoopStore.self) private var store
    var today: DateInterval

    var body: some View {
        let analytics = store.analytics
        let activityGoals = store.state.activities.filter { $0.goal > 0 }
        let activityCompleted = activityGoals.count { analytics.activity($0.id, in: today) >= $0.goal }
        let focusComplete = analytics.focus(in: today) >= TimeInterval(store.preferences.focusDailyMinutes * 60)
        let learningComplete = analytics.learning(in: today) >= TimeInterval(store.preferences.learningDailyMinutes * 60)
        let completed = activityCompleted + (focusComplete ? 1 : 0) + (learningComplete ? 1 : 0)
        let total = activityGoals.count + 2
        Surface(padding: 15) {
            HStack(spacing: 13) {
                IconTile(icon: "target")
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(title: "Daily goals")
                    Text("\(completed) of \(total) complete")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                Spacer()
                ProgressView(value: Double(completed), total: Double(total)).frame(maxWidth: 220)
                    .accessibilityLabel("Daily goals completed")
            }
        }
    }
}
