import Foundation

/// An ad is a separate row after six visible job rows, and only when a seventh
/// job row follows it. Search totals and job indexes never include this row.
enum SearchInlineAdPlacement {
    static func insertionIndex(visibleJobCount: Int, currentResults: Bool) -> Int? {
        currentResults && visibleJobCount > 6 ? 6 : nil
    }
}

/// Device-local, account-independent frequency cap. A candidate or a reserved
/// slot is not an impression: only the provider's rendered-impression callback
/// may commit the timestamp. An invalid stored value fails closed.
@MainActor
final class SearchAdImpressionLedger {
    static let rollingWindow: TimeInterval = 24 * 60 * 60
    static let dailyLimit = 5
    static let storageKey = "career.search.ad.lastImpression"
    private let defaults: UserDefaults
    private let key: String
    private var activeReservation: UUID?
    private var storageFailed = false

    init(defaults: UserDefaults = .standard, key: String = "career.search.ad.lastImpression") {
        self.defaults = defaults
        self.key = key
    }

    func canReserve(now: Date = Date()) -> Bool {
        guard activeReservation == nil, !storageFailed, let recent = recentImpressions(at: now) else { return false }
        return recent.count < Self.dailyLimit
    }

    private func recentImpressions(at now: Date) -> [Date]? {
        guard now.timeIntervalSince1970.isFinite else { return nil }
        guard let stored = defaults.object(forKey: key) else { return [] }
        let dates: [Date]
        if let previous = stored as? Date { // Older versions stored a single impression.
            dates = [previous]
        } else if let history = stored as? [Date] {
            dates = history
        } else {
            return nil
        }
        guard dates.count <= Self.dailyLimit,
              dates.allSatisfy({ $0.timeIntervalSince1970.isFinite && $0 <= now }) else { return nil }
        return dates.filter { now.timeIntervalSince($0) < Self.rollingWindow }
    }

    /// Only one Search screen can hold an uncommitted unit at a time.
    func reserve(now: Date = Date()) -> UUID? {
        guard canReserve(now: now) else { return nil }
        let token = UUID()
        activeReservation = token
        return token
    }

    func release(_ token: UUID) {
        if activeReservation == token { activeReservation = nil }
    }

    /// Call exactly once from the chosen provider's real impression callback.
    /// Each impression expires independently, exactly 24 hours after it was shown.
    @discardableResult
    func confirmRenderedImpression(_ token: UUID, now: Date = Date()) -> Bool {
        guard activeReservation == token else { return false }
        activeReservation = nil
        guard !storageFailed, var recent = recentImpressions(at: now), recent.count < Self.dailyLimit else { return false }
        recent.append(now)
        defaults.set(recent, forKey: key)
        guard defaults.synchronize(), defaults.array(forKey: key) as? [Date] == recent else {
            storageFailed = true
            return false
        }
        return true
    }
}
