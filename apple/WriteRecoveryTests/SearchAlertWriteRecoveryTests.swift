import UIKit
import UserNotifications
import XCTest
@testable import AhmadCareer

/// Drives CareerSearchAlerts through configure, attach, startWatching, and checkIfDue.
/// The acceptance sink records posts in the fixture folder. No system notification is sent.
@MainActor
final class SearchAlertWriteRecoveryTests: XCTestCase {
    private struct Fixture {
        let root: URL
        let discovery: CareerDiscoveryStore
        let alerts: CareerSearchAlerts
        var alertsFile: URL { root.appendingPathComponent("alerts/search-watch-v1.json") }
    }

    override func tearDown() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        CareerSearchAlerts.shared.configure(file: root.appendingPathComponent("reset.json"),
            service: AcceptanceDiscoveryHistory(root: root, sequence: .unavailable),
            acceptanceRoot: root)
    }

    func testNotificationOpensOnlyItsOwnWatchBeforeAndAfterRestore() async throws {
        let fixture = try await startedWatch()
        let original = try XCTUnwrap(fixture.alerts.watch)
        let originalNotification = "career.search." + original.id.uuidString + ".1733184000000"
        let unrelatedNotification = "career.search." + UUID().uuidString + ".1733184000000"
        let receiptFile = fixture.root.appendingPathComponent("search-history-fixture.json")
        let beforeWarm = try Data(contentsOf: receiptFile)

        XCTAssertEqual(fixture.alerts.activeNotificationWatchID, original.id)
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: unrelatedNotification)
        XCTAssertEqual(try Data(contentsOf: receiptFile), beforeWarm,
            "A warm app must not search from another watch's notification")
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: originalNotification)
        XCTAssertNotEqual(try Data(contentsOf: receiptFile), beforeWarm,
            "A warm app opens the notification's current watched search")

        var replacement = original
        replacement.id = UUID()
        try JSONEncoder().encode(replacement).write(to: fixture.alertsFile, options: .atomic)
        let restoredDiscovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("discovery.json"),
            service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc))
        fixture.alerts.configure(file: fixture.alertsFile,
            service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc), acceptanceRoot: fixture.root)
        restoredDiscovery.attach(to: replacement.scope)
        XCTAssertEqual(fixture.alerts.activeNotificationWatchID, replacement.id)
        let beforeCold = try Data(contentsOf: receiptFile)

        await fixture.alerts.openWatchedSearch(in: restoredDiscovery, notificationID: originalNotification)
        XCTAssertEqual(try Data(contentsOf: receiptFile), beforeCold,
            "A cold restored app must not open a replacement watch from an old card")
        let replacementNotification = "career.search." + replacement.id.uuidString + ".1733184000001"
        await fixture.alerts.openWatchedSearch(in: restoredDiscovery, notificationID: replacementNotification)
        XCTAssertNotEqual(try Data(contentsOf: receiptFile), beforeCold,
            "A cold restored app opens the card for its current watch")
    }

    func testTemporaryWriteFailureRecoversWhenStorageBecomesWritable() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        let before = try Data(contentsOf: due.file)
        try lock(due.directory)
        defer { unlock(due.directory) }

        let failed = await fixture.alerts.checkIfDue()
        let wedged = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: due.file))
        let postsAfterFailure = sinkPosts(fixture.root)
        print("BEFORE_RECOVERY id=\(wedged.id.uuidString) pending=\(wedged.pendingSummary?.count ?? 0) posts=\(postsAfterFailure) stored=\(fixture.alerts.storageProblem) check=\(failed) bytesSame=\(try Data(contentsOf: due.file) == before)")
        XCTAssertFalse(failed)
        XCTAssertTrue(fixture.alerts.storageProblem)
        XCTAssertEqual(try Data(contentsOf: due.file), before, "A failed write must leave the readable watch untouched")
        XCTAssertEqual(wedged.pendingSummary?.count, 1)
        XCTAssertEqual(postsAfterFailure, 1)
        XCTAssertEqual(fixture.alerts.statusKey, "New matches were found, but iPhone could not schedule the alert.")

        unlock(due.directory)
        async let firstRetry = fixture.alerts.checkIfDue()
        async let overlappingRetry = fixture.alerts.checkIfDue()
        let recovered = await firstRetry
        let overlap = await overlappingRetry
        let after = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: due.file))
        let postsAfterRecovery = sinkPosts(fixture.root)
        print("AFTER_RECOVERY old=\(due.originalID.uuidString) recovered=\(after.id.uuidString) pending=\(after.pendingSummary?.count ?? 0) posts=\(postsAfterRecovery) stored=\(fixture.alerts.storageProblem) check=\(recovered)")
        XCTAssertEqual(after.id, due.originalID)
        XCTAssertEqual(after.scope, PhoneRecordScope())
        XCTAssertFalse(fixture.alerts.storageProblem, "A later check must clear the latch once the folder accepts writes")
        XCTAssertNil(after.pendingSummary)
        XCTAssertEqual(postsAfterRecovery, 1, "The accepted alert must not be posted a second time")
        XCTAssertGreaterThan(after.nextEligibleAt, after.lastCheckedAt)
        XCTAssertTrue(recovered)
        XCTAssertTrue(overlap)
    }

    func testUnreadableAndMismatchedPendingSnapshotsStayPreserved() async throws {
        let fixture = try await startedWatch()
        let garbage = fixture.root.appendingPathComponent("alerts-unreadable/search-watch-v1.json")
        try FileManager.default.createDirectory(at: garbage.deletingLastPathComponent(), withIntermediateDirectories: true)
        let garbageBytes = Data("not a watch".utf8)
        try garbageBytes.write(to: garbage)
        fixture.alerts.configure(file: garbage, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        XCTAssertTrue(fixture.alerts.storageProblem)
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertFalse(fixture.alerts.canStillRestoreWatch)
        XCTAssertEqual(fixture.alerts.statusKey, "The saved search alert watch could not be read. It was preserved.")

        _ = await fixture.alerts.checkIfDue()
        await fixture.alerts.startWatching(fixture.discovery)
        XCTAssertEqual(try Data(contentsOf: garbage), garbageBytes)
        XCTAssertTrue(fixture.alerts.storageProblem)
        await fixture.alerts.stopWatching()
        XCTAssertFalse(FileManager.default.fileExists(atPath: garbage.path), "Clear unreadable watch must still remove the preserved file")
        XCTAssertFalse(fixture.alerts.storageProblem)
        XCTAssertEqual(fixture.alerts.statusKey, "Search alerts are off.")

        let second = try await startedWatch()
        let mismatched = try makeDue(second)
        var broken = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: mismatched.file))
        broken.pendingSummary = SearchAlertPendingSummary(count: 1, checkedAt: broken.lastCheckedAt.addingTimeInterval(5))
        let brokenFile = mismatched.directory.appendingPathComponent("pending-mismatch.json")
        let brokenBytes = try JSONEncoder().encode(broken)
        try brokenBytes.write(to: brokenFile)
        second.alerts.configure(file: brokenFile, service: AcceptanceDiscoveryHistory(root: second.root, sequence: .unavailable), acceptanceRoot: second.root)
        XCTAssertTrue(second.alerts.storageProblem)
        XCTAssertNil(second.alerts.watch)
        XCTAssertEqual(second.alerts.statusKey, "The saved search alert watch could not be read. It was preserved.")
        _ = await second.alerts.checkIfDue()
        await second.alerts.startWatching(second.discovery)
        XCTAssertEqual(try Data(contentsOf: brokenFile), brokenBytes)
        XCTAssertTrue(second.alerts.storageProblem)
        await second.alerts.stopWatching()
        XCTAssertFalse(FileManager.default.fileExists(atPath: brokenFile.path))
        XCTAssertFalse(second.alerts.storageProblem)
        XCTAssertEqual(second.alerts.statusKey, "Search alerts are off.")
    }

    func testMismatchedWorkspaceSnapshotStaysPreservedDuringRecovery() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        try lock(due.directory)
        _ = await fixture.alerts.checkIfDue()
        unlock(due.directory)
        XCTAssertTrue(fixture.alerts.storageProblem, "The readable watch is latched before the snapshot is swapped")

        var other = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: due.file))
        other.scope = PhoneRecordScope(origin: "https://career-ui.example", workspaceID: "other-workspace")
        XCTAssertTrue(other.valid)
        XCTAssertNotEqual(other.scope, PhoneRecordScope())
        let preserved = try JSONEncoder().encode(other)
        try preserved.write(to: due.file)

        _ = await fixture.alerts.checkIfDue()
        XCTAssertEqual(try Data(contentsOf: due.file), preserved, "Recovery must not replace another workspace snapshot")
        XCTAssertTrue(fixture.alerts.storageProblem)
    }

    func testNewerSameIDAndScopeSnapshotStaysPreservedDuringRecovery() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        try lock(due.directory)
        _ = await fixture.alerts.checkIfDue()
        unlock(due.directory)
        XCTAssertTrue(fixture.alerts.storageProblem)
        let acceptedPosts = sinkPosts(fixture.root)
        XCTAssertEqual(acceptedPosts, 1)

        var newer = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: due.file))
        newer.pendingSummary = nil
        newer.nextEligibleAt = newer.lastCheckedAt.addingTimeInterval(7200)
        XCTAssertTrue(newer.valid)
        XCTAssertEqual(newer.id, due.originalID)
        XCTAssertEqual(newer.scope, fixture.alerts.watch?.scope)
        let preserved = try JSONEncoder().encode(newer)
        try preserved.write(to: due.file, options: .atomic)

        _ = await fixture.alerts.checkIfDue()
        XCTAssertEqual(try Data(contentsOf: due.file), preserved,
            "A same-ID writer that retired the accepted alert must keep its newer snapshot")
        XCTAssertTrue(fixture.alerts.storageProblem)
        XCTAssertEqual(sinkPosts(fixture.root), acceptedPosts)
    }

    func testFailedExplicitStopCannotBecomeWriteRecovery() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        try lock(due.directory)
        _ = await fixture.alerts.checkIfDue()
        XCTAssertTrue(fixture.alerts.storageProblem)
        let preserved = try Data(contentsOf: due.file)
        await fixture.alerts.stopWatching()
        XCTAssertEqual(fixture.alerts.statusKey,
            "The search alert watch could not be cleared from this phone. Try again.")
        unlock(due.directory)

        _ = await fixture.alerts.checkIfDue()
        XCTAssertEqual(try Data(contentsOf: due.file), preserved,
            "A failed explicit stop must not silently resume and rewrite the watch")
        XCTAssertTrue(fixture.alerts.storageProblem)
        await fixture.alerts.stopWatching()
        XCTAssertFalse(FileManager.default.fileExists(atPath: due.file.path))
        XCTAssertFalse(fixture.alerts.storageProblem)
    }

    func testRegrantWhileDeniedCleanupWaitsPreservesCurrentAlerts() async throws {
        let fixture = try await startedWatch()
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let gate = Gate()
        delivery.deliveredGate = gate
        delivery.status = .denied
        let first = Task { await fixture.alerts.refreshPermission() }
        await fulfillment(of: [gate.entered], timeout: 5)
        delivery.status = .allowed
        await fixture.alerts.refreshPermission()
        delivery.delivered = ["career.search.current", "reminder.unrelated"]
        gate.release()
        await first.value
        XCTAssertEqual(fixture.alerts.permission, .allowed)
        XCTAssertEqual(delivery.delivered, ["career.search.current", "reminder.unrelated"])

        delivery.status = .denied
        await fixture.alerts.refreshPermission()
        XCTAssertEqual(delivery.delivered, ["reminder.unrelated"])
    }

    func testEarlierDeniedReadCannotOverrideNewerGrant() async throws {
        let fixture = try await startedWatch()
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let gate = Gate()
        delivery.permissionGate = gate
        delivery.status = .denied
        let background = Task { await fixture.alerts.checkIfDue() }
        await fulfillment(of: [gate.entered], timeout: 5)
        delivery.status = .allowed
        await fixture.alerts.refreshPermission()
        delivery.delivered = ["career.search.current"]
        gate.release()
        _ = await background.value
        XCTAssertEqual(fixture.alerts.permission, .allowed)
        XCTAssertEqual(delivery.delivered, ["career.search.current"])
    }

    func testNewerGrantReadCanFinishAfterOverlappingDenialTakesEffect() async throws {
        let fixture = try await startedWatch()
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let denial = Gate(), grant = Gate()
        delivery.permissionGate = denial
        delivery.status = .denied
        let earlier = Task { await fixture.alerts.refreshPermission() }
        await fulfillment(of: [denial.entered], timeout: 5)
        delivery.permissionGate = grant
        delivery.status = .allowed
        let later = Task { await fixture.alerts.refreshPermission() }
        await fulfillment(of: [grant.entered], timeout: 5)
        denial.release()
        await earlier.value
        XCTAssertEqual(fixture.alerts.permission, .denied)
        grant.release()
        await later.value
        XCTAssertEqual(fixture.alerts.permission, .allowed)
    }

    func testForegroundRefreshWhilePermissionPromptIsOpenPreservesExplicitWatch() async throws {
        let fixture = try await startedWatch()
        let previous = try XCTUnwrap(fixture.alerts.watch?.id)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let gate = Gate()
        delivery.requestGate = gate
        delivery.status = .unknown
        let start = Task { await fixture.alerts.startWatching(fixture.discovery) }
        await fulfillment(of: [gate.entered], timeout: 5)
        await fixture.alerts.refreshPermission()
        delivery.status = .allowed
        gate.release()
        await start.value
        XCTAssertEqual(fixture.alerts.permission, .allowed)
        XCTAssertNotEqual(try XCTUnwrap(fixture.alerts.watch?.id), previous)
    }

    func testStopCleanupCannotRemoveReplacementWatchNotification() async throws {
        let fixture = try await startedWatch()
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let gate = Gate()
        delivery.deliveredGate = gate
        let stop = Task { await fixture.alerts.stopWatching() }
        await fulfillment(of: [gate.entered], timeout: 5)
        await fixture.alerts.startWatching(fixture.discovery)
        let replacement = try XCTUnwrap(fixture.alerts.watch?.id)
        delivery.delivered = ["career.search." + replacement.uuidString]
        gate.release()
        await stop.value
        XCTAssertEqual(fixture.alerts.watch?.id, replacement)
        XCTAssertEqual(delivery.delivered, ["career.search." + replacement.uuidString])
    }

    func testSupersededStopRemovesObsoleteAlertAndKeepsReplacementAndFollowUp() async throws {
        let fixture = try await startedWatch()
        let oldID = try XCTUnwrap(fixture.alerts.watch?.id)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let gate = Gate()
        delivery.deliveredGate = gate
        let stop = Task { await fixture.alerts.stopWatching() }
        await fulfillment(of: [gate.entered], timeout: 5)
        await fixture.alerts.startWatching(fixture.discovery)
        let replacement = try XCTUnwrap(fixture.alerts.watch?.id)
        XCTAssertNotEqual(replacement, oldID)
        let obsolete = "career.search." + oldID.uuidString + ".1733184000000"
        let current = "career.search." + replacement.uuidString + ".1733184000001"
        delivery.delivered = [obsolete, current, "career.followup.2026-12-03"]
        gate.release()
        await stop.value
        XCTAssertEqual(delivery.delivered, [current, "career.followup.2026-12-03"])
    }

    func testCheckWithoutAWatchClearsLeftoverDeliveredSearchAlert() async throws {
        let fixture = try await startedWatch()
        let oldID = try XCTUnwrap(fixture.alerts.watch?.id)
        let relaunch = fixture.root.appendingPathComponent("relaunch/search-watch-v1.json")
        fixture.alerts.configure(file: relaunch, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertFalse(fixture.alerts.storageProblem)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let obsolete = "career.search." + oldID.uuidString + ".1733184000000"
        delivery.delivered = [obsolete, "career.followup.2026-12-03"]
        _ = await fixture.alerts.checkIfDue()
        XCTAssertEqual(delivery.delivered, ["career.followup.2026-12-03"])
        XCTAssertNil(fixture.alerts.activeNotificationWatchID)
    }

    func testWorkspaceSwitchClearsDeliveredAlertAndDoesNotOpenIt() async throws {
        let fixture = try await startedWatch()
        let oldID = try XCTUnwrap(fixture.alerts.watch?.id)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let obsolete = "career.search." + oldID.uuidString + ".1733184000000"
        delivery.delivered = [obsolete, "career.followup.2026-12-03"]
        let receipt = fixture.root.appendingPathComponent("search-history-fixture.json")
        let other = PhoneRecordScope(origin: "https://career-ui.example", workspaceID: "other-workspace")
        fixture.discovery.attach(to: other)
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertEqual(fixture.alerts.statusKey, "The earlier search alert watch was cleared after changing workspaces.")
        _ = await fixture.alerts.checkIfDue()
        XCTAssertEqual(delivery.delivered, ["career.followup.2026-12-03"])
        XCTAssertEqual(CareerNotificationRoute.destination(for: obsolete, activeWatchID: fixture.alerts.activeNotificationWatchID), .none)
        XCTAssertEqual(CareerNotificationRoute.destination(for: "career.followup.2026-12-03", activeWatchID: nil), .savedFollowUp)
        let before = try Data(contentsOf: receipt)
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: obsolete)
        XCTAssertEqual(try Data(contentsOf: receipt), before)
    }

    func testStopDuringQueuedSummaryRemovesDeliveredAlert() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        let watchID = due.originalID
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let obsolete = "career.search." + watchID.uuidString + ".1733184000000"
        delivery.delivered = [obsolete, "career.followup.2026-12-03"]
        let gate = Gate()
        delivery.deliveredGate = gate
        let check = Task { await fixture.alerts.checkIfDue() }
        await fulfillment(of: [gate.entered], timeout: 5)
        await fixture.alerts.stopWatching()
        gate.release()
        _ = await check.value
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertEqual(fixture.alerts.statusKey, "Search alerts are off.")
        XCTAssertEqual(delivery.delivered, ["career.followup.2026-12-03"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: due.file.path))
    }

    func testWorkspaceSwitchDuringQueuedSummaryDoesNotPostOrOpen() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        let watchID = due.originalID
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let obsolete = "career.search." + watchID.uuidString + ".1733184000000"
        delivery.delivered = [obsolete, "career.followup.2026-12-03"]
        let gate = Gate()
        delivery.deliveredGate = gate
        let check = Task { await fixture.alerts.checkIfDue() }
        await fulfillment(of: [gate.entered], timeout: 5)
        let other = PhoneRecordScope(origin: "https://career-ui.example", workspaceID: "other-workspace")
        fixture.discovery.attach(to: other)
        gate.release()
        _ = await check.value
        _ = await fixture.alerts.checkIfDue()
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertEqual(delivery.delivered, ["career.followup.2026-12-03"])
        XCTAssertEqual(CareerNotificationRoute.destination(for: obsolete, activeWatchID: fixture.alerts.activeNotificationWatchID), .none)
        let receipt = fixture.root.appendingPathComponent("search-history-fixture.json")
        let before = try Data(contentsOf: receipt)
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: obsolete)
        XCTAssertEqual(try Data(contentsOf: receipt), before)
    }

    func testWatchWithoutMatchIDsStillLoads() async throws {
        let fixture = try await startedWatch()
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: fixture.alertsFile)) as! [String: Any]
        object.removeValue(forKey: "latestMatchIDs")
        let watch = try JSONDecoder().decode(SearchAlertWatch.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(watch.latestMatchIDs, [])
        XCTAssertTrue(watch.valid)
    }

    func testCompleteCheckRemembersTheNewRole() async throws {
        let fixture = try await startedWatch()
        let saved = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        var due = saved
        due.nextEligibleAt = saved.lastCheckedAt
        let file = fixture.root.appendingPathComponent("due-bc/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(due).write(to: file)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc), acceptanceRoot: fixture.root)
        XCTAssertTrue(await fixture.alerts.checkIfDue())
        let senior = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        XCTAssertEqual(fixture.alerts.watch?.latestMatchIDs, [senior])
        await fixture.alerts.openWatchedSearch(in: fixture.discovery)
        XCTAssertEqual(fixture.discovery.alertMatchIDs, [])
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), fixture.discovery.jobs.map(\.id))
    }

    func testQuietCheckLeavesViewOnTheWholeBoardAndTheAlertOnTheRememberedRole() async throws {
        let fixture = try await startedWatch()
        let saved = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        var due = saved
        due.nextEligibleAt = saved.lastCheckedAt
        let senior = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        let bcFile = fixture.root.appendingPathComponent("due-bc/search-watch-v1.json")
        try FileManager.default.createDirectory(at: bcFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(due).write(to: bcFile)
        fixture.alerts.configure(file: bcFile, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc), acceptanceRoot: fixture.root)
        XCTAssertTrue(await fixture.alerts.checkIfDue())
        XCTAssertEqual(fixture.alerts.newCount, 1)
        XCTAssertEqual(fixture.alerts.watch?.latestMatchIDs, [senior])
        XCTAssertEqual(fixture.alerts.watch?.latestCheckFoundMatches, true)
        let posted = try XCTUnwrap(sinkEvents(fixture.root).last { $0.kind == "post" })
        let relaunchedAlert = fixture.root.appendingPathComponent("relaunch-alert/search-watch-v1.json")
        try FileManager.default.createDirectory(at: relaunchedAlert.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contentsOf: bcFile).write(to: relaunchedAlert)
        fixture.alerts.configure(file: relaunchedAlert, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.newCount)
        XCTAssertEqual(fixture.alerts.watch?.latestCheckFoundMatches, true)
        let announced = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("bc-discovery.json"),
            service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc))
        announced.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: announced)
        XCTAssertEqual(announced.visibleJobs.map(\.id), [senior])

        var quiet = try XCTUnwrap(fixture.alerts.watch)
        quiet.nextEligibleAt = quiet.lastCheckedAt
        let cbFile = fixture.root.appendingPathComponent("due-cb/search-watch-v1.json")
        try FileManager.default.createDirectory(at: cbFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(quiet).write(to: cbFile)
        fixture.alerts.configure(file: cbFile, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .cb), acceptanceRoot: fixture.root)
        XCTAssertTrue(await fixture.alerts.checkIfDue())
        XCTAssertEqual(fixture.alerts.newCount, 0)
        XCTAssertEqual(fixture.alerts.statusKey, "No new matches in the latest complete check.")
        XCTAssertEqual(fixture.alerts.watch?.latestMatchIDs, [senior])
        XCTAssertEqual(fixture.alerts.watch?.latestCheckFoundMatches, false)
        let relaunchedQuiet = fixture.root.appendingPathComponent("relaunch-quiet/search-watch-v1.json")
        try FileManager.default.createDirectory(at: relaunchedQuiet.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contentsOf: cbFile).write(to: relaunchedQuiet)
        fixture.alerts.configure(file: relaunchedQuiet, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .cb), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.newCount)
        XCTAssertEqual(fixture.alerts.watch?.latestCheckFoundMatches, false)
        let board = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("cb-discovery.json"),
            service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .cb))
        board.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: board)
        XCTAssertEqual(board.alertMatchIDs, [])
        XCTAssertEqual(board.visibleJobs.count, 2)
        let card = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("cb-card-discovery.json"),
            service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .cb))
        card.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: card, notificationID: posted.id)
        XCTAssertEqual(card.visibleJobs.map(\.id), [senior])
    }

    func testFailedSummaryLeavesTheOlderCardOnItsAnnouncedRole() async throws {
        let fixture = try await startedWatch()
        let earlier = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000101"
        let senior = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        let saved = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        var due = saved
        due.nextEligibleAt = saved.lastCheckedAt
        due.latestMatchIDs = [earlier]
        due.latestMatchCheckedAtMillis = 1_733_184_000_000
        due.latestCheckFoundMatches = false
        XCTAssertTrue(due.valid)
        let file = fixture.root.appendingPathComponent("due-older-card/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(due).write(to: file)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .bc), acceptanceRoot: fixture.root)
        let delivery = DelayedDelivery()
        delivery.postError = SummaryDeliveryError()
        let olderCard = "career.search." + due.id.uuidString + ".1733184000000"
        delivery.delivered = [olderCard, "career.followup.2026-12-04"]
        fixture.alerts.useTestDelivery(delivery)
        XCTAssertFalse(await fixture.alerts.checkIfDue())
        XCTAssertEqual(fixture.alerts.watch?.latestMatchIDs, [earlier])
        XCTAssertEqual(fixture.alerts.watch?.latestMatchCheckedAtMillis, 1_733_184_000_000)
        XCTAssertEqual(fixture.alerts.watch?.pendingSummary?.matchIDs, [senior])
        XCTAssertEqual(delivery.delivered, [olderCard, "career.followup.2026-12-04"])
        let board = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("older-card-discovery.json"),
            service: CombinedDiscovery(root: fixture.root))
        board.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: board, notificationID: olderCard)
        XCTAssertEqual(board.visibleJobs.map(\.id), [earlier])
        let current = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("pending-role-discovery.json"),
            service: CombinedDiscovery(root: fixture.root))
        current.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: current)
        XCTAssertEqual(current.visibleJobs.map(\.id), [senior])
        let otherCard = "career.search." + due.id.uuidString + ".1733184000001"
        let unrelated = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("other-card-discovery.json"),
            service: CombinedDiscovery(root: fixture.root))
        unrelated.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: unrelated, notificationID: otherCard)
        XCTAssertEqual(unrelated.alertMatchIDs, [])
        XCTAssertEqual(unrelated.visibleJobs.count, 3)
    }

    func testOpeningTheAlertLoadsALaterPageForTheRememberedRole() async throws {
        let fixture = try await startedWatch()
        let second = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [second]
        XCTAssertTrue(watch.valid)
        let file = fixture.root.appendingPathComponent("paged-watch/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: file)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paged-discovery.json"),
            service: PagedDiscovery(root: fixture.root))
        discovery.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(discovery.jobs.count, 2)
        XCTAssertEqual(discovery.visibleJobs.map(\.id), [second])
    }

    func testEditingTheSearchDuringALaterPageDoesNotKeepTheAlertFilter() async throws {
        let fixture = try await startedWatch()
        let first = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000101"
        let second = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [first, second]
        XCTAssertTrue(watch.valid)
        let file = fixture.root.appendingPathComponent("paged-edit/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: file)
        let service = PagedDiscoveryHoldingSecondPageWithExtraRole(root: fixture.root)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paged-edit-discovery.json"), service: service)
        discovery.attach(to: PhoneRecordScope())
        let opened = Task { await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000") }
        await fulfillment(of: [service.gate.entered], timeout: 5)
        discovery.query.keywords = "Draft"
        service.gate.release()
        await opened.value
        XCTAssertEqual(discovery.query.keywords, "Draft")
        XCTAssertEqual(discovery.alertMatchIDs, [])
        XCTAssertGreaterThan(discovery.jobs.count, 1)
    }

    func testCancellingALaterPageDoesNotKeepTheAlertFilter() async throws {
        let fixture = try await startedWatch()
        let first = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000101"
        let second = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        let extra = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000199"
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [first, second]
        XCTAssertTrue(watch.valid)
        let file = fixture.root.appendingPathComponent("paged-cancel/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: file)
        let service = PagedDiscoveryHoldingSecondPageWithExtraRole(root: fixture.root)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paged-cancel-discovery.json"), service: service)
        discovery.attach(to: PhoneRecordScope())
        let opened = Task { await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000") }
        await fulfillment(of: [service.gate.entered], timeout: 5)
        discovery.cancelSearch()
        service.gate.release()
        await opened.value
        XCTAssertEqual(discovery.alertMatchIDs, [])
        XCTAssertEqual(discovery.query, watch.query)
        XCTAssertTrue(discovery.visibleJobs.map(\.id).contains(extra))
        XCTAssertTrue(discovery.visibleJobs.map(\.id).contains(first))
    }

    func testStoppingTheWatchDuringALaterPageDoesNotKeepTheAlertFilter() async throws {
        let fixture = try await startedWatch()
        let second = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [second]
        XCTAssertTrue(watch.valid)
        let file = fixture.root.appendingPathComponent("paged-stop/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: file)
        let service = PagedDiscoveryHoldingSecondPage(root: fixture.root)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paged-stop-discovery.json"), service: service)
        discovery.attach(to: PhoneRecordScope())
        let opened = Task { await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000") }
        await fulfillment(of: [service.gate.entered], timeout: 5)
        await fixture.alerts.stopWatching()
        service.gate.release()
        await opened.value
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertEqual(discovery.alertMatchIDs, [])
        XCTAssertEqual(discovery.jobs.count, 2)
    }

    func testFailedLaterPageKeepsTheRememberedRoleAlreadyLoaded() async throws {
        let fixture = try await startedWatch()
        let first = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000101"
        let second = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [first, second]
        XCTAssertTrue(watch.valid)
        let file = fixture.root.appendingPathComponent("paged-fail/search-watch-v1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: file)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paged-fail-discovery.json"),
            service: PagedDiscoveryFailingSecondPage(root: fixture.root))
        discovery.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(discovery.visibleJobs.map(\.id), [first])
        XCTAssertNotNil(discovery.error)
        XCTAssertGreaterThan(discovery.jobs.count, 1)
    }

    func testOpeningTheAlertShowsOnlyTheRememberedRole() async throws {
        let fixture = try await startedWatch()
        let role = try XCTUnwrap(fixture.discovery.jobs.first)
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [role.id]
        XCTAssertTrue(watch.valid)
        let reloaded = fixture.root.appendingPathComponent("reopen/search-watch-v1.json")
        try FileManager.default.createDirectory(at: reloaded.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: reloaded)
        fixture.alerts.configure(file: reloaded, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        fixture.discovery.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: fixture.discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(fixture.discovery.alertMatchIDs, [role.id])
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), [role.id])
        XCTAssertEqual(fixture.discovery.jobs.count, 2)
        let shown = try await fixture.discovery.currentSearchApplicationSnapshot()
        XCTAssertEqual(shown.jobs.map(\.id), [role.id])
        XCTAssertTrue(shown.limitsToShownMatches)
        fixture.discovery.clearAlertFocus()
        XCTAssertEqual(fixture.discovery.visibleJobs.count, 2)
        let all = try await fixture.discovery.currentSearchApplicationSnapshot()
        XCTAssertEqual(all.jobs.count, 2)
        XCTAssertFalse(all.limitsToShownMatches)
    }

    func testOpeningTheAlertShowsBothRememberedRolesAndDropsOnlyMissingOnes() async throws {
        let fixture = try await startedWatch()
        let roles = fixture.discovery.jobs.map(\.id)
        XCTAssertEqual(roles.count, 2)
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = roles.sorted()
        XCTAssertTrue(watch.valid)
        let reloaded = fixture.root.appendingPathComponent("both/search-watch-v1.json")
        try FileManager.default.createDirectory(at: reloaded.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: reloaded)
        fixture.alerts.configure(file: reloaded, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        fixture.discovery.attach(to: PhoneRecordScope())
        await fixture.alerts.openWatchedSearch(in: fixture.discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(fixture.discovery.alertMatchIDs, roles.sorted())
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), roles)
        fixture.discovery.focusAlertMatches([roles[0], "not-on-this-board"], query: fixture.discovery.query)
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), [roles[0]])
        fixture.discovery.focusAlertMatches(["not-on-this-board", "also-missing"], query: fixture.discovery.query)
        XCTAssertEqual(fixture.discovery.alertMatchIDs, [])
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), roles)
        var other = fixture.discovery.query
        other.keywords = "Other"
        fixture.discovery.focusAlertMatches(roles, query: other)
        XCTAssertEqual(fixture.discovery.alertMatchIDs, [])
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), roles)
    }

    func testOpeningTheAlertDuringAProviderPauseKeepsTheDraftQuery() async throws {
        let fixture = try await startedWatch()
        let watch = try XCTUnwrap(fixture.alerts.watch)
        let service = CooldownDiscovery()
        let paused = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("paused-discovery.json"), service: service)
        paused.attach(to: PhoneRecordScope())
        paused.query.keywords = "Draft"
        await paused.search()
        XCTAssertEqual(service.searches, 1)
        XCTAssertGreaterThan(paused.retryAfter ?? .distantPast, Date())
        await fixture.alerts.openWatchedSearch(in: paused,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(paused.query.keywords, "Draft")
        XCTAssertEqual(service.searches, 1)
        XCTAssertNotEqual(paused.query, watch.query)
    }

    func testFailedAlertOpenRestoresTheDraftAndKeepsThePreviousResults() async throws {
        let fixture = try await startedWatch()
        let watch = try XCTUnwrap(fixture.alerts.watch)
        let service = UnavailableAfterFirstSearch(root: fixture.root)
        let discovery = CareerDiscoveryStore(file: fixture.root.appendingPathComponent("failed-open-discovery.json"), service: service)
        discovery.attach(to: PhoneRecordScope())
        await discovery.search()
        XCTAssertEqual(discovery.jobs.count, 2)
        discovery.query.keywords = "Draft"
        await fixture.alerts.openWatchedSearch(in: discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(discovery.query.keywords, "Draft")
        XCTAssertEqual(discovery.jobs.count, 2)
        XCTAssertEqual(discovery.alertMatchIDs, [])
        XCTAssertNotNil(discovery.error)
    }

    func testColdSearchTapWaitsForTheRestoredWatchThenShowsTheRememberedRole() async throws {
        let fixture = try await startedWatch()
        let role = try XCTUnwrap(fixture.discovery.jobs.first)
        var watch = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        watch.latestMatchIDs = [role.id]
        let reloaded = fixture.root.appendingPathComponent("cold/search-watch-v1.json")
        try FileManager.default.createDirectory(at: reloaded.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: reloaded)
        let id = "career.search." + watch.id.uuidString + ".1733184000000"
        let empty = fixture.root.appendingPathComponent("cold-empty/search-watch-v1.json")
        fixture.alerts.configure(file: empty, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.activeNotificationWatchID)
        XCTAssertEqual(CareerNotificationRoute.destination(for: id, activeWatchID: nil), .none)
        XCTAssertTrue(CareerNotificationRoute.retainsUntilWatchRestores(id, activeWatchID: nil))
        XCTAssertFalse(CareerNotificationRoute.retainsUntilWatchRestores("career.followup.2026-12-03", activeWatchID: nil))
        fixture.alerts.configure(file: reloaded, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        fixture.discovery.attach(to: PhoneRecordScope())
        let restored = fixture.alerts.activeNotificationWatchID
        XCTAssertEqual(restored, watch.id)
        XCTAssertEqual(CareerNotificationRoute.destination(for: id, activeWatchID: restored), .watchedSearch)
        XCTAssertFalse(CareerNotificationRoute.retainsUntilWatchRestores(id, activeWatchID: restored))
        let other = UUID(uuidString: "00000000-0000-4000-8000-0000000000BB")!
        XCTAssertEqual(CareerNotificationRoute.destination(for: id, activeWatchID: other), .none)
        XCTAssertFalse(CareerNotificationRoute.retainsUntilWatchRestores(id, activeWatchID: other))
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: id)
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), [role.id])
        await fixture.alerts.openWatchedSearch(in: fixture.discovery, notificationID: "career.followup.2026-12-03")
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), [role.id])
    }

    func testColdLaunchInstallsTheNotificationDelegateBeforeLaunchFinishes() {
        let center = UNUserNotificationCenter.current()
        let previous = center.delegate
        let delegate = CareerNotificationAppDelegate()
        XCTAssertTrue(center.delegate === delegate)
        XCTAssertTrue(delegate.application(UIApplication.shared, willFinishLaunchingWithOptions: nil))
        XCTAssertTrue(center.delegate === delegate)
        XCTAssertTrue(delegate.application(UIApplication.shared, didFinishLaunchingWithOptions: nil))
        XCTAssertTrue(center.delegate === delegate)
        center.delegate = previous
    }

    func testColdLaunchWithMissingScopePreferenceRestoresTheSameWatch() async throws {
        let fixture = try await startedWatch()
        let role = try XCTUnwrap(fixture.discovery.jobs.first)
        var watch = try XCTUnwrap(fixture.alerts.watch)
        watch.latestMatchIDs = [role.id]
        let restored = fixture.root.appendingPathComponent("cold-same/search-watch-v1.json")
        try FileManager.default.createDirectory(at: restored.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: restored)
        UserDefaults.standard.removeObject(forKey: "career.search.activeScope." + fixture.root.lastPathComponent)
        fixture.alerts.configure(file: restored, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertTrue(fixture.alerts.canStillRestoreWatch)
        XCTAssertTrue(CareerNotificationRoute.retainsUntilWatchRestores(
            "career.search." + watch.id.uuidString + ".1733184000000", activeWatchID: nil,
            watchFileCanRestore: fixture.alerts.canStillRestoreWatch))
        XCTAssertTrue(FileManager.default.fileExists(atPath: restored.path))
        fixture.discovery.attach(to: PhoneRecordScope())
        XCTAssertEqual(fixture.alerts.watch?.id, watch.id)
        XCTAssertEqual(fixture.alerts.watch?.latestMatchIDs, [role.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: restored.path))
        XCTAssertNil(fixture.alerts.statusKey)
        await fixture.alerts.openWatchedSearch(in: fixture.discovery,
            notificationID: "career.search." + watch.id.uuidString + ".1733184000000")
        XCTAssertEqual(fixture.discovery.visibleJobs.map(\.id), [role.id])
    }

    func testMissingScopePreferenceStillRemovesAnotherWorkspaceWatch() async throws {
        let fixture = try await startedWatch()
        let watch = try XCTUnwrap(fixture.alerts.watch)
        let copy = fixture.root.appendingPathComponent("cold-other/search-watch-v1.json")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(watch).write(to: copy)
        UserDefaults.standard.removeObject(forKey: "career.search.activeScope." + fixture.root.lastPathComponent)
        fixture.alerts.configure(file: copy, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .ab), acceptanceRoot: fixture.root)
        XCTAssertNil(fixture.alerts.watch)
        let other = PhoneRecordScope(origin: "https://career-ui.example", workspaceID: "other-workspace")
        fixture.discovery.attach(to: other)
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertFalse(fixture.alerts.canStillRestoreWatch)
        XCTAssertFalse(CareerNotificationRoute.retainsUntilWatchRestores(
            "career.search." + watch.id.uuidString + ".1733184000000", activeWatchID: nil,
            watchFileCanRestore: fixture.alerts.canStillRestoreWatch))
        XCTAssertEqual(fixture.alerts.statusKey, "The earlier search alert watch was cleared after changing workspaces.")
    }

    func testNewSummaryReplacesOlderSearchAlertsAndKeepsFollowUps() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        let old = "career.search." + due.originalID.uuidString + ".1733184000000"
        let older = (0..<10).map { "career.search." + due.originalID.uuidString + "." + String(format: "%013d", $0) }
        delivery.pending = older + ["career.followup.2026-12-03"]
        delivery.delivered = [old, "career.followup.2026-12-04"]
        _ = await fixture.alerts.checkIfDue()
        let searchDelivered = delivery.delivered.filter { $0.hasPrefix("career.search.") }
        XCTAssertEqual(searchDelivered.count, 1)
        XCTAssertFalse(searchDelivered.contains(old))
        XCTAssertFalse(delivery.pending.contains { $0.hasPrefix("career.search.") })
        XCTAssertEqual(delivery.pending, ["career.followup.2026-12-03"])
        XCTAssertTrue(delivery.delivered.contains("career.followup.2026-12-04"))
    }

    func testFailedSummaryKeepsPendingSearchAlertsAndFollowUps() async throws {
        let fixture = try await startedWatch()
        let due = try makeDue(fixture)
        let delivery = DelayedDelivery()
        delivery.postError = SummaryDeliveryError()
        fixture.alerts.useTestDelivery(delivery)
        let older = (0..<10).map { "career.search." + due.originalID.uuidString + "." + String(format: "%013d", $0) }
        delivery.pending = older + ["career.followup.2026-12-03"]
        delivery.delivered = ["career.followup.2026-12-04"]
        XCTAssertFalse(await fixture.alerts.checkIfDue())
        XCTAssertEqual(delivery.pending, older + ["career.followup.2026-12-03"])
        XCTAssertEqual(delivery.delivered, ["career.followup.2026-12-04"])
        XCTAssertNotNil(fixture.alerts.watch?.pendingSummary)
        XCTAssertEqual(fixture.alerts.statusKey, "New matches were found, but iPhone could not schedule the alert.")
    }

    func testOptInDuringAccountSwitchDoesNotKeepTheOldWatch() async throws {
        let fixture = try await startedWatch()
        let oldID = try XCTUnwrap(fixture.alerts.watch?.id)
        let delivery = DelayedDelivery()
        fixture.alerts.useTestDelivery(delivery)
        delivery.status = .unknown
        let gate = Gate()
        delivery.requestGate = gate
        let oldAlert = "career.search." + oldID.uuidString + ".1733184000000"
        delivery.pending = [oldAlert, "career.followup.2026-12-03"]
        delivery.delivered = [oldAlert, "career.followup.2026-12-04"]
        let optIn = Task { await fixture.alerts.startWatching(fixture.discovery) }
        await fulfillment(of: [gate.entered], timeout: 5)
        let other = PhoneRecordScope(origin: "https://career-ui.example", workspaceID: "other-workspace")
        fixture.discovery.attach(to: other)
        delivery.status = .allowed
        gate.release()
        await optIn.value
        XCTAssertNil(fixture.alerts.watch)
        XCTAssertEqual(fixture.discovery.currentScope, other)
        _ = await fixture.alerts.checkIfDue()
        XCTAssertFalse(delivery.pending.contains { $0.hasPrefix("career.search.") })
        XCTAssertFalse(delivery.delivered.contains { $0.hasPrefix("career.search.") })
        XCTAssertEqual(delivery.pending, ["career.followup.2026-12-03"])
        XCTAssertTrue(delivery.delivered.contains("career.followup.2026-12-04"))
    }

    func testPostedAlertPreviewOmitsEmployerRoleAndLocation() async throws {
        let fixture = try await startedWatch()
        _ = try makeDue(fixture)
        _ = await fixture.alerts.checkIfDue()
        let post = try XCTUnwrap(sinkEvents(fixture.root).last { $0.kind == "post" })
        let locale = (NativeLanguage(rawValue: UserDefaults.standard.string(forKey: NativeLanguage.storageKey) ?? "system") ?? .system).locale
        let copy = NativeCopy(locale: locale)
        XCTAssertEqual(post.title, copy("New matching jobs"))
        XCTAssertEqual(post.body, copy("One new role matches your watched search. Open Search to review."))
        for secret in ["Synthetic Harbor Research Studio", "Service Designer", "Senior Service Designer",
                       "Amman", "Toronto", "jobs.lever.co", "lever:global:synthetic-harbor-research"] {
            XCTAssertFalse(post.title.contains(secret), secret)
            XCTAssertFalse(post.body.contains(secret), secret)
            XCTAssertFalse(post.id.contains(secret), secret)
        }
    }

    private struct SummaryDeliveryError: Error {}

    @MainActor private final class PagedDiscoveryHoldingSecondPageWithExtraRole: CareerDiscoveryServing {
        let gate = Gate()
        private let base: AcceptanceDiscoveryHistory
        init(root: URL) { base = AcceptanceDiscoveryHistory(root: root, sequence: .ab) }
        func catalog() async throws -> DiscoveryCatalog { try await base.catalog() }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            let page = try await base.search(query, cursor: nil)
            let first = try XCTUnwrap(page.jobs.first)
            let extra = DiscoveryJob(id: first.sourceId + ":10000000-0000-4000-8000-000000000199",
                sourceId: first.sourceId, sourceName: first.sourceName, provider: first.provider,
                title: "Other Designer", company: first.company,
                url: first.url.replacingOccurrences(of: "000000000101", with: "000000000199"),
                location: first.location, country: first.country, remote: first.remote, summary: first.summary,
                publishedAt: first.publishedAt, updatedAt: first.updatedAt, checkedAt: first.checkedAt, stale: false)
            if cursor == nil {
                return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                    jobs: [extra, first], sources: page.sources, nextCursor: "second", totalMatches: 3,
                    limited: page.limited, notice: page.notice)
            }
            await gate.suspend()
            return page
        }
    }

    @MainActor private final class PagedDiscoveryHoldingSecondPage: CareerDiscoveryServing {
        let gate = Gate()
        private let base: AcceptanceDiscoveryHistory
        init(root: URL) { base = AcceptanceDiscoveryHistory(root: root, sequence: .ab) }
        func catalog() async throws -> DiscoveryCatalog { try await base.catalog() }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            let page = try await base.search(query, cursor: nil)
            let jobs = page.jobs
            guard jobs.count == 2 else { throw DiscoveryFailure(message: "The paged fixture expected two roles.") }
            if cursor == nil {
                return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                    jobs: [jobs[0]], sources: page.sources, nextCursor: "second", totalMatches: jobs.count,
                    limited: page.limited, notice: page.notice)
            }
            await gate.suspend()
            return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                jobs: [jobs[1]], sources: page.sources, nextCursor: nil, totalMatches: jobs.count,
                limited: page.limited, notice: page.notice)
        }
    }

    @MainActor private final class PagedDiscoveryFailingSecondPage: CareerDiscoveryServing {
        private let base: AcceptanceDiscoveryHistory
        init(root: URL) { base = AcceptanceDiscoveryHistory(root: root, sequence: .ab) }
        func catalog() async throws -> DiscoveryCatalog { try await base.catalog() }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            let page = try await base.search(query, cursor: nil)
            let first = try XCTUnwrap(page.jobs.first)
            let extra = DiscoveryJob(id: first.sourceId + ":10000000-0000-4000-8000-000000000199",
                sourceId: first.sourceId, sourceName: first.sourceName, provider: first.provider,
                title: "Other Designer", company: first.company,
                url: first.url.replacingOccurrences(of: "000000000101", with: "000000000199"),
                location: first.location, country: first.country, remote: first.remote, summary: first.summary,
                publishedAt: first.publishedAt, updatedAt: first.updatedAt, checkedAt: first.checkedAt, stale: false)
            if cursor == nil {
                return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                    jobs: [extra, first], sources: page.sources, nextCursor: "second", totalMatches: 3,
                    limited: page.limited, notice: page.notice)
            }
            throw DiscoveryFailure(message: "The next page of this watched search could not be loaded.")
        }
    }

    @MainActor private final class CombinedDiscovery: CareerDiscoveryServing {
        private let root: URL
        init(root: URL) { self.root = root }
        func catalog() async throws -> DiscoveryCatalog {
            try await AcceptanceDiscoveryHistory(root: root, sequence: .ab).catalog()
        }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            let earlier = try await AcceptanceDiscoveryHistory(root: root, sequence: .ab).search(query, cursor: nil)
            let later = try await AcceptanceDiscoveryHistory(root: root, sequence: .bc).search(query, cursor: nil)
            let senior = try XCTUnwrap(later.jobs.first)
            let source = try XCTUnwrap(earlier.sources.first)
            let jobs = earlier.jobs + [senior]
            let merged = DiscoverySourceStatus(id: source.id, name: source.name, provider: source.provider,
                boardUrl: source.boardUrl, status: source.status, checkedAt: source.checkedAt,
                availableCount: jobs.count, matchedCount: jobs.count, limited: false, error: nil)
            return DiscoveryPage(ok: earlier.ok, version: earlier.version, generatedAt: earlier.generatedAt,
                status: earlier.status, jobs: jobs, sources: [merged], nextCursor: nil, totalMatches: jobs.count,
                limited: false, notice: earlier.notice)
        }
    }

    @MainActor private final class PagedDiscovery: CareerDiscoveryServing {
        private let base: AcceptanceDiscoveryHistory
        init(root: URL) { base = AcceptanceDiscoveryHistory(root: root, sequence: .ab) }
        func catalog() async throws -> DiscoveryCatalog { try await base.catalog() }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            let page = try await base.search(query, cursor: nil)
            let jobs = page.jobs
            guard jobs.count == 2 else { throw DiscoveryFailure(message: "The paged fixture expected two roles.") }
            if cursor == nil {
                return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                    jobs: [jobs[0]], sources: page.sources, nextCursor: "second", totalMatches: jobs.count,
                    limited: page.limited, notice: page.notice)
            }
            guard cursor == "second" else { throw DiscoveryFailure(message: "The paged fixture rejected an unexpected page.") }
            return DiscoveryPage(ok: page.ok, version: page.version, generatedAt: page.generatedAt, status: page.status,
                jobs: [jobs[1]], sources: page.sources, nextCursor: nil, totalMatches: jobs.count,
                limited: page.limited, notice: page.notice)
        }
    }

    @MainActor private final class UnavailableAfterFirstSearch: CareerDiscoveryServing {
        private let root: URL
        private var searches = 0
        init(root: URL) { self.root = root }
        func catalog() async throws -> DiscoveryCatalog {
            try await AcceptanceDiscoveryHistory(root: root, sequence: .ab).catalog()
        }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            searches += 1
            let sequence: AcceptanceDiscoveryHistory.Sequence = searches == 1 ? .ab : .unavailable
            return try await AcceptanceDiscoveryHistory(root: root, sequence: sequence).search(query, cursor: cursor)
        }
    }

    @MainActor private final class CooldownDiscovery: CareerDiscoveryServing {
        var searches = 0
        func catalog() async throws -> DiscoveryCatalog { throw DiscoveryFailure(message: "unused") }
        func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
            searches += 1
            throw DiscoveryFailure(message: "The selected boards asked for a short pause.", retryAfter: Date().addingTimeInterval(60))
        }
    }

    @MainActor private final class Gate {
        let entered = XCTestExpectation(description: "Notification callback suspended")
        private var continuation: CheckedContinuation<Void, Never>?
        func suspend() async {
            await withCheckedContinuation {
                continuation = $0
                entered.fulfill()
            }
        }
        func release() { continuation?.resume(); continuation = nil }
    }

    @MainActor private final class DelayedDelivery: SearchAlertNotificationDelivering {
        var status: SearchAlertPermission = .allowed
        var permissionGate: Gate?
        var requestGate: Gate?
        var deliveredGate: Gate?
        var pending: [String] = []
        var delivered: [String] = []
        func permission() async -> SearchAlertPermission {
            let sample = status, gate = permissionGate
            permissionGate = nil
            await gate?.suspend()
            return sample
        }
        func requestPermission() async -> SearchAlertPermission {
            let gate = requestGate
            requestGate = nil
            await gate?.suspend()
            return status
        }
        func pendingIDs() async -> [String] { pending }
        func deliveredIDs() async -> [String] {
            let gate = deliveredGate
            deliveredGate = nil
            await gate?.suspend()
            return delivered
        }
        func removePending(_ ids: [String]) { pending.removeAll { ids.contains($0) } }
        func removeDelivered(_ ids: [String]) { delivered.removeAll { ids.contains($0) } }
        var postError: Error?
        func post(id: String, title: String, body: String) async throws {
            if let postError { throw postError }
            delivered.append(id)
        }
    }

    private func startedWatch() async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let discovery = CareerDiscoveryStore(file: root.appendingPathComponent("discovery.json"),
            service: AcceptanceDiscoveryHistory(root: root, sequence: .ab))
        let watchFile = root.appendingPathComponent("alerts/search-watch-v1.json")
        let alerts = CareerSearchAlerts.shared
        alerts.configure(file: watchFile, service: AcceptanceDiscoveryHistory(root: root, sequence: .ab), acceptanceRoot: root)
        discovery.attach(to: PhoneRecordScope())
        await discovery.search()
        XCTAssertNotNil(discovery.watchableQuery, "The offline search must produce a watchable query. \(discovery.error ?? "")")
        await alerts.startWatching(discovery)
        XCTAssertEqual(alerts.statusKey, "Watching this search. Earlier matches will not trigger an alert.")
        XCTAssertNotNil(alerts.watch)
        XCTAssertFalse(alerts.storageProblem)
        return Fixture(root: root, discovery: discovery, alerts: alerts)
    }

    private struct DueWatch {
        let directory: URL
        let file: URL
        let originalID: UUID
    }

    private func makeDue(_ fixture: Fixture) throws -> DueWatch {
        let saved = try JSONDecoder().decode(SearchAlertWatch.self, from: Data(contentsOf: fixture.alertsFile))
        var due = saved
        due.nextEligibleAt = saved.lastCheckedAt
        due.pendingSummary = SearchAlertPendingSummary(count: 1, checkedAt: saved.lastCheckedAt)
        let directory = fixture.root.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("search-watch-v1.json")
        try JSONEncoder().encode(due).write(to: file)
        fixture.alerts.configure(file: file, service: AcceptanceDiscoveryHistory(root: fixture.root, sequence: .unavailable), acceptanceRoot: fixture.root)
        XCTAssertEqual(fixture.alerts.watch?.id, saved.id)
        XCTAssertEqual(fixture.alerts.watch?.nextEligibleAt, saved.lastCheckedAt)
        XCTAssertFalse(fixture.alerts.storageProblem)
        return DueWatch(directory: directory, file: file, originalID: saved.id)
    }

    private func lock(_ directory: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
    }

    private func unlock(_ directory: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
    }

    private struct SinkEvent: Codable { let kind: String; let id: String; let title: String; let body: String }
    private func sinkEvents(_ root: URL) -> [SinkEvent] {
        let url = root.appendingPathComponent("search-alert-notifications.json")
        guard let bytes = try? Data(contentsOf: url),
              let events = try? JSONDecoder().decode([SinkEvent].self, from: bytes) else { return [] }
        return events
    }

    private func sinkPosts(_ root: URL) -> Int {
        sinkEvents(root).filter { $0.kind == "post" }.count
    }
}
