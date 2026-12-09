import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsPage: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var loginEnabled = SystemIntegration.loginEnabled
    @State private var notificationStatus: String?
    @State private var essentialSheet = false

    var body: some View {
        PageHeader(title: "Settings", subtitle: "Choose the timing, reminders, and goals that fit your day.") { EmptyView() }
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Focus timer")
                Form {
                    NumberSetting(title: "Pomodoro", value: setting(\.focusMinutes), range: 1...240)
                    NumberSetting(title: "Short break", value: setting(\.shortBreakMinutes), range: 1...90)
                    NumberSetting(title: "Long break", value: setting(\.longBreakMinutes), range: 1...120)
                    NumberSetting(title: "Long break after", value: setting(\.longBreakEvery), range: 1...20, suffix: "sessions")
                    Toggle("Start the next focus or break automatically", isOn: setting(\.automaticFocus))
                    Toggle("Send focus timer notifications", isOn: setting(\.focusNotifications))
                    Toggle("Show countdown in the menu bar", isOn: setting(\.menuTimer))
                }
            }
        }
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Goals")
                Form {
                    NumberSetting(title: "Daily focus", value: setting(\.focusDailyMinutes), range: 5...1440, step: 5)
                    NumberSetting(title: "Weekly focus", value: setting(\.focusWeeklyMinutes), range: 5...10080, step: 5)
                    NumberSetting(title: "Daily learning", value: setting(\.learningDailyMinutes), range: 5...1440, step: 5)
                    NumberSetting(title: "Weekly learning", value: setting(\.learningWeeklyMinutes), range: 5...10080, step: 5)
                    NumberSetting(title: "Monthly learning", value: setting(\.learningMonthlyMinutes), range: 5...44640, step: 5)
                }
            }
        }
        PlanningSettingsPanel()
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Health reminders", detail: "Intervals count active focus time across sessions.")
                Form {
                    Toggle("Send health reminder notifications", isOn: reminderSetting(\.notifications))
                    NumberSetting(title: "Postpone for", value: reminderSetting(\.postponeMinutes), range: 1...60)
                }
                ForEach(store.state.reminders.rules) { rule in
                    Divider()
                    reminderRow(rule)
                }
            }
        }
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Fasting and sound")
                Form {
                    Toggle("Enable fasting and meal tracking", isOn: setting(\.fastingEnabled))
                    Toggle("Send eating window notifications", isOn: setting(\.fastingNotifications)).disabled(!store.preferences.fastingEnabled)
                    Toggle("Play the selected sound during focus", isOn: setting(\.autoSound))
                    Toggle("Continue automatic audio during breaks", isOn: setting(\.breakSound)).disabled(!store.preferences.autoSound)
                }
            }
        }
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "System and data", detail: "LifeLoop keeps your settings and history on this Mac.")
                Form {
                    Toggle("Launch at login", isOn: Binding(get: { loginEnabled }, set: { desired in
                        do { try SystemIntegration.setLogin(desired) }
                        catch { store.errorMessage = error.localizedDescription }
                        loginEnabled = SystemIntegration.loginEnabled
                    }))
                }
                HStack {
                    Button("Enable macOS notifications") {
                        Task {
                            let granted = await store.requestNotifications()
                            notificationStatus = granted ? "Notifications enabled." : "Allow LifeLoop in System Settings → Notifications."
                        }
                    }
                    .buttonStyle(ActionStyle(compact: true))
                    if let notificationStatus { Text(notificationStatus).font(.caption).foregroundStyle(Palette.muted) }
                }
                HStack {
                    Button("Export JSON…") { export(.json) }.buttonStyle(ActionStyle(compact: true))
                    Button("Export CSV…") { export(.commaSeparatedText) }.buttonStyle(ActionStyle(compact: true))
                    Button("Dashboard cards…") { essentialSheet.toggle() }.buttonStyle(ActionStyle(compact: true))
                        .popover(isPresented: $essentialSheet) { CustomizeCards() }
                }
            }
        }
    }

    private func reminderRow(_ rule: ReminderRule) -> some View {
        Form {
            Toggle(rule.kind.title, isOn: ruleBinding(rule, \.enabled))
            if rule.enabled {
                NumberSetting(title: "Every", value: ruleBinding(rule, \.minutes), range: 1...240)
                if let id = rule.kind.activityID, let activity = store.activity(id) {
                    Stepper(value: ruleBinding(rule, \.amount), in: activity.unit.increments...10000,
                            step: activity.unit.increments) {
                        LabeledContent("Amount", value: "\(Display.amount(rule.amount)) \(activity.unit.rawValue)")
                    }
                }
            }
        }
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { store.preferences[keyPath: keyPath] }, set: { value in store.updatePreferences { $0[keyPath: keyPath] = value } })
    }

    private func reminderSetting<Value>(_ keyPath: WritableKeyPath<ReminderEngine, Value>) -> Binding<Value> {
        Binding(get: { store.state.reminders[keyPath: keyPath] }, set: { value in store.updateReminderSettings { $0[keyPath: keyPath] = value } })
    }

    private func ruleBinding<Value>(_ rule: ReminderRule, _ keyPath: WritableKeyPath<ReminderRule, Value>) -> Binding<Value> {
        Binding(get: {
            store.state.reminders.rules.first(where: { $0.kind == rule.kind })?[keyPath: keyPath] ?? rule[keyPath: keyPath]
        }, set: { value in
            var updated = store.state.reminders.rules.first(where: { $0.kind == rule.kind }) ?? rule
            updated[keyPath: keyPath] = value
            store.updateRule(updated)
        })
    }

    private func export(_ type: UTType) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = type == .json ? "LifeLoop.json" : "LifeLoop.csv"
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                let data = try type == .json
                    ? DataExport.json(state: store.state, history: store.history)
                    : DataExport.csv(history: store.history)
                try data.write(to: url, options: .atomic)
            } catch {
                store.errorMessage = "Couldn’t export data. \(error.localizedDescription)"
            }
        }
    }
}

