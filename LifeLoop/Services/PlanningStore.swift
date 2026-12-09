import Foundation

extension LifeLoopStore {
    var plan: PlanningState { state.plan }
    var currentDay: DateInterval { StatisticsPeriod.day.interval(containing: displayDay, calendar: calendar) }

    func progress(for goal: SmartGoal) -> GoalProgress { goal.progress(at: max(displayDay, clock()), analytics: analytics) }

    func updatePlanningSettings(_ update: (inout PlanningSettings) -> Void) {
        var settings = plan.settings
        update(&settings)
        guard settings != plan.settings else { return }
        agentTask?.cancel()
        change { state, _, _ in state.plan.settings = settings }
    }

    @discardableResult
    func saveGoal(_ input: SmartGoal) -> Bool {
        var goal = input
        goal.title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        goal.start = calendar.startOfDay(for: input.start)
        goal.deadline = calendar.startOfDay(for: input.deadline)
        guard !goal.title.isEmpty, goal.title.count <= 100, goal.target.isFinite,
              goal.target > 0, goal.target <= 1_000_000, goal.start <= goal.deadline,
              goal.metric != .sessions || goal.target.rounded() == goal.target,
              goal.metric != .activity || goal.activityID.flatMap(activity) != nil else { return false }
        return change { state, _, _ in
            var goals = state.plan.goals
            if let index = goals.firstIndex(where: { $0.id == goal.id }) {
                let previous = goals[index]
                if previous.metric != goal.metric || previous.start != goal.start || previous.target != goal.target
                    || previous.deadline != goal.deadline || previous.activityID != goal.activityID {
                    goal.adjustment = nil
                } else {
                    goal.adjustment = previous.adjustment
                }
                goals[index] = goal
            } else {
                goals.append(goal)
            }
            state.plan.goals = goals
        }
    }

    func deleteGoal(_ id: UUID) {
        change { state, _, _ in
            state.plan.goals.removeAll { $0.id == id }
            state.plan.goalNotices[id] = nil
        }
    }

    @discardableResult
    func savePlanReminder(_ input: PlanReminder) -> Bool {
        var reminder = input
        reminder.title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reminder.title.isEmpty, reminder.title.count <= 100, reminder.date > clock() else { return false }
        return change { state, _, _ in Self.replaceReminder(reminder.id, with: reminder, in: &state) }
    }

    func deletePlanReminder(_ id: UUID) {
        change { state, _, _ in Self.replaceReminder(id, with: nil, in: &state) }
    }

    func resolveProposal(_ id: UUID, as status: AgentProposal.Status) {
        var problem: String?
        change { state, _, now in
            guard let index = state.plan.proposals.firstIndex(where: { $0.id == id }) else { return }
            let proposal = state.plan.proposals[index]
            switch (proposal.status, status) {
            case (.pending, .applied), (.applied, .undone):
                let undo = status == .undone
                if !undo, case .target(let goal, _) = proposal.change, progress(for: goal).completed >= goal.target {
                    problem = "This goal is already complete."
                    return
                }
                if !Self.perform(proposal.change, in: &state, now: now, calendar: calendar, undo: undo) {
                    problem = undo ? "A later edit has superseded this change." : "This proposal expired or no longer fits your plan or settings."
                    return
                }
            case (.pending, .dismissed): break
            default: return
            }
            state.plan.proposals[index].status = status
        }
        if let problem { errorMessage = problem }
    }

