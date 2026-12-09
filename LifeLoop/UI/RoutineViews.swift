import SwiftUI

struct RoutinesPage: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var editing: Routine?
    @State private var deleting: Routine?

    var body: some View {
        PageHeader(title: "Routines", subtitle: "Build a repeatable rhythm of focus and healthy breaks.") {
            Button {
                editing = Routine(name: "", steps: [.init()])
            } label: { Label("New routine", systemImage: "plus") }
                .buttonStyle(ActionStyle(filled: true))
        }
        .sheet(item: $editing) { RoutineEditor(routine: $0) }
        if let active = store.routine.active, let step = store.routine.step {
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SectionTitle(title: active.name,
                                     detail: "Step \(store.routine.index + 1) of \(active.steps.count) · Round \(store.routine.round)")
                        Spacer()
                        Button("Stop routine") { store.stopRoutine() }.buttonStyle(ActionStyle(compact: true))
                    }
                    FocusHero()
                    if step.kind == .activity && store.routine.phase != .completed {
                        Text("Confirm \(step.title(activities: store.state.activities).lowercased()) when you’ve finished.")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                }
            }
        }
        if store.state.routines.isEmpty {
            Surface {
                EmptyMessage(icon: Page.routines.icon, title: "No saved routines", detail: "Add a routine to combine focus sessions and activities.")
            }
        }
        ForEach(store.state.routines) { routine in routineCard(routine) }
        .confirmationDialog("Delete this routine?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete routine", role: .destructive) {
                if let deleting { store.deleteRoutine(deleting.id) }
                deleting = nil
            }
        }
    }

    private func routineCard(_ routine: Routine) -> some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    IconTile(icon: Page.routines.icon, size: 38)
                    SectionTitle(title: routine.name, detail: summary(routine))
                    Spacer()
                    Button("Edit") { editing = routine }.buttonStyle(ActionStyle(compact: true))
                    Button {
                        deleting = routine
                    } label: { Image(systemName: "trash") }
                        .buttonStyle(ActionStyle(compact: true)).help("Delete routine").accessibilityLabel("Delete routine")
                        .disabled(store.routine.active?.id == routine.id)
                    Button("Start") { store.startRoutine(routine) }.buttonStyle(ActionStyle(filled: true, compact: true))
                        .disabled(store.routine.active != nil || store.timer.isStarted)
                }
                ForEach(Array(routine.steps.enumerated()), id: \.element.id) { index, step in
                    HStack(spacing: 10) {
                        Text((index + 1).formatted()).font(.caption.monospacedDigit())
                            .foregroundStyle(Palette.accent).frame(width: 22, height: 22)
                            .background(Palette.soft, in: Circle())
                        Text(step.title(activities: store.state.activities)).font(.callout.weight(.medium))
                        if step.optional {
                            Text("Optional").font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Text(step.detail(activities: store.state.activities)).font(.caption).foregroundStyle(Palette.muted)
                    }
                }
            }
        }
    }

    private func summary(_ routine: Routine) -> String {
        let transition = routine.automatic ? "Automatic transitions" : "Manual transitions"
        let repeats = routine.repeats ? "Repeats" : "Runs once"
        let schedule = routine.upcoming(after: .now, lastStarted: store.routine.scheduledRuns[routine.id])
        return [repeats, transition, schedule.map { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }].compactMap { $0 }
            .joined(separator: " · ")
    }
}

