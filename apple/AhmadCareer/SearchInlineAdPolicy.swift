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
        guard activeReservation == nil, !storageFailed else { return false }
        guard let stored = defaults.object(forKey: key) else { return true }
        guard let last = stored as? Date, last.timeIntervalSince1970.isFinite else { return false }
        return now.timeIntervalSince(last) >= Self.rollingWindow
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
    /// A successful commit keeps the current card usable but bars a new unit
    /// until a full rolling day has elapsed.
    @discardableResult
    func confirmRenderedImpression(_ token: UUID, now: Date = Date()) -> Bool {
        guard activeReservation == token else { return false }
        activeReservation = nil
        guard canReserve(now: now) else { return false }
        defaults.set(now, forKey: key)
        guard defaults.synchronize(), defaults.object(forKey: key) as? Date == now else {
            storageFailed = true
            return false
        }
        return true
    }
}
