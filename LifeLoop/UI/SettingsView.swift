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
                    Toggle("Show live timer in the menu bar", isOn: setting(\.menuTimer))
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
