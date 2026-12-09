import SwiftUI

struct HealthPage: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var logging = false
    @State private var editing: ActivityType?
    @State private var historyFilter: String? = nil

    var body: some View {
        PageHeader(title: "Health", subtitle: "Make room for movement, water, and rest.") {
            Button { logging = true } label: { Label("Log activity", systemImage: "plus") }
                .buttonStyle(ActionStyle(filled: true))
        }
        if !store.state.reminders.pending.isEmpty { RemindersPanel() }
        HStack {
            SectionTitle(title: "Activity goals")
            Spacer()
            Button { editing = ActivityType(name: "", unit: .repetitions) } label: {
                Label("New activity", systemImage: "plus")
            }
            .buttonStyle(ActionStyle(compact: true))
        }
        let today = StatisticsPeriod.day.interval(containing: .now)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(store.state.activities) { activity in
                activityCard(activity, today: today)
            }
        }
        if store.preferences.fastingEnabled { FastingPanel() }
        HStack {
            SectionTitle(title: "Health history")
            Spacer()
            Picker("Filter", selection: $historyFilter) {
                Text("All activity").tag(nil as String?)
                ForEach(store.state.activities) { Text($0.name).tag(Optional($0.id)) }
                if store.preferences.fastingEnabled { Text("Fasting & meals").tag(Optional("fasting-history")) }
            }
            .labelsHidden()
            .fixedSize()
        }
        HistoryPanel(title: "Entries", entries: store.history.filter { entry in
            if entry.kind == .activity { return historyFilter == nil || historyFilter == entry.activityID }
            guard store.preferences.fastingEnabled, historyFilter == nil || historyFilter == "fasting-history" else { return false }
            return entry.kind == .fast || entry.kind == .meal
        })
        .sheet(isPresented: $logging) { ActivityEntryEditor() }
        .sheet(item: $editing) { ActivityTypeEditor(activity: $0) }
        .onChange(of: store.preferences.fastingEnabled) { _, enabled in
            if !enabled && historyFilter == "fasting-history" { historyFilter = nil }
        }
    }

    private func activityCard(_ activity: ActivityType, today: DateInterval) -> some View {
        let amount = store.analytics.activity(activity.id, in: today)
        return Surface(padding: 13) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    IconTile(icon: activity.icon, size: 31)
                    Text(activity.name).font(.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Button { editing = activity } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(ActionStyle(compact: true)).help("Edit \(activity.name)")
                        .accessibilityLabel("Edit \(activity.name)")
                    Button { store.logActivity(activity.id) } label: { Image(systemName: "plus") }
                        .buttonStyle(ActionStyle(filled: true, compact: true))
                        .help("Log \(Display.amount(activity.defaultAmount)) \(activity.unit.rawValue)")
                        .accessibilityLabel("Log \(activity.name)")
                }
                if activity.goal > 0 {
                    ProgressView(value: min(amount / activity.goal, 1))
                        .accessibilityLabel("\(activity.name) goal")
                    Text("\(Display.amount(amount)) of \(Display.amount(activity.goal)) \(activity.unit.rawValue)")
                        .font(.caption).foregroundStyle(Palette.muted)
                } else {
                    Text("\(Display.amount(amount)) \(activity.unit.rawValue) today")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
        }
    }
}

struct RemindersPanel: View {
    @Environment(LifeLoopStore.self) private var store

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Health reminders")
                ForEach(store.state.reminders.pending) { kind in
                    HStack {
                        IconTile(icon: "bell", background: Palette.goldSoft)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(kind.title).font(.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                            Text(kind.detail).font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button("Skip") { store.resolveReminder(kind, .skip) }.buttonStyle(ActionStyle(compact: true))
                        Button("Postpone") { store.resolveReminder(kind, .postpone) }.buttonStyle(ActionStyle(compact: true))
                        Button("Complete") { store.resolveReminder(kind, .complete) }.buttonStyle(ActionStyle(filled: true, compact: true))
                    }
                }
            }
        }
    }
}

