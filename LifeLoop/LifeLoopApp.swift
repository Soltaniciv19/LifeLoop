import AppKit
import SwiftUI

@MainActor @Observable
private final class AppSession {
    var store: LifeLoopStore?
    var error: String?
    var page = Page.today

    init() { load() }

    func load() {
        do {
            let environment = ProcessInfo.processInfo.environment
            let storeURL = environment["LIFELOOP_STORE_PATH"].map { URL(filePath: $0) }
            let testing = environment["XCTestBundlePath"] != nil
            let persistence = try Persistence(inMemory: testing, url: storeURL)
            store = try LifeLoopStore(persistence: persistence, system: testing ? nil : SystemIntegration())
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

@main
struct LifeLoopApp: App {
    @State private var session = AppSession()

    var body: some Scene {
        Window("LifeLoop", id: "main") {
            @Bindable var session = session
            Group {
                if let store = session.store {
                    AppShell(page: $session.page)
                        .environment(store)
                } else {
                    VStack(spacing: 13) {
                        Text("LifeLoop couldn’t open its local store.").font(.headline)
                        Text(session.error ?? "").foregroundStyle(.secondary).textSelection(.enabled)
                        Button("Retry") { session.load() }
                    }
                    .padding(25)
                    .frame(minWidth: 420, minHeight: 180)
                }
            }
            .windowDismissBehavior(.enabled)
            .windowMinimizeBehavior(.enabled)
            .windowFullScreenBehavior(.enabled)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1110, height: 789)
        .commands { LifeLoopCommands(session: session) }

        Window("Focus Timer", id: "floating") {
            if let store = session.store {
                FocusHero(presentation: .floating)
                    .environment(store)
                    .padding(8)
                    .background(Palette.canvas)
                    .background(FloatingWindow())
                    .frame(width: 267)
            }
        }
        .defaultPosition(.topTrailing)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        LifeLoopMenuBar(store: session.store) { session.page = .goals }
    }
}

private struct LifeLoopMenuBar: Scene {
    var store: LifeLoopStore?
    var showGoals: () -> Void

    var body: some Scene {
        MenuBarExtra {
            if let store {
                MenuBarPanel(showGoals: showGoals).environment(store)
            } else {
                Text("The local store is unavailable. Open LifeLoop to retry.").padding()
            }
        } label: {
            Text(store?.menuBar.title ?? "LifeLoop")
                .monospacedDigit()
                .accessibilityLabel("LifeLoop timer")
                .accessibilityValue(store?.menuBar.title ?? "")
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarPanel: View {
    @Environment(LifeLoopStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var feedback: String?
    var showGoals: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FocusHero(presentation: .floating)
            dashboard
            HStack {
                Button("Log water") {
                    if store.logActivity("water") { feedback = "Water logged" }
                }
                Button(store.audio.isPlaying ? "Pause audio" : "Play audio") { store.audio.toggle(store.preferences) }
            }
            .buttonStyle(ActionStyle(compact: true))
            if let feedback { Text(feedback).font(.caption).foregroundStyle(Palette.muted) }
            if let reminder = store.state.reminders.pending.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text(reminder.title).font(.callout.weight(.semibold))
                    HStack {
                        Button("Complete") { store.resolveReminder(reminder, .complete) }
                        Button("Postpone") { store.resolveReminder(reminder, .postpone) }
                        Button("Skip") { store.resolveReminder(reminder, .skip) }
                    }
                    .buttonStyle(ActionStyle(compact: true))
                }
            }
            Divider()
            HStack {
                Button("Open LifeLoop") { open("main") }
                Button("Float timer") { open("floating") }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(ActionStyle(compact: true))
        }
        .padding(12)
        .frame(width: 355)
        .background(Palette.canvas)
    }

    private var dashboard: some View {
        let analytics = store.analytics
        let today = store.currentDay
        let study = analytics.learning(in: today)
        let sessions = analytics.sessions(in: today)
        let movement = store.history.filter {
            $0.kind == .activity && $0.date >= today.start && $0.date < today.end
                && !["water", "sitting", "eyes"].contains($0.activityID ?? "")
        }
        let activityIDs = Set(movement.compactMap(\.activityID))
        let activities = store.state.activities.filter { activityIDs.contains($0.id) }.prefix(3)
        let goals = store.plan.goals.filter {
            store.calendar.startOfDay(for: $0.start) <= today.start && store.calendar.startOfDay(for: $0.deadline) >= today.start
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Today").font(.headline)
                Spacer()
                Button("Goals") { showGoals(); open("main") }.buttonStyle(ActionStyle(compact: true))
            }
            HStack(spacing: 12) {
                metric("Study time", Display.duration(study))
                metric("Focus sessions", "\(sessions)")
                metric("Movement logs", "\(movement.count)")
            }
            if !activities.isEmpty {
                Text(activities.map(\.name).joined(separator: " · "))
                    .lineLimit(1).font(.caption).foregroundStyle(Palette.muted)
            }
            Divider()
            if goals.isEmpty {
                let studyTarget = Double(store.preferences.learningDailyMinutes * 60)
                let focus = analytics.focus(in: today)
                let focusTarget = Double(store.preferences.focusDailyMinutes * 60)
                dailyProgress("Study goal", done: study, target: studyTarget)
                dailyProgress("Focus goal", done: focus, target: focusTarget)
            } else {
                ForEach(goals.prefix(2)) { goal in GoalProgressSummary(goal: goal, compact: true) }
                if goals.count > 2 {
                    Button("All \(goals.count) goals") { showGoals(); open("main") }.buttonStyle(.link)
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dailyProgress(_ title: String, done: Double, target: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Display.duration(done)) / \(Display.duration(target))").monospacedDigit()
            }
            ProgressView(value: min(1, done / max(1, target))).accessibilityLabel(title)
        }
        .font(.caption)
        .foregroundStyle(Palette.muted)
    }

    private func open(_ id: String) {
        NSApp.activate()
        openWindow(id: id)
    }
}

private struct LifeLoopCommands: Commands {
    var session: AppSession
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                session.page = .settings
                openWindow(id: "main")
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        CommandMenu("LifeLoop") {
            Button("Show Today") {
                session.page = .today
                openWindow(id: "main")
            }
            .keyboardShortcut("1", modifiers: .command)
            Button("Show Focus") {
                session.page = .focus
                openWindow(id: "main")
            }
            .keyboardShortcut("2", modifiers: .command)
            Divider()
            Button("Start, Pause, or Resume") { session.store?.toggleTimer() }
                .keyboardShortcut(.space, modifiers: [.command, .shift])
                .disabled(session.store == nil)
            Button("Skip Current Step") { session.store?.finishTimer(skip: true) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                .disabled(session.store == nil)
            Button("Log Water") { session.store?.logActivity("water") }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(session.store == nil)
            Button("Show Floating Timer") { openWindow(id: "floating") }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }
    }
}

private struct FloatingWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowAnchor { WindowAnchor() }
    func updateNSView(_ nsView: WindowAnchor, context: Context) {}

    final class WindowAnchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.level = .floating
            window?.collectionBehavior.insert(.fullScreenAuxiliary)
            window?.isMovableByWindowBackground = true
        }
    }
}
