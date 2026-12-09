import Foundation
import Observation

@MainActor @Observable
final class LifeLoopStore {
    enum ReminderAction { case complete, postpone, skip }
    private(set) var state: SavedState
    private(set) var history: [LogEntry]
    private(set) var displayDay: Date
    var errorMessage: String?
    let audio = AudioEngine()
    let menuBar = MenuBarCountdown()
    var agentIsReviewing = false
    var agentStatus: String?
    @ObservationIgnored var agentTask: Task<Void, Never>?

    @ObservationIgnored private let persistence: Persistence
    @ObservationIgnored private let system: SystemIntegration?
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?
    @ObservationIgnored let clock: () -> Date
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let planner: OpenAIPlanner
    @ObservationIgnored let openAIKey: @MainActor () throws -> String?

    init(
        persistence: Persistence,
        system: SystemIntegration? = nil,
        calendar: Calendar = .autoupdatingCurrent,
        clock: @escaping () -> Date = { .now },
        planner: OpenAIPlanner = .init(),
        openAIKey: @escaping @MainActor () throws -> String? = OpenAIKeychain.read
    ) throws {
        self.persistence = persistence
        self.system = system
        self.clock = clock
        self.calendar = calendar
        self.planner = planner
        self.openAIKey = openAIKey
        displayDay = calendar.startOfDay(for: clock())
        (state, history) = try persistence.load()
        system?.onReminderAction = { [weak self] kind, action in
            switch action {
            case "complete": self?.resolveReminder(kind, .complete)
            case "postpone": self?.resolveReminder(kind, .postpone)
            case "skip": self?.resolveReminder(kind, .skip)
            default: break
            }
        }
        system?.onWake = { [weak self] in self?.reconcile() }
        system?.resetPending()
        system?.refreshPlannerAuthorization()
        if system != nil { reconcile() }
    }

    var analytics: Analytics { .init(entries: history, calendar: calendar) }
    var preferences: Preferences { state.preferences }
    var timer: FocusEngine { state.timer }
    var routine: RoutineEngine { state.routine }
    var fasting: FastingTracker { state.fasting }

    func activity(_ id: String) -> ActivityType? { state.activities.first { $0.id == id } }
    func subject(_ id: UUID?) -> LearningSubject? { state.subjects.first { $0.id == id } }

    func updatePreferences(_ update: (inout Preferences) -> Void) {
        change { state, _, _ in
            let previous = state.preferences
            update(&state.preferences)
            if !state.timer.isStarted && state.routine.active == nil {
                state.timer.duration = state.preferences.duration(for: state.timer.mode)
            }
            if previous.fastingEnabled && !state.preferences.fastingEnabled { state.fasting.reset() }
        }
    }

    func configureTimer(_ edit: (inout FocusEngine) -> Void) {
        change { state, _, _ in
            guard !state.timer.isStarted, state.routine.active == nil else { return }
            edit(&state.timer)
            state.timer.duration = state.preferences.duration(for: state.timer.mode)
        }
    }

    func toggleTimer() {
        if routine.active != nil {
            toggleRoutineStep()
            return
        }
        change { state, _, now in
            if state.timer.isRunning { state.timer.pause(at: now) }
            else { state.timer.start(at: now) }
        }
    }

    func finishTimer(skip: Bool = false) {
        if routine.active != nil {
            finishRoutineStep(skip: skip)
            return
        }
        change { state, entries, now in
            Self.endFocus(&state, at: now, skipped: skip, entries: &entries)
        }
    }

    func resetTimer() {
        change { state, _, now in
            guard state.routine.active == nil else { return }
            Self.bankReminderTime(&state, at: now)
            state.timer.reset()
        }
    }

