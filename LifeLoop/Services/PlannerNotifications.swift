import Foundation

enum PlannerNotifications {
    struct Notice {
        var id: String
        var title: String
        var body: String
    }

    private struct Candidate {
        var id: UUID
        var date: Date
        var title: String
        var goal: SmartGoal?
    }

    static func nextDate(in state: SavedState, now: Date, calendar: Calendar, enabled: Bool) -> Date? {
        guard enabled, state.plan.settings.notifications else { return nil }
        return candidates(in: state.plan, now: now, calendar: calendar).compactMap { candidate in
            let date = eligibleDate(for: candidate, in: state, now: now, calendar: calendar)
            return date.flatMap { $0 > now ? $0 : nil }
        }.min()
    }

    static func deliverDue(in state: inout SavedState, history: [LogEntry], at now: Date, calendar: Calendar) -> [Notice] {
        guard state.plan.settings.notifications else { return [] }
        let analytics = Analytics(entries: history, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        var plan = state.plan
        var notices: [Notice] = []
        for candidate in candidates(in: plan, now: now, calendar: calendar) where candidate.date <= now {
            guard let allowed = eligibleDate(for: candidate, in: state, now: now, calendar: calendar),
                  allowed <= now else { continue }
            if let goal = candidate.goal {
                let progress = goal.progress(at: now, analytics: analytics)
                if progress.completed < goal.target && progress.today < progress.dailyTarget {
                    notices.append(.init(id: "goal.\(goal.id)", title: goal.title, body: "You have progress left on today’s target."))
                }
                plan.goalNotices[goal.id] = today
            } else {
                notices.append(.init(id: "planner.\(candidate.id)", title: candidate.title, body: "LifeLoop reminder"))
                plan.sentReminders[candidate.id] = candidate.date
            }
        }
        if plan != state.plan { state.plan = plan }
        return notices
    }

    private static func candidates(in plan: PlanningState, now: Date, calendar: Calendar) -> [Candidate] {
        let today = calendar.startOfDay(for: now)
        let goals = plan.goals.compactMap { goal -> Candidate? in
            guard let minute = goal.reminderMinute, (0..<1440).contains(minute),
                  calendar.startOfDay(for: goal.start) <= today, today <= calendar.startOfDay(for: goal.deadline),
                  plan.goalNotices[goal.id].map({ !calendar.isDate($0, inSameDayAs: today) }) ?? true,
                  let due = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today),
                  calendar.isDate(due, inSameDayAs: today) else { return nil }
            return .init(id: goal.id, date: due, title: goal.title, goal: goal)
        }
        let reminders = plan.reminders.compactMap { reminder -> Candidate? in
            guard plan.sentReminders[reminder.id] != reminder.date else { return nil }
            return .init(id: reminder.id, date: reminder.date, title: reminder.title)
        }
        return goals + reminders
    }

    private static func eligibleDate(for candidate: Candidate, in state: SavedState, now: Date, calendar: Calendar) -> Date? {
        var date = max(candidate.date, now)
        if state.timer.isRunning && state.timer.mode.isFocus {
            guard let end = state.timer.end else { return candidate.date > now ? candidate.date : nil }
            date = max(date, end)
        }
        date = state.plan.settings.nextAllowedNotice(after: date, calendar: calendar)
        if candidate.goal != nil && !calendar.isDate(date, inSameDayAs: now) { return nil }
        return date
    }
}
