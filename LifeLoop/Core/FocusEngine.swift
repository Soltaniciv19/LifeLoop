import Foundation

struct FocusEngine: Codable, Equatable {
    var mode = FocusMode.pomodoro
    var category = FocusCategory.work
    var customCategory = ""
    var subjectID: UUID?
    var posture = Posture.sitting
    var duration: TimeInterval? = 25 * 60
    var startedAt: Date?
    var runningSince: Date?
    var accumulated: TimeInterval = 0
    var postureOffset: TimeInterval = 0
    var segments: [TimeSegment] = []
    var cycleCount = 0

    var isRunning: Bool { runningSince != nil }
    var isStarted: Bool { startedAt != nil }
    var end: Date? {
        guard let runningSince, let duration else { return nil }
        return runningSince.addingTimeInterval(max(0, duration - accumulated))
    }

    func elapsed(at date: Date) -> TimeInterval {
        let active = runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0
        let total = accumulated + active
        return min(total, duration ?? total)
    }

    func clockValue(at date: Date) -> TimeInterval {
        let elapsed = elapsed(at: date)
        return duration.map { ceil(max(0, $0 - elapsed)) } ?? floor(elapsed)
    }

    mutating func configure(_ newMode: FocusMode, duration: TimeInterval?) {
        reset()
        mode = newMode
        self.duration = duration
    }

    mutating func start(at date: Date) {
        guard !isRunning else { return }
        if startedAt == nil { startedAt = date }
        runningSince = date
    }

    mutating func pause(at date: Date) {
        if let runningSince, let segment = currentSegment(from: runningSince, at: date) {
            segments.append(segment)
        }
        accumulated = elapsed(at: date)
        runningSince = nil
    }

    mutating func reset() {
        startedAt = nil
        runningSince = nil
        accumulated = 0
        postureOffset = 0
        segments = []
    }

    mutating func postureEntry(at date: Date) -> LogEntry? {
        let activeTime = elapsed(at: date)
        var offset = postureOffset
        postureOffset = activeTime
        let periods = activeSegments(at: date).compactMap { segment -> TimeSegment? in
            defer { offset = max(0, offset - segment.duration) }
            guard offset < segment.duration else { return nil }
            return .init(start: segment.start.addingTimeInterval(offset), end: segment.end)
        }
        let seconds = periods.reduce(0) { $0 + $1.duration }
        guard mode.isFocus, seconds >= 1, let first = periods.first, let last = periods.last else { return nil }
        return .init(kind: .activity, date: last.end, amount: seconds / 60,
                     label: posture.title, activityID: posture.activityID,
                     start: first.start, segments: periods)
    }

    func session(at date: Date) -> LogEntry? {
        let seconds = elapsed(at: date)
        guard mode.isFocus, isStarted, seconds >= 1 else { return nil }
        let title = category == .custom && !customCategory.isEmpty ? customCategory : category.rawValue
        let periods = activeSegments(at: date)
        return .init(kind: .focus, date: date, amount: seconds, label: title,
                     subjectID: category == .learning ? subjectID : nil, category: category,
                     start: periods.first?.start ?? startedAt, segments: periods)
    }

    private func activeSegments(at date: Date) -> [TimeSegment] {
        guard let runningSince, let segment = currentSegment(from: runningSince, at: date) else {
            return segments
        }
        return segments + [segment]
    }

    private func currentSegment(from start: Date, at date: Date) -> TimeSegment? {
        let stop = min(date, end ?? date)
        return stop > start ? .init(start: start, end: stop) : nil
    }

    func nextMode(afterCompleted completed: Bool, every: Int) -> FocusMode {
        guard mode.isFocus else { return .pomodoro }
        let count = cycleCount + (completed && mode == .pomodoro ? 1 : 0)
        return completed && mode == .pomodoro && count > 0 && count.isMultiple(of: max(1, every))
            ? .longBreak : .shortBreak
    }
}
