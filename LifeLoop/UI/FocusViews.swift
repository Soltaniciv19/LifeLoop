import SwiftUI

enum TimerPresentation {
    case dashboard, full, floating
}

struct FocusHero: View {
    @Environment(LifeLoopStore.self) private var store
    var presentation = TimerPresentation.dashboard

    private var expanded: Bool { presentation == .full }
    private var isFloating: Bool { presentation == .floating }
    private var timer: FocusEngine {
        store.routine.step?.kind == .activity ? store.routine.activityClock : store.timer
    }
    private var title: String {
        if let step = store.routine.step { return step.title(activities: store.state.activities) }
        return timer.mode.isFocus ? "Focus session" : timer.mode.title
    }
    private var detail: String {
        if let routine = store.routine.active { return routine.name }
        guard timer.mode.isFocus else { return "Take a moment to reset." }
        if let subject = store.subject(timer.subjectID), timer.category == .learning { return subject.name }
        if timer.category == .custom && !timer.customCategory.isEmpty { return timer.customCategory }
        return timer.category.rawValue + " · " + timer.posture.title.lowercased()
    }
    private var status: String {
        if store.routine.phase == .completed { return "Step complete" }
        if timer.isRunning { return "In progress" }
        if store.routine.step?.kind == .activity, timer.clockValue(at: .now) == 0, timer.duration != nil {
            return "Ready to confirm"
        }
        return timer.isStarted ? "Paused" : "Ready"
    }

