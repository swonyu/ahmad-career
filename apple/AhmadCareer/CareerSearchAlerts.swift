#if os(iOS)
import BackgroundTasks
import Combine
import CryptoKit
import Foundation
import UIKit
import UserNotifications

private enum SearchAlertSchedule {
    static let identifier = "com.ahmadalayed.career.search-refresh"
    static let notificationPrefix = CareerNotificationRoute.searchPrefix
    static let interval: TimeInterval = 6 * 60 * 60
    static let failedRetry: TimeInterval = 60 * 60

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let work = Task { @MainActor in
                let success = await CareerSearchAlerts.shared.checkIfDue()
                refresh.setTaskCompleted(success: success)
                CareerSearchAlerts.shared.scheduleBackgroundRefresh()
            }
            refresh.expirationHandler = { work.cancel() }
        }
    }

    static func cancel() { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier) }
}

enum SearchAlertPermission: Equatable { case unknown, allowed, denied }

@MainActor
protocol SearchAlertNotificationDelivering: AnyObject {
    func permission() async -> SearchAlertPermission
    func requestPermission() async -> SearchAlertPermission
    func pendingIDs() async -> [String]
    func deliveredIDs() async -> [String]
    func removePending(_ ids: [String])
    func removeDelivered(_ ids: [String])
    func post(id: String, title: String, body: String) async throws
}

@MainActor
private final class SystemSearchAlertDelivery: SearchAlertNotificationDelivering {
    private let center = UNUserNotificationCenter.current()

    func permission() async -> SearchAlertPermission {
        let settings = await withCheckedContinuation { continuation in
            center.getNotificationSettings { continuation.resume(returning: $0) }
        }
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        case .notDetermined: return .unknown
        @unknown default: return .denied
        }
    }
    func requestPermission() async -> SearchAlertPermission {
        _ = await withCheckedContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
        return await permission()
    }
    func pendingIDs() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { continuation.resume(returning: $0.map(\.identifier)) }
        }
    }
    func deliveredIDs() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getDeliveredNotifications { continuation.resume(returning: $0.map { $0.request.identifier }) }
        }
    }
    func removePending(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }
    func removeDelivered(_ ids: [String]) { center.removeDeliveredNotifications(withIdentifiers: ids) }
    func post(id: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

#if DEBUG
/// A UUID-scoped, offline notification sink for UI acceptance. It never calls iOS notification APIs.
@MainActor
private final class AcceptanceSearchAlertDelivery: SearchAlertNotificationDelivering {
    private struct Event: Codable { let kind: String; let id: String; let title: String; let body: String }
    private let file: URL
    private let failedOnceFile: URL
    private let acceptedThenFailedFile: URL
    init(root: URL) {
        file = root.appendingPathComponent("search-alert-notifications.json")
        failedOnceFile = root.appendingPathComponent("search-alert-failed-once")
        acceptedThenFailedFile = root.appendingPathComponent("search-alert-accepted-then-failed-once")
    }
    func permission() async -> SearchAlertPermission {
        ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_PERMISSION"] == "denied" ? .denied : .allowed
    }
    func requestPermission() async -> SearchAlertPermission { await permission() }
    func pendingIDs() async -> [String] { [] }
    func deliveredIDs() async -> [String] {
        let events = (try? recordedEvents()) ?? []
        var delivered = Set<String>()
        for event in events {
            if event.kind == "post" { delivered.insert(event.id) }
            if event.kind == "removeDelivered" { delivered.remove(event.id) }
        }
        return Array(delivered)
    }
    func removePending(_ ids: [String]) { for id in ids { try? record(Event(kind: "removePending", id: id, title: "", body: "")) } }
    func removeDelivered(_ ids: [String]) { for id in ids { try? record(Event(kind: "removeDelivered", id: id, title: "", body: "")) } }
    func post(id: String, title: String, body: String) async throws {
        if ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_FAIL_ONCE"] == "1",
           !FileManager.default.fileExists(atPath: failedOnceFile.path) {
            try FileManager.default.createDirectory(at: failedOnceFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: failedOnceFile, options: .atomic)
            throw CocoaError(.fileWriteUnknown)
        }
        if ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_ACCEPT_THEN_FAIL_ONCE"] == "1",
           !FileManager.default.fileExists(atPath: acceptedThenFailedFile.path) {
            try record(Event(kind: "post", id: id, title: title, body: body))
            try Data().write(to: acceptedThenFailedFile, options: .atomic)
            throw CocoaError(.fileWriteUnknown)
        }
        try record(Event(kind: "post", id: id, title: title, body: body))
    }
    private func recordedEvents() throws -> [Event] {
        if FileManager.default.fileExists(atPath: file.path) {
            let bytes = try Data(contentsOf: file)
            guard bytes.count < 64 * 1_024 else { throw CocoaError(.coderInvalidValue) }
            return try JSONDecoder().decode([Event].self, from: bytes)
        }
        return []
    }
    private func record(_ event: Event) throws {
        var events = try recordedEvents()
        guard events.count < 64 else { throw CocoaError(.coderInvalidValue) }
        events.append(event)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(events).write(to: file, options: .atomic)
    }
}

/// A partial board that includes a new-looking role. It must not advance the
/// watch baseline or produce a notification in the isolated UI journey.
@MainActor
private final class AcceptanceSearchAlertPartialService: CareerDiscoveryServing {
    private let source = DiscoverySource(id: "lever:global:synthetic-harbor-research",
        name: "Synthetic Harbor Research Studio", provider: "lever", region: "global",
        board: "synthetic-harbor-research", boardUrl: "https://jobs.lever.co/synthetic-harbor-research")
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [source.id], sources: [source],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Offline synthetic partial-board fixture.")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        guard cursor == nil, query.sources == [source.id] else { throw SearchAlertCheckFailure.incomplete }
        let checked = "2026-11-21T18:00:00.000Z"
        let jobs = [102, 103].map { number in
            let posting = "10000000-0000-4000-8000-" + String(format: "%012d", number)
            return DiscoveryJob(id: source.id + ":" + posting, sourceId: source.id, sourceName: source.name,
                provider: "lever", title: number == 102 ? "Service Designer" : "Senior Service Designer",
                company: source.name, url: source.boardUrl + "/" + posting, location: "Remote",
                country: "GB", remote: true, summary: "Synthetic partial-board observation only.",
                publishedAt: nil, updatedAt: nil, checkedAt: checked, stale: false)
        }
        return DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "partial", jobs: jobs,
            sources: [DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider,
                boardUrl: source.boardUrl, status: "fresh", checkedAt: checked, availableCount: 3,
                matchedCount: 2, limited: true, error: nil)], nextCursor: nil, totalMatches: 2,
            limited: true, notice: "Offline synthetic partial-board fixture.")
    }
}

