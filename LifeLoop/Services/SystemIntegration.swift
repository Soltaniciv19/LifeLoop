import AppKit
import Foundation
import Observation
import ServiceManagement
import UserNotifications

@MainActor
final class SystemIntegration: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var scheduled: [String: Date] = [:]
    private(set) var plannerNotificationsAuthorized = false
    var onReminderAction: ((ReminderKind, String) -> Void)?
    var onWake: (() -> Void)?

    override init() {
        super.init()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "health", actions: [
                .init(identifier: "complete", title: "Complete"),
                .init(identifier: "postpone", title: "Postpone"),
                .init(identifier: "skip", title: "Skip")
            ], intentIdentifiers: [])
        ])
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(woke), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(woke), name: .NSSystemClockDidChange, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(woke), name: .NSSystemTimeZoneDidChange, object: nil
        )
    }

    @objc private func woke() {
        onWake?()
        refreshPlannerAuthorization()
    }

    func refreshPlannerAuthorization() {
        Task { [weak self] in
            guard let self else { return }
            let status = await center.notificationSettings().authorizationStatus
            let allowed = status == .authorized || status == .provisional
            if plannerNotificationsAuthorized != allowed {
                plannerNotificationsAuthorized = allowed
                onWake?()
            }
        }
    }

    func requestNotifications() async throws -> Bool {
        let allowed = try await center.requestAuthorization(options: [.alert, .sound])
        if allowed {
            plannerNotificationsAuthorized = true
            scheduled.removeAll()
            onWake?()
        }
        return allowed
    }

    func post(id: String, title: String, body: String, reminder: ReminderKind? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let reminder {
            content.categoryIdentifier = "health"
            content.userInfo = ["reminder": reminder.rawValue]
        }
        center.add(.init(identifier: id, content: content, trigger: nil)) { _ in }
    }

    func dismissReminder(_ kind: ReminderKind) {
        center.removeDeliveredNotifications(withIdentifiers: ["health.\(kind.rawValue)"])
    }

    func schedule(_ notices: [Notice], now: Date) {
        let next = Dictionary(uniqueKeysWithValues: notices.map { ($0.id, $0.date) })
        let removed = scheduled.compactMap { id, date in
            next[id] == nil && date > now ? id : nil
        }
        if !removed.isEmpty { center.removePendingNotificationRequests(withIdentifiers: removed) }
        for notice in notices where scheduled[notice.id] != notice.date {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            let seconds = max(1, notice.date.timeIntervalSince(now))
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            center.add(.init(identifier: notice.id, content: content, trigger: trigger)) { _ in }
        }
        scheduled = next
    }

    func resetPending() {
        center.removeAllPendingNotificationRequests()
        scheduled.removeAll()
    }

    struct Notice {
        var id: String
        var date: Date
        var title: String
        var body: String
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let raw = response.notification.request.content.userInfo["reminder"] as? String,
              let kind = ReminderKind(rawValue: raw) else { return }
        let action = response.actionIdentifier
        await MainActor.run { onReminderAction?(kind, action) }
    }

    static var loginEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func setLogin(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }
}


@MainActor @Observable
final class MenuBarCountdown {
    private(set) var title = "LifeLoop"
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var timer: FocusEngine?
    @ObservationIgnored private var updates: Task<Void, Never>?

    init(clock: @escaping () -> Date = { .now }) {
        self.clock = clock
    }

    func synchronize(_ next: FocusEngine?) {
        if timer != next {
            updates?.cancel()
            updates = nil
            timer = next
            if let next, next.isRunning {
                updates = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(80)) }
                        catch { return }
                        self?.refresh()
                    }
                }
            }
        }
        refresh()
    }

    private func refresh() {
        let next = timer.map { Display.clock($0.clockValue(at: clock())) } ?? "LifeLoop"
        if title != next { title = next }
    }
}