private struct ActivityTypeEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State var activity: ActivityType

    var body: some View {
        let known = store.activity(activity.id) != nil
        let builtIn = ActivityType.defaults.contains { $0.id == activity.id }
        EditorFrame(title: known ? "Edit activity" : "New activity",
                    disabled: activity.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !activity.defaultAmount.isFinite || activity.defaultAmount <= 0
                    || !activity.goal.isFinite || activity.goal < 0) {
            activity.name = activity.name.trimmingCharacters(in: .whitespacesAndNewlines)
            store.saveActivity(activity)
        } content: {
            Form {
                TextField("Activity name", text: $activity.name).disabled(builtIn)
                Picker("Unit", selection: $activity.unit) {
                    ForEach(ActivityUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(known)
                TextField("Quick-log amount", value: $activity.defaultAmount, format: .number)
                TextField("Daily goal", value: $activity.goal, format: .number)
                Text("Set the daily goal to 0 to keep this activity optional.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(18)
        }
    }
}

struct FastingPanel: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var starting = false
    @State private var meal = false

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "Fasting", detail: "Plan your fasting and eating windows.")
                    Spacer()
                    Button { meal = true } label: { Label("Log meal", systemImage: "fork.knife") }
                        .buttonStyle(ActionStyle(compact: true))
                }
                if store.fasting.phase == .ready {
                    VStack(alignment: .leading, spacing: 9) {
                        Picker("Schedule", selection: Binding(get: { store.preferences.fastingPlan }, set: { plan in
                            store.updatePreferences { $0.fastingPlan = plan }
                        })) {
                            ForEach(FastingPlan.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if store.preferences.fastingPlan == .custom {
                            HStack(spacing: 16) {
                                customHours("Fasting hours", \.customFastHours)
                                customHours("Eating hours", \.customEatHours)
                            }
                        }
                        let durations = store.preferences.fastingDurations
                        Text("\(Display.duration(durations.fast)) fasting · \(Display.duration(durations.eat)) eating")
                            .font(.callout).foregroundStyle(Palette.muted)
                        Button("Start fast…") { starting = true }.buttonStyle(ActionStyle(filled: true))
                    }
                } else {
                    TimerTimeline(running: true) { now in
                        let start = store.fasting.start ?? now
                        let end = store.fasting.deadline ?? now
                        let elapsed = max(0, min(now, end).timeIntervalSince(start))
                        let remaining = max(0, end.timeIntervalSince(now))
                        HStack(spacing: 16) {
                            IconTile(icon: store.fasting.phase == .fasting ? "hourglass" : "fork.knife", size: 43)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(store.fasting.phase == .fasting ? "Fasting · \(store.fasting.plan.rawValue)" : "Eating window")
                                    .font(.callout.weight(.semibold))
                                Text(Display.clock(elapsed) + " elapsed")
                                    .font(.title2.monospacedDigit())
                                Text(Display.duration(remaining) + " remaining").font(.caption).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            if store.fasting.phase == .fasting {
                                Button("End fast") { store.finishFast() }.buttonStyle(ActionStyle())
                            } else {
                                Button("Close eating window") { store.endEatingWindow() }.buttonStyle(ActionStyle())
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $starting) { FastStartEditor() }
        .sheet(isPresented: $meal) { MealEditor() }
    }

    private func customHours(_ title: String, _ keyPath: WritableKeyPath<Preferences, Double>) -> some View {
        Stepper(value: Binding(get: { store.preferences[keyPath: keyPath] }, set: { hours in
            store.updatePreferences { $0[keyPath: keyPath] = hours }
        }), in: 0.5...48, step: 0.5) {
            LabeledContent(title, value: Display.amount(store.preferences[keyPath: keyPath]))
        }
    }
}

private struct FastStartEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var start = Date()

    var body: some View {
        EditorFrame(title: "Start a fast", saveTitle: "Start") {
            store.beginFast(at: start)
        } content: {
            Form { DatePicker("Fasting began", selection: $start, in: ...Date.now) }.padding(18)
        }
    }
}

private struct MealEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var title = ""
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        EditorFrame(title: "Log a meal", saveTitle: "Log", disabled: trimmed.isEmpty) {
            store.saveEntry(.init(kind: .meal, date: date, amount: 1, label: trimmed, note: note))
        } content: {
            Form {
                TextField("Meal", text: $title)
                DatePicker("Date", selection: $date, in: ...Date.now)
                TextField("Note", text: $note, axis: .vertical).lineLimit(2...4)
            }
            .padding(18)
        }
    }
}