@MainActor
private final class AcceptanceSearchAlertDelayedService: CareerDiscoveryServing {
    private let base: any CareerDiscoveryServing
    init(base: any CareerDiscoveryServing) { self.base = base }
    func catalog() async throws -> DiscoveryCatalog { try await base.catalog() }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        try await Task.sleep(nanoseconds: 500_000_000)
        return try await base.search(query, cursor: cursor)
    }
}
#endif

struct SearchAlertPendingSummary: Codable, Equatable {
    var count: Int
    var checkedAt: Date
    /// Roles this undelivered check found. Empty on a summary written before the
    /// card and the roles were stored together.
    var matchIDs: [String]
    /// Milliseconds encoded in the notification id. Kept as an integer so a
    /// later reload matches the card that was posted from this summary.
    var checkedAtMillis: Int64?

    init(count: Int, checkedAt: Date, matchIDs: [String] = [], checkedAtMillis: Int64? = nil) {
        self.count = count
        self.checkedAt = checkedAt
        self.matchIDs = matchIDs
        self.checkedAtMillis = checkedAtMillis
    }

    private enum CodingKeys: String, CodingKey {
        case count, checkedAt, matchIDs, checkedAtMillis
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = try container.decode(Int.self, forKey: .count)
        checkedAt = try container.decode(Date.self, forKey: .checkedAt)
        matchIDs = try container.decodeIfPresent([String].self, forKey: .matchIDs) ?? []
        checkedAtMillis = try container.decodeIfPresent(Int64.self, forKey: .checkedAtMillis)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(count, forKey: .count)
        try container.encode(checkedAt, forKey: .checkedAt)
        try container.encode(matchIDs, forKey: .matchIDs)
        try container.encodeIfPresent(checkedAtMillis, forKey: .checkedAtMillis)
    }
}

struct SearchAlertWatch: Codable, Equatable {
    var schemaVersion = 1
    var id: UUID
    var scope: PhoneRecordScope
    var query: DiscoveryQuery
    var sources: [String]
    var history: DiscoverySearchHistory
    var lastCheckedAt: Date
    var nextEligibleAt: Date
    var pendingSummary: SearchAlertPendingSummary? = nil
    /// Roles from the latest alert whose card was accepted. They stay after delivery
    /// so that card can show those roles. A newer check keeps its roles on the
    /// pending summary until its own card is accepted.
    var latestMatchIDs: [String] = []
    /// Notification timestamp, in milliseconds, for `latestMatchIDs`. A quiet
    /// check does not move it. Absent on a watch saved before cards were tied to a check.
    var latestMatchCheckedAtMillis: Int64? = nil
    /// True only when the latest complete check found roles. A later quiet check
    /// clears it. View uses the pending roles when a card is still waiting, and
    /// otherwise uses `latestMatchIDs` only while this is true.
    var latestCheckFoundMatches = false

