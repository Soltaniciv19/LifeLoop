import Foundation

struct RoutineStep: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case focus = "Focus", activity = "Activity"
        var id: Self { self }
    }

    var id = UUID()
    var kind = Kind.focus
    var posture = Posture.sitting
    var category = FocusCategory.work
    var subjectID: UUID? = nil
    var minutes = 30
    var activityID = "squats"
    var amount = 5.0
    var optional = false

    func title(activities: [ActivityType]) -> String {
        switch kind {
        case .focus: "Focus · \(posture.title)"
        case .activity: activities.first { $0.id == activityID }?.name ?? "Activity"
        }
    }

    func detail(activities: [ActivityType]) -> String {
        if kind == .focus { return "\(minutes) min · \(category.rawValue)" }
        let unit = activities.first { $0.id == activityID }?.unit.rawValue ?? ""
        return "\(amount.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
    }
}

struct Routine: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var steps: [RoutineStep]
    var repeats = true
    var automatic = true
    var notify = true
    var skipOptional: Bool? = nil
    var scheduled = false
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var startHour = 9
    var startMinute = 0

    func scheduledTime(on date: Date, calendar: Calendar) -> Date? {
        guard scheduled, days.contains(calendar.component(.weekday, from: date)) else { return nil }
        return calendar.date(bySettingHour: startHour, minute: startMinute, second: 0, of: date)
    }

    func upcoming(after now: Date, lastStarted: Date?, calendar: Calendar = .current) -> Date? {
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  let time = scheduledTime(on: day, calendar: calendar),
                  time > now,
                  lastStarted.map({ !calendar.isDate($0, inSameDayAs: time) }) ?? true else { continue }
            return time
        }
        return nil
    }

    static var example: Self {
        .init(name: "The Workday Loop", steps: [
            .init(),
            .init(kind: .activity),
            .init(posture: .standing),
            .init(kind: .activity),
            .init(kind: .activity, activityID: "walking", amount: 3),
            .init(kind: .activity, activityID: "water", amount: 250, optional: true)
        ])
    }
}

struct RoutineEngine: Codable, Equatable {
    enum Phase: String, Codable { case ready, active, completed }
    var active: Routine?
    var index = 0
    var round = 1
    var phase = Phase.ready
    var scheduledRuns: [UUID: Date] = [:]
    var activityClock = FocusEngine(mode: .unlimited, duration: nil)
    var savedTimer: FocusEngine?

    var step: RoutineStep? {
        guard let active, active.steps.indices.contains(index) else { return nil }
        return active.steps[index]
    }

    mutating func begin(_ routine: Routine, saving timer: FocusEngine? = nil) {
        guard !routine.steps.isEmpty else { return }
        active = routine
        savedTimer = timer
        index = 0
        round = 1
        phase = .ready
        activityClock.reset()
    }

    mutating func advance() {
        guard let active else { return }
        if index + 1 < active.steps.count {
            index += 1
        } else if active.repeats {
            round += 1
            index = 0
        } else {
            stop()
        }
        phase = .ready
        activityClock.reset()
    }

    mutating func stop() {
        active = nil
        savedTimer = nil
        index = 0
        round = 1
        phase = .ready
        activityClock.reset()
    }
}
