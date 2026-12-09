import Foundation

enum StatisticsPeriod: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    var id: Self { self }

    var calendarUnit: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    var bucketUnit: Calendar.Component {
        switch self {
        case .day: .hour
        case .week, .month: .day
        case .year: .month
        }
    }

    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: calendarUnit, for: date) ?? .init(start: date, duration: 0)
    }
}

struct Analytics {
    var entries: [LogEntry]
    var calendar = Calendar.current

    func amount(of entry: LogEntry, in interval: DateInterval) -> Double {
        if let duration = entry.duration, let start = entry.start, duration > 0 {
            let periods = entry.segments ?? [.init(start: start, end: entry.date)]
            let seconds = periods.reduce(0) { total, period in
                total + max(0, min(interval.end, period.end).timeIntervalSince(max(interval.start, period.start)))
            }
            return entry.amount * min(1, seconds / duration)
        }
        return entry.date >= interval.start && entry.date < interval.end ? entry.amount : 0
    }

    func total(in interval: DateInterval, where includes: (LogEntry) -> Bool) -> Double {
        entries.lazy.filter(includes).reduce(0) { $0 + amount(of: $1, in: interval) }
    }

    func focus(in interval: DateInterval) -> TimeInterval { total(in: interval) { $0.kind == .focus } }
    func work(in interval: DateInterval) -> TimeInterval { total(in: interval) { $0.kind == .focus && $0.category == .work } }
    func learning(in interval: DateInterval, subject: UUID? = nil) -> TimeInterval {
        total(in: interval) { LearningTracker.includes($0) && (subject == nil || $0.subjectID == subject) }
    }

    func activity(_ id: String, in interval: DateInterval) -> Double {
        total(in: interval) { $0.kind == .activity && $0.activityID == id }
    }

    func sessions(in interval: DateInterval) -> Int {
        entries.count { $0.kind == .focus && $0.date >= interval.start && $0.date < interval.end }
    }

    func activeDays(where includes: (LogEntry) -> Bool) -> [Date: Double] {
        var days: [Date: Double] = [:]
        for entry in entries where includes(entry) {
            var day = calendar.startOfDay(for: entry.start ?? entry.date)
            let last = calendar.startOfDay(for: entry.date)
            while day <= last, let interval = calendar.dateInterval(of: .day, for: day) {
                let value = amount(of: entry, in: interval)
                if value > 0 { days[day, default: 0] += value }
                day = interval.end
            }
        }
        return days
    }

    func streaks(from days: [Date: Double], now: Date) -> (current: Int, longest: Int) {
        let today = calendar.startOfDay(for: now)
        let ordered = days.keys.filter { $0 <= today }.sorted()
        var previous: Date?
        var running = 0
        var longest = 0
        for day in ordered {
            let next = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            running = next == day ? running + 1 : 1
            longest = max(longest, running)
            previous = day
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        let current = previous != nil && (previous == today || previous == yesterday) ? running : 0
        return (current, longest)
    }
}

enum Display {
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds))
        if whole >= 3600 { return String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60) }
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    static func amount(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(0...1)))
    }
}
