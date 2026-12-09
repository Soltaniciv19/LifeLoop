import Foundation

enum ReminderKind: String, Codable, CaseIterable, Identifiable {
    case posture, squats, pushups, calf, walking, water, stretch, eyes

    var id: Self { self }
    var title: String {
        switch self {
        case .posture: "Switch posture"
        case .squats: "Do a few squats"
        case .pushups: "Do a few push-ups"
        case .calf: "Do a few calf raises"
        case .walking: "Take a short walk"
        case .water: "Drink water"
        case .stretch: "Take a stretch break"
        case .eyes: "Rest your eyes"
        }
    }

    var detail: String {
        switch self {
        case .posture: "Alternate between sitting and standing."
        case .eyes: "Look at something 20 feet away for 20 seconds."
        default: "Take a moment for this activity, then mark it complete."
        }
    }

    var activityID: String? { self == .posture ? nil : rawValue }
}

struct ReminderRule: Codable, Equatable, Identifiable {
    var kind: ReminderKind
    var enabled = false
    var minutes: Int
    var amount: Double
    var id: ReminderKind { kind }

    static let defaults: [Self] = [
        .init(kind: .posture, enabled: true, minutes: 30, amount: 0),
        .init(kind: .squats, minutes: 45, amount: 5),
        .init(kind: .pushups, minutes: 60, amount: 5),
        .init(kind: .calf, minutes: 60, amount: 10),
        .init(kind: .walking, minutes: 60, amount: 3),
        .init(kind: .water, enabled: true, minutes: 45, amount: 250),
        .init(kind: .stretch, minutes: 45, amount: 2),
        .init(kind: .eyes, enabled: true, minutes: 20, amount: 1)
    ]
}

struct ReminderEngine: Codable, Equatable {
    var rules = ReminderRule.defaults
    var notifications = true
    var postponeMinutes = 5
    var bankedFocus: TimeInterval = 0
    var dueAtFocus: [ReminderKind: TimeInterval] = [:]
    var pending: [ReminderKind] = []

    mutating func collect(at focus: TimeInterval) -> [ReminderKind] {
        let due = rules.filter {
            $0.enabled && !pending.contains($0.kind) && focus >= threshold(for: $0)
        }.map(\.kind)
        pending.append(contentsOf: due)
        return due
    }

    func threshold(for rule: ReminderRule) -> TimeInterval {
        dueAtFocus[rule.kind] ?? TimeInterval(rule.minutes * 60)
    }

    func next(after focus: TimeInterval) -> TimeInterval? {
        rules.filter { $0.enabled && !pending.contains($0.kind) }
            .map { max(0, threshold(for: $0) - focus) }.min()
    }

    mutating func resolve(_ kind: ReminderKind, at focus: TimeInterval, postpone: Bool) {
        guard pending.contains(kind), let rule = rules.first(where: { $0.kind == kind }) else { return }
        pending.removeAll { $0 == kind }
        dueAtFocus[kind] = focus + TimeInterval((postpone ? postponeMinutes : rule.minutes) * 60)
    }
}

enum FastingPlan: String, Codable, CaseIterable, Identifiable {
    case standard = "16:8", extended = "18:6", omad = "OMAD", custom = "Custom"
    var id: Self { self }
}

struct FastingTracker: Codable, Equatable {
    enum Phase: String, Codable { case ready, fasting, eating }
    var phase = Phase.ready
    var start: Date?
    var deadline: Date?
    var eatingDuration: TimeInterval = 0
    var plan = FastingPlan.standard

    mutating func begin(at date: Date, preferences: Preferences) {
        phase = .fasting
        start = date
        let durations = preferences.fastingDurations
        deadline = date.addingTimeInterval(durations.fast)
        eatingDuration = durations.eat
        plan = preferences.fastingPlan
    }

    mutating func finish(at date: Date) -> LogEntry? {
        guard phase == .fasting, let start else { return nil }
        let end = min(date, deadline ?? date)
        let duration = max(0, end.timeIntervalSince(start))
        phase = .eating
        self.start = end
        deadline = end.addingTimeInterval(eatingDuration)
        guard duration >= 1 else { return nil }
        return .init(kind: .fast, date: end, amount: duration, label: plan.rawValue, start: start)
    }

    mutating func reset() {
        self = Self()
    }
}

enum ActivityTracker {
    static func entry(_ type: ActivityType, amount: Double, date: Date = .now) -> LogEntry? {
        guard amount.isFinite, amount > 0 else { return nil }
        return .init(kind: .activity, date: date, amount: amount, label: type.name, activityID: type.id)
    }
}

enum LearningTracker {
    static func entry(_ subject: LearningSubject, minutes: Double, date: Date = .now) -> LogEntry? {
        guard minutes.isFinite, minutes > 0 else { return nil }
        return .init(kind: .learning, date: date, amount: minutes * 60, label: subject.name, subjectID: subject.id)
    }

    static func includes(_ entry: LogEntry) -> Bool {
        entry.kind == .learning || (entry.kind == .focus && entry.category == .learning)
    }
}
