import SwiftUI

struct GoalsPage: View {
    @Environment(LifeLoopStore.self) private var store
    @Binding var page: Page
    @State private var goalEditor: SmartGoal?
    @State private var reminderEditor: PlanReminder?

    var body: some View {
        PageHeader(title: "Goals", subtitle: "Set a deadline and track your daily pace.") {
            Button {
                let today = store.currentDay.start
                let deadline = store.calendar.date(byAdding: .day, value: 9, to: today) ?? today
                goalEditor = SmartGoal(start: today, deadline: deadline)
            } label: {
                Label("New goal", systemImage: "plus")
            }
            .buttonStyle(ActionStyle(filled: true))
        }
        if store.plan.goals.isEmpty {
            Surface { Text("Add a study, focus, or activity goal to see your daily target.").foregroundStyle(Palette.muted) }
        }
        ForEach(store.plan.goals) { goal in
            Surface {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top) {
                        SectionTitle(title: goal.title, detail: "\(goal.metric.title) · Due \(goal.deadline.formatted(date: .abbreviated, time: .omitted))")
                        Spacer()
                        Button("Edit") { goalEditor = goal }.buttonStyle(ActionStyle(compact: true))
                    }
                    GoalProgressSummary(goal: goal)
                }
            }
        }
        reminders
        plannerReview
            .sheet(item: $goalEditor) { GoalEditor(goal: $0) }
            .sheet(item: $reminderEditor) { PlanReminderEditor(reminder: $0) }
    }

    private var reminders: some View {
        Surface {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(title: "Scheduled reminders")
                    Spacer()
                    Button("New reminder") {
                        reminderEditor = PlanReminder(date: store.clock().addingTimeInterval(3600))
                    }
                    .buttonStyle(ActionStyle(compact: true))
                }
                ForEach(store.plan.reminders.sorted { $0.date < $1.date }) { reminder in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(reminder.title).font(.callout.weight(.semibold))
                            Text(reminder.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        if store.plan.sentReminders[reminder.id] == reminder.date {
                            Text("Sent").font(.caption).foregroundStyle(Palette.muted)
                        }
                        Button("Edit") { reminderEditor = reminder }.buttonStyle(ActionStyle(compact: true))
                    }
                }
                if store.plan.reminders.isEmpty {
                    Text("No scheduled reminders.").font(.callout).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private var plannerReview: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "AI planner")
                    Spacer()
                    if store.plan.settings.autonomy == .off {
                        Button("Open Settings") { page = .settings }.buttonStyle(ActionStyle(compact: true))
                    } else {
                        Button(store.agentIsReviewing ? "Reviewing…" : "Review my plan") { store.reviewPlan() }
                            .buttonStyle(ActionStyle(compact: true)).disabled(store.agentIsReviewing)
                    }
                }
                if let status = store.agentStatus { Text(status).font(.caption).foregroundStyle(Palette.muted) }
                if let advice = store.plan.advice { Text(advice).font(.callout).textSelection(.enabled) }
                ForEach(store.plan.proposals) { proposal in
                    Divider()
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(proposal.title).font(.callout.weight(.semibold))
                            Text(proposal.reason).font(.callout)
                            Text("\(proposal.status.rawValue) · \(proposal.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        if proposal.status == .pending {
                            Button("Dismiss") { store.resolveProposal(proposal.id, as: .dismissed) }
                            Button("Apply") { store.resolveProposal(proposal.id, as: .applied) }
                                .disabled(store.plan.settings.autonomy == .off)
                        }
                        if proposal.status == .applied {
                            Button("Undo") { store.resolveProposal(proposal.id, as: .undone) }
                        }
                    }
                    .buttonStyle(ActionStyle(compact: true))
                }
            }
        }
    }
}

struct GoalProgressSummary: View {
    @Environment(LifeLoopStore.self) private var store
    var goal: SmartGoal
    var compact = false

