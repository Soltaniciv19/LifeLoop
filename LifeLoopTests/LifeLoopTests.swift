import AVFoundation
import Foundation
import Testing
@testable import LifeLoop

@MainActor
struct LifeLoopTests {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func countdownUsesActualTimeAndIgnoresPause() {
        var timer = FocusEngine(duration: 60)
        timer.start(at: epoch)
        timer.pause(at: epoch.addingTimeInterval(22.25))
        #expect(timer.elapsed(at: epoch.addingTimeInterval(400)) == 22.25)
        #expect(timer.clockValue(at: epoch.addingTimeInterval(400)) == 38)
        timer.start(at: epoch.addingTimeInterval(500))
        let end = epoch.addingTimeInterval(537.75)
        #expect(timer.end == end)
        #expect(timer.elapsed(at: end.addingTimeInterval(10_000)) == 60)
        #expect(timer.session(at: end)?.segments?.map(\.duration) == [22.25, 37.75])
    }

    @Test func unlimitedTimerAndBreakRotation() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        store.updatePreferences { $0.longBreakEvery = 2; $0.focusMinutes = 1 }
        store.toggleTimer()
        clock.advance(60)
        store.reconcile()
        #expect(store.timer.mode == .shortBreak)
        store.finishTimer(skip: true)
        store.toggleTimer()
        clock.advance(60)
        store.reconcile()
        #expect(store.timer.mode == .longBreak)
        store.configureTimer { $0.mode = .unlimited }
        store.toggleTimer()
        clock.advance(4_000)
        store.reconcile()
        #expect(store.timer.isRunning)
        #expect(store.timer.clockValue(at: clock.now) == 4_000)
        store.finishTimer()
        #expect(store.history.filter { $0.kind == .focus }.count == 3)
    }

    @Test func restoresADeadlineFromDiskAndRecordsItOnce() throws {
        let clock = TestClock(epoch)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "LifeLoop.store")

        func begin() throws {
            let store = try LifeLoopStore(persistence: Persistence(url: url), clock: { clock.now })
            store.updatePreferences { $0.focusMinutes = 1; $0.automaticFocus = true }
            store.toggleTimer()
            clock.advance(15)
            store.toggleTimer()
        }

        try begin()
        clock.advance(100)
        let restored = try LifeLoopStore(persistence: Persistence(url: url), clock: { clock.now })
        #expect(restored.timer.clockValue(at: clock.now) == 45)
        #expect(!restored.timer.isRunning)
        restored.toggleTimer()
        let deadline = try #require(restored.timer.end)
        clock.advance(10_000)
        restored.reconcile()
        restored.reconcile()
        let reloaded = try LifeLoopStore(persistence: Persistence(url: url), clock: { clock.now })
        let focus = reloaded.history.filter { $0.kind == .focus }
        #expect(focus.count == 1)
        #expect(focus.first?.amount == 60)
        #expect(focus.first?.date == deadline)
        #expect(reloaded.timer.mode == .shortBreak)
        #expect(reloaded.timer.runningSince == clock.now)
    }

    @Test func routineWaitsForConfirmationAndSkipsWithoutLogging() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        store.configureTimer { $0.mode = .unlimited; $0.category = .personal }
        let routine = Routine(name: "Test", steps: [
            .init(posture: .standing, minutes: 1),
            .init(kind: .activity, activityID: "walking", amount: 1),
            .init(kind: .activity, amount: 3, optional: true)
        ], repeats: false)
        store.startRoutine(routine)
        #expect(store.timer.isRunning)
        clock.advance(60)
        store.reconcile()
        #expect(store.routine.index == 1)
        #expect(store.routine.phase == .ready)
        store.toggleRoutineStep()
        clock.advance(20)
        store.toggleRoutineStep()
        clock.advance(100)
        store.reconcile()
        #expect(store.routine.activityClock.clockValue(at: clock.now) == 40)
        store.toggleRoutineStep()
        clock.advance(40)
        store.reconcile()
        #expect(!store.routine.activityClock.isRunning)
        #expect(!store.history.contains { $0.activityID == "walking" })
        store.finishRoutineStep()
        store.finishRoutineStep(skip: true)
        #expect(store.routine.active == nil)
        #expect(store.timer.mode == .unlimited)
        #expect(store.timer.category == .personal)
        #expect(store.history.contains { $0.activityID == "walking" && $0.amount == 1 })
        #expect(store.history.contains { $0.activityID == "standing" && $0.amount == 1 })
        #expect(!store.history.contains { $0.activityID == "squats" })
    }

    @Test func routineCanOmitOptionalSteps() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        let routine = Routine(name: "Quick loop", steps: [
            .init(kind: .activity, activityID: "water", amount: 250, optional: true),
            .init(kind: .activity, activityID: "squats", amount: 5)
        ], repeats: false, skipOptional: true)
        store.startRoutine(routine)
        #expect(store.routine.step?.activityID == "squats")
        store.finishRoutineStep()
        #expect(store.routine.active == nil)
        #expect(store.history.map(\.activityID) == ["squats"])
    }

    @Test func scheduledManualRoutineRunsOnceAndLoopsAfterExplicitTransition() throws {
        let calendar = makeCalendar()
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8, minute: 59)))
        let clock = TestClock(day)
        let store = try makeStore(clock, calendar: calendar)
        let routine = Routine(name: "Morning", steps: [.init(kind: .activity)], automatic: false,
                              scheduled: true, days: [4], startHour: 9)
        store.saveRoutine(routine)
        #expect(store.upcomingRoutine(after: day)?.date == day.addingTimeInterval(60))
        clock.advance(60)
        store.reconcile()
        #expect(store.routine.active?.id == routine.id)
        store.finishRoutineStep()
        #expect(store.routine.phase == .completed)
        #expect(store.routine.round == 1)
        store.toggleRoutineStep()
        #expect(store.routine.round == 2)
        store.stopRoutine()
        store.reconcile()
        #expect(store.routine.active == nil)
    }

    @Test func postponedAndSkippedRemindersDoNotCreateEntries() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        store.configureTimer { $0.mode = .unlimited }
        store.updateRule(.init(kind: .water, enabled: true, minutes: 1, amount: 200))
        store.updateReminderSettings { $0.postponeMinutes = 1 }
        store.toggleTimer()
        clock.advance(60)
        store.reconcile()
        #expect(store.state.reminders.pending.contains(.water))
        store.resolveReminder(.water, .postpone)
        #expect(store.history.isEmpty)
        store.toggleTimer()
        clock.advance(400)
        store.reconcile()
        #expect(!store.state.reminders.pending.contains(.water))
        store.toggleTimer()
        clock.advance(60)
        store.reconcile()
        #expect(store.state.reminders.pending.contains(.water))
        store.resolveReminder(.water, .skip)
        #expect(store.history.isEmpty)
        clock.advance(60)
        store.resolveReminder(.water, .complete)
        store.resolveReminder(.water, .complete)
        #expect(store.history.map(\.amount) == [200])
    }

    @Test func postureAndActivityHistoryCanBeEditedAndDeleted() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        store.configureTimer { $0.mode = .unlimited }
        store.updateRule(.init(kind: .posture, enabled: true, minutes: 1, amount: 0))
        store.toggleTimer()
        clock.advance(60)
        store.resolveReminder(.posture, .complete)
        #expect(store.timer.posture == .standing)
        clock.advance(90)
        store.finishTimer()
        #expect(store.history.first { $0.activityID == "sitting" }?.amount == 1)
        #expect(store.history.first { $0.activityID == "standing" }?.amount == 1.5)
        store.logActivity("squats")
        var entry = try #require(store.history.first { $0.activityID == "squats" })
        entry.amount = 8
        store.saveEntry(entry)
        let day = StatisticsPeriod.day.interval(containing: clock.now)
        #expect(store.analytics.activity("squats", in: day) == 8)
        store.deleteEntry(entry.id)
        #expect(store.analytics.activity("squats", in: day) == 0)
    }

    @Test func fastingOpensAndClosesEatingWindowAfterInterruption() throws {
        let clock = TestClock(epoch)
        let store = try makeStore(clock)
        store.updatePreferences { $0.fastingPlan = .omad }
        store.beginFast()
        clock.advance(23 * 3600)
        store.reconcile()
        #expect(store.fasting.phase == .eating)
        #expect(store.history.first?.amount == Double(23 * 3600))
        clock.advance(2 * 3600)
        store.reconcile()
        #expect(store.fasting.phase == .ready)
        #expect(store.history.filter { $0.kind == .fast }.count == 1)
        store.beginFast()
        store.updatePreferences { $0.fastingEnabled = false }
        #expect(store.fasting.phase == .ready)
        #expect(store.history.count == 1)
    }

    @Test func learningTotalsUseActiveSegmentsAcrossMidnight() throws {
        let calendar = makeCalendar()
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 23, minute: 58)))
        let clock = TestClock(day)
        let store = try makeStore(clock, calendar: calendar)
        let subject = LearningSubject(name: "Swift", category: "Programming")
        store.saveSubject(subject)
        store.configureTimer { $0.mode = .unlimited; $0.category = .learning; $0.subjectID = subject.id }
        store.toggleTimer()
        clock.advance(60)
        store.toggleTimer()
        clock.advance(120)
        store.toggleTimer()
        clock.advance(60)
        store.finishTimer()
        store.saveEntry(try #require(LearningTracker.entry(subject, minutes: 3, date: clock.now)))
        let today = StatisticsPeriod.day.interval(containing: clock.now, calendar: calendar)
        let yesterday = StatisticsPeriod.day.interval(containing: day, calendar: calendar)
        #expect(store.analytics.focus(in: today) == 60)
        #expect(store.analytics.focus(in: yesterday) == 60)
        #expect(store.analytics.learning(in: today, subject: subject.id) == 240)
        #expect(store.analytics.learning(in: yesterday, subject: subject.id) == 60)
        let days = store.analytics.activeDays(where: LearningTracker.includes)
        #expect(store.analytics.streaks(from: days, now: clock.now).current == 2)
    }

    @Test func exportsHistoryAndProtectsCSVFields() throws {
        let entry = LogEntry(kind: .meal, date: epoch, amount: 1, label: "Soup, bread", note: "=A1\"quoted\"")
        let csv = String(decoding: DataExport.csv(history: [entry]), as: UTF8.self)
        #expect(csv.contains("\"Soup, bread\""))
        #expect(csv.contains("\"'=A1\"\"quoted\"\"\""))
        let json = try DataExport.json(state: SavedState(), history: [entry])
        let document = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(document["version"] as? Int == 1)
        #expect((document["history"] as? [[String: Any]])?.first?["label"] as? String == "Soup, bread")
    }

    @Test func previousSoundscapePreferencesStillDecode() throws {
        let previous: [String: Soundscape] = [
            "Gentle Rain": .rain, "Deep Forest": .forest, "Ocean Waves": .lake,
            "Cozy Fireplace": .rain, "Mountain Retreat": .lake
        ]
        for (oldTitle, replacement) in previous {
            let json = try JSONEncoder().encode(oldTitle)
            #expect(try JSONDecoder().decode(Soundscape.self, from: json) == replacement)
        }
        for sound in Soundscape.allCases {
            let json = try JSONEncoder().encode(sound)
            #expect(try JSONDecoder().decode(Soundscape.self, from: json) == sound)
        }
    }

    @Test func allBundledSoundscapesDecodeAsStereoLoops() throws {
        let app = Bundle(for: StateRecord.self)
        let durations: [Soundscape: ClosedRange<Double>] = [.rain: 54...57, .forest: 296...300, .lake: 257...260]
        #expect(Soundscape.allCases.count == durations.count)

        for sound in Soundscape.allCases {
            let url = try #require(app.url(forResource: sound.file, withExtension: "m4a"))
            let audio = try AVAudioFile(forReading: url)
            let duration = Double(audio.length) / audio.processingFormat.sampleRate
            #expect(audio.processingFormat.channelCount == 2)
            #expect(try #require(durations[sound]).contains(duration))

            let frames: AVAudioFrameCount = 128
            let start = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: frames))
            let end = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: frames))
            try audio.read(into: start, frameCount: frames)
            audio.framePosition = audio.length - Int64(frames)
            try audio.read(into: end, frameCount: frames)
            #expect(start.frameLength == frames)
            #expect(end.frameLength == frames)
            let first = try #require(start.floatChannelData)
            let last = try #require(end.floatChannelData)
            for channel in 0..<2 {
                let boundaryJump = abs(first[channel][0] - last[channel][Int(frames) - 1])
                #expect(boundaryJump < 0.02)
            }
        }
    }

    @Test func menuBarShowsOnlyTheCountdownAndHoldsWhenPaused() {
        let clock = TestClock(epoch)
        let menuBar = MenuBarCountdown(clock: { clock.now })
        var timer = FocusEngine(duration: 25 * 60)
        menuBar.synchronize(timer)
        #expect(menuBar.title == "25:00")
        timer.start(at: clock.now)
        clock.advance(17)
        menuBar.synchronize(timer)
        #expect(menuBar.title == "24:43")
        timer.pause(at: clock.now)
        clock.advance(60)
        menuBar.synchronize(timer)
        #expect(menuBar.title == "24:43")
        menuBar.synchronize(nil)
        #expect(menuBar.title == "LifeLoop")
    }

    @Test func studyGoalRebalancesAfterABusyOrQuietDay() throws {
        let calendar = makeCalendar()
        let start = calendar.startOfDay(for: epoch)
        let deadline = try #require(calendar.date(byAdding: .day, value: 9, to: start))
        let secondDay = try #require(calendar.date(byAdding: .day, value: 1, to: start))
        let goal = SmartGoal(title: "Study", target: 1800, start: start, deadline: deadline)
        let today = start.addingTimeInterval(18 * 3600)
        let entry = LogEntry(kind: .learning, date: today, amount: 240 * 60, label: "Study")
        var analytics = Analytics(entries: [entry], calendar: calendar)
        #expect(goal.progress(at: today, analytics: analytics).dailyTarget == 180)
        #expect(goal.progress(at: today, analytics: analytics).today == 240)
        #expect(goal.progress(at: secondDay, analytics: analytics).dailyTarget == 1560.0 / 9)
        analytics.entries[0].amount = 60 * 60
        #expect(goal.progress(at: secondDay, analytics: analytics).dailyTarget == 1740.0 / 9)
        #expect(goal.progress(at: deadline, analytics: analytics).dailyTarget == 1740)
        let expired = try #require(calendar.date(byAdding: .day, value: 1, to: deadline))
        analytics.entries.append(.init(kind: .learning, date: expired, amount: 600, label: "Late"))
        #expect(goal.progress(at: expired, analytics: analytics).completed == 60)
    }

    @Test func plannerRemindersWaitForFocusAndQuietHoursAndDeliverOnce() throws {
        let calendar = makeCalendar()
        let day = calendar.startOfDay(for: epoch)
        let started = day.addingTimeInterval(20 * 3600 + 50 * 60)
        let reminder = PlanReminder(title: "Walk", date: started.addingTimeInterval(300))
        var state = SavedState()
        state.plan.reminders = [reminder]
        state.timer.start(at: started)
        let morning = try #require(calendar.date(byAdding: .day, value: 1, to: day)).addingTimeInterval(8 * 3600)
        #expect(PlannerNotifications.deliverDue(in: &state, history: [], at: reminder.date, calendar: calendar).isEmpty)
        #expect(PlannerNotifications.nextDate(in: state, now: reminder.date, calendar: calendar, enabled: true) == morning)
        state.timer.reset()
        #expect(PlannerNotifications.deliverDue(in: &state, history: [], at: morning, calendar: calendar).map(\.title) == ["Walk"])
        #expect(PlannerNotifications.deliverDue(in: &state, history: [], at: morning, calendar: calendar).isEmpty)
    }

    @Test func olderSavedStateGetsPlannerDefaults() throws {
        let original = SavedState()
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(SavedState.self, from: data)
        #expect(decoded.plan == PlanningState())
        #expect(decoded.preferences == original.preferences)
    }

    @Test func networkReviewStagesChangesAndUndoRestoresDuration() async throws {
        let calendar = makeCalendar()
        let clock = TestClock(epoch)
        let mock = OpenAIPlanner { request in
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["model"] as? String == "gpt-6-luna")
            #expect(json["store"] as? Bool == false)
            let input = try #require(json["input"] as? [[String: Any]])
            let replies = input.filter { $0["type"] as? String == "function_call_output" }
            let output: [[String: Any]]
            switch replies.count {
            case 0:
                output = [["type": "function_call", "name": "read_plan", "call_id": "read", "arguments": "{}"]]
            case 1:
                #expect((replies.first?["output"] as? String)?.contains("recentActivity") == true)
                output = [["type": "function_call", "name": "set_focus_duration", "call_id": "allowed",
                           "arguments": #"{"minutes":20,"reason":"Try shorter blocks."}"#]]
            case 2:
                output = [["type": "function_call", "name": "set_focus_duration", "call_id": "blocked",
                           "arguments": #"{"minutes":90,"reason":"Go much longer."}"#]]
            default:
                output = [["type": "message", "content": [["type": "output_text", "text": "Try shorter blocks."]]]]
            }
            return (try JSONSerialization.data(withJSONObject: ["status": "completed", "output": output]), 200)
        }
        let store = try LifeLoopStore(persistence: Persistence(inMemory: true), calendar: calendar,
                                      clock: { clock.now }, planner: mock, openAIKey: { "test-key" })
        store.updatePlanningSettings { $0.autonomy = .review }
        store.reviewPlan()
        await store.agentTask?.value
        #expect(store.plan.advice == "Try shorter blocks.")
        #expect(store.preferences.focusMinutes == 25)
        #expect(store.plan.proposals.count == 1)
        let proposal = try #require(store.plan.proposals.first)
        #expect(proposal.status == .pending)

        store.toggleTimer()
        let originalDeadline = store.timer.end
        store.resolveProposal(proposal.id, as: .applied)
        #expect(store.preferences.focusMinutes == 20)
        #expect(store.timer.end == originalDeadline)
        store.resolveProposal(proposal.id, as: .undone)
        #expect(store.preferences.focusMinutes == 25)
        #expect(store.plan.proposals.first?.status == .undone)

        store.updatePlanningSettings { $0.autonomy = .automatic }
        store.reviewPlan()
        await store.agentTask?.value
        #expect(store.preferences.focusMinutes == 20)
        #expect(store.plan.proposals.first?.status == .applied)
        #expect(store.timer.end == originalDeadline)
        store.updatePreferences { $0.focusMinutes = 30 }
        let applied = try #require(store.plan.proposals.first)
        store.resolveProposal(applied.id, as: .undone)
        #expect(store.preferences.focusMinutes == 30)
    }

    private func makeStore(_ clock: TestClock, calendar: Calendar = .current) throws -> LifeLoopStore {
        try LifeLoopStore(persistence: Persistence(inMemory: true), calendar: calendar, clock: { clock.now })
    }

    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
}

@MainActor
private final class TestClock {
    var now: Date

    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now.addTimeInterval(seconds) }
}