private struct PlanningSettingsPanel: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var key = ""
    @State private var hasKey = false
    @State private var keyStatus: String?
    @State private var model = ""
    @State private var instructions = ""

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Goal and planner notifications")
                Form {
                    Toggle("Send goal and planner notifications", isOn: setting(\.notifications))
                    Picker("Start of notification hours", selection: setting(\.notificationStart)) {
                        ForEach(0..<store.plan.settings.notificationEnd, id: \.self) { hour in
                            Text(hourLabel(hour)).tag(hour)
                        }
                    }
                    Picker("End of notification hours", selection: setting(\.notificationEnd)) {
                        ForEach((store.plan.settings.notificationStart + 1)...24, id: \.self) { hour in
                            Text(hourLabel(hour)).tag(hour)
                        }
                    }
                }
                Text("LifeLoop delivers these notifications while it’s running and outside active focus sessions.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
        }
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "OpenAI planner")
                Text("When you enable AI reviews, LifeLoop sends recent logged activity, goal progress, upcoming reminders, and planner preferences to OpenAI. Activity notes and the local database stay on this Mac.")
                    .font(.callout).foregroundStyle(Palette.muted)
                Form {
                    SecureField(hasKey ? "Replace API key" : "OpenAI API key", text: $key)
                    HStack {
                        Text(hasKey ? "API key saved in Keychain" : "No API key saved").font(.caption).foregroundStyle(Palette.muted)
                        Spacer()
                        if hasKey { Button("Remove key") { updateKey(remove: true) } }
                        Button("Save key") { updateKey(remove: false) }
                            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let keyStatus { Text(keyStatus).font(.caption).foregroundStyle(Palette.muted) }
                    TextField("Model ID", text: $model)
                    TextField("Additional planner instructions", text: $instructions, axis: .vertical)
                        .lineLimit(2...4)
                    Button("Save model and instructions") {
                        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.updatePlanningSettings {
                            $0.model = name.isEmpty ? "gpt-6-luna" : String(name.prefix(100))
                            $0.instructions = String(instructions.prefix(1000))
                        }
                        model = store.plan.settings.model
                        instructions = store.plan.settings.instructions
                    }
                    Picker("AI autonomy", selection: setting(\.autonomy)) {
                        ForEach(AgentAutonomy.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Review automatically after meaningful progress changes", isOn: setting(\.reviewAutomatically))
                        .disabled(store.plan.settings.autonomy == .off)
                    Toggle("Allow daily target adjustments", isOn: setting(\.allowTargets))
                    if store.plan.settings.allowTargets {
                        NumberSetting(title: "Maximum change to daily target", value: setting(\.maxTargetChange), range: 5...50, step: 5, suffix: "%")
                    }
                    Toggle("Allow changes to future Pomodoro durations", isOn: setting(\.allowFocus))
                    if store.plan.settings.allowFocus {
                        NumberSetting(title: "Minimum Pomodoro", value: setting(\.minFocusMinutes), range: 1...store.plan.settings.maxFocusMinutes)
                        NumberSetting(title: "Maximum Pomodoro", value: setting(\.maxFocusMinutes), range: store.plan.settings.minFocusMinutes...240)
                    }
                    Toggle("Allow planner to create and reschedule reminders", isOn: setting(\.allowReminders))
                }
            }
        }
        .onAppear {
            model = store.plan.settings.model
            instructions = store.plan.settings.instructions
            do { hasKey = try OpenAIKeychain.read() != nil }
            catch { keyStatus = error.localizedDescription }
        }
    }

    private func updateKey(remove: Bool) {
        do {
            if remove {
                try OpenAIKeychain.remove()
            } else {
                let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.count <= 512,
                      trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
                    keyStatus = "Enter an API key without spaces."
                    return
                }
                try OpenAIKeychain.save(trimmed)
            }
            store.agentTask?.cancel()
            key = ""
            hasKey = !remove
            keyStatus = nil
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        if hour == 24 { return "End of day" }
        let date = store.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: store.displayDay)
        return date?.formatted(date: .omitted, time: .shortened) ?? "\(hour):00"
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<PlanningSettings, Value>) -> Binding<Value> {
        Binding(get: { store.plan.settings[keyPath: keyPath] },
                set: { value in store.updatePlanningSettings { $0[keyPath: keyPath] = value } })
    }
}
