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
                        largeText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US",
                               "-career.display.language.acceptance.\(fixture)", language]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixture
        app.launchEnvironment["CAREER_UI_DISCOVERY_SEQUENCE"] = sequence
        app.launchEnvironment["CAREER_UI_SEARCH_ALERT_NOW"] = String(Int(time))
        if connected { app.launchEnvironment["CAREER_UI_APPLICATION_AVAILABILITY"] = "disabled" }
        if denied { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PERMISSION"] = "denied" }
        if partial { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PARTIAL"] = "1" }
        if parallel { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_PARALLEL_CHECKS"] = "1" }
        if failOnce { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_FAIL_ONCE"] = "1" }
        if acceptThenFailOnce { app.launchEnvironment["CAREER_UI_SEARCH_ALERT_ACCEPT_THEN_FAIL_ONCE"] = "1" }
        app.launch()
        XCTAssertTrue(app.staticTexts["acceptance.offline"].waitForExistence(timeout: 15))
        let search = app.tabBars.buttons[language == "ar" ? "البحث" : "Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<16 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "Expected control must be reachable")
    }

    private func tap(_ identifier: String, in app: XCUIApplication) {
        let element = app.buttons[identifier]
        reveal(element, in: app)
        element.tap()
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
        tap("discovery.alerts.shortcut", in: app)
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

    func testWatchedSearchStaysReachableAtLargestTextInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let app = launch(fixture: UUID().uuidString, sequence: "ab", time: 1_800_000_000, language: language, largeText: true)
            let keywords = app.descendants(matching: .any).matching(identifier: "discovery.keywords.caption").firstMatch
            reveal(keywords, in: app)
            XCTAssertTrue(keywords.isHittable, keywords.label)
            XCTAssertTrue(keywords.label.contains(language == "ar" ? "المسمى الوظيفي أو كلمة مفتاحية" : "Job title or keyword"), keywords.label)
            let location = app.descendants(matching: .any).matching(identifier: "discovery.location.caption").firstMatch
            reveal(location, in: app)
            XCTAssertTrue(location.isHittable, location.label)
            XCTAssertTrue(location.label.contains(language == "ar" ? "نص الموقع (اختياري)" : "Location text (optional)"), location.label)
            let remote = app.descendants(matching: .any).matching(identifier: "discovery.remote").firstMatch
            reveal(remote, in: app)
            XCTAssertTrue(remote.isHittable, remote.label)
            XCTAssertTrue(remote.label.contains(language == "ar" ? "وظائف عن بُعد فقط" : "Remote roles only"), remote.label)
            let boards = app.buttons["discovery.chooseBoards"]
            reveal(boards, in: app)
            XCTAssertTrue(boards.isHittable, boards.label)
            XCTAssertTrue(boards.label.contains(language == "ar" ? "صفحات وظائف جهات العمل · مجموعة مقترحة" : "Employer boards · suggested selection"), boards.label)
            boards.tap()
            let suggested = app.buttons["discovery.suggestedBoards"]
            XCTAssertTrue(suggested.waitForExistence(timeout: 8), suggested.label)
            reveal(suggested, in: app)
            XCTAssertTrue(suggested.isHittable, suggested.label)
            XCTAssertTrue(suggested.label.contains(language == "ar" ? "استخدام الصفحات المقترحة" : "Use suggested boards"), suggested.label)
            let limit = app.descendants(matching: .any).matching(identifier: "discovery.boardLimit").firstMatch
            reveal(limit, in: app)
            XCTAssertTrue(limit.isHittable, limit.label)
            XCTAssertTrue(limit.label.contains(language == "ar" ? "اختر حتى أربع صفحات بدلًا من الاقتراحات." : "Select up to four boards"), limit.label)
            let choice = app.buttons["discovery.boardChoice.lever:global:synthetic-harbor-research"]
            let choiceDeadline = Date().addingTimeInterval(18)
            while Date() < choiceDeadline {
                if choice.exists && choice.label.contains("Synthetic Harbor Research Studio") { break }
                if !choice.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(choice, in: app)
            XCTAssertTrue(choice.isHittable, choice.label)
            XCTAssertTrue(choice.label.contains("Synthetic Harbor Research Studio"), choice.label)
            XCTAssertTrue(choice.label.contains(language == "ar" ? "صفحة وظائف Lever" : "Lever board"), choice.label)
            XCTAssertEqual(String(describing: choice.value ?? ""), language == "ar" ? "محدد" : "Selected", "The suggested board is the one a watch will use")
            choice.tap()
            XCTAssertEqual(String(describing: choice.value ?? ""), language == "ar" ? "محدد" : "Selected", "The only suggestion stays selected")
            XCTAssertTrue(suggested.label.contains(language == "ar" ? "استخدام الصفحات المقترحة" : "Use suggested boards"), suggested.label)
            let boardURL = app.descendants(matching: .any).matching(identifier: "discovery.boardURL.caption").firstMatch
            reveal(boardURL, in: app)
            XCTAssertTrue(boardURL.isHittable, boardURL.label)
            XCTAssertTrue(boardURL.label.contains(language == "ar" ? "رابط صفحة الوظائف العامة لجهة العمل" : "Public employer board URL"), boardURL.label)
            let paste = app.descendants(matching: .any).matching(identifier: "discovery.boardPaste").firstMatch
            reveal(paste, in: app)
            XCTAssertTrue(paste.isHittable, paste.label)
            XCTAssertTrue(paste.label.contains(language == "ar" ? "ألصق رابط صفحة التوظيف أو إعلان الوظيفة" : "Paste a Greenhouse or Lever board"), paste.label)
            let done = app.navigationBars.buttons[language == "ar" ? "تم" : "Done"]
            XCTAssertTrue(done.waitForExistence(timeout: 8), done.label)
            done.tap()
            let privacy = app.descendants(matching: .any).matching(identifier: "discovery.searchPrivacy").firstMatch
            reveal(privacy, in: app)
            XCTAssertTrue(privacy.isHittable, privacy.label)
            XCTAssertTrue(privacy.label.contains(language == "ar" ? "يرسل البحث هذه الكلمات والصفحات المختارة فقط" : "Search sends only these words and board choices"), privacy.label)
            let linkedIn = app.descendants(matching: .any).matching(identifier: "discovery.linkedin").firstMatch
            reveal(linkedIn, in: app)
            XCTAssertTrue(linkedIn.isHittable, linkedIn.label)
            XCTAssertTrue(linkedIn.label.contains(language == "ar" ? "البحث في LinkedIn" : "Search LinkedIn"), linkedIn.label)
            let linkedInNote = app.descendants(matching: .any).matching(identifier: "discovery.linkedinPrivacy").firstMatch
            reveal(linkedInNote, in: app)
            XCTAssertTrue(linkedInNote.isHittable, linkedInNote.label)
            XCTAssertTrue(linkedInNote.label.contains(language == "ar" ? "يفتح LinkedIn باستخدام كلماتك المفتاحية" : "Opens LinkedIn with only your keyword"), linkedInNote.label)
            let search = app.buttons["discovery.search"]
            for _ in 0..<16 {
                if search.exists && search.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(search.isHittable, search.label)
            XCTAssertTrue(search.label.contains(language == "ar" ? "البحث عن وظائف" : "Search jobs"), search.label)
            search.tap()
            let searchAgain = app.buttons["discovery.search"]
            for _ in 0..<16 {
                if searchAgain.exists && searchAgain.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(searchAgain.isHittable, searchAgain.label)
            searchAgain.tap()
            let fresh = app.descendants(matching: .any).matching(identifier: "discovery.newSince").firstMatch
            reveal(fresh, in: app)
            XCTAssertTrue(fresh.isHittable, fresh.label)
            XCTAssertTrue(fresh.label.contains(language == "ar" ? "الجديد منذ بحثي السابق" : "New since my last search"), fresh.label)
            let coverage = app.descendants(matching: .any).matching(identifier: "discovery.coverage").firstMatch
            reveal(coverage, in: app)
            XCTAssertTrue(coverage.isHittable, coverage.label)
            XCTAssertTrue(coverage.label.contains(language == "ar" ? "نطاق جهات العمل وحداثة النتائج" : "Employer coverage and freshness"), coverage.label)
            coverage.tap()
            let board = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.coverage.board.")).firstMatch
            reveal(board, in: app)
            XCTAssertTrue(board.isHittable, board.label)
            XCTAssertTrue(board.label.contains("Synthetic Harbor Research Studio"), board.label)
            XCTAssertTrue(board.label.contains(language == "ar" ? "تم جلبها لهذا البحث" : "Fetched for this search"), board.label)
            let heading = app.descendants(matching: .any).matching(identifier: "discovery.alerts.heading").firstMatch
            reveal(heading, in: app)
            XCTAssertTrue(heading.isHittable, heading.label)
            XCTAssertTrue(heading.label.contains(language == "ar" ? "تنبيهات الوظائف الجديدة" : "New job alerts"), heading.label)
            let enable = app.buttons["discovery.alerts.enable"]
            reveal(enable, in: app)
            XCTAssertTrue(enable.isHittable, enable.label)
            XCTAssertTrue(enable.label.contains(language == "ar" ? "نبّهني بالوظائف المطابقة الجديدة" : "Notify me about new matches"), enable.label)
            enable.tap()
            let shortcut = app.buttons["discovery.alerts.shortcut"]
            XCTAssertTrue(shortcut.waitForExistence(timeout: 8), shortcut.label)
            XCTAssertTrue(shortcut.isHittable, shortcut.label)
            XCTAssertTrue(shortcut.label.contains(language == "ar" ? "تنبيهات الوظائف الجديدة" : "New job alerts"), shortcut.label)
            let summary = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            reveal(summary, in: app)
            XCTAssertTrue(summary.isHittable, summary.label)
            XCTAssertTrue(summary.label.contains("Synthetic Harbor Research Studio"), summary.label)
            XCTAssertTrue(summary.label.contains(language == "ar" ? "تتم مراقبة هذا البحث" : "Watching this search"), summary.label)
            let view = app.buttons["discovery.alerts.view"]
            reveal(view, in: app)
            XCTAssertTrue(view.isHittable, view.label)
            XCTAssertTrue(view.label.contains(language == "ar" ? "عرض البحث الذي تراقبه" : "View watched search"), view.label)
            let stop = app.buttons["discovery.alerts.disable"]
            reveal(stop, in: app)
            XCTAssertTrue(stop.isHittable, stop.label)
            XCTAssertTrue(stop.label.contains(language == "ar" ? "إيقاف المراقبة" : "Stop watching"), stop.label)
            let schedule = app.descendants(matching: .any).matching(identifier: "discovery.alerts.schedule").firstMatch
            reveal(schedule, in: app)
            XCTAssertTrue(schedule.isHittable, schedule.label)
            XCTAssertTrue(schedule.label.contains(language == "ar" ? "بعد نحو ست ساعات" : "about every six hours"), schedule.label)
            app.terminate()
        }
    }

    func testReplacingTheWatchedSearchStaysReachableAtLargestTextInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let app = launch(fixture: UUID().uuidString, sequence: "ab", time: 1_800_000_000, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            let summary = app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            let field = app.textFields["discovery.keywords"]
            for _ in 0..<16 {
                if field.exists && field.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(field.isHittable, field.label)
            field.tap()
            let keyboardSearch = app.buttons["discovery.keyboardSearch"]
            let keyboardDone = app.buttons["discovery.keyboardDone"]
            if keyboardSearch.waitForExistence(timeout: 4) {
                XCTAssertTrue(keyboardSearch.isHittable, keyboardSearch.label)
                XCTAssertTrue(keyboardSearch.label.contains(language == "ar" ? "البحث عن وظائف" : "Search jobs"), keyboardSearch.label)
                XCTAssertTrue(keyboardDone.isHittable, keyboardDone.label)
                XCTAssertTrue(keyboardDone.label.contains(language == "ar" ? "انتهيت من الكتابة" : "Done typing"), keyboardDone.label)
                field.typeText("synthetic-switch")
                keyboardSearch.tap()
            } else {
                field.typeText("synthetic-switch")
                tap("discovery.search", in: app)
            }
            let previous = language == "ar" ? "تتم مراقبة بحث سابق" : "Watching a previous search"
            let deadline = Date().addingTimeInterval(18)
            while Date() < deadline {
                if summary.exists && summary.label.contains(previous) { break }
                if !summary.exists || !summary.isHittable { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(summary, in: app)
            XCTAssertTrue(summary.isHittable, summary.label)
            XCTAssertTrue(summary.label.contains(previous), summary.label)
            let replace = app.buttons["discovery.alerts.replace"]
            reveal(replace, in: app)
            XCTAssertTrue(replace.isHittable, replace.label)
            XCTAssertTrue(replace.label.contains(language == "ar" ? "راقب هذه النتائج بدلاً منها" : "Watch these results instead"), replace.label)
            replace.tap()
            let current = language == "ar" ? "تتم مراقبة هذا البحث" : "Watching this search"
            let replaced = Date().addingTimeInterval(18)
            while Date() < replaced {
                if summary.exists && summary.label.contains(current) { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            XCTAssertTrue(summary.label.contains(current), summary.label)
            XCTAssertFalse(summary.label.contains(previous), summary.label)
            app.terminate()
        }
    }

    func testOpenedAlertKeepsShowAllReachableAtLargestTextInEnglishAndArabic() {
        let role = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        let earlier = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000102"
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_000_000
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar" ? "لن تُرسل تنبيهات للوظائف التي ظهرت سابقاً" : "Earlier matches will not trigger", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 7 * 60 * 60, language: language, largeText: true)
            waitFor("discovery.alerts.newCount", containing: language == "ar" ? "وظيفة مطابقة جديدة" : "One new match", in: app)
            tap("discovery.alerts.view", in: app)
            let review = app.buttons["discovery.currentSearchApply"]
            for _ in 0..<16 {
                if review.exists && review.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(review.isHittable, review.label)
            XCTAssertTrue(review.label.contains(language == "ar" ? "مراجعة التطابقات المعروضة" : "Review shown matches"), review.label)
            review.tap()
            let scope = app.descendants(matching: .any).matching(identifier: "discovery.currentSearchApply.scope").firstMatch
            let scopeDeadline = Date().addingTimeInterval(18)
            while Date() < scopeDeadline {
                if scope.exists && scope.label.contains(language == "ar" ? "التطابقات المعروضة فقط هي المضمّنة." : "Only the shown matches are included.") { break }
                if !scope.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(scope, in: app)
            XCTAssertTrue(scope.isHittable, scope.label)
            XCTAssertTrue(scope.label.contains(language == "ar" ? "التطابقات المعروضة فقط هي المضمّنة." : "Only the shown matches are included."), scope.label)
            let notice = app.descendants(matching: .any).matching(identifier: "discovery.currentSearchApply.manualNotice").firstMatch
            reveal(notice, in: app)
            XCTAssertTrue(notice.isHittable, notice.label)
            XCTAssertTrue(notice.label.contains(language == "ar" ? "لا توجد جهة توظيف متصلة تتيح التقديم التلقائي حاليًا." : "No verified Auto Apply connection is active."), notice.label)
            let employer = app.descendants(matching: .any).matching(identifier: "discovery.currentSearchApply.employer.\(role)").firstMatch
            reveal(employer, in: app)
            XCTAssertTrue(employer.isHittable, employer.label)
            XCTAssertTrue(employer.label.contains("Senior Service Designer"), employer.label)
            XCTAssertTrue(employer.label.contains("Synthetic Harbor Research Studio"), employer.label)
            let back = app.navigationBars.buttons[language == "ar" ? "البحث عن وظائف" : "Search jobs"]
            XCTAssertTrue(back.waitForExistence(timeout: 8), back.label)
            back.tap()
            let shownCount = app.descendants(matching: .any).matching(identifier: "discovery.results.heading").firstMatch
            for _ in 0..<16 {
                if shownCount.exists && shownCount.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(shownCount.isHittable, shownCount.label)
            XCTAssertTrue(shownCount.label.contains(language == "ar" ? "المعروض" : "shown"), shownCount.label)
            let showAll = app.buttons["discovery.alert.showAll"]
            for _ in 0..<16 {
                if showAll.exists && showAll.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(showAll.isHittable, showAll.label)
            XCTAssertTrue(showAll.label.contains(language == "ar" ? "عرض كل النتائج" : "Show all results"), showAll.label)
            let newOnly = app.buttons["discovery.newOnly"]
            for _ in 0..<12 {
                if newOnly.exists && newOnly.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(newOnly.isHittable, newOnly.label)
            XCTAssertTrue(newOnly.label.contains(language == "ar" ? "الجديد فقط" : "New only"), newOnly.label)
            XCTAssertFalse(newOnly.isEnabled, "New only stays off while the watched matches are shown")
            let remembered = app.descendants(matching: .any).matching(identifier: "discovery.job.\(role)").firstMatch
            for _ in 0..<16 {
                if remembered.exists && remembered.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(remembered.isHittable, remembered.label)
            XCTAssertTrue(remembered.label.contains("Senior Service Designer"), remembered.label)
            XCTAssertTrue(remembered.label.contains("Synthetic Harbor Research Studio"), remembered.label)
            XCTAssertTrue(remembered.label.contains(language == "ar" ? "جديدة في هذا البحث" : "New to this search"), remembered.label)
            XCTAssertTrue(remembered.label.contains(language == "ar" ? "عُثر على إشارة للعمل عن بُعد" : "Remote wording found"), remembered.label)
            remembered.tap()
            let detailTitle = language == "ar" ? "فرصة" : "Opportunity"
            XCTAssertTrue(app.navigationBars[detailTitle].waitForExistence(timeout: 8))
            let remote = app.descendants(matching: .any).matching(identifier: "discovery.job.remoteConfirm").firstMatch
            reveal(remote, in: app)
            XCTAssertTrue(remote.isHittable, remote.label)
            XCTAssertTrue(remote.label.contains(language == "ar" ? "تأكد من المواقع المسموح بها" : "confirm eligible locations"), remote.label)
            let posting = app.descendants(matching: .any).matching(identifier: "discovery.job.openPosting").firstMatch
            reveal(posting, in: app)
            XCTAssertTrue(posting.isHittable, posting.label)
            XCTAssertTrue(posting.label.contains(language == "ar" ? "فتح إعلان جهة العمل" : "Open employer posting"), posting.label)
            let share = app.descendants(matching: .any).matching(identifier: "jobShare.disclosure").firstMatch
            reveal(share, in: app)
            XCTAssertTrue(share.isHittable, share.label)
            XCTAssertTrue(share.label.contains(language == "ar" ? "مشاركة الوظيفة مع صديق" : "Share job with a friend"), share.label)
            let notice = app.descendants(matching: .any).matching(identifier: "discovery.job.saveNotice").firstMatch
            reveal(notice, in: app)
            XCTAssertTrue(notice.isHittable, notice.label)
            XCTAssertTrue(notice.label.contains(language == "ar" ? "ينسخ الحفظ هذا الرابط العام" : "Saving copies this public link"), notice.label)
            let sourceHeading = app.descendants(matching: .any).matching(identifier: "discovery.job.sourceHeading").firstMatch
            reveal(sourceHeading, in: app)
            XCTAssertTrue(sourceHeading.isHittable, sourceHeading.label)
            XCTAssertTrue(sourceHeading.label.contains(language == "ar" ? "المصدر وحداثة المعلومات" : "Source and freshness"), sourceHeading.label)
            let board = app.descendants(matching: .any).matching(identifier: "discovery.job.employerBoard").firstMatch
            reveal(board, in: app)
            XCTAssertTrue(board.isHittable, board.label)
            XCTAssertTrue(board.label.contains(language == "ar" ? "صفحة وظائف جهة العمل" : "Employer board"), board.label)
            XCTAssertTrue(board.label.contains("Synthetic Harbor Research Studio"), board.label)
            app.navigationBars[detailTitle].buttons.firstMatch.tap()
            for _ in 0..<16 {
                if showAll.exists && showAll.isHittable { break }
                app.swipeDown()
            }
            showAll.tap()
            for _ in 0..<12 {
                if newOnly.exists && newOnly.isHittable { break }
                app.swipeDown()
            }
            XCTAssertTrue(newOnly.isHittable, newOnly.label)
            XCTAssertTrue(newOnly.isEnabled, "New only applies again after the watched matches are cleared")
            let prior = app.descendants(matching: .any).matching(identifier: "discovery.job.\(earlier)").firstMatch
            for _ in 0..<16 {
                if prior.exists { break }
                app.swipeUp()
            }
            XCTAssertTrue(prior.waitForExistence(timeout: 8), "Show all results must restore the other role")
            XCTAssertTrue(remembered.exists)
            app.terminate()
        }
    }

    func testChangingWorkspaceClearsOldWatch() {
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_100_000
            print("SEARCH_ALERT_SCOPE_FIXTURE=\(fixture)")
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar" ? "لن تُرسل تنبيهات للوظائف التي ظهرت سابقاً" : "Earlier matches will not trigger", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, connected: true, language: language, largeText: true)
            let status = app.descendants(matching: .any).matching(identifier: "discovery.alerts.status").firstMatch
            let cleared = language == "ar" ? "مُسحت مراقبة تنبيهات البحث السابقة بعد تغيير مساحة العمل." : "cleared after changing workspaces"
            let deadline = Date().addingTimeInterval(18)
            while Date() < deadline {
                if status.exists && status.label.contains(cleared) { break }
                if !status.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(status, in: app)
            XCTAssertTrue(status.isHittable, status.label)
            XCTAssertTrue(status.label.contains(cleared), status.label)
            XCTAssertFalse(app.buttons["discovery.alerts.disable"].exists, "The previous workspace watch is gone")
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "discovery.alerts.watchedSummary").firstMatch.exists,
                           "The cleared watch no longer describes an employer")
            let needsSearch = app.descendants(matching: .any).matching(identifier: "discovery.alerts.needsSearch").firstMatch
            reveal(needsSearch, in: app)
            XCTAssertTrue(needsSearch.isHittable, needsSearch.label)
            XCTAssertTrue(needsSearch.label.contains(language == "ar" ? "أكمل بحثاً ناجحاً قبل تفعيل تنبيهات الوظائف." : "Complete a successful search before turning on job alerts."), needsSearch.label)
            app.terminate()
        }
    }

    func testDeniedPermissionDoesNotStartWatch() {
        let fixture = UUID().uuidString
        print("SEARCH_ALERT_DENIED_FIXTURE=\(fixture)")
        let app = launch(fixture: fixture, sequence: "ab", time: 1_800_200_000, denied: true)
        tap("discovery.search", in: app)
        tap("discovery.alerts.enable", in: app)
        waitFor("discovery.alerts.status", containing: "Notifications are off", in: app)
        XCTAssertFalse(app.buttons["discovery.alerts.disable"].exists)
        XCTAssertTrue(app.buttons["discovery.alerts.settings"].exists)
    }

    func testDeniedOptInStaysReachableAtLargestTextInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let app = launch(fixture: UUID().uuidString, sequence: "ab", time: 1_800_200_000, denied: true, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar"
                ? "الإشعارات متوقفة. فعّلها في إعدادات iPhone لمراقبة بحث."
                : "Notifications are off", in: app)
            XCTAssertFalse(app.buttons["discovery.alerts.disable"].exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "discovery.alerts.paused").firstMatch.exists,
                           "A refused opt-in has no watch to pause")
            let settings = app.buttons["discovery.alerts.settings"]
            reveal(settings, in: app)
            XCTAssertTrue(settings.isHittable, settings.label)
            XCTAssertTrue(settings.label.contains(language == "ar" ? "فتح إعدادات iPhone" : "Open iPhone Settings"), settings.label)
            app.terminate()
        }
    }

    func testPausedWatchStaysReachableAtLargestTextInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_200_000
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar" ? "لن تُرسل تنبيهات للوظائف التي ظهرت سابقاً" : "Earlier matches will not trigger", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "ab", time: start + 60, denied: true, language: language, largeText: true)
            let paused = app.descendants(matching: .any).matching(identifier: "discovery.alerts.paused").firstMatch
            let deadline = Date().addingTimeInterval(18)
            while Date() < deadline {
                if paused.exists && paused.label.contains(language == "ar" ? "توقفت مراقبة هذا البحث مؤقتاً" : "This watch is paused.") { break }
                if !paused.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(paused, in: app)
            XCTAssertTrue(paused.isHittable, paused.label)
            XCTAssertTrue(paused.label.contains(language == "ar" ? "الإشعارات متوقفة في إعدادات iPhone. توقفت مراقبة هذا البحث مؤقتاً." : "Notifications are off in iPhone Settings. This watch is paused."), paused.label)
            XCTAssertTrue(app.buttons["discovery.alerts.disable"].exists, "The paused watch remains installed")
            let settings = app.buttons["discovery.alerts.settings"]
            reveal(settings, in: app)
            XCTAssertTrue(settings.isHittable, settings.label)
            XCTAssertTrue(settings.label.contains(language == "ar" ? "فتح إعدادات iPhone" : "Open iPhone Settings"), settings.label)
            app.terminate()
        }
    }

    func testFailedWatchCheckStaysReachableAtLargestTextInEnglishAndArabic() {
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_300_000
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar" ? "لن تُرسل تنبيهات للوظائف التي ظهرت سابقاً" : "Earlier matches will not trigger", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "unavailable", time: start + 6 * 60 * 60, language: language, largeText: true)
            let status = app.descendants(matching: .any).matching(identifier: "discovery.alerts.status").firstMatch
            let expected = language == "ar" ? "تعذر فحص لوحات الوظائف التي تراقبها بالكامل. لم يُرسل أي تنبيه." : "No alert was sent"
            let deadline = Date().addingTimeInterval(18)
            while Date() < deadline {
                if status.exists && status.label.contains(expected) { break }
                if !status.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(status, in: app)
            XCTAssertTrue(status.isHittable, status.label)
            XCTAssertTrue(status.label.contains(expected), status.label)
            let stop = app.buttons["discovery.alerts.disable"]
            reveal(stop, in: app)
            XCTAssertTrue(stop.isHittable, stop.label)
            XCTAssertTrue(stop.label.contains(language == "ar" ? "إيقاف المراقبة" : "Stop watching"), stop.label)
            app.terminate()
        }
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

    func testFailedScheduleKeepsTheMatchReachableAtLargestTextInEnglishAndArabic() {
        let role = "lever:global:synthetic-harbor-research:10000000-0000-4000-8000-000000000103"
        for language in ["en", "ar"] {
            let fixture = UUID().uuidString
            let start: TimeInterval = 1_800_500_000
            var app = launch(fixture: fixture, sequence: "ab", time: start, language: language, largeText: true)
            tap("discovery.search", in: app)
            tap("discovery.alerts.enable", in: app)
            waitFor("discovery.alerts.status", containing: language == "ar" ? "لن تُرسل تنبيهات للوظائف التي ظهرت سابقاً" : "Earlier matches will not trigger", in: app)
            app.terminate()

            app = launch(fixture: fixture, sequence: "bc", time: start + 6 * 60 * 60, failOnce: true, language: language, largeText: true)
            let status = app.descendants(matching: .any).matching(identifier: "discovery.alerts.status").firstMatch
            let expected = language == "ar" ? "عُثر على وظائف مطابقة جديدة، لكن iPhone لم يتمكن من جدولة التنبيه." : "could not schedule the alert"
            let deadline = Date().addingTimeInterval(18)
            while Date() < deadline {
                if status.exists && status.label.contains(expected) { break }
                if !status.exists { app.swipeUp() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(status, in: app)
            XCTAssertTrue(status.isHittable, status.label)
            XCTAssertTrue(status.label.contains(expected), status.label)
            let view = app.buttons["discovery.alerts.view"]
            reveal(view, in: app)
            XCTAssertTrue(view.isHittable, view.label)
            XCTAssertTrue(view.label.contains(language == "ar" ? "عرض البحث الذي تراقبه" : "View watched search"), view.label)
            view.tap()
            let remembered = app.descendants(matching: .any).matching(identifier: "discovery.job.\(role)").firstMatch
            reveal(remembered, in: app)
            XCTAssertTrue(remembered.isHittable, remembered.label)
            XCTAssertTrue(remembered.label.contains("Senior Service Designer"), remembered.label)
            remembered.tap()
            let save = app.buttons["discovery.saveOpportunity"]
            reveal(save, in: app)
            XCTAssertTrue(save.isHittable, save.label)
            XCTAssertTrue(save.label.contains(language == "ar" ? "حفظ الفرصة" : "Save opportunity"), save.label)
            save.tap()
            let saved = app.descendants(matching: .any).matching(identifier: "discovery.saved").firstMatch
            let savedDeadline = Date().addingTimeInterval(18)
            let savedText = language == "ar" ? "محفوظة لمراجعة التقديم" : "Saved for application review"
            while Date() < savedDeadline {
                if saved.exists && saved.label.contains(savedText) { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(saved, in: app)
            XCTAssertTrue(saved.isHittable, saved.label)
            XCTAssertTrue(saved.label.contains(savedText), saved.label)
            let track = app.descendants(matching: .any).matching(identifier: "discovery.trackOpportunity").firstMatch
            reveal(track, in: app)
            XCTAssertTrue(track.isHittable, track.label)
            XCTAssertTrue(track.label.contains(language == "ar" ? "متابعة هذه الفرصة" : "Track this opportunity"), track.label)
            track.tap()
            let posting = app.descendants(matching: .any).matching(identifier: "saved.openPosting").firstMatch
            let postingDeadline = Date().addingTimeInterval(18)
            while Date() < postingDeadline {
                if posting.exists { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            reveal(posting, in: app)
            XCTAssertTrue(posting.isHittable, posting.label)
            XCTAssertTrue(posting.label.contains(language == "ar" ? "فتح إعلان جهة العمل" : "Open employer posting"), posting.label)
            let notice = app.descendants(matching: .any).matching(identifier: "saved.submissionNotice").firstMatch
            reveal(notice, in: app)
            XCTAssertTrue(notice.isHittable, notice.label)
            XCTAssertTrue(notice.label.contains(language == "ar" ? "لا يُحتسب إرسال طلب" : "never counts as a submission"), notice.label)
            let record = app.buttons["record.edit"]
            reveal(record, in: app)
            XCTAssertTrue(record.isHittable, record.label)
            XCTAssertTrue(record.label.contains(language == "ar" ? "إضافة سجل تقديمك" : "Add your application record"), record.label)
            let remove = app.buttons["saved.removeLink"]
            reveal(remove, in: app)
            XCTAssertTrue(remove.isHittable, remove.label)
            XCTAssertTrue(remove.label.contains(language == "ar" ? "إزالة الرابط المحفوظ" : "Remove saved link"), remove.label)
            app.terminate()
        }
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
        tap("discovery.alerts.shortcut", in: app)
        reveal(app.buttons["discovery.alerts.disable"], in: app)
        XCTAssertFalse(app.staticTexts["discovery.alerts.newCount"].exists, "A paused alert must not replay")
        app.terminate()

        app = launch(fixture: fixture, sequence: "bc", time: start + 13 * 3600)
        waitFor("discovery.alerts.status", containing: "No new matches", in: app)
        XCTAssertFalse(app.staticTexts["discovery.alerts.newCount"].exists)
    }
}
