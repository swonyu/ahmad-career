import Foundation
#if os(iOS)
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class CareerNotificationRoutes: ObservableObject {
    static let shared = CareerNotificationRoutes()
    @Published var identifier: String?
}

final class CareerNotificationAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    // A killed app delivers the Notification Center response before didFinishLaunching returns.
    // The adaptor creates this object first, so the delegate is in place for that response.
    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func application(_ application: UIApplication, willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let id = response.notification.request.identifier
        await MainActor.run { CareerNotificationRoutes.shared.identifier = id }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

#endif

struct FollowUpSchedule: Equatable {
    let enabled: Bool
    let days: [String]
    let locale: Locale
    static let prefix = "career.followup."
    static func obsoleteDelivered(_ identifiers: [String], schedule: FollowUpSchedule, allowed: Bool) -> [String] {
        // Delivered reminders can outlive their scheduled time. Keep every active
        // day, including overdue and shared days, while a local/current-scope job owns it.
        let retained: Set<String> = schedule.enabled && allowed
            ? Set(schedule.days.filter(PhoneRecordDay.valid).map { prefix + $0 }) : []
        return identifiers.filter { $0.hasPrefix(prefix) && !retained.contains($0) }
    }
    static func upcoming(_ days: [String], now: Date, zone: TimeZone, limit: Int) -> [(id: String, time: DateComponents)] {
        let calendar = PhoneRecordDay.calendar(zone: zone)
        return Set(days).sorted().compactMap { day -> (String, DateComponents)? in
            guard let date = PhoneRecordDay.date(day, zone: zone) else { return nil }
            var time = calendar.dateComponents([.year, .month, .day], from: date)
            time.hour = 9
            time.minute = 0
            guard let fire = calendar.date(from: time), fire > now else { return nil }
            // Use the Gregorian civil date in the device's current time zone when it fires.
            var floatingCalendar = Calendar(identifier: .gregorian)
            floatingCalendar.timeZone = .autoupdatingCurrent
            time.calendar = floatingCalendar
            return (prefix + day, time)
        }.prefix(max(0, limit)).map { $0 }
    }
}

enum CareerNotificationRoute: Equatable {
    case watchedSearch, savedFollowUp, none

    static let searchPrefix = "career.search."

    static func matchesWatchedSearch(_ identifier: String, watchID: UUID) -> Bool {
        watchedSearchMillis(identifier, watchID: watchID) != nil
    }

    /// The millisecond timestamp encoded after the watch id. Nil unless the
    /// suffix is a non-empty decimal integer.
    static func watchedSearchMillis(_ identifier: String, watchID: UUID) -> Int64? {
        let prefix = searchPrefix + watchID.uuidString + "."
        guard identifier.hasPrefix(prefix) else { return nil }
        let timestamp = identifier.utf8.dropFirst(prefix.utf8.count)
        guard !timestamp.isEmpty, timestamp.allSatisfy({ (48...57).contains($0) }),
              let millis = Int64(String(decoding: timestamp, as: UTF8.self)) else { return nil }
        return millis
    }

    static func destination(for identifier: String, activeWatchID: UUID?) -> Self {
        if identifier.hasPrefix(FollowUpSchedule.prefix) { return .savedFollowUp }
        if let activeWatchID, matchesWatchedSearch(identifier, watchID: activeWatchID) { return .watchedSearch }
        return .none
    }

    /// Older search cards may be removed. Follow-ups and every other prefix stay.
    static func staleSearchAlerts(among identifiers: [String], keeping identifier: String) -> [String] {
        identifiers.filter { $0 != identifier && $0.hasPrefix(searchPrefix) }
    }

    /// A search tap that arrives before its watch is restored must stay stored.
    /// A follow-up, a mismatched watch, a discarded file, and any other id are finished immediately.
    static func retainsUntilWatchRestores(_ identifier: String, activeWatchID: UUID?, watchFileCanRestore: Bool = true) -> Bool {
        destination(for: identifier, activeWatchID: activeWatchID) == .none
            && activeWatchID == nil && identifier.hasPrefix(searchPrefix) && watchFileCanRestore
    }
}

#if os(iOS)
@MainActor
final class FollowUpReminders: ObservableObject {
    @Published private(set) var permissionRevision = 0
    @Published private(set) var denied = false
    @Published private(set) var schedulingFailed = false
    private let center = UNUserNotificationCenter.current()
    private var next: FollowUpSchedule?
    private var running = false

    static var storageKey: String { NativeAppearance.storageKey + ".followUpReminders" }

    func requestPermission() async -> Bool {
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
        denied = (await center.notificationSettings()).authorizationStatus == .denied
        permissionRevision += 1
        return allowed
    }

    // Only one writer touches this prefix. Edits or opt-outs that arrive during an await run next.
    func update(_ schedule: FollowUpSchedule) {
        next = schedule
        guard !running else { return }
        running = true
        Task {
            while let schedule = next {
                next = nil
                await reconcile(schedule)
            }
            running = false
        }
    }

    private func reconcile(_ schedule: FollowUpSchedule) async {
        let status = (await center.notificationSettings()).authorizationStatus
        denied = status == .denied
        let allowed = [.authorized, .provisional, .ephemeral].contains(status)
        let pending = await center.pendingNotificationRequests()
        let ours = pending.filter { $0.identifier.hasPrefix(FollowUpSchedule.prefix) }
        // Reserve ten slots for matching-job alerts even when they have no queued requests.
        let otherCount = pending.filter { !$0.identifier.hasPrefix(FollowUpSchedule.prefix) && !$0.identifier.hasPrefix("career.search.") }.count
        let searchCount = pending.count - ours.count - otherCount
        let capacity = min(50, 64 - otherCount - max(10, searchCount))
        let desired = schedule.enabled && allowed
            ? FollowUpSchedule.upcoming(schedule.days, now: Date(), zone: .current, limit: capacity) : []
        let identifiers = Set(desired.map(\.id))
        let obsolete = ours.map(\.identifier).filter { !identifiers.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: obsolete)
        let delivered = await center.deliveredNotifications()
        // A workspace/toggle change during the await belongs to the next pass.
        guard next == nil else { return }
        let stale = FollowUpSchedule.obsoleteDelivered(delivered.map(\.request.identifier), schedule: schedule, allowed: allowed)
        if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
        let copy = NativeCopy(locale: schedule.locale)
        let content = UNMutableNotificationContent()
        content.title = copy("Job follow-up")
        content.body = copy("Open your saved follow-ups for today.")
        content.sound = .default
        var failed = false
        for (id, time) in desired {
            if let existing = ours.first(where: { $0.identifier == id }),
               existing.content.title == content.title, existing.content.body == content.body,
               let trigger = existing.trigger as? UNCalendarNotificationTrigger,
               trigger.nextTriggerDate() == UNCalendarNotificationTrigger(dateMatching: time, repeats: false).nextTriggerDate() { continue }
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false)))
            } catch { failed = true }
        }
        schedulingFailed = failed
    }
}
#endif
