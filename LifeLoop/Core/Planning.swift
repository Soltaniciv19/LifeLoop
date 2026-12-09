import Foundation

enum GoalMetric: String, Codable, CaseIterable, Identifiable {
    case study, focus, sessions, activity

    var id: Self { self }
    var title: String {
        switch self {
        case .study: "Study time"
        case .focus: "Focus time"
        case .sessions: "Focus sessions"
        case .activity: "Physical activity"
        }
    }
    var isTime: Bool { self == .study || self == .focus }

    func amount(in interval: DateInterval, analytics: Analytics, activityID: String?) -> Double {
        guard interval.duration > 0 else { return 0 }
        switch self {
        case .study: return analytics.learning(in: interval) / 60
        case .focus: return analytics.focus(in: interval) / 60
        case .sessions: return Double(analytics.sessions(in: interval))
        case .activity: return activityID.map { analytics.activity($0, in: interval) } ?? 0
        }
    }
}

struct SmartGoal: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var metric: GoalMetric = .study
    var activityID: String?
    var target = 60.0
    var start: Date
    var deadline: Date
    var reminderMinute: Int?
    var adjustment: DailyAdjustment?

    struct DailyAdjustment: Codable, Equatable {
        var day: Date
        var percent: Int
    }

    func progress(at now: Date, analytics: Analytics) -> GoalProgress {
        let calendar = analytics.calendar
        let day = calendar.startOfDay(for: now)
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: deadline)
        let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        let cutoff = min(now, end)
        // Include timestamped entries logged at the instant the view refreshes.
        let throughNow = cutoff < end ? cutoff.addingTimeInterval(0.000_001) : cutoff
        let completed = metric.amount(in: .init(start: first, end: max(first, throughNow)),
                                      analytics: analytics, activityID: activityID)
        let today = metric.amount(in: .init(start: max(day, first), end: max(day, first, throughNow)),
                                  analytics: analytics, activityID: activityID)
        let active = first <= day && day <= last
        let days = active ? (calendar.dateComponents([.day], from: day, to: last).day ?? 0) + 1 : 0
        let beforeToday = max(0, completed - today)
        let remaining = max(0, target - beforeToday)
        let baseline = days > 0 ? remaining / Double(days) : 0
        let percent = adjustment.flatMap { calendar.isDate($0.day, inSameDayAs: day) ? $0.percent : nil } ?? 0
        let paced = days == 1 ? remaining : baseline * (1 + Double(percent) / 100)
        let daily = min(remaining, max(0, metric == .sessions ? paced.rounded(.up) : paced))
        return .init(completed: completed, today: today, dailyTarget: daily, daysLeft: days, upcoming: day < first)
    }
}

struct GoalProgress {
    var completed: Double
    var today: Double
    var dailyTarget: Double
    var daysLeft: Int
    var upcoming: Bool
}

struct PlanReminder: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var date: Date
}

enum AgentAutonomy: String, Codable, CaseIterable, Identifiable {
    case off, review, automatic

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Off"
        case .review: "Require approval"
        case .automatic: "Apply within limits"
        }
    }
}

struct PlanningSettings: Codable, Equatable {
    var notifications = true
    var notificationStart = 8
    var notificationEnd = 21
    var autonomy: AgentAutonomy = .off
    var reviewAutomatically = false
    var model = "gpt-6-luna"
    var instructions = ""
    var allowTargets = true
    var allowFocus = true
    var allowReminders = true
    var maxTargetChange = 25
    var minFocusMinutes = 10
    var maxFocusMinutes = 50

    func nextAllowedNotice(after now: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: now)
        guard hour < notificationStart || hour >= notificationEnd else { return now }
        return calendar.nextDate(after: now, matching: DateComponents(hour: notificationStart, minute: 0),
                                 matchingPolicy: .nextTime) ?? now
    }
}

// Both sides of a change are saved so applying or undoing it can detect later edits.
enum AgentChange: Codable, Equatable {
    case target(goal: SmartGoal, to: SmartGoal.DailyAdjustment)
    case focus(from: Int, to: Int)
    case reminder(id: UUID, from: PlanReminder?, to: PlanReminder)
}

struct AgentProposal: Codable, Equatable, Identifiable {
    enum Status: String, Codable {
        case pending = "Needs approval", applied = "Applied", dismissed = "Dismissed", undone = "Undone"
    }

    var id = UUID()
    var date: Date
    var change: AgentChange
    var title: String
    var reason: String
    var status = Status.pending
}

struct PlanningState: Codable, Equatable {
    var settings = PlanningSettings()
    var goals: [SmartGoal] = []
    var reminders: [PlanReminder] = []
    var goalNotices: [UUID: Date] = [:]
    var sentReminders: [UUID: Date] = [:]
    var proposals: [AgentProposal] = []
    var advice: String?
    var lastAutomaticReview: Date?
}
