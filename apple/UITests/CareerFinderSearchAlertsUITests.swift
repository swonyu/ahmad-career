import XCTest

/// Runs the real Search UI with an isolated public-search fixture, injected clock,
/// and offline notification sink. The sink receipt is checked separately in the
/// app container; no test request goes to an employer or iOS notification service.
@MainActor
final class CareerFinderSearchAlertsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(fixture: String, sequence: String, time: TimeInterval, connected: Bool = false,
                        denied: Bool = false, partial: Bool = false, parallel: Bool = false,
                        failOnce: Bool = false, acceptThenFailOnce: Bool = false, language: String = "en",
                        openSavedAlert: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US",
                               "-career.display.language.acceptance.\(fixture)", language]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixture
        app.launchEnvironment["CAREER_UI_DISCOVERY_SEQUENCE"] = sequence
        app.launchEnvironment["CAREER_UI_SEARCH_ALERT_NOW"] = String(Int(time))
        app.launchEnvironment["CAREER_UI_INTERCEPT_EXTERNAL_POSTING"] = "1"
        if connected { app.launchEnvironment["CAREER_UI_APPLICATION_AVAILABILITY"] = "disabled" }
        if denied { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PERMISSION"] = "denied" }
        if partial { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PARTIAL"] = "1" }
        if parallel { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PARALLEL_CHECKS"] = "1" }
        if failOnce { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_FAIL_ONCE"] = "1" }
        if acceptThenFailOnce { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_ACCEPT_THEN_FAIL_ONCE"] = "1" }
        if openSavedAlert { app.launchEnvironment["CAREER_UI_OPEN_SAVED_SEARCH_ALERT"] = "1" }
        app.launch()
        XCTAssertTrue(app.staticTexts["acceptance.offline"].waitForExistence(timeout: 15))
        let search = app.tabBars.buttons[language == "ar" ? "البحث" : "Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<16 {
            guard element.exists else { app.swipeUp(); continue }
            let frame = element.frame
            let top = app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame.maxY : app.frame.minY
            let bottom = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
            if element.isHittable && frame.minY >= top + 4 && frame.maxY <= bottom - 4 { return }
            let height = bottom - top
            guard height > 120, frame.midY.isFinite else { app.swipeUp(); continue }
            let middle = top + height / 2
            let down = frame.midY < middle
            let distance = min(160, height * 0.36, max(38, abs(frame.midY - middle)))
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: app.frame.midX, dy: middle + (down ? -distance / 2 : distance / 2)))
            let to = origin.withOffset(CGVector(dx: app.frame.midX, dy: middle + (down ? distance / 2 : -distance / 2)))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("Expected \(element) fully inside visible content")
    }

    private func tap(_ identifier: String, in app: XCUIApplication) {
        let element = app.buttons[identifier]
        if identifier.hasPrefix("chat.prompt.") {
            revealChatPromptChip(element, in: app)
        } else {
            reveal(element, in: app)
        }
        element.tap()
    }

    private func openAlerts(in app: XCUIApplication) {
        let shortcut = app.buttons["discovery.alerts.shortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 5) && shortcut.isHittable, "Job alerts must be reachable in the toolbar")
        shortcut.tap()
    }

    private func waitFor(_ identifier: String, containing expected: String, in app: XCUIApplication) {
        let element = app.staticTexts[identifier]
        let deadline = Date().addingTimeInterval(18)
        while Date() < deadline {
            if element.exists && element.label.contains(expected) { return }
            if !element.exists { app.swipeUp() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTFail("Expected \(identifier) to contain \(expected); observed \(element.exists ? element.label : "missing")")
    }

    func testIncompleteCheckPreservesBaselineAndNewMatchNeverRepeats() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_000_000
        print("SEARCH_ALERT_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        let firstRole = app.descendants(matching: .any)
            .matching(identifier: "discovery.job.lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000101").firstMatch
        reveal(firstRole, in: app)
        XCTAssertTrue(firstRole.isHittable, "The first result remains reachable before alert controls")
        openAlerts(in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "unavailable", time: start + 6 * 60 * 60)
        waitFor("discovery.alerts.status", containing: "No alert was sent", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60)
        waitFor("discovery.alerts.newCount", containing: "One new match", in: app)
        let newRole = app.descendants(matching: .any)
            .matching(identifier: "discovery.job.lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103").firstMatch
        XCTAssertFalse(newRole.exists, "The restored older Search page must not be mistaken for the watched recheck")
        tap("discovery.alerts.view", in: app)
        for _ in 0..<16 {
            if newRole.exists { break }
            app.swipeDown()
        }
        XCTAssertTrue(newRole.waitForExistence(timeout: 8), "View watched search must show the new matching role")
        app.terminate()

        app = launch(fixture: fixture, sequence: "cb", time: start + 13 * 60 * 60)
        waitFor("discovery.alerts.status", containing: "No new matches", in: app)
        XCTAssertFalse(app.staticTexts["discovery.alerts.newCount"].exists)
        tap("discovery.alerts.disable", in: app)
        waitFor("discovery.alerts.status", containing: "Search alerts are off", in: app)
    }

    func testChatChecksWatchedSearchWithoutRepeatingNewMatches() {
        let start: TimeInterval = 1_800_000_000
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            print("CHAT_WATCH_FIXTURE=\(fixture) language=\(language)")
            let arabic = language == "ar"
            let chat = arabic ? "المحادثة" : "Chat"
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            let summary = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            app.terminate()

            app = launch(fixture: fixture, sequence: "unavailable", time: start + 60, language: language)
            app.tabBars.buttons[chat].tap()
            tap("chat.prompt.checkWatch", in: app)
            waitFor("voice.reply", containing: arabic ? "لم نحدّث خط الأساس" : "Its baseline was not changed", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 120, language: language)
            app.tabBars.buttons[chat].tap()
            tap("chat.prompt.checkWatch", in: app)
            waitFor("voice.reply", containing: "Senior Service Designer", in: app)
            let oneMatch = arabic ? "عُثر على وظيفة مطابقة جديدة في آخر فحص مكتمل."
                                 : "One new match found in the latest complete check."
            XCTAssertTrue(app.staticTexts["voice.reply"].label.contains(oneMatch))
            XCTAssertTrue(app.tabBars.buttons[chat].isSelected, "Checking a watch reports back in Chat")
            XCTAssertTrue(app.buttons["chat.openWatchedSearch"].exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "chat-watch-new-" + language
            attachment.lifetime = .keepAlways
            add(attachment)

            tap("chat.prompt.checkWatch", in: app)
            let empty = arabic ? "لا توجد وظائف مطابقة جديدة في آخر فحص مكتمل." : "No new matches in the latest complete check."
            waitFor("voice.reply", containing: empty, in: app)
            XCTAssertFalse(app.staticTexts["voice.reply"].label.contains("Senior Service Designer"))
            app.terminate()
        }
    }

    func testWatchedSearchIdentifiesItsEmployerInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let app = launch(fixture: UUID().uuidString, sequence: "ab", time: 1_800_000_000, language: language)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            let summary = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            XCTAssertTrue(summary.label.contains("Synthetic Harbor Research Studio"), summary.label)
            XCTAssertTrue(summary.label.contains(language == "ar" ? "تتم مراقبة هذا البحث" : "Watching this search"), summary.label)
            XCTAssertTrue(app.buttons["discovery.alerts.view"].exists)
            app.terminate()
        }
    }

    func testChatAndSearchShowTheSameAlertCooldownInBothLanguages() {
        let start: TimeInterval = 1_800_510_000
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let arabic = language == "ar"
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            let saved = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            app.terminate()

            app = launch(fixture: fixture, sequence: "quotaLimited", time: start + 1, language: language)
            let chat = app.tabBars.buttons[arabic ? "المحادثة" : "Chat"]
            XCTAssertTrue(chat.waitForExistence(timeout: 5) && chat.isHittable)
            chat.tap()
            let expected = arabic ? "حاول مجددًا بعد" : "Try again after"
            tap("chat.prompt.checkWatch", in: app)
            waitFor("voice.reply", containing: expected, in: app)
            let deadline = app.staticTexts["voice.reply"].label
            tap("chat.openWatchedSearch", in: app)
            tap("discovery.alerts.check", in: app)
            waitFor("discovery.alerts.manualStatus", containing: expected, in: app)
            XCTAssertEqual(app.staticTexts["discovery.alerts.manualStatus"].label, deadline,
                           "Both controls report the same service deadline")
            #if targetEnvironment(simulator)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "alert-cooldown-" + language
            screenshot.lifetime = .keepAlways
            add(screenshot)
            #endif
            app.terminate()
        }
    }

    func testTwoWatchedSearchesStaySeparateAndCanBeManagedInBothLanguages() {
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_350_000
            let arabic = language == "ar"
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language)
            tap("discovery.search", in: app)
            openAlerts(in: app)
            tap("discovery.alerts.enable", in: app)
            let initial = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(initial.waitForExistence(timeout: 8), "The original alert must be saved before adding another")

            let filters = app.buttons["discovery.editFilters"]
            XCTAssertTrue(filters.waitForExistence(timeout: 5) && filters.isHittable)
            filters.tap()
            let location = app.textFields["discovery.location"]
            reveal(location, in: app)
            location.tap()
            location.typeText("Toronto")
            let search = app.buttons["discovery.keyboardSearch"]
            XCTAssertTrue(search.waitForExistence(timeout: 5) && search.isHittable)
            search.tap()
            openAlerts(in: app)
            let addAlert = app.buttons["discovery.alerts.add"]
            reveal(addAlert, in: app)
            XCTAssertEqual(addAlert.label, arabic ? "تابع هذا البحث أيضًا" : "Watch this search too")
            addAlert.tap()

            let prefix = "discovery.alerts.watchedSummary."
            let toronto = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", prefix, "Toronto")
            let city = app.descendants(matching: .any).matching(toronto).firstMatch
            reveal(city, in: app)
            let suffix = String(city.identifier.dropFirst(prefix.count))
            XCTAssertNotNil(UUID(uuidString: suffix))
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "independent-job-alerts-" + language
            attachment.lifetime = .keepAlways
            add(attachment)

            tap("discovery.alerts.check." + suffix, in: app)
            waitFor("discovery.alerts.manualStatus." + suffix,
                    containing: arabic ? "لا توجد وظائف مطابقة جديدة" : "No new matches", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "ab", time: start + 1, language: language)
            openAlerts(in: app)
            let restoredCity = app.descendants(matching: .any).matching(toronto).firstMatch
            reveal(restoredCity, in: app)
            XCTAssertEqual(restoredCity.identifier, prefix + suffix)
            tap("discovery.alerts.disable." + suffix, in: app)
            let remaining = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            reveal(remaining, in: app)
            XCTAssertFalse(remaining.label.contains("Toronto"))
            XCTAssertFalse(restoredCity.exists)
            app.terminate()
        }
    }

    func testSavedAlertOpensNativeOpportunityDetailsInEnglishAndArabic() {
        let roleID = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_000_000
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60, language: language)
            waitFor("discovery.alerts.newCount", containing: language == "ar" ? "وظيفة مطابقة جديدة" : "One new match", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60,
                         language: language, openSavedAlert: true)
            let original = app.descendants(matching: .any).matching(identifier: "discovery.alert.role.\(roleID)").firstMatch
            XCTAssertTrue(original.waitForExistence(timeout: 15), "The saved alert must name its original role")
            let details = app.descendants(matching: .any).matching(identifier: "discovery.alert.detail.\(roleID)").firstMatch
            XCTAssertTrue(details.waitForExistence(timeout: 15), "A live advertised role must offer native details")
            reveal(details, in: app)
            XCTAssertTrue(details.isHittable, details.label)
            XCTAssertTrue(details.label.contains(language == "ar" ? "تفاصيل الفرصة" : "Opportunity details"), details.label)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "saved-alert-details-\(language)"
            attachment.lifetime = .keepAlways
            add(attachment)
            details.tap()
            XCTAssertTrue(app.navigationBars[language == "ar" ? "فرصة" : "Opportunity"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["Senior Service Designer"].exists)
            let save = app.buttons["discovery.saveOpportunity"]
            reveal(save, in: app)
            XCTAssertTrue(save.isEnabled && save.isHittable, "Save must be ready in native details")
            save.tap()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "discovery.saved").firstMatch.waitForExistence(timeout: 8),
                "A still-live advertised role can be saved locally from native details")
            app.terminate()
        }
    }

    func testChangingWorkspaceClearsOldWatch() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_100_000
        print("SEARCH_ALERT_SCOPE_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, connected: true)
        waitFor("discovery.alerts.status", containing: "cleared after changing workspaces", in: app)
        XCTAssertFalse(app.buttons["discovery.alerts.disable"].exists)
    }

    func testDeniedPermissionDoesNotStartWatch() {
        let fixture = UUID().uuidString
        print("SEARCH_ALERT_DENIED_FIXTURE=\(fixture)")
        let app = launch(fixture: fixture, sequence: "ab", time: 1_800_200_000, denied: true)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Notifications are off", in: app)
        XCTAssertFalse(app.buttons["discovery.alerts.disable"].exists)
        reveal(app.buttons["discovery.alerts.settings"], in: app)
    }

    func testPartialBoardWithNewLookingRoleDoesNotAlert() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_300_000
        print("SEARCH_ALERT_PARTIAL_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "ab", time: start + 6 * 60 * 60, partial: true)
        waitFor("discovery.alerts.status", containing: "No alert was sent", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60)
        waitFor("discovery.alerts.newCount", containing: "One new match", in: app)
    }

    func testConcurrentForegroundChecksPostOneSummary() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_400_000
        print("SEARCH_ALERT_PARALLEL_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, parallel: true)
        waitFor("discovery.alerts.newCount", containing: "One new match", in: app)
    }

    func testOneTimeNotificationFailureRetriesSameSummaryWithoutRepeating() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_500_000
        print("SEARCH_ALERT_RETRY_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, failOnce: true)
        waitFor("discovery.alerts.status", containing: "could not schedule the alert", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60, failOnce: true)
        waitFor("discovery.alerts.newCount", containing: "One new match", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "cb", time: start + 13 * 60 * 60, failOnce: true)
        waitFor("discovery.alerts.status", containing: "No new matches", in: app)
    }

    func testAcceptedAlertWithReportedFailureIsReconciledOnRetry() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_600_000
        print("SEARCH_ALERT_RECONCILE_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, acceptThenFailOnce: true)
        waitFor("discovery.alerts.status", containing: "could not schedule the alert", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60, acceptThenFailOnce: true)
        waitFor("discovery.alerts.newCount", containing: "One new match", in: app)
    }

    func testRestoringPermissionDoesNotReplayAnEarlierSummary() {
        let fixture = UUID().uuidString
        let start: TimeInterval = 1_800_700_000
        print("SEARCH_ALERT_PERMISSION_RESTORE_FIXTURE=\(fixture)")
        var app = launch(fixture: fixture, sequence: "ab", time: start)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Earlier matches will not trigger", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 3600, acceptThenFailOnce: true)
        waitFor("discovery.alerts.status", containing: "could not schedule the alert", in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 3600, denied: true)
        reveal(app.buttons["discovery.alerts.settings"], in: app)
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 8 * 3600)
        openAlerts(in: app)
        reveal(app.buttons["discovery.alerts.disable"], in: app)
        XCTAssertFalse(app.staticTexts["discovery.alerts.newCount"].exists, "A paused alert must not replay")
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 13 * 3600)
        waitFor("discovery.alerts.status", containing: "No new matches", in: app)
        XCTAssertFalse(app.staticTexts["discovery.alerts.newCount"].exists)
    }
}