    func updateRule(_ rule: ReminderRule) {
        change { state, _, now in
            guard let index = state.reminders.rules.firstIndex(where: { $0.kind == rule.kind }) else { return }
            let previous = state.reminders.rules[index]
            state.reminders.rules[index] = rule
            if rule.enabled != previous.enabled || rule.minutes != previous.minutes {
                state.reminders.dueAtFocus[rule.kind] = Self.reminderTime(state, at: now) + TimeInterval(rule.minutes * 60)
            }
            if !rule.enabled { state.reminders.pending.removeAll { $0 == rule.kind } }
        }
        if !rule.enabled { system?.dismissReminder(rule.kind) }
    }

    func updateReminderSettings(_ edit: (inout ReminderEngine) -> Void) {
        change { state, _, _ in edit(&state.reminders) }
    }

    func resolveReminder(_ kind: ReminderKind, _ action: ReminderAction) {
        let saved = change { state, entries, now in
            guard state.reminders.pending.contains(kind),
                  let rule = state.reminders.rules.first(where: { $0.kind == kind }) else { return }
            if action == .complete {
                if kind == .posture {
                    if let segment = state.timer.postureEntry(at: now) { entries.append(segment) }
                    state.timer.posture = state.timer.posture.opposite
                } else if let type = state.activities.first(where: { $0.id == kind.activityID }),
                          let entry = ActivityTracker.entry(type, amount: rule.amount, date: now) {
                    entries.append(entry)
                }
            }
            let focus = Self.reminderTime(state, at: now)
            state.reminders.resolve(kind, at: focus, postpone: action == .postpone)
        }
        if saved { system?.dismissReminder(kind) }
    }

    func saveActivity(_ activity: ActivityType) {
        change { state, _, _ in
            if let index = state.activities.firstIndex(where: { $0.id == activity.id }) {
                state.activities[index] = activity
            } else {
                state.activities.append(activity)
            }
        }
    }

    @discardableResult
    func logActivity(_ id: String, amount: Double? = nil) -> Bool {
        guard let type = activity(id) else { return false }
        return change { _, entries, now in
            if let entry = ActivityTracker.entry(type, amount: amount ?? type.defaultAmount, date: now) {
                entries.append(entry)
            }
        }
    }

    func saveSubject(_ subject: LearningSubject) {
        change { state, _, _ in
            if let index = state.subjects.firstIndex(where: { $0.id == subject.id }) {
                state.subjects[index] = subject
            } else {
                state.subjects.append(subject)
            }
        }
    }

    func saveEntry(_ entry: LogEntry) {
        guard entry.amount.isFinite, entry.amount > 0 else { return }
        change { _, entries, _ in entries.append(entry) }
    }

    func deleteEntry(_ id: UUID) {
        _ = change(deleting: [id]) { _, _, _ in }
    }

    func beginFast(at started: Date? = nil) {
        change { state, _, now in
            guard state.preferences.fastingEnabled, state.fasting.phase == .ready else { return }
            state.fasting.begin(at: min(started ?? now, now), preferences: state.preferences)
        }
    }

    func finishFast() {
        change { state, entries, now in
            if let entry = state.fasting.finish(at: now) { entries.append(entry) }
        }
    }

    func endEatingWindow() {
        change { state, _, _ in
            guard state.fasting.phase == .eating else { return }
            state.fasting.reset()
        }
    }

    func saveRoutine(_ routine: Routine) {
        guard !routine.steps.isEmpty else { return }
        change { state, _, _ in
            if let index = state.routines.firstIndex(where: { $0.id == routine.id }) {
                state.routines[index] = routine
            } else {
                state.routines.append(routine)
            }
        }
    }

    func deleteRoutine(_ id: UUID) {
        change { state, _, _ in
            state.routines.removeAll { $0.id == id }
            state.routine.scheduledRuns.removeValue(forKey: id)
        }
    }

    func startRoutine(_ routine: Routine) {
        change { state, _, now in
            guard state.routine.active == nil, !state.timer.isStarted else { return }
            Self.beginRoutine(routine, state: &state, at: now)
        }
    }

    func stopRoutine() {
        change { state, _, now in
            guard state.routine.active != nil else { return }
            Self.bankReminderTime(&state, at: now)
            Self.restoreFocusSetup(&state)
            state.routine.stop()
        }
    }