    var valid: Bool {
        guard schemaVersion == 1, scope.valid, query.validationError == nil,
              sources == Array(Set(sources)).sorted(),
              DiscoveryHistoryPolicy.sourceIDs(for: query, defaults: []) == sources,
              let key = DiscoveryHistoryPolicy.key(for: query, sourceIDs: sources),
              DiscoveryHistoryPolicy.valid(history), history.searches.count == 1,
              let search = history.searches.first, search.key == key,
              Set(search.boards.map(\.sourceId)) == Set(sources), search.boards.allSatisfy(\.ready),
              lastCheckedAt.timeIntervalSince1970.isFinite, nextEligibleAt.timeIntervalSince1970.isFinite,
              lastCheckedAt.timeIntervalSince1970 >= 0, nextEligibleAt >= lastCheckedAt else { return false }
        let seen = Set(search.boards.flatMap(\.seenIds))
        guard latestMatchIDs.count <= DiscoveryPolicy.maximumStoredJobs,
              latestMatchIDs == latestMatchIDs.sorted(),
              Set(latestMatchIDs).count == latestMatchIDs.count,
              Set(latestMatchIDs).isSubset(of: seen) else { return false }
        if let pendingSummary {
            guard pendingSummary.count > 0, pendingSummary.count <= DiscoveryPolicy.maximumStoredJobs,
                  pendingSummary.checkedAt == lastCheckedAt else { return false }
            if !pendingSummary.matchIDs.isEmpty {
                guard let millis = pendingSummary.checkedAtMillis, millis >= 0,
                      pendingSummary.matchIDs.count == pendingSummary.count,
                      pendingSummary.matchIDs == pendingSummary.matchIDs.sorted(),
                      Set(pendingSummary.matchIDs).count == pendingSummary.matchIDs.count,
                      Set(pendingSummary.matchIDs).isSubset(of: seen) else { return false }
            }
        }
        if let millis = latestMatchCheckedAtMillis {
            guard millis >= 0, Double(millis) / 1_000 <= lastCheckedAt.timeIntervalSince1970 + 1 else { return false }
        }
        return true
    }
}

extension SearchAlertWatch {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, scope, query, sources, history, lastCheckedAt, nextEligibleAt, pendingSummary, latestMatchIDs, latestMatchCheckedAtMillis, latestCheckFoundMatches
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        id = try container.decode(UUID.self, forKey: .id)
        scope = try container.decode(PhoneRecordScope.self, forKey: .scope)
        query = try container.decode(DiscoveryQuery.self, forKey: .query)
        sources = try container.decode([String].self, forKey: .sources)
        history = try container.decode(DiscoverySearchHistory.self, forKey: .history)
        lastCheckedAt = try container.decode(Date.self, forKey: .lastCheckedAt)
        nextEligibleAt = try container.decode(Date.self, forKey: .nextEligibleAt)
        pendingSummary = try container.decodeIfPresent(SearchAlertPendingSummary.self, forKey: .pendingSummary)
        latestMatchIDs = try container.decodeIfPresent([String].self, forKey: .latestMatchIDs) ?? []
        latestMatchCheckedAtMillis = try container.decodeIfPresent(Int64.self, forKey: .latestMatchCheckedAtMillis)
        latestCheckFoundMatches = try container.decodeIfPresent(Bool.self, forKey: .latestCheckFoundMatches) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(scope, forKey: .scope)
        try container.encode(query, forKey: .query)
        try container.encode(sources, forKey: .sources)
        try container.encode(history, forKey: .history)
        try container.encode(lastCheckedAt, forKey: .lastCheckedAt)
        try container.encode(nextEligibleAt, forKey: .nextEligibleAt)
        try container.encodeIfPresent(pendingSummary, forKey: .pendingSummary)
        try container.encode(latestMatchIDs, forKey: .latestMatchIDs)
        try container.encodeIfPresent(latestMatchCheckedAtMillis, forKey: .latestMatchCheckedAtMillis)
        try container.encode(latestCheckFoundMatches, forKey: .latestCheckFoundMatches)
    }
}

private struct SearchAlertSnapshot {
    let page: DiscoveryPage
    let jobs: [DiscoveryJob]
    let sources: [String]
}

private enum SearchAlertCheckFailure: Error { case incomplete }

@MainActor
final class CareerSearchAlerts: ObservableObject {
    static let shared = CareerSearchAlerts()

    @Published private(set) var watch: SearchAlertWatch?
    @Published private(set) var permission: SearchAlertPermission = .unknown
    @Published private(set) var busy = false
    @Published private(set) var statusKey: String?
    @Published private(set) var newCount: Int?
    @Published private(set) var storageProblem = false

    private static let productionFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CareerFinder/search-watch-v1.json")
    private var file = CareerSearchAlerts.productionFile
    private var scopePreferenceKey = "career.search.activeScope"
    private var service: any CareerDiscoveryServing = CareerDiscoveryClient()
    private var delivery: any SearchAlertNotificationDelivering = SystemSearchAlertDelivery()
    private var now: () -> Date = Date.init
    private var generation = 0
    // Notification settings callbacks can arrive in a different order than the reads began.
    private var permissionRead = 0
    private var acceptedPermissionRead = 0
    private var writeRecoveryPending = false

    private init() { reload() }

    #if DEBUG
    func useTestDelivery(_ delivery: any SearchAlertNotificationDelivering) { self.delivery = delivery }
    #endif