#if CAREER_SYSTEM_INTENT_TESTS && canImport(AppIntentsTesting)
// Run on a runtime matching the Xcode SDK with CAREER_SYSTEM_INTENT_TESTS enabled.
import AppIntents
import AppIntentsTesting

final class CareerFinderSystemIntentTests: XCTestCase {
    @MainActor
    private func launchOfflineIntentHost() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["CAREER_UI_APPLICATION_AVAILABILITY"] = "disabled"
        app.launch()
        XCTAssertTrue(app.staticTexts["acceptance.offline"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    func testCountDueFollowUpsThroughShortcuts() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("System intent testing requires iOS 27.") }
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = UUID().uuidString
        app.launchEnvironment["CAREER_UI_APPLICATION_AVAILABILITY"] = "disabled"
        app.launchEnvironment["CAREER_UI_ORPHAN_RECORD"] = "1"
        app.launchEnvironment["CAREER_UI_DUE_FOLLOWUP"] = "today"
        app.launch()
        XCTAssertTrue(app.staticTexts["acceptance.offline"].waitForExistence(timeout: 15))
        let definitions = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")
        let intent = definitions.intents["CountDueFollowUpsIntent"].makeIntent()
        let result = try await intent.run()
        let count: Int = try result.value
        XCTAssertEqual(count, 1)
        let second: Int = try await intent.run().value
        XCTAssertEqual(second, count)
    }