private struct RoutineEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State var routine: Routine
    @State private var selectedID: UUID?

    var body: some View {
        let title = routine.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let eligibleSteps = routine.skipOptional == true ? routine.steps.filter { !$0.optional } : routine.steps
        let invalidAmount = routine.steps.contains { $0.kind == .activity && (!$0.amount.isFinite || $0.amount <= 0) }
        EditorFrame(title: store.state.routines.contains { $0.id == routine.id } ? "Edit routine" : "New routine",
                    disabled: title.isEmpty || eligibleSteps.isEmpty || invalidAmount || (routine.scheduled && routine.days.isEmpty),
                    width: 620) {
            routine.name = title
            store.saveRoutine(routine)
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Form {
                        TextField("Routine name", text: $routine.name)
                        Toggle("Repeat continuously", isOn: $routine.repeats)
                        Toggle("Automatic transitions", isOn: $routine.automatic)
                        Toggle("Notify me at each step", isOn: $routine.notify)
                        Toggle("Skip optional steps", isOn: Binding(get: { routine.skipOptional ?? false }, set: { routine.skipOptional = $0 }))
                        Toggle("Start on a workday schedule", isOn: $routine.scheduled)
                        if routine.scheduled {
                            DatePicker("Start time", selection: scheduleTime, displayedComponents: .hourAndMinute)
                            HStack(spacing: 6) {
                                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                                    Toggle(Calendar.current.shortWeekdaySymbols[day - 1], isOn: weekday(day))
                                        .toggleStyle(.button)
                                }
                            }
                        }
                    }
                    Divider()
                    HStack {
                        SectionTitle(title: "Steps")
                        Spacer()
                        Button("Add focus") { append(.init()) }
                        Button("Add activity") { append(.init(kind: .activity)) }
                    }
                    ForEach(Array(routine.steps.enumerated()), id: \.element.id) { index, step in
                        DisclosureGroup(isExpanded: Binding(get: { selectedID == step.id }, set: { expanded in
                            selectedID = expanded ? step.id : nil
                        })) {
                            stepFields($routine.steps[index])
                                .padding(.top, 8)
                        } label: {
                            HStack {
                                Text("\(index + 1). \(step.title(activities: store.state.activities))")
                                Spacer()
                                Button { routine.steps.swapAt(index, index - 1) } label: { Image(systemName: "arrow.up") }
                                    .disabled(index == 0).help("Move step up").accessibilityLabel("Move step up")
                                Button { routine.steps.swapAt(index, index + 1) } label: { Image(systemName: "arrow.down") }
                                    .disabled(index + 1 == routine.steps.count).help("Move step down").accessibilityLabel("Move step down")
                                Button(role: .destructive) { routine.steps.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                    .help("Remove step").accessibilityLabel("Remove step")
                            }
                        }
                        .padding(7)
                        .background(Palette.canvas, in: .rect(cornerRadius: 6))
                    }
                }
                .padding(18)
            }
            .frame(height: 470)
        }
    }

    private func stepFields(_ step: Binding<RoutineStep>) -> some View {
        Form {
            if step.wrappedValue.kind == .focus {
                NumberSetting(title: "Duration", value: step.minutes, range: 1...240)
                Picker("Posture", selection: step.posture) { ForEach(Posture.allCases) { Text($0.title).tag($0) } }
                Picker("Category", selection: step.category) { ForEach(FocusCategory.allCases) { Text($0.rawValue).tag($0) } }
                if step.wrappedValue.category == .learning {
                    Picker("Learning subject", selection: step.subjectID) {
                        Text("Unassigned").tag(nil as UUID?)
                        ForEach(store.state.subjects) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            } else {
                let type = store.activity(step.wrappedValue.activityID)
                Picker("Activity", selection: step.activityID) {
                    ForEach(store.state.activities) { Text($0.name).tag($0.id) }
                }
                .onChange(of: step.wrappedValue.activityID) { _, id in step.amount.wrappedValue = store.activity(id)?.defaultAmount ?? 1 }
                TextField("Amount (\(type?.unit.rawValue ?? "units"))", value: step.amount, format: .number)
            }
            Toggle("Optional step", isOn: step.optional)
        }
    }

    private func append(_ step: RoutineStep) {
        routine.steps.append(step)
        selectedID = step.id
    }

    private var scheduleTime: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: routine.startHour, minute: routine.startMinute, second: 0, of: .now) ?? .now
        }, set: { date in
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            routine.startHour = time.hour ?? 9
            routine.startMinute = time.minute ?? 0
        })
    }

    private func weekday(_ day: Int) -> Binding<Bool> {
        Binding(get: { routine.days.contains(day) }, set: { active in
            if active { routine.days.insert(day) } else { routine.days.remove(day) }
        })
    }
}