    var body: some View {
        let progress = store.progress(for: goal)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if compact { Text(goal.title).fontWeight(.semibold).lineLimit(1) }
                else { Text("Overall progress") }
                Spacer()
                Text("\(amount(progress.completed)) / \(amount(goal.target, target: true))").monospacedDigit()
            }
            ProgressView(value: min(progress.completed / goal.target, 1))
                .accessibilityLabel("Overall progress for \(goal.title)")
            if progress.completed >= goal.target {
                Text("Goal complete")
            } else if progress.upcoming {
                Text("Starts \(goal.start.formatted(date: .abbreviated, time: .omitted))")
            } else if progress.daysLeft > 0 {
                Text("Today \(amount(progress.today)) / \(amount(progress.dailyTarget, target: true))")
                if !compact, progress.daysLeft > 1 {
                    let remaining = max(0, goal.target - progress.completed)
                    Text("\(amount(remaining / Double(progress.daysLeft - 1), target: true)) per day after today at current progress")
                }
            } else {
                Text("Deadline passed")
            }
        }
        .font(compact ? .caption : .callout)
        .foregroundStyle(Palette.muted)
    }

    private func amount(_ value: Double, target: Bool = false) -> String {
        if goal.metric.isTime { return Display.duration((target ? value.rounded(.up) : value) * 60) }
        if goal.metric == .sessions && target { return Display.amount(value.rounded(.up)) }
        let unit = goal.activityID.flatMap(store.activity)?.unit.rawValue
        return unit.map { "\(Display.amount(value)) \($0)" } ?? Display.amount(value)
    }
}

private struct GoalEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var goal: SmartGoal
    @State private var error: String?
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionTitle(title: saved ? "Edit goal" : "New goal")
            Form {
                TextField("Name", text: $goal.title)
                Picker("Measure", selection: $goal.metric) {
                    ForEach(GoalMetric.allCases) { Text($0.title).tag($0) }
                }
                if goal.metric == .activity {
                    Picker("Activity", selection: $goal.activityID) {
                        Text("Select an activity").tag(nil as String?)
                        ForEach(store.state.activities) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                TextField("Target (\(unit))", value: target, format: .number)
                DatePicker("Starts", selection: $goal.start, displayedComponents: .date)
                DatePicker("Deadline", selection: $goal.deadline, displayedComponents: .date)
                Toggle("Daily reminder", isOn: Binding(
                    get: { goal.reminderMinute != nil },
                    set: { goal.reminderMinute = $0 ? 17 * 60 : nil }
                ))
                if goal.reminderMinute != nil {
                    DatePicker("Reminder time", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                if saved { Button("Delete goal", role: .destructive) { confirmDelete = true } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if store.saveGoal(goal) { dismiss() }
                    else { error = "Enter a name, a positive target, and a deadline on or after the start date. Use whole focus sessions." }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .confirmationDialog("Delete \(goal.title)?", isPresented: $confirmDelete) {
            Button("Delete goal", role: .destructive) { store.deleteGoal(goal.id); dismiss() }
        }
    }

    private var saved: Bool { store.plan.goals.contains { $0.id == goal.id } }
    private var unit: String {
        if goal.metric.isTime { return "hours" }
        if goal.metric == .sessions { return "sessions" }
        return goal.activityID.flatMap(store.activity)?.unit.rawValue ?? "quantity"
    }

    private var target: Binding<Double> {
        Binding(get: { goal.target / (goal.metric.isTime ? 60 : 1) },
                set: { goal.target = $0 * (goal.metric.isTime ? 60 : 1) })
    }

    private var reminderTime: Binding<Date> {
        Binding(get: {
            let minute = goal.reminderMinute ?? 0
            let noon = store.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: .now) ?? .now
            return store.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: noon) ?? noon
        }, set: {
            let parts = store.calendar.dateComponents([.hour, .minute], from: $0)
            goal.reminderMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }
}

private struct PlanReminderEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var reminder: PlanReminder
    @State private var error = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: saved ? "Edit reminder" : "New reminder")
            Form {
                TextField("Title", text: $reminder.title)
                DatePicker("Date and time", selection: $reminder.date)
            }
            Text("LifeLoop delivers reminders during your notification hours and between focus sessions.")
                .font(.callout).foregroundStyle(Palette.muted)
            if error { Text("Enter a title of up to 100 characters and choose a future time.").font(.callout).foregroundStyle(.red) }
            HStack {
                if saved { Button("Delete", role: .destructive) { store.deletePlanReminder(reminder.id); dismiss() } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if store.savePlanReminder(reminder) { dismiss() }
                    else { error = true }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private var saved: Bool { store.plan.reminders.contains { $0.id == reminder.id } }
}