    @MainActor
    func testSearchJobsThroughShortcuts() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("System intent testing requires iOS 27.") }
        _ = launchOfflineIntentHost()
        let definitions = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")

        let search = definitions.intents["SearchJobsIntent"].makeIntent(role: "Interface designer", city: "Remote")
        let first: Int = try await search.run().value
        XCTAssertEqual(first, 1, "The shortcut should return the verified total from its offline acceptance source.")
        let repeated: Int = try await search.run().value
        XCTAssertEqual(repeated, first, "Repeated runs should return the same deterministic count.")
    }

    @MainActor
    func testSiriSearchSchemaAcceptsValidCriteria() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("The in-app search schema requires iOS 27.") }
        _ = launchOfflineIntentHost()
        let intent = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")
            .intents["SearchInCareerFinderIntent"]
            .makeIntent(criteria: StringSearchCriteria(term: "Interface designer"))
        _ = try await intent.run()
    }

    @MainActor
    func testPostingAnalysisThroughShortcutsReturnsOnlySourceText() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("System intent testing requires iOS 27.") }
        _ = launchOfflineIntentHost()
        for posting in [
            "Responsibilities include quality checks and clear handovers.\nA degree is optional.\nExperience with CAD is required.",
            "تشمل المهام مراجعة تقارير الجودة.\nيُفضّل وجود خبرة في التحليل."
        ] {
            let intent = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")
                .intents["AnalyzeJobPostingIntent"].makeIntent(postingText: posting)
            let excerpts: String = try await intent.run().value
            let lines = excerpts.split(separator: "\n")
            XCTAssertFalse(lines.isEmpty)
            XCTAssertLessThanOrEqual(lines.count, 3)
            XCTAssertTrue(lines.allSatisfy { posting.contains($0) }, "The intent must return verbatim posting excerpts.")
        }
    }

    @MainActor
    func testEmptyPostingAnalysisExplainsMissingText() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("System intent testing requires iOS 27.") }
        _ = launchOfflineIntentHost()
        let intent = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")
            .intents["AnalyzeJobPostingIntent"].makeIntent(postingText: " \n\t")
        do {
            let _: String = try await intent.run().value
            XCTFail("Empty posting text must not produce a successful analysis.")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Paste some job-posting text"),
                "Expected the missing-text failure, got: \(error.localizedDescription)")
        }
    }

    @MainActor
    func testWatchedSearchWithoutSavedWatchThrowsInsteadOfReturningZero() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("System intent testing requires iOS 27.") }
        _ = launchOfflineIntentHost()
        let definitions = IntentDefinitions(bundleIdentifier: "com.ahmadalayed.career")
        let intent = definitions.intents["CheckWatchedSearchIntent"].makeIntent()
        do {
            let _: Int = try await intent.run().value
            XCTFail("No saved watch must not become a successful zero-new-jobs result.")
        } catch {
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("watched search"),
                "Expected the localized missing-watch failure, got: \(error.localizedDescription)")
        }
    }
}
#endif