    static func registerBackgroundRefresh() { SearchAlertSchedule.register() }

    /// A second search store must not replace a watch file that a test or an
    /// earlier store already selected. The production file can still move to
    /// the store that owns the phone's search.
    func canAdoptWatchFile(_ candidate: URL) -> Bool {
        file == candidate || file == Self.productionFile
    }

    func configure(file: URL, service: any CareerDiscoveryServing, acceptanceRoot: URL? = nil) {
        self.service = service
        #if DEBUG
        if acceptanceRoot != nil && ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_PARTIAL"] == "1" {
            self.service = AcceptanceSearchAlertPartialService()
        } else if acceptanceRoot != nil && ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_PARALLEL_CHECKS"] == "1" {
            self.service = AcceptanceSearchAlertDelayedService(base: service)
        }
        #endif
        guard self.file != file else { return }
        generation += 1
        invalidatePermissionReads()
        self.file = file
        if let acceptanceRoot {
            scopePreferenceKey = "career.search.activeScope." + acceptanceRoot.lastPathComponent
            #if DEBUG
            delivery = AcceptanceSearchAlertDelivery(root: acceptanceRoot)
            if let raw = ProcessInfo.processInfo.environment["CAREER_UI_SEARCH_ALERT_NOW"],
               let value = TimeInterval(raw), value.isFinite, value >= 0 {
                now = { Date(timeIntervalSince1970: value) }
            }
            #endif
        } else {
            scopePreferenceKey = "career.search.activeScope"
            delivery = SystemSearchAlertDelivery()
            now = Date.init
        }
        reload()
    }

    private func scopeTag(_ scope: PhoneRecordScope) -> String {
        SHA256.hash(data: Data((scope.origin + "\u{0}" + scope.workspaceID).utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    private func activeScopeMatches(_ state: SearchAlertWatch) -> Bool {
        UserDefaults.standard.string(forKey: scopePreferenceKey) == scopeTag(state.scope)
    }
    private func reload() {
        watch = nil; storageProblem = false; writeRecoveryPending = false; statusKey = nil; newCount = nil
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let bytes = try Data(contentsOf: file)
            guard bytes.count <= 2 * 1_024 * 1_024 else { throw CocoaError(.coderInvalidValue) }
            let saved = try JSONDecoder().decode(SearchAlertWatch.self, from: bytes)
            guard saved.valid else { throw CocoaError(.coderInvalidValue) }
            if activeScopeMatches(saved) { watch = saved }
        } catch {
            storageProblem = true
            statusKey = "The saved search alert watch could not be read. It was preserved."
        }
    }

    func attach(to scope: PhoneRecordScope) {
        guard scope.valid else { return }
        UserDefaults.standard.set(scopeTag(scope), forKey: scopePreferenceKey)
        if watch == nil, !storageProblem, FileManager.default.fileExists(atPath: file.path) {
            // A cold launch can reach this workspace before its scope preference
            // was available, so reload suppressed a watch that belongs here.
            reload()
        }
        if let watch {
            if watch.scope != scope {
                discardWatch(reason: "The earlier search alert watch was cleared after changing workspaces.")
            }
        } else if !storageProblem && FileManager.default.fileExists(atPath: file.path) {
            // The file belongs to another workspace. Remove its private query.
            discardWatch(reason: "The earlier search alert watch was cleared after changing workspaces.")
        }
    }

    func clearForSearchReset() {
        guard watch != nil || FileManager.default.fileExists(atPath: file.path) else { return }
        discardWatch(reason: "Search alerts are off.")
    }

    private func discardWatch(reason: String) {
        generation += 1
        let ticket = generation
        invalidatePermissionReads()
        self.watch = nil
        writeRecoveryPending = false
        statusKey = reason
        newCount = nil
        do { try FileManager.default.removeItem(at: file) }
        catch { storageProblem = true }
        SearchAlertSchedule.cancel()
        Task { await clearOwnNotifications(ifCurrentGeneration: ticket) }
    }

    private func invalidatePermissionReads() {
        permissionRead += 1
        acceptedPermissionRead = permissionRead
    }

    @discardableResult
    private func readPermission(requestIfUnknown: Bool = false) async -> Bool {
        permissionRead += 1
        let sample = permissionRead, ticket = generation
        var status = await delivery.permission()
        guard !Task.isCancelled else { return false }
        if requestIfUnknown && ticket == generation && status == .unknown
            && (sample >= acceptedPermissionRead || permission == .unknown) {
            status = await delivery.requestPermission()
            guard !Task.isCancelled, ticket == generation else { return false }
            // A foreground read can finish while the permission dialog is still open.
            if sample < acceptedPermissionRead && permission == .unknown { return await readPermission() }
        }
        guard sample >= acceptedPermissionRead else { return false }
        acceptedPermissionRead = sample
        permission = status
        return true
    }

    func refreshPermission() async {
        guard await readPermission() else { return }
        switch permission {
        case .denied: _ = await pauseForDeniedPermission()
        case .allowed: scheduleBackgroundRefresh()
        case .unknown: break
        }
    }

    func startWatching(_ discovery: CareerDiscoveryStore) async {
        guard !busy, let captured = discovery.watchableQuery else {
            statusKey = "Complete a successful search before turning on job alerts."
            return
        }
        busy = true; statusKey = nil; newCount = nil
        defer { busy = false }
        let scope = discovery.currentScope
        let ticket = generation
        await readPermission(requestIfUnknown: true)
        guard !Task.isCancelled, ticket == generation, discovery.currentScope == scope,
              discovery.watchableQuery == captured else { return }
        guard permission == .allowed else {
            statusKey = "Notifications are off. Enable them in iPhone Settings to watch a search."
            return
        }
        do {
            let snapshot = try await fetchComplete(query: captured, expectedSources: discovery.lastSearchSources)
            guard !Task.isCancelled, ticket == generation, discovery.currentScope == scope,
                  discovery.watchableQuery == captured else { return }
            var fixed = captured
            fixed.sources = snapshot.sources
            let stamp = now()
            let baseline = DiscoveryHistoryPolicy.evaluate(history: DiscoverySearchHistory(), query: fixed,
                page: snapshot.page, jobs: snapshot.jobs, now: Int64(stamp.timeIntervalSince1970 * 1_000))
            guard let result = baseline.result, baseline.sources == snapshot.sources,
                  result.newIds.isEmpty, result.comparedSourceIds.isEmpty,
                  Set(result.baselinedSourceIds) == Set(snapshot.sources), result.pendingSourceIds.isEmpty,
                  !result.coverageLimited, !result.baselineReset else { throw SearchAlertCheckFailure.incomplete }
            let replacement = SearchAlertWatch(id: UUID(), scope: scope, query: fixed, sources: snapshot.sources,
                history: baseline.history, lastCheckedAt: stamp, nextEligibleAt: stamp.addingTimeInterval(SearchAlertSchedule.interval))
            guard replacement.valid else { throw SearchAlertCheckFailure.incomplete }
            try save(replacement)
            generation += 1; watch = replacement; storageProblem = false
            statusKey = "Watching this search. Earlier matches will not trigger an alert."
            await clearOwnNotifications(ifCurrentGeneration: generation)
            scheduleBackgroundRefresh()
        } catch {
            statusKey = error is SearchAlertCheckFailure
                ? "Every selected board needs a complete check before alerts can start. Try the search again later."
                : "The search alert watch could not start. Check your connection and try again."
        }
    }

    func stopWatching() async {
        generation += 1
        invalidatePermissionReads()
        writeRecoveryPending = false
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        } catch {
            storageProblem = true
            statusKey = "The search alert watch could not be cleared from this phone. Try again."
            return
        }
        watch = nil; storageProblem = false; newCount = nil
        statusKey = "Search alerts are off."
        SearchAlertSchedule.cancel()
        await clearOwnNotifications(ifCurrentGeneration: generation)
    }

    var activeNotificationWatchID: UUID? {
        guard let watch, activeScopeMatches(watch) else { return nil }
        return watch.id
    }

    /// A cold tap can arrive before this workspace reloads its file. A discarded
    /// or unreadable file will not produce that watch later.
    var canStillRestoreWatch: Bool {
        watch == nil && !storageProblem && FileManager.default.fileExists(atPath: file.path)
    }

    /// The notification route and the visible Search action both use the
    /// ordinary public search path, with the exact board IDs frozen in the watch.
    func openWatchedSearch(in discovery: CareerDiscoveryStore, notificationID: String? = nil) async {
        guard let saved = watch, activeScopeMatches(saved),
              notificationID.map({ CareerNotificationRoute.matchesWatchedSearch($0, watchID: saved.id) }) ?? true else { return }
        let ticket = generation
        // A cold-start notification may arrive before the root view attaches
        // its restored application workspace to Discovery.
        for _ in 0..<20 {
            if discovery.currentScope == saved.scope { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard ticket == generation, watch?.id == saved.id else { return }
        }
        guard ticket == generation, watch?.id == saved.id,
              discovery.currentScope == saved.scope, activeScopeMatches(saved) else { return }
        // A provider pause already blocks Search. Opening the alert must not
        // replace the draft query with a search that cannot run.
        if let deadline = discovery.retryAfter, deadline > Date() { return }
        // A card opens only the roles recorded for its own timestamp. View follows
        // the undelivered check, or the latest delivered check while that check
        // still found roles. A cold launch keeps those saved fields.
        let matches = rolesForOpen(notificationID: notificationID, saved: saved)
        let draft = discovery.query
        discovery.query = saved.query
        await discovery.search()
        guard ticket == generation, watch?.id == saved.id, activeScopeMatches(saved),
              discovery.currentScope == saved.scope else { return }
        // A failed check keeps the previous rows. Put the draft back instead of
        // leaving the watched words on results that were not replaced.
        guard discovery.error == nil, discovery.lastQuery == saved.query else {
            if discovery.query == saved.query { discovery.query = draft }
            return
        }
        // A remembered role can sit past the first page. Keep the pages that
        // belong to this search until those roles are loaded or the pages end.
        var pages = 0
        while !matches.isEmpty, discovery.canLoadMore, pages < 40,
              !Set(matches).isSubset(of: Set(discovery.jobs.map(\.id))) {
            pages += 1
            await discovery.search(more: true)
            guard discovery.error == nil, discovery.lastQuery == saved.query,
                  ticket == generation, watch?.id == saved.id, activeScopeMatches(saved) else { break }
        }
        guard ticket == generation, watch?.id == saved.id, activeScopeMatches(saved),
              discovery.currentScope == saved.scope, discovery.query == saved.query,
              discovery.lastQuery == saved.query else { return }
        // A failed later page can still show the roles already loaded. Cancelling
        // is the user stopping that open, so the loaded rows stay unfiltered.
        if discovery.error == "Search stopped. Previous results and saved opportunities are kept." { return }
        discovery.focusAlertMatches(matches, query: saved.query)
    }

    @discardableResult
    func checkIfDue() async -> Bool {
        guard !busy else { return true }
        // The watch file can already be gone while its delivered alert remains,
        // because removal is asynchronous and does not survive suspension.
        guard var saved = watch, activeScopeMatches(saved) else {
            if !storageProblem { await clearOwnNotifications(ifCurrentGeneration: generation) }
            return true
        }
        busy = true
        let ticket = generation
        defer { busy = false }
        await readPermission()
        guard !Task.isCancelled, ticket == generation, watch?.id == saved.id, activeScopeMatches(saved) else { return false }
        guard permission == .allowed else {
            if permission == .denied { return await pauseForDeniedPermission() }
            SearchAlertSchedule.cancel()
            return true
        }
        let stamp = now()
        guard stamp >= saved.nextEligibleAt else { scheduleBackgroundRefresh(); return true }
        if let pending = saved.pendingSummary {
            do {
                guard try await postPendingSummary(saved, ticket: ticket), let current = watch,
                      current.id == saved.id else { return false }
                saved = current
                newCount = pending.count
                statusKey = nil
            } catch {
                guard ticket == generation, watch?.id == saved.id, activeScopeMatches(saved) else { return false }
                delayPendingDelivery(saved, at: stamp)
                return false
            }
            guard stamp >= saved.nextEligibleAt else { scheduleBackgroundRefresh(); return true }
        }
        statusKey = "Checking watched search for new matches…"; newCount = nil
        do {
            let snapshot = try await fetchComplete(query: saved.query, expectedSources: saved.sources)
            guard !Task.isCancelled, ticket == generation, watch?.id == saved.id,
                  activeScopeMatches(saved) else { return false }
            let comparison = DiscoveryHistoryPolicy.evaluate(history: saved.history, query: saved.query,
                page: snapshot.page, jobs: snapshot.jobs, now: Int64(stamp.timeIntervalSince1970 * 1_000))
            guard let result = comparison.result, comparison.sources == saved.sources,
                  !result.coverageLimited, !result.baselineReset, result.pendingSourceIds.isEmpty,
                  Set(result.comparedSourceIds) == Set(saved.sources) else { throw SearchAlertCheckFailure.incomplete }
            var updated = saved
            updated.history = comparison.history
            updated.lastCheckedAt = stamp
            updated.nextEligibleAt = stamp.addingTimeInterval(SearchAlertSchedule.interval)
            if !result.newIds.isEmpty {
                // Leave the delivered card's roles in place until this card is accepted.
                updated.pendingSummary = SearchAlertPendingSummary(count: result.newIds.count, checkedAt: stamp,
                    matchIDs: result.newIds, checkedAtMillis: Int64(stamp.timeIntervalSince1970 * 1_000))
                updated.latestCheckFoundMatches = true
            } else {
                updated.latestCheckFoundMatches = false
            }
            guard updated.valid else { throw SearchAlertCheckFailure.incomplete }
            // Commit seen IDs and the retryable summary together before scheduling.
            try save(updated)
            watch = updated; storageProblem = false
            newCount = result.newIds.count
            statusKey = result.newIds.isEmpty ? "No new matches in the latest complete check." : nil
            if updated.pendingSummary != nil {
                do {
                    guard try await postPendingSummary(updated, ticket: ticket) else { return false }
                } catch {
                    guard ticket == generation, watch?.id == updated.id, activeScopeMatches(updated) else { return false }
                    delayPendingDelivery(updated, at: stamp)
                    return false
                }
            }
            scheduleBackgroundRefresh()
            return true
        } catch {
            guard ticket == generation, watch?.id == saved.id else { return false }
            if Task.isCancelled { return false }
            var delayed = saved
            let retry = (error as? DiscoveryFailure)?.retryAfter ?? stamp.addingTimeInterval(SearchAlertSchedule.failedRetry)
            delayed.nextEligibleAt = max(stamp.addingTimeInterval(SearchAlertSchedule.failedRetry), retry)
            do { try save(delayed); watch = delayed }
            catch { storageProblem = true }
            statusKey = "The watched boards could not be checked completely. No alert was sent."
            scheduleBackgroundRefresh()
            return false
        }
    }

    private func delayPendingDelivery(_ saved: SearchAlertWatch, at stamp: Date) {
        var retry = saved
        retry.nextEligibleAt = stamp.addingTimeInterval(SearchAlertSchedule.failedRetry)
        do { try save(retry); watch = retry }
        catch { storageProblem = true }
        statusKey = "New matches were found, but iPhone could not schedule the alert."
        scheduleBackgroundRefresh()
    }

    func scheduleBackgroundRefresh() {
        SearchAlertSchedule.cancel()
        guard let watch, permission == .allowed, activeScopeMatches(watch) else { return }
        let request = BGAppRefreshTaskRequest(identifier: SearchAlertSchedule.identifier)
        request.earliestBeginDate = max(watch.nextEligibleAt, now().addingTimeInterval(15 * 60))
        try? BGTaskScheduler.shared.submit(request)
    }

    private func save(_ value: SearchAlertWatch) throws {
        guard value.valid else { throw CocoaError(.coderInvalidValue) }
        if storageProblem, !recoverableStoredWatch(for: value) { throw CocoaError(.coderInvalidValue) }
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= 2 * 1_024 * 1_024 else { throw CocoaError(.coderInvalidValue) }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            if watch != nil { writeRecoveryPending = true }
            throw error
        }
        storageProblem = false
        writeRecoveryPending = false
    }

    /// Retry only a failed write of this in-memory watch. A newer disk snapshot,
    /// another workspace, or a failed removal must never be overwritten.
    private func recoverableStoredWatch(for value: SearchAlertWatch) -> Bool {
        guard writeRecoveryPending, let current = watch, current.valid,
              current.id == value.id, current.scope == value.scope,
              activeScopeMatches(current),
              let bytes = try? Data(contentsOf: file), bytes.count <= 2 * 1_024 * 1_024,
              let saved = try? JSONDecoder().decode(SearchAlertWatch.self, from: bytes),
              saved.valid, saved == current else { return false }
        return true
    }

    private func fetchComplete(query: DiscoveryQuery, expectedSources: [String]?) async throws -> SearchAlertSnapshot {
        let outgoing = DiscoveryPolicy.serviceQuery(query)
        var cursor: String?
        var usedCursors = Set<String>()
        var firstSources: [DiscoverySourceStatus]?
        var total: Int?
        var jobs: [DiscoveryJob] = []
        var seen = Set<String>()
        var finalPage: DiscoveryPage?
        for _ in 0..<40 {
            try Task.checkCancellation()
            let page = try await service.search(outgoing, cursor: cursor)
            try DiscoveryPolicy.validate(page)
            guard page.status == "complete", !page.limited, page.totalMatches <= DiscoveryPolicy.maximumStoredJobs,
                  page.sources.allSatisfy({ ["fresh", "cached"].contains($0.status) && !$0.limited && $0.error == nil
                      && $0.checkedAt.flatMap(ApplicationReviewPolicy.date) != nil }),
                  page.jobs.allSatisfy({ !$0.stale }),
                  firstSources == nil || firstSources == page.sources,
                  total == nil || total == page.totalMatches else { throw SearchAlertCheckFailure.incomplete }
            firstSources = page.sources; total = page.totalMatches
            for job in page.jobs {
                guard seen.insert(job.id).inserted else { throw SearchAlertCheckFailure.incomplete }
                jobs.append(job)
            }
            guard jobs.count <= page.totalMatches else { throw SearchAlertCheckFailure.incomplete }
            finalPage = page
            guard let next = page.nextCursor else { break }
            guard usedCursors.insert(next).inserted else { throw SearchAlertCheckFailure.incomplete }
            cursor = next
        }
        guard let page = finalPage, page.nextCursor == nil, jobs.count == page.totalMatches,
              let sources = DiscoveryHistoryPolicy.sourceIDs(for: query, defaults: page.sources.map(\.id)),
              sources == page.sources.map(\.id).sorted(),
              expectedSources == nil || expectedSources == sources,
              page.sources.allSatisfy({ source in jobs.filter { $0.sourceId == source.id }.count == source.matchedCount })
        else { throw SearchAlertCheckFailure.incomplete }
        return SearchAlertSnapshot(page: page, jobs: jobs, sources: sources)
    }

    private func postPendingSummary(_ saved: SearchAlertWatch, ticket: Int) async throws -> Bool {
        guard let summary = saved.pendingSummary else { return true }
        let millis = summary.checkedAtMillis ?? Int64(summary.checkedAt.timeIntervalSince1970 * 1_000)
        let identifier = SearchAlertSchedule.notificationPrefix + saved.id.uuidString + "."
            + String(format: "%013lld", millis)
        let pending = await delivery.pendingIDs()
            .filter { $0.hasPrefix(SearchAlertSchedule.notificationPrefix) }.sorted()
        guard ticket == generation, watch?.id == saved.id, activeScopeMatches(saved) else { return false }
        let delivered = await delivery.deliveredIDs()
        guard ticket == generation, watch?.id == saved.id, activeScopeMatches(saved) else { return false }
        if !pending.contains(identifier) && !delivered.contains(identifier) {
            // Older cards are removed only after this post is accepted. A thrown post
            // must leave the queued search alerts and follow-ups where they are.
            let locale = (NativeLanguage(rawValue: UserDefaults.standard.string(forKey: NativeLanguage.storageKey) ?? "system") ?? .system).locale
            let copy = NativeCopy(locale: locale)
            let body = summary.count == 1 ? copy("One new role matches your watched search. Open Search to review.")
                : copy.format("{0} new roles match your watched search. Open Search to review.", [String(summary.count)])
            try await delivery.post(id: identifier, title: copy("New matching jobs"), body: body)
            if ticket != generation || watch?.id != saved.id || !activeScopeMatches(saved) {
                delivery.removePending([identifier])
                delivery.removeDelivered([identifier])
                return false
            }
        }
        // One current summary. Older search cards would open this watch with different roles.
        // The delivered snapshot includes follow-ups; only career.search ids may be removed.
        let stalePending = CareerNotificationRoute.staleSearchAlerts(among: pending, keeping: identifier)
        let staleDelivered = CareerNotificationRoute.staleSearchAlerts(among: delivered, keeping: identifier)
        if !stalePending.isEmpty { delivery.removePending(stalePending) }
        if !staleDelivered.isEmpty { delivery.removeDelivered(staleDelivered) }
        try clearPendingSummary(saved)
        return true
    }

    private func clearPendingSummary(_ saved: SearchAlertWatch) throws {
        var cleared = saved
        if let pending = saved.pendingSummary, !pending.matchIDs.isEmpty {
            cleared.latestMatchIDs = pending.matchIDs
            cleared.latestMatchCheckedAtMillis = pending.checkedAtMillis
        }
        cleared.pendingSummary = nil
        cleared.nextEligibleAt = max(cleared.nextEligibleAt, cleared.lastCheckedAt.addingTimeInterval(SearchAlertSchedule.interval))
        try save(cleared)
        watch = cleared
    }

    /// The notification id selects the roles recorded for that card. View selects
    /// the check that has not been delivered yet, then the latest delivered check.
    private func rolesForOpen(notificationID: String?, saved: SearchAlertWatch) -> [String] {
        if let notificationID {
            guard let stamp = CareerNotificationRoute.watchedSearchMillis(notificationID, watchID: saved.id) else { return [] }
            if let pending = saved.pendingSummary, pending.checkedAtMillis == stamp, !pending.matchIDs.isEmpty {
                return pending.matchIDs
            }
            if let recorded = saved.latestMatchCheckedAtMillis, recorded == stamp {
                return saved.latestMatchIDs
            }
            if saved.latestMatchCheckedAtMillis == nil && saved.pendingSummary?.checkedAtMillis == nil {
                return saved.latestMatchIDs
            }
            return []
        }
        if let pending = saved.pendingSummary, !pending.matchIDs.isEmpty { return pending.matchIDs }
        return saved.latestCheckFoundMatches ? saved.latestMatchIDs : []
    }

    private func pauseForDeniedPermission() async -> Bool {
        generation += 1
        SearchAlertSchedule.cancel()
        if let watch, watch.pendingSummary != nil {
            // Retire the retry before removing iOS's evidence that it may have already been delivered.
            do { try clearPendingSummary(watch) }
            catch { return false }
        }
        newCount = nil
        await clearOwnNotifications(ifCurrentGeneration: generation, whileDenied: true)
        return permission == .denied
    }

    private func belongsToCurrentWatch(_ identifier: String) -> Bool {
        guard let watch, activeScopeMatches(watch) else { return false }
        return identifier.hasPrefix(SearchAlertSchedule.notificationPrefix + watch.id.uuidString)
    }

    private func clearOwnNotifications(ifCurrentGeneration ticket: Int, whileDenied: Bool = false) async {
        let sink = delivery
        let pending = await sink.pendingIDs().filter { $0.hasPrefix(SearchAlertSchedule.notificationPrefix) }
        let delivered = await sink.deliveredIDs().filter { $0.hasPrefix(SearchAlertSchedule.notificationPrefix) }
        guard !whileDenied || permission == .denied else { return }
        let stalePending: [String]
        let staleDelivered: [String]
        if ticket == generation {
            stalePending = pending
            staleDelivered = delivered
        } else if whileDenied {
            return
        } else {
            // A newer watch may have started while this cleanup was reading iOS.
            // Drop only the alerts that are not that watch's; leave follow-ups untouched.
            stalePending = pending.filter { !belongsToCurrentWatch($0) }
            staleDelivered = delivered.filter { !belongsToCurrentWatch($0) }
        }
        if !stalePending.isEmpty { sink.removePending(stalePending) }
        if !staleDelivered.isEmpty { sink.removeDelivered(staleDelivered) }
    }
}
#endif