    func toggleRoutineStep() {
        change { state, _, now in
            guard let step = state.routine.step else { return }
            switch state.routine.phase {
            case .completed:
                Self.advanceRoutine(&state, at: now)
                if state.routine.phase == .ready { Self.startRoutineStep(&state, at: now) }
            case .ready:
                Self.startRoutineStep(&state, at: now)
            case .active:
                if step.kind == .focus {
                    if state.timer.isRunning { state.timer.pause(at: now) } else { state.timer.start(at: now) }
                } else if state.routine.activityClock.isRunning {
                    state.routine.activityClock.pause(at: now)
                } else if let duration = state.routine.activityClock.duration,
                          state.routine.activityClock.elapsed(at: now) >= duration {
                    return
                } else {
                    state.routine.activityClock.start(at: now)
                }
            }
        }
    }

    func finishRoutineStep(skip: Bool = false) {
        change { state, entries, now in
            guard let step = state.routine.step, state.routine.phase != .completed else { return }
            if step.kind == .focus {
                guard skip || state.timer.isStarted else { return }
                Self.endFocus(&state, at: now, skipped: skip, entries: &entries)
            } else {
                if !skip, let type = state.activities.first(where: { $0.id == step.activityID }),
                   let entry = ActivityTracker.entry(type, amount: step.amount, date: now) {
                    entries.append(entry)
                }
                Self.completeRoutineStep(&state, at: now, advance: skip)
            }
        }
    }

    func upcomingRoutine(after now: Date = .now) -> (routine: Routine, date: Date)? {
        state.routines.compactMap { routine in
            routine.upcoming(after: now, lastStarted: state.routine.scheduledRuns[routine.id], calendar: calendar)
                .map { (routine, $0) }
        }.min { $0.1 < $1.1 }
    }

    func requestNotifications() async -> Bool {
        do { return try await system?.requestNotifications() ?? false }
        catch { errorMessage = error.localizedDescription; return false }
    }

    func reconcile() { _ = change { _, _, _ in } }

    @discardableResult
    func change(
        deleting ids: [UUID] = [],
        _ mutate: (inout SavedState, inout [LogEntry], Date) -> Void
    ) -> Bool {
        let now = clock()
        var next = state
        var entries: [LogEntry] = []
        var due: [ReminderKind] = []
        Self.evaluate(&next, now: now, calendar: calendar, entries: &entries, reminders: &due)
        mutate(&next, &entries, now)
        Self.evaluate(&next, now: now, calendar: calendar, entries: &entries, reminders: &due)
        let edited = Set(entries.map(\.id)).union(ids)
        let updatedHistory = edited.isEmpty ? history
            : (entries + history.filter { !edited.contains($0.id) }).sorted { $0.date > $1.date }
        let plannerNotices = system?.plannerNotificationsAuthorized == true
            ? PlannerNotifications.deliverDue(in: &next, history: updatedHistory, at: now, calendar: calendar)
            : []
        do {
            if next != state || !entries.isEmpty || !ids.isEmpty {
                try persistence.save(next, writing: entries, deleting: ids)
                let oldStepID = state.routine.step?.id
                let oldRound = state.routine.round
                state = next
                if !edited.isEmpty { history = updatedHistory }
                for notice in plannerNotices {
                    system?.post(id: notice.id, title: notice.title, body: notice.body)
                }
                if next.reminders.notifications {
                    for kind in due where next.reminders.pending.contains(kind) {
                        system?.post(id: "health.\(kind.rawValue)", title: kind.title, body: kind.detail, reminder: kind)
                    }
                }
                if let routine = next.routine.active, routine.notify, let step = next.routine.step,
                   oldStepID != step.id || oldRound != next.routine.round {
                    system?.post(id: "routine.step", title: "\(routine.name) · \(step.title(activities: next.activities))",
                                 body: step.detail(activities: next.activities))
                }
            }
            let today = calendar.startOfDay(for: now)
            if displayDay != today { displayDay = today }
            activateServices(now: now)
            if system != nil { considerAutomaticReview(now: now) }
            return true
        } catch {
            errorMessage = "LifeLoop couldn’t save the change. \(error.localizedDescription)"
            deadlineTask?.cancel()
            deadlineTask = nil
            return false
        }
    }

