import Foundation

enum FocusMode: String, Codable, CaseIterable, Identifiable {
    case pomodoro, shortBreak, longBreak, unlimited

    var id: Self { self }
    var title: String {
        switch self {
        case .pomodoro: "Pomodoro"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        case .unlimited: "Unlimited"
        }
    }
    var isFocus: Bool { self == .pomodoro || self == .unlimited }
}

enum FocusCategory: String, Codable, CaseIterable, Identifiable {
    case work = "Work", learning = "Learning", personal = "Personal Projects", custom = "Custom"
    var id: Self { self }
}

enum Posture: String, Codable, CaseIterable, Identifiable {
    case sitting, standing
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var opposite: Self { self == .sitting ? .standing : .sitting }
    var activityID: String { rawValue }
}

enum ActivityUnit: String, Codable, CaseIterable, Identifiable {
    case repetitions = "reps", minutes = "min", milliliters = "mL", times
    var id: Self { self }
    var increments: Double { self == .milliliters ? 50 : 1 }
}

struct ActivityType: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var unit: ActivityUnit
    var icon: String = "figure.mixed.cardio"
    var defaultAmount: Double = 1
    var goal: Double = 0

    static let defaults: [Self] = [
        .init(id: "squats", name: "Squats", unit: .repetitions, icon: "figure.strengthtraining.functional", defaultAmount: 5, goal: 25),
        .init(id: "pushups", name: "Push-ups", unit: .repetitions, icon: "figure.core.training", defaultAmount: 5, goal: 15),
        .init(id: "calf", name: "Calf Raises", unit: .repetitions, icon: "figure.step.training", defaultAmount: 10, goal: 20),
        .init(id: "walking", name: "Walking", unit: .minutes, icon: "figure.walk", defaultAmount: 3, goal: 20),
        .init(id: "stretch", name: "Stretching", unit: .minutes, icon: "figure.flexibility", defaultAmount: 2, goal: 10),
        .init(id: "sitting", name: "Sitting", unit: .minutes, icon: "chair", defaultAmount: 30),
        .init(id: "standing", name: "Standing", unit: .minutes, icon: "figure.stand", defaultAmount: 30, goal: 60),
        .init(id: "water", name: "Water", unit: .milliliters, icon: "drop.fill", defaultAmount: 250, goal: 2000),
        .init(id: "eyes", name: "Eye Rest", unit: .times, icon: "eye", defaultAmount: 1)
    ]
}

struct LearningSubject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var category: String
}

enum LogKind: String, Codable, CaseIterable {
    case focus, activity, learning, fast, meal
}

struct TimeSegment: Codable, Equatable {
    var start: Date
    var end: Date
    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

struct LogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: LogKind
    var date: Date
    var amount: Double
    var label: String
    var activityID: String? = nil
    var subjectID: UUID? = nil
    var category: FocusCategory? = nil
    var note = ""
    var start: Date? = nil
    var segments: [TimeSegment]? = nil

    var duration: TimeInterval? {
        switch kind {
        case .focus, .learning, .fast: amount
        case .activity where start != nil: amount * 60
        default: nil
        }
    }
}

enum Soundscape: String, Identifiable, Codable, CaseIterable {
    case rain = "Rain and Thunder"
    case forest = "Forest Ambience"
    case lake = "Nature at the Lake"

    var id: Self { self }

    var file: String {
        switch self {
        case .rain: "rain"
        case .forest: "forest"
        case .lake: "lake"
        }
    }

    var icon: String {
        switch self {
        case .rain: "cloud.bolt.rain"
        case .forest: "tree"
        case .lake: "water.waves"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let title = try container.decode(String.self)
        if let saved = Self(rawValue: title) {
            self = saved
            return
        }
        switch title {
        case "Gentle Rain", "Cozy Fireplace": self = .rain
        case "Deep Forest": self = .forest
        case "Ocean Waves", "Mountain Retreat": self = .lake
        default: throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown soundscape.")
        }
    }
}

enum DashboardCard: String, Codable, CaseIterable, Identifiable {
    case focus, work, learning, sessions, posture, exercise, fasting, water
    var id: Self { self }
    var title: String {
        switch self {
        case .focus: "Focus time"
        case .work: "Working hours"
        case .learning: "Learning time"
        case .sessions: "Focus sessions"
        case .posture: "Sitting · Standing"
        case .exercise: "Exercise reps"
        case .fasting: "Fasting"
        case .water: "Water"
        }
    }
    var icon: String {
        switch self {
        case .focus: "scope"
        case .work: "briefcase"
        case .learning: "book"
        case .sessions: "checkmark.circle"
        case .posture: "figure.stand"
        case .exercise: "figure.strengthtraining.functional"
        case .fasting: "fork.knife"
        case .water: "drop"
        }
    }
}

struct Preferences: Codable, Equatable {
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15
    var longBreakEvery = 4
    var automaticFocus = false
    var focusDailyMinutes = 120
    var focusWeeklyMinutes = 600
    var learningDailyMinutes = 30
    var learningWeeklyMinutes = 150
    var learningMonthlyMinutes = 600
    var sound = Soundscape.rain
    var volume = 0.45
    var muted = false
    var autoSound = true
    var breakSound = false
    var fastingEnabled = true
    var fastingPlan = FastingPlan.standard
    var customFastHours = 17.0
    var customEatHours = 7.0
    var fastingNotifications = true
    var focusNotifications = true
    var menuTimer = true
    var dashboardCards: [DashboardCard] = [.focus, .sessions, .learning, .water]

    func duration(for mode: FocusMode) -> TimeInterval? {
        switch mode {
        case .pomodoro: TimeInterval(focusMinutes * 60)
        case .shortBreak: TimeInterval(shortBreakMinutes * 60)
        case .longBreak: TimeInterval(longBreakMinutes * 60)
        case .unlimited: nil
        }
    }

    var fastingDurations: (fast: TimeInterval, eat: TimeInterval) {
        let custom = (customFastHours * 3600, customEatHours * 3600)
        switch fastingPlan {
        case .standard: return (16 * 3600, 8 * 3600)
        case .extended: return (18 * 3600, 6 * 3600)
        case .omad: return (23 * 3600, 3600)
        case .custom: return custom
        }
    }
}

struct SavedState: Codable, Equatable {
    var preferences = Preferences()
    var timer = FocusEngine()
    var routine = RoutineEngine()
    var reminders = ReminderEngine()
    var fasting = FastingTracker()
    var routines = [Routine.example]
    var activities = ActivityType.defaults
    var subjects: [LearningSubject] = []
    private var planning: PlanningState?

    var plan: PlanningState {
        get { planning ?? PlanningState() }
        set { planning = newValue }
    }
}