    var body: some View {
        VStack(spacing: expanded ? 18 : 12) {
            if !isFloating {
                HStack {
                    Label(title, systemImage: "timer").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(Color(hex: 0xB7D4A0)).frame(width: 5, height: 5)
                        Text(status).font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.white.opacity(0.10), in: Capsule())
                }
                .foregroundStyle(Palette.heroForeground)
            }
            TimerTimeline(running: timer.isRunning) { date in
                TimerDial(timer: timer, date: date, detail: detail, size: expanded ? 241 : (isFloating ? 136 : 172))
            }
            FocusControls(onHero: true, compact: isFloating)
        }
        .padding(isFloating ? 13 : (expanded ? 24 : 18))
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(LinearGradient(colors: [Color(hex: 0x173B31), Color(hex: 0x245344), Color(hex: 0x315B48)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Contours()
                .stroke(Palette.heroForeground.opacity(0.09), lineWidth: 1)
                .clipShape(.rect(cornerRadius: 20))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct Contours: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for offset in 0..<9 {
            let step = CGFloat(offset) * 15
            path.move(to: CGPoint(x: rect.width * 0.39 + step, y: rect.height + 25))
            path.addQuadCurve(to: CGPoint(x: rect.width + 28, y: rect.height * 0.05 + step),
                              control: CGPoint(x: rect.width * 0.78 + step, y: rect.height * 0.31 + step / 4))
        }
        return path
    }
}

private struct TimerDial: View {
    var timer: FocusEngine
    var date: Date
    var detail: String
    var size: CGFloat

    var body: some View {
        let elapsed = timer.elapsed(at: date)
        let progress = timer.duration.map { max(0, 1 - elapsed / max(1, $0)) } ?? 1
        ZStack {
            Circle().inset(by: 2).strokeBorder(.white.opacity(0.12), lineWidth: 1)
            Circle().inset(by: 10).strokeBorder(.white.opacity(0.16), lineWidth: 5)
            Circle().inset(by: 12.5)
                .trim(from: 0, to: progress)
                .stroke(AngularGradient(colors: [Color(hex: 0xCBE0AD), Color(hex: 0x89B3A0), Color(hex: 0xCBE0AD)],
                                        center: .center), style: .init(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 5) {
                Text(Display.clock(timer.clockValue(at: date)))
                    .font(.system(size: size * 0.30, weight: .light, design: .rounded))
                    .monospacedDigit().tracking(-2)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(Palette.heroForeground)
                    .accessibilityLabel("Timer")
                    .accessibilityValue(Display.clock(timer.clockValue(at: date)))
                Text(detail)
                    .font(.system(size: size < 150 ? 9 : 10, weight: .medium))
                    .lineLimit(1).foregroundStyle(Palette.heroSecondary)
            }
            .frame(width: size * 0.77)
        }
        .frame(width: size, height: size)
    }
}

struct FocusControls: View {
    @Environment(LifeLoopStore.self) private var store
    var onHero = false
    var compact = false

    var body: some View {
        if let step = store.routine.step, step.kind == .activity {
            HStack(spacing: 7) {
                if store.routine.phase == .completed {
                    mainButton("Next step", "arrow.right") { store.toggleRoutineStep() }
                } else {
                    mainButton("Complete", "checkmark") { store.finishRoutineStep() }
                    let clock = store.routine.activityClock
                    if clock.duration == nil || clock.clockValue(at: .now) > 0 {
                        auxiliary(clock.isRunning ? "Pause timer" : (clock.isStarted ? "Resume timer" : "Time activity"),
                                  clock.isRunning ? "pause" : "timer") { store.toggleRoutineStep() }
                    }
                    auxiliary("Skip step", "forward.end") { store.finishRoutineStep(skip: true) }
                }
            }
        } else {
            let timer = store.timer
            let completed = store.routine.phase == .completed
            HStack(spacing: 7) {
                let label = completed ? "Next step" : timer.isRunning ? "Pause" : (timer.isStarted ? "Resume" : "Start focus")
                let startLabel = !timer.mode.isFocus && label == "Start focus" ? "Start break" : label
                mainButton(startLabel, completed ? "arrow.right" : (timer.isRunning ? "pause.fill" : "play.fill")) {
                    store.toggleTimer()
                }
                if timer.isStarted {
                    auxiliary("Finish session", "checkmark") { store.finishTimer() }
                }
                if !completed {
                    auxiliary("Skip", "forward.end") { store.finishTimer(skip: true) }
                }
                if store.routine.active == nil && timer.isStarted && !compact {
                    auxiliary("Reset timer", "arrow.counterclockwise") { store.resetTimer() }
                }
            }
        }
    }

    private func mainButton(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }
            .buttonStyle(ActionStyle(filled: true, onHero: onHero, compact: compact))
    }

    private func auxiliary(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(minWidth: 12) }
            .buttonStyle(ActionStyle(onHero: onHero, compact: compact))
            .help(title)
            .accessibilityLabel(title)
    }
}

struct FocusPage: View {
    @Environment(LifeLoopStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        PageHeader(title: "Focus", subtitle: "Protect time for the work that matters.") {
            Button { openWindow(id: "floating") } label: { Label("Floating timer", systemImage: "macwindow") }
                .buttonStyle(ActionStyle())
        }
        FocusHero(presentation: .full)
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Session setup")
                Form {
                    Picker("Mode", selection: timerBinding(\.mode)) {
                        ForEach(FocusMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Category", selection: timerBinding(\.category)) {
                        ForEach(FocusCategory.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if store.timer.category == .custom {
                        TextField("Category name", text: timerBinding(\.customCategory))
                    }
                    if store.timer.category == .learning {
                        Picker("Learning subject", selection: timerBinding(\.subjectID)) {
                            Text("Unassigned").tag(nil as UUID?)
                            ForEach(store.state.subjects) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    if store.timer.mode.isFocus {
                        Picker("Posture", selection: timerBinding(\.posture)) {
                            ForEach(Posture.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                .disabled(store.timer.isStarted || store.routine.active != nil)
                if store.timer.isStarted || store.routine.active != nil {
                    Text("Session setup is available when the timer is ready.").font(.caption).foregroundStyle(Palette.muted)
                }
            }
        }
        SoundControls()
        HistoryPanel(title: "Recent focus sessions", entries: store.history.filter { $0.kind == .focus })
    }

    private func timerBinding<T>(_ keyPath: WritableKeyPath<FocusEngine, T>) -> Binding<T> {
        Binding(get: { store.timer[keyPath: keyPath] }, set: { value in store.configureTimer { $0[keyPath: keyPath] = value } })
    }
}

struct SoundControls: View {
    @Environment(LifeLoopStore.self) private var store

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Soundscapes", detail: "Field recordings available offline.")
                HStack(spacing: 8) {
                    ForEach(Soundscape.allCases) { sound in
                        let selected = store.preferences.sound == sound
                        Button {
                            store.updatePreferences { $0.sound = sound }
                        } label: {
                            VStack(spacing: 7) {
                                Image(systemName: sound.icon).font(.title3)
                                Text(sound.rawValue).font(.caption.weight(.medium)).lineLimit(1)
                            }
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(selected ? Palette.accent : Palette.muted)
                            .background(selected ? Palette.soft : Palette.canvas, in: .rect(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        store.audio.toggle(store.preferences)
                    } label: {
                        Label(store.audio.isPlaying ? "Pause audio" : "Play audio",
                              systemImage: store.audio.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(ActionStyle())
                    Button {
                        store.updatePreferences { $0.muted.toggle() }
                    } label: {
                        Image(systemName: store.preferences.muted ? "speaker.slash" : "speaker.wave.2").frame(width: 16)
                    }
                    .buttonStyle(ActionStyle(compact: true))
                    .accessibilityLabel(store.preferences.muted ? "Unmute" : "Mute")
                    Slider(value: Binding(get: { store.preferences.volume }, set: { volume in
                        store.updatePreferences { $0.volume = volume }
                    }), in: 0...1) { Text("Ambient volume") }.labelsHidden().frame(maxWidth: 190)
                    Spacer()
                }
                if let error = store.audio.errorMessage { Text(error).foregroundStyle(.red) }
            }
        }
    }
}