    private func activateServices(now: Date) {
        guard let system else { return }
        let autoPlay = preferences.autoSound && timer.isRunning && (timer.mode.isFocus || preferences.breakSound)
        audio.synchronize(preferences, autoPlay: autoPlay)
        let displayTimer = routine.step?.kind == .activity ? routine.activityClock : timer
        menuBar.synchronize(preferences.menuTimer ? displayTimer : nil)
        var deadlines = [timer.end, routine.activityClock.end, preferences.fastingEnabled ? fasting.deadline : nil]
            .compactMap { $0 }
        var notices: [SystemIntegration.Notice] = []
        if preferences.focusNotifications, let end = timer.end, end > now {
            let title = timer.mode.isFocus ? "Focus complete" : "Break complete"
            notices.append(.init(id: "focus.end.\(end.timeIntervalSince1970)", date: end, title: title, body: "Your \(timer.mode.title.lowercased()) timer has finished."))
        }
        if timer.isRunning && timer.mode.isFocus, let delay = state.reminders.next(after: Self.reminderTime(state, at: now)) {
            deadlines.append(now.addingTimeInterval(delay))
        }
        if preferences.fastingEnabled && preferences.fastingNotifications, let end = fasting.deadline {
            if fasting.phase == .fasting {
                notices.append(.init(id: "fast.open.\(end.timeIntervalSince1970)", date: end, title: "Eating window open", body: "Your \(fasting.plan.rawValue) fasting period is complete."))
            }
            let close = fasting.phase == .fasting ? end.addingTimeInterval(fasting.eatingDuration) : end
            notices.append(.init(id: "fast.close.\(close.timeIntervalSince1970)", date: close, title: "Eating window ended", body: "Start a new fast when you’re ready."))
        }
        if let upcoming = upcomingRoutine(after: now) {
            deadlines.append(upcoming.date)
            if upcoming.routine.notify {
                notices.append(.init(id: "routine.schedule.\(upcoming.date.timeIntervalSince1970)", date: upcoming.date, title: upcoming.routine.name, body: "Your scheduled workday routine is due."))
            }
        }
        system.schedule(notices, now: now)
        if let plannerDate = PlannerNotifications.nextDate(in: state, now: now, calendar: calendar,
                                                          enabled: system.plannerNotificationsAuthorized) {
            deadlines.append(plannerDate)
        }
        if let tomorrow = calendar.dateInterval(of: .day, for: now)?.end {
            deadlines.append(tomorrow)
        }

        deadlineTask?.cancel()
        deadlineTask = nil
        if let nearest = deadlines.min() {
            let wait = max(0.05, nearest.timeIntervalSince(now))
            deadlineTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                self?.reconcile()
            }
        }
    }

    private static func evaluate(
        _ state: inout SavedState,
        now: Date,
        calendar: Calendar,
        entries: inout [LogEntry],
        reminders: inout [ReminderKind]
    ) {
        if state.timer.isRunning && state.timer.mode.isFocus {
            let focus = reminderTime(state, at: now)
            reminders += state.reminders.collect(at: focus)
        }
        if let end = state.timer.end, end <= now {
            endFocus(&state, at: end, transitionAt: now, skipped: false, entries: &entries)
        }
        if let end = state.routine.activityClock.end, end <= now {
            state.routine.activityClock.pause(at: end)
        }
        if state.preferences.fastingEnabled, let end = state.fasting.deadline, end <= now {
            if let entry = state.fasting.finish(at: end) { entries.append(entry) }
            if let close = state.fasting.deadline, close <= now { state.fasting.reset() }
        }
        for routine in state.routines {
            guard let scheduled = routine.scheduledTime(on: now, calendar: calendar),
                  now >= scheduled, now.timeIntervalSince(scheduled) < 60,
                  state.routine.scheduledRuns[routine.id].map({ !calendar.isDate($0, inSameDayAs: scheduled) }) ?? true else { continue }
            state.routine.scheduledRuns[routine.id] = scheduled
            if state.routine.active == nil && !state.timer.isStarted {
                beginRoutine(routine, state: &state, at: now)
            }
        }
    }

    private static func endFocus(
        _ state: inout SavedState,
        at date: Date,
        transitionAt: Date? = nil,
        skipped: Bool,
        entries: inout [LogEntry]
    ) {
        let entry = skipped ? nil : state.timer.session(at: date)
        if let entry { entries.append(entry) }
        if !skipped, let posture = state.timer.postureEntry(at: date) { entries.append(posture) }
        bankReminderTime(&state, at: date)
        let next = state.timer.nextMode(afterCompleted: entry != nil, every: state.preferences.longBreakEvery)
        if state.routine.active != nil {
            if state.timer.isStarted { state.timer.pause(at: date) }
            state.timer.reset()
            completeRoutineStep(&state, at: transitionAt ?? date, advance: skipped)
        } else {
            if entry != nil && state.timer.mode == .pomodoro { state.timer.cycleCount += 1 }
            state.timer.configure(next, duration: state.preferences.duration(for: next))
            if state.preferences.automaticFocus && !skipped { state.timer.start(at: transitionAt ?? date) }
        }
    }

    private static func reminderTime(_ state: SavedState, at date: Date) -> TimeInterval {
        state.reminders.bankedFocus + (state.timer.mode.isFocus ? state.timer.elapsed(at: date) : 0)
    }

    private static func bankReminderTime(_ state: inout SavedState, at date: Date) {
        state.reminders.bankedFocus = reminderTime(state, at: date)
    }

    private static func beginRoutine(_ routine: Routine, state: inout SavedState, at date: Date) {
        var available = routine
        if available.skipOptional == true { available.steps.removeAll { $0.optional } }
        state.routine.begin(available, saving: state.timer)
        if available.automatic, state.routine.step?.kind == .focus { startRoutineStep(&state, at: date) }
    }

    private static func startRoutineStep(_ state: inout SavedState, at date: Date) {
        guard let step = state.routine.step else { return }
        state.routine.phase = .active
        if step.kind == .focus {
            state.timer.configure(.pomodoro, duration: TimeInterval(step.minutes * 60))
            state.timer.category = step.category
            state.timer.subjectID = step.subjectID
            state.timer.posture = step.posture
            state.timer.start(at: date)
        } else {
            let activity = state.activities.first { $0.id == step.activityID }
            let duration = activity?.unit == .minutes ? step.amount * 60 : nil
            state.routine.activityClock.configure(.unlimited, duration: duration)
            state.routine.activityClock.start(at: date)
        }
    }

    private static func advanceRoutine(_ state: inout SavedState, at date: Date) {
        let automatic = state.routine.active?.automatic == true
        let prior = state.routine.savedTimer
        state.routine.advance()
        if state.routine.active == nil {
            state.routine.savedTimer = prior
            restoreFocusSetup(&state)
            state.routine.savedTimer = nil
        } else if automatic && state.routine.step?.kind == .focus {
            startRoutineStep(&state, at: date)
        }
    }

    private static func restoreFocusSetup(_ state: inout SavedState) {
        state.timer = state.routine.savedTimer ?? FocusEngine()
        state.timer.duration = state.preferences.duration(for: state.timer.mode)
    }

    private static func completeRoutineStep(_ state: inout SavedState, at date: Date, advance: Bool) {
        state.routine.activityClock.reset()
        if advance || state.routine.active?.automatic == true { advanceRoutine(&state, at: date) }
        else { state.routine.phase = .completed }
    }
}
