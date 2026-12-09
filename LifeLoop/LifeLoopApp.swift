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
            let persistence = try Persistence(inMemory: environment["XCTestBundlePath"] != nil, url: storeURL)
            store = try LifeLoopStore(persistence: persistence, system: SystemIntegration())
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

        LifeLoopMenuBar(store: session.store)
    }
}

private struct LifeLoopMenuBar: Scene {
    var store: LifeLoopStore?

    var body: some Scene {
        MenuBarExtra(store?.menuBar.title ?? "∞") {
            if let store {
                MenuBarPanel().environment(store)
            } else {
                Text("The local store is unavailable. Open LifeLoop to retry.").padding()
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarPanel: View {
    @Environment(LifeLoopStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FocusHero(presentation: .floating)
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
        .frame(width: 321)
        .background(Palette.canvas)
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