    func considerAutomaticReview(now: Date) {
        let settings = plan.settings
        guard settings.autonomy != .off, settings.reviewAutomatically, !agentIsReviewing,
              !(timer.isRunning && timer.mode.isFocus),
              plan.lastAutomaticReview.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true else { return }
        let day = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return }
        let previousEnd = day.addingTimeInterval(-0.001)
        let missedPace = plan.goals.contains { goal in
            let progress = goal.progress(at: now, analytics: analytics)
            guard progress.daysLeft > 0, progress.completed < goal.target,
                  yesterday >= calendar.startOfDay(for: goal.start) else { return false }
            let previous = goal.progress(at: previousEnd, analytics: analytics)
            guard previous.dailyTarget > 0 else { return false }
            let ratio = previous.today / previous.dailyTarget
            return ratio < 0.75 || ratio >= 1.25
        }
        let recentFocus = history.lazy.drop(while: { $0.date > now }).prefix { $0.date >= day }.contains {
            $0.kind == .focus && ($0.segments?.contains(where: { $0.duration >= 3600 }) ?? ($0.amount >= 3600))
        }
        if missedPace || recentFocus { reviewPlan(automatic: true) }
    }

    func reviewPlan(automatic: Bool = false) {
        let settings = plan.settings
        guard settings.autonomy != .off, !agentIsReviewing else { return }
        agentIsReviewing = true
        agentStatus = nil
        if automatic || settings.reviewAutomatically {
            let saved = change { state, _, now in state.plan.lastAutomaticReview = now }
            if !saved {
                agentIsReviewing = false
                return
            }
        }
        let snapshot = state
        let reviewDay = displayDay
        agentTask = Task { [weak self] in
            guard let self else { return }
            defer {
                agentIsReviewing = false
                agentTask = nil
            }
            do {
                guard let key = try openAIKey(), !key.isEmpty else {
                    throw PlannerError.message("Add an OpenAI API key in Settings to review your plan.")
                }
                let context = try planningContext()
                let result = try await planner.review(context: context, settings: settings, key: key)
                try Task.checkCancellation()
                guard plan.settings == settings, calendar.isDate(clock(), inSameDayAs: reviewDay) else {
                    agentStatus = "The plan changed during the review. Run it again to see current suggestions."
                    return
                }
                var rejected = 0
                let saved = change { state, _, now in
                    for (name, request) in result.proposed {
                        guard var proposal = self.proposal(name, request, snapshot: snapshot, now: now) else {
                            rejected += 1
                            continue
                        }
                        // Verify the proposal against the latest state before persisting it.
                        var edited = state
                        guard Self.perform(proposal.change, in: &edited, now: now, calendar: calendar),
                              !state.plan.proposals.contains(where: { $0.status == .pending && $0.change == proposal.change }) else {
                            rejected += 1
                            continue
                        }
                        if settings.autonomy == .automatic {
                            state = edited
                            proposal.status = .applied
                        }
                        state.plan.proposals.insert(proposal, at: 0)
                    }
                    state.plan.advice = result.advice
                }
                if saved {
                    agentStatus = rejected == 0 ? "Review complete." : "Review complete. \(rejected) proposals did not fit your current plan or limits."
                }
            } catch is CancellationError {
                agentStatus = "Review canceled."
            } catch {
                if !Task.isCancelled { agentStatus = error.localizedDescription }
            }
        }
    }

    private func planningContext() throws -> String {
        let now = clock()
        let since = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let recent = history.lazy.filter { entry in
            entry.date >= since && entry.date <= now && [.focus, .learning, .activity].contains(entry.kind)
        }.prefix(45).map { entry -> [String: Any] in
            let time = entry.kind == .focus || entry.kind == .learning
            var row: [String: Any] = ["date": entry.date.ISO8601Format(), "type": entry.kind.rawValue,
                                      "amount": time ? entry.amount / 60 : entry.amount, "unit": time ? "min" : "logged units"]
            if let id = entry.activityID, let type = self.activity(id) {
                row["activity"] = type.id
                row["unit"] = type.unit.rawValue
            }
            if let category = entry.category { row["category"] = category.rawValue }
            return row
        }
        let goals = plan.goals.lazy.filter { self.calendar.startOfDay(for: $0.deadline) >= self.calendar.startOfDay(for: now) }
            .prefix(30).map { goal -> [String: Any] in
                let progress = self.progress(for: goal)
                return ["id": goal.id.uuidString, "metric": goal.metric.rawValue, "target": goal.target,
                        "activity": goal.activityID ?? "", "deadline": goal.deadline.ISO8601Format(),
                        "todayTarget": progress.dailyTarget, "todayCompleted": progress.today,
                        "totalCompleted": progress.completed, "daysLeft": progress.daysLeft,
                        "unit": goal.metric.isTime ? "min" : goal.activityID.flatMap(self.activity)?.unit.rawValue ?? "sessions"]
            }
        let settings = plan.settings
        let reminders = plan.reminders.lazy.filter { $0.date > now }.prefix(20).map {
            ["id": $0.id.uuidString, "title": $0.title, "date": $0.date.ISO8601Format()]
        }
        var context: [String: Any] = [
            "now": now.ISO8601Format(), "timeZone": calendar.timeZone.identifier,
            "goals": Array(goals), "recentActivity": Array(recent), "reminders": Array(reminders),
            "focusMinutes": preferences.focusMinutes, "minFocusMinutes": settings.minFocusMinutes,
            "maxFocusMinutes": settings.maxFocusMinutes, "maxTargetChangePercent": settings.maxTargetChange,
            "notificationStartHour": settings.notificationStart, "notificationEndHour": settings.notificationEnd
        ]
        if let next = upcomingRoutine(after: now) { context["nextScheduledRoutine"] = next.date.ISO8601Format() }
        if let end = timer.end { context["currentTimerEnds"] = end.ISO8601Format() }
        return String(decoding: try JSONSerialization.data(withJSONObject: context, options: .sortedKeys), as: UTF8.self)
    }

    private func proposal(_ name: String, _ request: AgentRequest, snapshot: SavedState, now: Date) -> AgentProposal? {
        let reason = String(request.reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !reason.isEmpty else { return nil }
        switch name {
        case "adjust_daily_target":
            guard let id = request.goalID, let percent = request.percent,
                  let goal = snapshot.plan.goals.first(where: { $0.id == id }),
                  plan.goals.first(where: { $0.id == id }) == goal else { return nil }
            let progress = progress(for: goal)
            guard progress.daysLeft > 1, progress.completed < goal.target, progress.dailyTarget > 0 else { return nil }
            let adjustment = SmartGoal.DailyAdjustment(day: calendar.startOfDay(for: now), percent: percent)
            let title = "\(goal.title) · Today’s pace \(percent.formatted(.number.sign(strategy: .always())))%"
            return .init(date: now, change: .target(goal: goal, to: adjustment), title: title, reason: reason)
        case "set_focus_duration":
            guard let minutes = request.minutes else { return nil }
            return .init(date: now, change: .focus(from: snapshot.preferences.focusMinutes, to: minutes),
                         title: "Pomodoro duration · \(snapshot.preferences.focusMinutes) → \(minutes) min", reason: reason)
        case "save_reminder":
            guard let title = request.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, title.count <= 100, let date = request.date else { return nil }
            let previous = snapshot.plan.reminders.first { $0.id == request.reminderID }
            guard request.reminderID == nil || previous != nil,
                  previous.map({ $0.date > now }) ?? true else { return nil }
            let reminder = PlanReminder(id: previous?.id ?? UUID(), title: title, date: date)
            let next = "\(title) · \(date.formatted(date: .abbreviated, time: .shortened))"
            let summary = previous.map {
                "\($0.title) · \($0.date.formatted(date: .abbreviated, time: .shortened)) → \(next)"
            } ?? "New reminder · \(next)"
            return .init(date: now, change: .reminder(id: reminder.id, from: previous, to: reminder),
                         title: summary, reason: reason)
        default: return nil
        }
    }

    private static func perform(
        _ change: AgentChange, in state: inout SavedState, now: Date, calendar: Calendar, undo: Bool = false
    ) -> Bool {
        let settings = state.plan.settings
        guard undo || settings.autonomy != .off else { return false }
        switch change {
        case .target(let goal, let to):
            guard let index = state.plan.goals.firstIndex(where: { $0.id == goal.id }) else { return false }
            let current = state.plan.goals[index]
            if undo {
                guard current.adjustment == to else { return false }
            } else {
                guard settings.allowTargets, current == goal, calendar.isDate(to.day, inSameDayAs: now),
                      calendar.startOfDay(for: current.deadline) > to.day,
                      (-settings.maxTargetChange...settings.maxTargetChange).contains(to.percent),
                      to != goal.adjustment else { return false }
            }
            state.plan.goals[index].adjustment = undo ? goal.adjustment : to
        case .focus(let from, let to):
            guard state.preferences.focusMinutes == (undo ? to : from), from != to,
                  undo || (settings.allowFocus && (settings.minFocusMinutes...settings.maxFocusMinutes).contains(to)) else { return false }
            state.preferences.focusMinutes = undo ? from : to
            if !state.timer.isStarted && state.routine.active == nil { state.timer.duration = state.preferences.duration(for: state.timer.mode) }
        case .reminder(let id, let from, let to):
            guard state.plan.reminders.first(where: { $0.id == id }) == (undo ? to : from), from != to else { return false }
            if !undo {
                let hour = calendar.component(.hour, from: to.date)
                guard settings.allowReminders, to.date > now,
                      (settings.notificationStart..<settings.notificationEnd).contains(hour),
                      from.map({ $0.date > now }) ?? true else { return false }
            }
            // An elapsed reminder can be restored in the list without posting it a second time.
            if undo, let from, from.date <= now { state.plan.sentReminders[id] = from.date }
            Self.replaceReminder(id, with: undo ? from : to, in: &state)
        }
        return true
    }

    private static func replaceReminder(_ id: UUID, with reminder: PlanReminder?, in state: inout SavedState) {
        if let index = state.plan.reminders.firstIndex(where: { $0.id == id }) {
            if let reminder { state.plan.reminders[index] = reminder }
            else { state.plan.reminders.remove(at: index) }
        } else if let reminder {
            state.plan.reminders.append(reminder)
        }
        if reminder == nil { state.plan.sentReminders[id] = nil }
    }
}
