import XCTest
import UIKit

/// Opt-in Files-provider journey with synthetic PDFs staged by the host script.
/// This uses the normal profile editor and system document picker; no live service is called.
@MainActor
final class CareerFinderCVReaderUITests: ApplicationHistoryUITestCase {
    private var filesFolder = ""

    private func configure(_ language: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["CAREER_CV_READER_FILES_FOLDER"],
              folder.hasPrefix("Career Finder CV QA "), folder.count < 80 else {
            throw XCTSkip("Stage the synthetic PDFs in the simulator Files provider first")
        }
        self.language = language
        phase = "cv-reader"
        fixtureID = UUID().uuidString
        filesFolder = folder
    }

    private func openProfile(_ app: XCUIApplication, fromHome: Bool = false) throws {
        modalNavigationTitle = nil
        try tap(item(fromHome ? "home.applicationProfile" : "applications.profile", app: app), app: app)
        modalNavigationTitle = localized("Application profile", "ملف التقديم")
        try wait("The normal profile editor opens", app: app) {
            navigationBars(modalNavigationTitle!, app: app).count == 1
                && item("application.firstName", app: app).exists
        }
    }

    private func launchIsolatedGuest(currentSearch: Bool = false, cvCoverage: String? = nil,
                                     contentSize: String = "UICTContentSizeCategoryL") throws -> XCUIApplication {
        modalNavigationTitle = nil
        let app = XCUIApplication()
        let locale = language == "ar" ? ("ar", "ar_JO") : ("en", "en_US")
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(locale.0))", "-AppleLocale", locale.1,
            "-UIPreferredContentSizeCategoryName", contentSize]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        if currentSearch { app.launchEnvironment["CAREER_UI_CURRENT_SEARCH_APPLY"] = "cv-file-verification" }
        if let cvCoverage { app.launchEnvironment["CAREER_UI_CV_COVERAGE"] = cvCoverage }
        if cvCoverage == "card-terms" {
            app.launchEnvironment["CAREER_UI_CARD_TERMS_JSON"] = try XCTUnwrap(
                ProcessInfo.processInfo.environment["CAREER_UI_CARD_TERMS_JSON"], "Stage the public-metadata card fixtures")
        }
        app.launch()
        try wait("The fresh guest uses isolated offline acceptance", app: app, timeout: 15) {
            item("acceptance.offline", app: app).exists
        }
        if currentSearch { try tab("Search", "البحث", app: app) }
        else if cvCoverage == nil { try tab("Apply", "التقديم", app: app) }
        return app
    }

    private func selectPDF(_ filename: String, app: XCUIApplication, existingCV: String? = nil,
                           pickerAlreadyOpen: Bool = false, forward: Bool = true) throws {
        if !pickerAlreadyOpen {
            let choose = item(existingCV == nil ? "application.resume.picker" : "profile.linkedinPDF", app: app)
            try tap(choose, app: app, forward: forward)
        }
        try chooseFileInFiles(filename, app: app)
        let files = app.navigationBars.matching(identifier: "FullDocumentManagerViewControllerNavigationBar").element
        try wait("The Files picker returns to the profile", app: app, timeout: 20) {
            !files.exists && navigationBars(modalNavigationTitle!, app: app).count == 1
        }
        let current = item("application.resume.currentFilename", app: app)
        try wait("The chosen PDF snapshot is shown", app: app, timeout: 15) {
            current.exists && current.label == (existingCV ?? filename)
        }
    }

    private func chooseFileInFiles(_ filename: String, app: XCUIApplication) throws {
        let files = app.navigationBars.matching(identifier: "FullDocumentManagerViewControllerNavigationBar").element
        let tabs = app.tabBars.matching(identifier: "DOC.browsingModeTabBar").element
        let browse = tabs.buttons.matching(NSPredicate(format: "label == %@", localized("Browse", "تصفح"))).element
        try wait("The real Files picker opens", app: app, timeout: 20) {
            files.exists && browse.exists && browse.isHittable
        }
        if !browse.isSelected { browse.tap() }
        let localRootPrefix = "DOC.browsingRoot Source: com.apple.FileProvider.LocalStorage, Title: "
        let root = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH %@", localRootPrefix)).element
        let contents = root.collectionViews.matching(identifier: "File View").element
        let folderHeader = files.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", filesFolder + ",")).element
        let phoneNames = language == "ar" ? ["على الـ iPhone", "على iPhone"] : ["On My iPhone"]
        let phoneTitle = files.staticTexts.matching(NSPredicate(format: "label IN %@", phoneNames)).element
        let phoneMenu = files.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
            phoneNames[0] + ",", phoneNames[phoneNames.count - 1] + ",")).element
        // The provider root identifier can still say On My iPhone inside an old folder.
        func atPhoneRoot() -> Bool { phoneTitle.exists || phoneMenu.exists }
        let location = app.cells.matching(NSPredicate(format: "label IN %@", phoneNames)).element
        if !folderHeader.exists {
            // Back can return to Locations while Files remembers a previous picker folder.
            let folder = contents.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filesFolder + ","))
            let back = files.buttons.matching(NSPredicate(format: "identifier IN %@",
                ["BackButton", "DOC.navBarButton.backInHistory"])).element
            for _ in 0..<4 {
                try wait("Files shows the staged folder or the navigation to reach it", app: app, timeout: 20) {
                    atPhoneRoot() || (location.exists && location.isHittable)
                        || (back.exists && back.isHittable)
                }
                if atPhoneRoot() { break }
                let next = location.exists && location.isHittable ? location : back
                try chromeTap(next, app: app)
            }
            try require(atPhoneRoot(), "Files must reach the local folder list", app: app)
            // Tap the icon above the caption to avoid Files inline Rename.
            try tapFilesEntry(folder, in: contents, below: files, above: tabs, app: app, iconOnly: true)
        }
        try wait("The synthetic CV folder opens", app: app, timeout: 20) { folderHeader.exists }
        let url = URL(fileURLWithPath: filename)
        let stem = url.deletingPathExtension().lastPathComponent
        let file = contents.cells.matching(identifier: stem + ", " + url.pathExtension)
        try tapFilesEntry(file, in: contents, below: files, above: tabs, app: app)
    }

    private func tapFilesEntry(_ matches: XCUIElementQuery, in contents: XCUIElement,
                               below bar: XCUIElement, above tabs: XCUIElement,
                               app: XCUIApplication, iconOnly: Bool = false) throws {
        for attempt in 0..<40 {
            let window = app.frame
            let top = max(window.minY, bar.frame.maxY) + 8
            let bottom = min(window.maxY, tabs.frame.minY) - 8
            let viewport = CGRect(x: window.minX, y: top, width: window.width, height: bottom - top)
                .intersection(contents.frame)
            try require(!viewport.isNull && !viewport.isInfinite && viewport.width > 44 && viewport.height > 100,
                        "Files has an unobstructed collection between its navigation and tab bars", app: app)
            let item = matches.element
            var targetFrame = CGRect.null
            if matches.count == 1 {
                let frame = item.frame
                if !iconOnly, viewport.contains(frame), !frame.isEmpty, item.isHittable {
                    item.tap()
                    return
                }
                let icons = item.images
                if icons.count == 1 {
                    let icon = icons.element.frame
                    if frame.contains(icon), !icon.isEmpty {
                        targetFrame = icon
                        // At accessibility sizes the caption inflates the cell. Touch
                        // only the visible thumbnail inside this exact cell's frame.
                        if viewport.contains(icon), item.isHittable {
                            item.coordinate(withNormalizedOffset: .zero).withOffset(
                                CGVector(dx: icon.midX - frame.minX, dy: icon.midY - frame.minY)).tap()
                            return
                        }
                    }
                }
                if targetFrame.isNull && !frame.isInfinite { targetFrame = frame }
            }
            // Files remembers the previous scroll position. Cover later rows first,
            // then sweep back for an earlier item whose accessibility node is absent.
            let fallbackOffset = attempt < 20 ? viewport.height : -viewport.height
            let offset = targetFrame.isNull ? fallbackOffset : targetFrame.midY - viewport.midY
            let distance = min(viewport.height * 0.8, max(28, abs(offset)))
            let half = (offset < 0 ? -distance : distance) / 2
            // Keep both endpoints inside a column rather than on the grid's gutter.
            let x = viewport.minX + viewport.width * 0.25 - window.minX
            let center = viewport.midY - window.minY
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let from = origin.withOffset(CGVector(dx: x, dy: center + half))
            let to = origin.withOffset(CGVector(dx: x, dy: center - half))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        try require(false, "The unique staged Files entry needs a visible tap target inside the picker", app: app)
    }

    func testLinkedInProfilePDFAddsHistoryAndKeepsApplicationCV() throws {
        try configure("en")
        let app = try launchIsolatedGuest()
        try openProfile(app)
        try selectPDF("CV-Reader-A.pdf", app: app)
        try selectPDF("CV-Reader-LinkedIn.pdf", app: app, existingCV: "CV-Reader-A.pdf")
        let sections = item("profile.linkedinPDF.sections", app: app)
        try tap(sections, app: app)
        try wait("Imported professional history is shown in the normal profile", app: app) {
            app.staticTexts["Quality Engineer at Example Systems"].exists && app.staticTexts["Example University"].exists
        }
    }

    func testCurrentSearchVerifiesTheExactSavedCVFromFiles() throws {
        for selectedLanguage in ["en", "ar"] {
            try configure(selectedLanguage)
            let app = try launchIsolatedGuest(currentSearch: true)
            try tap(app.buttons["discovery.search"], app: app)
            try tap(app.buttons["discovery.currentSearchApply"], app: app)
            let card = app.buttons["discovery.currentSearchApply.profileCV"]
            let setup = app.buttons["discovery.currentSearchApply.profileSetup"]
            let consent = app.switches["discovery.currentSearchApply.consent"]
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            let nextControl = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@",
                ["discovery.currentSearchApply.profileSetup", "discovery.currentSearchApply.consent"])).firstMatch
            try reveal(nextControl, app: app)
            try require(setup.exists && setup.isHittable && !consent.exists && !prepare.exists,
                        "An incomplete profile must open CV setup before offering preparation", app: app)
            try tap(setup, app: app)
            let profileTitle = localized("Application profile", "ملف التقديم")
            modalNavigationTitle = profileTitle
            let storedName = "CV-Reader-Review.pdf"
            try selectPDF(storedName, app: app, pickerAlreadyOpen: true)
            try nav(localized("Save", "حفظ"), app: app)
            try wait("Saving the PDF returns to the same Search review", app: app, timeout: 20) {
                modalIsClosed(profileTitle, app: app) && card.exists && card.label.contains(storedName)
            }
            modalNavigationTitle = nil

            try tap(card, app: app)
            try chooseFileInFiles("CV-Reader-Review-alternate.pdf", app: app)
            let issue = app.staticTexts["discovery.currentSearchApply.cvIssue"]
            let previewTitle = localized("CV preview", "معاينة السيرة الذاتية")
            try wait("Different PDF bytes of the same size are rejected within the same Search review", app: app, timeout: 20) {
                issue.exists && issue.label.contains(localized("This PDF differs", "يختلف عن السيرة الذاتية"))
            }
            try require(modalIsClosed(previewTitle, app: app), "A different file never opens a preview", app: app)
            captureCV("review-rejected-different-pdf", app: app)

            try tap(card, app: app)
            try chooseFileInFiles("CV-Reader-Review-copy.pdf", app: app)
            modalNavigationTitle = previewTitle
            let verifiedName = app.staticTexts["discovery.currentSearchApply.cvPreview.name"]
            let document = item("discovery.currentSearchApply.cvPreview.document", app: app)
            try wait("The matching bytes open the saved CV preview under its original name", app: app, timeout: 20) {
                navigationBars(previewTitle, app: app).count == 1 && verifiedName.exists
                    && verifiedName.label == storedName && document.exists && document.frame.height > 100
            }
            captureCV("review-verified-saved-pdf", app: app)
            try nav(localized("Done", "تم"), app: app)
            modalNavigationTitle = nil
            try wait("Closing the preview keeps the saved CV", app: app) { card.exists && card.label.contains(storedName) }
            try reveal(prepare, app: app)
            try require(!prepare.isEnabled, "Preview does not approve application preparation", app: app)
            app.terminate()
        }
    }

    func testApplyFillsProfileBeforeReviewingTheSameSavedJob() throws {
        for selectedLanguage in ["en", "ar"] {
            try configure(selectedLanguage)
            let app = try launchIsolatedGuest(currentSearch: true)
            try tap(app.buttons["discovery.search"], app: app)
            try tap(app.buttons["discovery.job.fixture-bulk-1"], app: app)
            try tap(app.buttons["discovery.saveOpportunity"], app: app)
            try wait("The discovered job is saved", app: app) { item("discovery.saved", app: app).exists }
            try tab("Apply", "التقديم", app: app)
            let opportunity = app.buttons["applications.select.synthetic-job-1"]
            try tap(opportunity, app: app)
            let action = app.buttons["applications.review"]
            let choosePDF = localized("Choose a PDF CV", "اختر سيرة ذاتية بصيغة PDF")
            try require(action.isEnabled && normalized(action.label) == choosePDF,
                        "The selected job must offer CV setup before review. Actual action: \(action.label)", app: app)
            captureCV("apply-cv-required", app: app)
            try tap(action, app: app)

            let profileTitle = localized("Application profile", "ملف التقديم")
            modalNavigationTitle = profileTitle
            let filename = "CV-Reader-Review.pdf"
            try selectPDF(filename, app: app, pickerAlreadyOpen: true)
            try nav(localized("Save", "حفظ"), app: app)
            try wait("Saving the CV returns to the same selected opportunity", app: app, timeout: 20) {
                modalIsClosed(profileTitle, app: app) && action.isEnabled &&
                    action.label.hasPrefix(localized("Review applications", "مراجعة الطلبات")) &&
                    opportunity.value as? String == localized("Selected", "محدد")
            }
            modalNavigationTitle = nil
            let numbers = action.label.split(whereSeparator: { !$0.isNumber }).map(String.init)
            try require(numbers == [localized("1", "١")], "Exactly one selected job is offered for review", app: app)
            try tap(action, app: app)

            let reviewTitle = localized("Review applications", "مراجعة الطلبات")
            modalNavigationTitle = reviewTitle
            try wait("Apply opens a review for the selected job", app: app) {
                navigationBars(reviewTitle, app: app).count == 1
            }
            let posting = "review.synthetic-plan-1.synthetic-job-1"
            try tap(detail(posting, app: app), app: app)
            let resume = detail(posting, suffix: ".resume", app: app)
            try reveal(resume, app: app)
            try require(resume.label.contains(filename), "The review uses the saved PDF for this job", app: app)
            captureCV("apply-review-with-saved-cv", app: app)
            let submit = app.buttons["application.review.submit"]
            try reveal(submit, app: app)
            try require(!submit.isEnabled, "Saving a CV and opening review leaves submission unapproved", app: app)
            app.terminate()
        }
    }

    func testHomeCVRemoteRowsRespectSaudiWorksites() throws {
        for language in ["en", "ar"] {
            try configure(language)
            phase = "remote-worksites"
            let app = try launchIsolatedGuest(cvCoverage: "remote-worksites")
            defer { app.terminate() }
            try require(app.tabBars.buttons[localized("Start", "البداية")].isSelected,
                        "The isolated guest starts on Home", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            try chooseFileInFiles(localized("CV-Reader-Realistic.pdf", "CV-Reader-Publication-Ar.pdf"), app: app)

            let remote = "fixture-cv-remote-saudi"
            let neutral = "fixture-cv-remote-unknown"
            let contradicted = "fixture-cv-remote-uae-only"
            let remoteRow = app.buttons["discovery.job." + remote]
            let neutralRow = app.buttons["discovery.job." + neutral]
            let rejectedRow = app.buttons["discovery.job." + contradicted]
            try wait("The Files import opens completed Saudi results", app: app, timeout: 45) {
                app.tabBars.buttons[localized("Search", "البحث")].isSelected
                    && item("cvResults.list", app: app).exists && (neutralRow.exists || remoteRow.exists)
                    && !item("cvResults.loading", app: app).exists
            }

            let neutralLocation = app.staticTexts["cvResults.job.city." + neutral]
            let neutralMarker = item("cvResults.job.remote." + neutral, app: app)
            try revealCVResult(neutralRow, app: app)
            try require(neutralLocation.exists && neutralLocation.label == "Riyadh, Saudi Arabia" && !neutralMarker.exists,
                        "An eligible Riyadh posting with an unknown provider flag has no remote marker", app: app)
            try require(!rejectedRow.exists, "The UAE-only posting cannot use the conflicting Saudi country flag", app: app)
            captureCV("area23-remote-unknown-" + language, app: app)

            let remoteLocation = app.staticTexts["cvResults.job.city." + remote]
            let remoteMarker = app.staticTexts["cvResults.job.remote." + remote]
            try revealCVResult(remoteRow, app: app)
            try require(remoteLocation.exists && remoteLocation.label == "Remote within Saudi Arabia"
                        && remoteMarker.exists && cvResultsViewport(app).contains(remoteMarker.frame)
                        && remoteMarker.label.contains(localized("Remote wording found", "عُثر على إشارة للعمل عن بُعد")),
                        "The explicit Saudi remote posting has a visible localized wording marker", app: app)
            captureCV("area23-remote-saudi-" + language, app: app)
            try require(!rejectedRow.exists, "Only Saudi-eligible postings appear around the remote result", app: app)

            // Check below the visible cards in case an ineligible row is mounted lazily.
            for _ in 0..<3 {
                try scroll(170, app: app, precise: true)
                try require(!rejectedRow.exists && !item("cvResults.job.remote." + contradicted, app: app).exists,
                            "The provider remote flag does not admit a UAE-only posting", app: app)
            }
        }
    }

    func testHomeCVPublicationBoundaryEnglish() throws { try verifyHomeCVPublicationBoundary("en") }
    func testHomeCVPublicationBoundaryArabic() throws { try verifyHomeCVPublicationBoundary("ar") }

    private func verifyHomeCVPublicationBoundary(_ language: String) throws {
        try configure(language)
        phase = "publication-boundary"
        let app = try launchIsolatedGuest(cvCoverage: "publication-boundary")
        defer { app.terminate() }
        try require(app.tabBars.buttons[localized("Start", "البداية")].isSelected,
                    "The isolated guest starts on Home", app: app)
        try tap(app.buttons["home.addCV"], app: app)
        try chooseFileInFiles(localized("CV-Reader-Realistic.pdf", "CV-Reader-Publication-Ar.pdf"), app: app)

        let firstIncluded = "fixture-cv-publication-first-included"
        let jobIDPrefix = "discovery.job.fixture-cv-publication-"
        let admittedRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", jobIDPrefix))
        let row = app.buttons["discovery.job." + firstIncluded]
        try wait("The real import opens completed recent Saudi results with the oldest eligible posting", app: app, timeout: 45) {
            app.tabBars.buttons[localized("Search", "البحث")].isSelected
                && item("cvResults.list", app: app).exists && row.exists
                && !item("cvResults.loading", app: app).exists
        }
        let age = app.staticTexts["cvResults.job.postingAge." + firstIncluded]
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: localized("en", "ar@numbers=arab"))
        formatter.dateTimeStyle = .named
        let expectedAge = formatter.localizedString(from: DateComponents(day: -29))
        try revealCVResult(row, app: app)
        try require(age.exists && age.label == expectedAge,
                    "The oldest eligible posting displays its localized 29-day publication age", app: app)
        try require((row.value as? String) == localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")
                    && !app.staticTexts["cvResults.job.match." + firstIncluded].exists,
                    "The direct match remains accessible without a repeated standard-size chip", app: app)
        try require(admittedRows.allElementsBoundByIndex.map(\.identifier) == [row.identifier],
                    "Only the row published inside the window appears", app: app)
        captureCV("area53-publication-boundary-" + language, app: app)

        // Reveal any old or undated rows a regression could mount below the first card.
        for _ in 0..<4 {
            try scroll(170, app: app, precise: true)
            try require(["last-excluded", "unknown"].allSatisfy { !app.buttons[jobIDPrefix + $0].exists },
                        "A recent update admits neither the 30-day-old row nor the undated row", app: app)
        }
        try tap(row, app: app, forward: false)
        try wait("The included card opens the exact posting detail", app: app) {
            app.navigationBars[localized("Opportunity", "فرصة")].exists && app.staticTexts["Software Engineer"].exists
        }
        let externalLink = item("discovery.externalPosting", app: app)
        try reveal(externalLink, app: app)
        try require(externalLink.exists && externalLink.isHittable,
                    "The employer posting is available without opening its website", app: app)
        let share = app.buttons[localized("Share job with a friend", "مشاركة الوظيفة مع صديق")]
        try tap(share, app: app)
        let postingURL = app.staticTexts["jobShare.url"]
        try reveal(postingURL, app: app)
        let boardURL = "https://jobs.lever.co/career-fixture"
        try require(postingURL.label == boardURL + "/53333333-3333-4333-8333-333333333331",
                    "The preview retains the selected posting's exact public website URL", app: app)
        let board = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
            boardURL, "Synthetic employer")).firstMatch
        try reveal(board, app: app)
        try require(board.label.contains(boardURL) && board.label.contains("Synthetic employer"),
                    "The same selected employer board and website appear in source attribution", app: app)
        captureCV("area53-publication-source-" + language, app: app)
    }

    /// Area 3 only: actual CV upload, source-backed card facts, and compact metadata.
    /// All postings and the staged PDF are offline fictional fixtures.
    func testPublishedJobTermsEnglishAndArabic() throws { try verifyPublishedJobTerms(large: false) }
    func testPublishedJobTermsAtLargestText() throws { try verifyPublishedJobTerms(large: true) }

    private func verifyPublishedJobTerms(large: Bool) throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "card-terms",
                contentSize: large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL")
            defer { app.terminate() }
            try chooseHomeCV("CV-Reader-Realistic.pdf", app: app)
            let list = app.collectionViews["cvResults.list"]
            try wait("A fictional CV opens the Saudi results", app: app, timeout: 35) {
                list.exists && !item("cvResults.loading", app: app).exists
                    && list.buttons["discovery.job.greenhouse:card-fixture:901"].exists
            }
            let cases = [
                ("901", localized("Part-time", "دوام جزئي"),
                 localized("Preferred experience: 3 to 5 years", "الخبرة المفضلة: من ٣ إلى ٥ سنوات")),
                ("902", localized("Full-time", "دوام كامل"),
                 localized("Minimum experience: 3 years", "الحد الأدنى للخبرة: ٣ سنوات"))
            ]
            for (suffix, employment, experience) in cases {
                let id = "greenhouse:card-fixture:" + suffix
                let row = list.buttons["discovery.job." + id]
                let term = app.staticTexts["cvResults.job.employment." + id]
                let qualification = app.staticTexts["cvResults.job.experience." + id]
                try revealCVResult(term, app: app)
                try require(term.label == employment && row.label.contains(employment),
                            "The employer's job type is visible and accessible on its own row", app: app)
                try revealCVResult(qualification, app: app)
                let label = qualification.label.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
                try require(label == experience && row.label.contains(qualification.label)
                            && !app.staticTexts["cvResults.pay." + id].exists,
                            "The card keeps the employer's quantity and qualification without inventing a salary", app: app)
                if large {
                    try require(term.frame.maxY <= qualification.frame.minY + 1,
                                "At the largest text size the two terms stack without overlap", app: app)
                }
                captureCV("area03-published-terms-" + (large ? "xxxl-" : "regular-") + suffix, app: app)
            }
            let missing = "greenhouse:card-fixture:903"
            let missingTitle = list.staticTexts["cvResults.job.title." + missing]
            try revealCVResult(missingTitle, app: app)
            try require(missingTitle.label == "Software Engineer, Platform"
                        && !list.staticTexts["cvResults.job.employment." + missing].exists
                        && !list.staticTexts["cvResults.job.experience." + missing].exists,
                        "Team experience and unspecified employment do not become applicant facts", app: app)

            let senior = "greenhouse:card-fixture:904"
            let seniorRow = list.buttons["discovery.job." + senior]
            let seniorType = list.staticTexts["cvResults.job.employment." + senior]
            let seniorLevel = list.staticTexts["cvResults.job.seniority." + senior]
            try revealCVResult(seniorLevel, app: app, forward: false)
            let visibleLevel = seniorLevel.label.replacingOccurrences(of: "\u{2068}", with: "")
                .replacingOccurrences(of: "\u{2069}", with: "")
            let rowLabel = seniorRow.label.replacingOccurrences(of: "\u{2068}", with: "")
                .replacingOccurrences(of: "\u{2069}", with: "")
            try require(seniorType.label == localized("Contract", "عقد")
                        && visibleLevel == localized("Experience level: Mid to senior", "مستوى الخبرة: متوسط إلى متقدم")
                        && rowLabel.contains(visibleLevel),
                        "The source's employment and seniority labels appear together on the CV result", app: app)
            captureCV("area03-seniority-" + (large ? "xxxl-" : "regular-") + language, app: app)

            let selected = "greenhouse:card-fixture:901"
            let selectedTerm = list.staticTexts["cvResults.job.employment." + selected]
            try revealCVResult(selectedTerm, app: app, forward: false)
            selectedTerm.tap()
            try wait("The selected job opens its own detail", app: app) {
                app.navigationBars[localized("Opportunity", "فرصة")].exists
            }
            let employment = app.staticTexts["discovery.detail.employment." + selected]
            let experience = app.staticTexts["discovery.detail.experience." + selected]
            try reveal(employment, app: app)
            try require(employment.label == localized("Part-time", "دوام جزئي"),
                        "The employer's published job type stays visible in detail", app: app)
            try reveal(experience, app: app)
            let detailExperience = experience.label.replacingOccurrences(of: "\u{2068}", with: "")
                .replacingOccurrences(of: "\u{2069}", with: "")
            try require(detailExperience == localized("Preferred experience: 3 to 5 years", "الخبرة المفضلة: من ٣ إلى ٥ سنوات"),
                        "The published experience stays visible in detail", app: app)
            captureCV("area55-detail-terms-" + (large ? "xxxl-" : "regular-") + language, app: app)
        }
    }

    func testCVResultCardFactsRemainSourceBacked() throws {
        var wrappedSectors: [String] = []
        for language in ["en", "ar"] {
            try configure(language)
            phase = "card-facts"
            modalNavigationTitle = nil
            let app = XCUIApplication()
            let locale = language == "ar" ? ("ar", "ar_JO") : ("en", "en_US")
            app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(locale.0))",
                "-AppleLocale", locale.1, "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
            app.launchEnvironment["CAREER_UI_CV_COVERAGE"] = "1"
            app.launch()
            defer { app.terminate() }
            try wait("An isolated fictional guest opens on the CV-first Start tab", app: app, timeout: 20) {
                item("acceptance.offline", app: app).exists
                    && app.tabBars.buttons[localized("Start", "البداية")].isSelected
                    && app.buttons["home.addCV"].exists
            }
            try require(app.frame.width <= 390, "Area 3 runs on a narrow iPhone of at most 390 points", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
            try wait("One CV upload automatically opens recent Saudi jobs", app: app, timeout: 45) {
                app.tabBars.buttons[localized("Search", "البحث")].isSelected
                    && item("cvResults.list", app: app).exists
                    && app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.job.")).firstMatch.exists
            }
            let direct = localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")
            let list = app.collectionViews["cvResults.list"]
            let heading = list.staticTexts[direct]
            let anchor = list.staticTexts["cvResults.job.title.headcount:sa:fixture-government"]
            try wait("The paged fixture has settled before scrolling the direct-match section", app: app) {
                anchor.exists && list.buttons["discovery.job.fixture-cv-paged"].exists
                    && !item("cvResults.loading", app: app).exists
            }
            let originalY = anchor.frame.midY
            try scroll(150, app: app, precise: true)
            try require(originalY - anchor.frame.midY > 50 && heading.exists
                        && heading.frame.midY >= app.navigationBars.element.frame.maxY
                        && heading.frame.maxY <= anchor.frame.minY && cvResultsViewport(app).contains(anchor.frame),
                        "A real list scroll keeps the direct-match heading visible above its jobs", app: app)
            captureCV("area02-scrolled-direct-heading", app: app)
            let unknownSector = localized("Employer sector · Not specified", "قطاع جهة العمل · غير محدد")
            let cases: [(id: String, title: String, company: String, city: String, sector: String?, hasPay: Bool)] = [
                ("headcount:sa:fixture-government", "Software Engineer, Public Services", "Example Public Agency",
                 "Riyadh, Saudi Arabia", localized("Government role", "وظيفة حكومية"), false),
                ("headcount:sa:fixture-private", "مُهندِسة البرمجيات", "Example Private Employer",
                 "Riyadh, Saudi Arabia", localized("Private sector", "القطاع الخاص"), true),
                ("fixture-engineer-wide", "Software Engineer, Platform", "Shared synthetic name", "Riyadh", nil, false)
            ]
            for fixture in cases {
                let row = app.buttons["discovery.job." + fixture.id]
                try reveal(row, app: app, forward: fixture.id != "fixture-engineer-wide")
                func fact(_ name: String) -> XCUIElement {
                    app.staticTexts["cvResults.job." + name + "." + fixture.id]
                }
                let title = fact("title"), employer = fact("employer"), city = fact("city")
                let age = fact("postingAge"), sector = fact("sector"), match = fact("match")
                let pay = app.staticTexts["cvResults.pay." + fixture.id]
                try require(title.label == fixture.title && employer.label == fixture.company
                            && city.label == fixture.city,
                            "The card preserves this posting's title, employer, and location", app: app)
                try require(age.exists && !age.label.isEmpty
                            && age.label == localized("yesterday", "أمس"),
                            "Publication yesterday is rendered as a localized publication age", app: app)
                let standaloneDivider = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label == %@", "·"))
                let rowWithoutSector = row.label.replacingOccurrences(of: sector.label, with: "")
                try require(standaloneDivider.count == 0 && row.label.contains(age.label)
                            && !rowWithoutSector.contains("·"),
                            "The visual age divider adds no accessible element or punctuation to the row", app: app)
                try require(!match.exists
                            && (row.value as? String) == localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية"),
                            "The direct match keeps its accessible context without a repeated standard-size chip", app: app)
                try require(heading.exists && heading.frame.midY >= app.navigationBars.element.frame.maxY
                            && heading.frame.maxY <= title.frame.minY + 1,
                            "The direct-match heading stays visible above the card after scrolling", app: app)
                if let expected = fixture.sector {
                    try require(sector.exists && sector.label.contains(expected),
                                "Only the known fictional employer type is labeled", app: app)
                    let lineHeight = UIFont.preferredFont(forTextStyle: .caption1,
                        compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).lineHeight
                    if sector.frame.height > lineHeight * 1.5 {
                        wrappedSectors.append("\(language): \(fixture.id), height \(sector.frame.height), caption \(lineHeight)")
                    }
                } else {
                    try require(sector.exists && sector.label == unknownSector,
                                "Unknown employer type is shown as unconfirmed", app: app)
                }
                if fixture.hasPay {
                    let numberPattern = try NSRegularExpression(pattern: #"\p{Nd}+(?:[,٬]\p{Nd}{3})*"#)
                    let payText = pay.label as NSString
                    let amounts = numberPattern.matches(in: pay.label, range: NSRange(location: 0, length: payText.length)).map {
                        payText.substring(with: $0.range).compactMap(\.wholeNumberValue).map(String.init).joined()
                    }
                    try require(pay.exists && amounts == ["12000", "16000"] && pay.label.contains("SAR")
                                && (language != "en" || pay.label.contains("–"))
                                && pay.label.contains(localized("per month", "شهريًا")),
                                "The source's exact 12000 to 16000 SAR monthly range survives localization", app: app)
                    if language == "ar" {
                        try require(pay.label.contains("من") && pay.label.contains("إلى"),
                                    "Arabic distinguishes lower and upper pay bounds", app: app)
                    }
                } else {
                    try require(!pay.exists, "An absent salary does not acquire an estimated pay line", app: app)
                }
                let known = [title, employer, city, age, sector] + (fixture.hasPay ? [pay] : [])
                try require(known.allSatisfy { whole($0, app: app) },
                            "All known facts fit in the visible card above the tab bar", app: app)
                let save = app.buttons["discovery.quickSave." + fixture.id]
                try require(!row.frame.intersects(save.frame),
                            "The card facts and save target do not overlap", app: app)
                captureCV("area03-" + fixture.id.replacingOccurrences(of: ":", with: "-"), app: app)
                let geometry: [String: Any] = [
                    "language": language, "jobID": fixture.id, "fictional": true,
                    "appWidth": app.frame.width, "appHeight": app.frame.height,
                    "facts": known.map { ["id": $0.identifier, "label": $0.label,
                        "x": $0.frame.minX, "y": $0.frame.minY, "width": $0.frame.width,
                        "height": $0.frame.height] as [String: Any] }
                ]
                let bytes = try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
                let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
                attachment.name = "area03-\(language)-\(fixture.id.replacingOccurrences(of: ":", with: "-"))-geometry"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            try require(["fixture-cv-old", "fixture-cv-undated", "fixture-cv-stale", "fixture-cv-foreign"]
                        .allSatisfy { !app.buttons["discovery.job." + $0].exists },
                        "Missing publication dates and out-of-scope fixture rows remain excluded", app: app)
        }
        XCTAssertTrue(wrappedSectors.isEmpty,
            "Short sector labels must stay intact by using the available stacked layout: \(wrappedSectors.joined(separator: "; "))")
    }

    func testCVSectorLabelsEnglishNormal() throws { try verifyCVSectorLabels("en", largeText: false) }
    func testCVSectorLabelsArabicNormal() throws { try verifyCVSectorLabels("ar", largeText: false) }
    func testCVSectorLabelsEnglishLarge() throws { try verifyCVSectorLabels("en", largeText: true) }
    func testCVSectorLabelsArabicLarge() throws { try verifyCVSectorLabels("ar", largeText: true) }

    func testCVLimitedCoverageEnglish() throws { try verifyCVLimitedCoverage("en") }
    func testCVLimitedCoverageArabic() throws { try verifyCVLimitedCoverage("ar") }

    func testCVEmptyResultsRecoveryEnglishAndArabic() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "result-return-redacted")
            defer { app.terminate() }

            let accountantCV = "CV-Home-Accountant.pdf"
            try chooseHomeCV(accountantCV, app: app)
            let empty = app.staticTexts[localized("No matching Saudi jobs from the past 30 days in the sources we checked.",
                                                  "لم نجد في المصادر التي فحصناها وظائف مطابقة في السعودية نُشرت خلال آخر ٣٠ يومًا.")]
            let retry = app.buttons[localized("Retry this search", "إعادة هذا البحث")]
            try wait("The completed zero offers a localized retry", app: app, timeout: 35) {
                empty.exists && retry.exists && !item("cvResults.coverageWarning", app: app).exists
            }
            try tap(retry, app: app)
            try wait("The empty feed can finish again without a coverage warning", app: app) {
                empty.exists && retry.exists && !item("cvResults.coverageWarning", app: app).exists
            }

            try showSavedHomeCV(accountantCV, app: app)
            try chooseHomeCV("CV-Reader-Realistic.pdf", replacing: true, app: app)
            let firstJob = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try wait("The new CV finds a Saudi listing", app: app, timeout: 35) { firstJob.exists }
            try selectCVFilter(app.buttons[localized("Government", "القطاع الحكومي")],
                               from: app.buttons["cvResults.filters"], app: app)
            let filtered = app.staticTexts[localized("No loaded jobs match these filters.",
                "لا توجد وظائف مطابقة لهذه المرشحات ضمن النتائج المتاحة.")]
            let clear = app.buttons["cvResults.empty.clearFilters"]
            try wait("An empty filtered view offers its own clear action", app: app) {
                filtered.exists && clear.exists && !retry.exists
            }
            try tap(clear, app: app)
            try wait("Clearing filters restores the already loaded jobs", app: app) {
                firstJob.exists && !filtered.exists && !clear.exists
            }
        }
    }

    private func verifyCVLimitedCoverage(_ language: String) throws {
        try configure(language)
        let app = try launchIsolatedGuest(cvCoverage: "coverage-limited")
        defer { app.terminate() }
        try tap(app.buttons["home.addCV"], app: app)
        try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)

        let warning = app.staticTexts[localized("Some result pages could not be fully checked.",
                                               "تعذر التحقق من بعض صفحات النتائج بالكامل.")]
        let retry = app.buttons[localized("Retry this search", "إعادة هذا البحث")]
        try wait("Limited CV results show the localized paging warning and retry", app: app, timeout: 35) {
            item("cvResults.list", app: app).exists && warning.exists && retry.exists
        }
        let firstJob = app.buttons["discovery.job.fixture-limited-0"]
        try require(firstJob.exists && warning.frame.maxY < firstJob.frame.minY,
                    "Partial coverage and retry appear before the first of many loaded jobs", app: app)
        let generic = app.staticTexts[localized("Some job sources could not be fully checked.",
                                               "تعذر فحص بعض مصادر الوظائف بالكامل.")]
        let completed = app.staticTexts[localized("No matching Saudi jobs from the past 30 days in the sources we checked.",
                                                 "لم نجد في المصادر التي فحصناها وظائف مطابقة في السعودية نُشرت خلال آخر ٣٠ يومًا.")]
        try require(!generic.exists && !completed.exists,
                    "The limited result has a single warning and does not report a completed zero", app: app)
        captureCV("cv-coverage-limited-" + language, app: app)
    }

    private func revealSectorElement(_ element: XCUIElement, app: XCUIApplication) throws {
        // Lazy rows can disappear above or below the viewport. Try both directions
        // before recording one failure; the inherited reveal fails on its first sweep.
        for forward in [true, false] {
            for _ in 0..<24 {
                if whole(element, app: app) { return }
                let bounds = viewport(app)
                let frame = element.exists ? element.frame : .null
                let visibleFrame = [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite)
                    && frame.width > 0 && frame.height > 0 && frame.intersects(bounds)
                let delta: CGFloat = visibleFrame ? frame.midY - bounds.midY : (forward ? 170 : -170)
                try scroll(abs(delta) < 1 ? (forward ? 80 : -80) : delta, app: app, precise: true)
            }
        }
        try require(false, "The sector field must be fully visible after bounded scrolling in both directions", app: app)
    }

    private func verifyCVSectorLabels(_ language: String, largeText: Bool) throws {
        try configure(language)
        modalNavigationTitle = nil
        let size = largeText ? "large" : "normal"
        let category = largeText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"
        phase = "sector-" + size
        let app = XCUIApplication()
        let locale = language == "ar" ? ("ar", "ar_JO") : ("en", "en_US")
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(locale.0))", "-AppleLocale", locale.1,
            "-UIPreferredContentSizeCategoryName", category]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        app.launchEnvironment["CAREER_UI_CV_COVERAGE"] = "1"
        app.launch()
        defer { app.terminate() }
        let choose = app.buttons["home.addCV"]
        try wait("The isolated guest offers the ordinary CV import", app: app, timeout: 20) {
            item("acceptance.offline", app: app).exists && choose.exists
        }
        try tap(choose, app: app)
        try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
        let rows: [(String, String, String)] = [
            ("unknown", "fixture-engineer-wide", localized("Employer sector · Not specified",
                                                          "قطاع جهة العمل · غير محدد")),
            ("government", "headcount:sa:fixture-government", localized("Government role", "وظيفة حكومية")),
            ("private", "headcount:sa:fixture-private", localized("Private sector", "القطاع الخاص"))
        ]
        try wait("One CV import opens the Saudi results", app: app, timeout: 35) {
            app.tabBars.buttons[localized("Search", "البحث")].isSelected
                && item("cvResults.list", app: app).exists
                && app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.job.")).firstMatch.exists
        }
        captureCV("area52-mixed-" + language + "-" + size, app: app)
        for (kind, id, expected) in rows {
            let row = app.buttons["discovery.job." + id]
            let title = app.staticTexts["cvResults.job.title." + id]
            let badge = app.staticTexts["cvResults.job.sector." + id]
            try revealSectorElement(title, app: app)
            // This screenshot also survives a real missing-label failure.
            captureCV("area52-row-" + kind + "-" + language + "-" + size, app: app)
            try revealSectorElement(badge, app: app)
            try require(badge.label == expected,
                        "The " + kind + " row has an explicit accurate localized sector label", app: app)
            let age = app.staticTexts["cvResults.job.postingAge." + id]
            try revealSectorElement(age, app: app)
            try require(age.exists && !age.label.isEmpty, "The same row preserves the posting age", app: app)
            for _ in 0..<8 {
                if whole(badge, app: app) && whole(age, app: app) { break }
                let bounds = viewport(app), pair = badge.frame.union(age.frame)
                try require(pair.height <= bounds.height,
                            "The sector label and posting age fit together in the content viewport", app: app)
                try scroll(pair.midY - bounds.midY, app: app, precise: true)
            }
            try require(whole(badge, app: app) && whole(age, app: app),
                        "The complete " + kind + " label and posting age remain visible at " + size + " text", app: app)
            try require(!badge.frame.insetBy(dx: 1, dy: 1).intersects(age.frame.insetBy(dx: 1, dy: 1)),
                        "The sector label does not overlap the posting age", app: app)
            try require(row.label.contains(expected),
                        "The job accessibility label includes its sector evidence", app: app)
            captureCV("area52-" + kind + "-" + language + "-" + size, app: app)
            let value: [String: String] = [
                "fixtureID": fixtureID, "language": language, "requestedContentSize": category,
                "sector": kind, "jobID": id, "label": badge.label, "expected": expected,
                "badgeFrame": String(describing: badge.frame), "postingAgeFrame": String(describing: age.frame),
                "viewport": String(describing: viewport(app)), "rowLabel": row.label
            ]
            let bytes = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            let evidence = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
            evidence.name = "area52-sector-accessibility-" + kind + "-" + language + "-" + size
            evidence.lifetime = .keepAlways
            add(evidence)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "area52-sector-AX-" + kind + "-" + language + "-" + size
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
    }

    func testCVDetailSaveFirstFoldEnglishAndArabic() throws {
        for locale in ["en", "ar"] {
            try configure(locale)
            var app = try launchIsolatedGuest(cvCoverage: "result-return-redacted")
            defer { app.terminate() }
            try chooseHomeCV("CV-Reader-Realistic.pdf", app: app)
            let row = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try wait("The fictional CV opens a recent Saudi posting", app: app, timeout: 35) { row.exists }
            try tap(row, app: app)
            let link = app.buttons["discovery.externalPosting"]
            let save = app.buttons["discovery.saveOpportunity"]
            try wait("Employer link and Save settle on the first detail screen", app: app, timeout: 10) {
                link.exists && save.exists && app.navigationBars[self.localized("Opportunity", "فرصة")].exists
            }
            try require(app.staticTexts[localized("Employer shown on original posting", "اسم جهة العمل موجود في الإعلان الأصلي")].exists,
                        "A redacted employer has a localized display hint", app: app)
            let bounds = viewport(app)
            try require(whole(link, app: app) && whole(save, app: app)
                        && bounds.contains(link.frame) && bounds.contains(save.frame)
                        && link.frame.maxY <= save.frame.minY
                        && save.frame.maxY < app.tabBars.element.frame.minY
                        && save.frame.height >= 43.999
                        && save.label == localized("Save opportunity", "حفظ الفرصة")
                        && app.buttons.matching(identifier: "discovery.saveOpportunity").count == 1,
                "The employer link and one localized 44-point Save action fit above the glass bar without scrolling", app: app)
            captureCV("area55-link-save-first-fold", app: app)

            save.tap()
            let status = item("discovery.saved", app: app)
            try wait("The first save reports its localized local result", app: app) {
                status.exists && status.label == self.localized(
                    "Opportunity saved on this phone only. The employer was not included; check the original posting before applying.",
                    "حُفظت الوظيفة على هذا الهاتف فقط. لم يُدرج اسم جهة العمل؛ تحقق من الإعلان الأصلي قبل التقديم.")
            }
            try require(!save.exists && item("discovery.trackOpportunity", app: app).exists,
                "Saved status and Track replace the single Save control", app: app)
            captureCV("area55-saved-status", app: app)
            try chromeTap(app.navigationBars[localized("Opportunity", "فرصة")].buttons.firstMatch, app: app)
            try tap(row, app: app)
            try wait("Reopening the result keeps the localized status", app: app) {
                status.exists && status.label == self.localized("Saved for application review", "محفوظة لمراجعة التقديم")
            }
            app.terminate()

            app = try launchIsolatedGuest(cvCoverage: "result-return-redacted")
            try tap(app.buttons["home.addCV"], app: app)
            let reopenedRow = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try wait("The saved CV reopens its fictional Saudi result", app: app, timeout: 35) { reopenedRow.exists }
            try tap(reopenedRow, app: app)
            let reopenedStatus = item("discovery.saved", app: app)
            try wait("The saved role survives an app relaunch", app: app) {
                reopenedStatus.exists && reopenedStatus.label == self.localized("Saved for application review", "محفوظة لمراجعة التقديم")
                    && !app.buttons["discovery.saveOpportunity"].exists && item("discovery.trackOpportunity", app: app).exists
            }
            captureCV("area55-saved-after-relaunch", app: app)
        }
    }

    func testCVDetailSaveAtLargestTextEnglishAndArabic() throws {
        for locale in ["en", "ar"] {
            try configure(locale)
            let app = try launchIsolatedGuest(cvCoverage: "result-return-redacted",
                                              contentSize: "UICTContentSizeCategoryAccessibilityXXXL")
            defer { app.terminate() }
            try chooseHomeCV("CV-Reader-Realistic.pdf", app: app)
            let row = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try wait("The fictional CV opens a recent Saudi posting at largest text", app: app, timeout: 35) { row.exists }
            let title = app.staticTexts["cvResults.job.title.headcount:sa:fixture-return-01"]
            try revealCVResult(title, app: app)
            title.tap()
            let link = app.buttons["discovery.externalPosting"]
            let save = app.buttons["discovery.saveOpportunity"]
            try reveal(link, app: app)
            try reveal(save, app: app)
            try require(whole(save, app: app) && save.frame.width >= 43.999 && save.frame.height >= 43.999
                        && save.label == localized("Save opportunity", "حفظ الفرصة")
                        && link.frame.maxY <= save.frame.minY,
                "At largest text, scrolling reaches the full localized 44-point Save action after the employer link", app: app)
            captureCV("area55-save-largest-text", app: app)
        }
    }

    /// Area 9: normal Files import, duplicate-looking rows, exact posting and one Back.
    /// A pending source remains active while the licensed result is read.
    func testCVResultOpensExactPostingAndReturnsToItsRow() throws {
        for language in ["en", "ar"] {
            for pending in [false, true] {
                try configure(language)
                phase = "area09-return"
                let mode = pending ? "result-return-pending" : "result-return"
                let began = ProcessInfo.processInfo.systemUptime
                let app = try launchIsolatedGuest(cvCoverage: mode)
                try chooseHomeCV("CV-Reader-Realistic.pdf", app: app)
                let list = app.collectionViews["cvResults.list"]
                let first = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
                try wait("One fictional CV opens useful Saudi results", app: app, timeout: 25) {
                    app.tabBars.buttons[localized("Search", "البحث")].isSelected && list.exists && first.exists
                }
                try require(app.tabBars.buttons.count == 4 &&
                            !app.navigationBars[localized("Application profile", "ملف التقديم")].exists,
                    "Opening a job requires no account, Chat tab or manual profile", app: app)
                let filters = app.buttons["cvResults.filters"]
                let cityOption = app.buttons[localized("Riyadh", "الرياض")]
                try selectCVFilter(cityOption, from: filters, app: app)
                let city = app.buttons["cvResults.removeCityFilter"]
                try wait("The optional city filter is active before navigation", app: app) {
                    city.exists && (city.value as? String) == localized("Riyadh", "الرياض")
                }
                for suffix in ["08", "09"] {
                    let id = "headcount:sa:fixture-return-" + suffix
                    let row = app.buttons["discovery.job." + id]
                    try revealCVResult(row, app: app)
                    let before = row.frame
                    try require(whole(row, app: app) && cvResultsViewport(app).contains(before)
                                && (!first.exists || !whole(first, app: app)),
                        "The chosen row is several cards into the list", app: app)
                    let filterBefore = city.value as? String
                    if pending {
                        try require(ProcessInfo.processInfo.systemUptime - began < 240,
                            "The source with a 300-second delay cannot have completed before this tap", app: app)
                    }
                    captureCV("area09-" + mode + "-before-" + suffix + "-" + language, app: app)
                    row.tap()
                    let detail = app.navigationBars[localized("Opportunity", "فرصة")]
                    try wait("A single row action opens the job detail with one Back control", app: app) {
                        detail.exists && detail.buttons.count == 1
                    }
                    try require(app.staticTexts["Fictional Return Employer"].exists,
                        "The visible detail header retains the selected employer", app: app)
                    let availability = item("discovery.detail.freshness", app: app)
                    let posting = item("discovery.externalPosting", app: app)
                    try require(whole(availability, app: app) && whole(posting, app: app)
                                && availability.frame.maxY <= posting.frame.minY,
                        "Availability and the complete employer posting action appear together before scrolling", app: app)
                    captureCV("area55-posting-on-arrival-" + mode + "-" + suffix + "-" + language, app: app)
                    let marker = "Fictional posting reference RETURN-" + suffix
                        + ". This is an original offline navigation fixture."
                    let summary = app.staticTexts[marker]
                    try reveal(summary, app: app)
                    try require(summary.exists && summary.label == marker,
                        "The detail belongs to this exact posting despite identical titles and employer names", app: app)
                    captureCV("area09-" + mode + "-detail-" + suffix + "-" + language, app: app)
                    try chromeTap(detail.buttons.element, app: app)
                    try wait("One Back returns directly to the selected loaded row", app: app, timeout: 10) {
                        !detail.exists && list.exists && whole(row, app: app) && cvResultsViewport(app).contains(row.frame)
                    }
                    let after = row.frame
                    if pending {
                        try require(ProcessInfo.processInfo.systemUptime - began < 240,
                            "Return continuity is checked before the slow source can complete", app: app)
                    }
                    try require(abs(after.minY - before.minY) <= 8
                                && abs(after.height - before.height) <= 2
                                && (city.value as? String) == filterBefore,
                        "Returning preserves the same row position and active filter without scrolling or retry", app: app)
                    let value: [String: Any] = [
                        "language": language, "mode": mode, "jobID": id,
                        "elapsedFromLaunch": ProcessInfo.processInfo.systemUptime - began,
                        "beforeY": before.minY, "afterY": after.minY,
                        "beforeHeight": before.height, "afterHeight": after.height,
                        "cityBefore": filterBefore ?? "", "cityAfter": (city.value as? String) ?? "",
                        "postingReference": marker
                    ]
                    let bytes = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
                    let receipt = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.json")
                    receipt.name = "area09-return-geometry-" + mode + "-" + suffix + "-" + language
                    receipt.lifetime = .keepAlways
                    add(receipt)
                    captureCV("area09-" + mode + "-returned-" + suffix + "-" + language, app: app)
                }
                app.terminate()
            }
        }
    }

    func testHomeCVFindsJobsWithoutAnotherAction() throws {
        for language in ["en", "ar"] {
            try configure(language)
            modalNavigationTitle = nil
            let app = XCUIApplication()
            let locale = language == "ar" ? ("ar", "ar_JO") : ("en", "en_US")
            app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(locale.0))", "-AppleLocale", locale.1,
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
            app.launchEnvironment["CAREER_UI_CV_COVERAGE"] = "1"
            app.launch()
            let choose = app.buttons["home.addCV"]
            try wait("A fresh isolated guest opens directly on Start", app: app, timeout: 15) {
                item("acceptance.offline", app: app).exists
                    && app.tabBars.buttons[localized("Start", "البداية")].isSelected && choose.exists
            }
            try require(choose.label == localized("Find jobs from my CV", "ابحث عن وظائف بسيرتي الذاتية")
                        && choose.isEnabled && whole(choose, app: app)
                        && min(choose.frame.width, choose.frame.height) >= 44,
                        "The complete localized CV action is reachable before scrolling or navigating", app: app)
            let cvCard = app.cells.containing(.button, identifier: "home.addCV").firstMatch
            let manualSearch = app.buttons["home.discover"]
            try require(cvCard.exists && cvCard.buttons.count == 1 && manualSearch.exists
                        && !cvCard.buttons["home.discover"].exists && manualSearch.frame.minY >= cvCard.frame.maxY,
                        "The primary CV card has one action; manual search stays in a separate row below it", app: app)
            let expectedTabs = language == "ar" ? ["البداية", "البحث", "التقديم", "المحفوظات"]
                                                : ["Start", "Search", "Apply", "Saved"]
            try require(app.tabBars.buttons.count == expectedTabs.count
                        && expectedTabs.allSatisfy { app.tabBars.buttons[$0].exists }
                        && !app.navigationBars[localized("Application profile", "ملف التقديم")].exists
                        && !item("application.firstName", app: app).exists,
                        "First launch has the four existing tabs without Chat or a profile form", app: app)
            let google = app.buttons["home.login.google"]
            let linkedIn = app.buttons["home.login.linkedin"]
            let connectionCode = app.buttons["home.login.code"]
            let profileSetup = app.buttons["home.applicationProfile"]
            try require(google.exists && google.isHittable && linkedIn.exists && linkedIn.isHittable
                        && abs(google.frame.midY - linkedIn.frame.midY) < 8
                        && min(google.frame.width, google.frame.height) >= 44
                        && min(linkedIn.frame.width, linkedIn.frame.height) >= 44
                        && connectionCode.exists && connectionCode.isHittable
                        && profileSetup.exists && profileSetup.isHittable
                        && min(profileSetup.frame.width, profileSetup.frame.height) >= 44,
                        "Compact optional sign-in controls share a row with accessible touch targets; code and profile remain available", app: app)
            captureCV("home-cv-first-launch-" + language, app: app)
            try tap(choose, app: app)
            try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
            let searchTab = app.tabBars.buttons[localized("Search", "البحث")]
            let matchingJob = app.buttons["discovery.job.fixture-engineer"]
            let widerJob = app.buttons["discovery.job.fixture-engineer-wide"]
            let otherJob = app.buttons["discovery.job.fixture-cv-other"]
            let saudiResults = app.navigationBars[localized("Saudi jobs", "وظائف السعودية")]
            try wait("Choosing the PDF recovers the unavailable board and shows Saudi jobs", app: app, timeout: 35) {
                searchTab.isSelected && saudiResults.exists && widerJob.exists
            }
            let more = app.buttons["discovery.job.fixture-cv-paged"]
            try wait("More matching jobs load without a search or paging button", app: app, timeout: 20) {
                more.exists
            }
            try require(app.tabBars.buttons.count == 4
                        && !app.navigationBars[localized("Application profile", "ملف التقديم")].exists,
                        "The CV opens results through the four-tab app", app: app)
            try require(widerJob.label.localizedCaseInsensitiveContains("Software Engineer")
                        && app.buttons.matching(identifier: "discovery.job.fixture-engineer-wide").count == 1,
                        "Each eligible direct match is shown once", app: app)
            try require(["fixture-cv-foreign", "fixture-cv-foreign-page", "fixture-cv-remote", "fixture-cv-unrelated",
                         "fixture-cv-old", "fixture-cv-undated", "fixture-cv-stale"]
                        .allSatisfy { !app.buttons["discovery.job." + $0].exists },
                        "Out-of-scope, older, undated and stale jobs stay out of the results", app: app)
            let government = app.buttons["discovery.job.headcount:sa:fixture-government"]
            let privateSector = app.buttons["discovery.job.headcount:sa:fixture-private"]
            try wait("Recent government and private feed jobs appear without opening a job board", app: app) {
                government.exists && privateSector.exists
            }
            try require(government.label.contains(localized("Government role", "وظيفة حكومية")),
                "A verified government posting has its bilingual sector label", app: app)
            try require(privateSector.label.contains(localized("Private sector", "القطاع الخاص")) &&
                        privateSector.label.contains("البرمجيات"),
                "An English CV finds an Arabic equivalent with the bilingual sector label", app: app)
            let governmentSector = app.staticTexts["cvResults.job.sector.headcount:sa:fixture-government"]
            let privateSectorLabel = app.staticTexts["cvResults.job.sector.headcount:sa:fixture-private"]
            try require((widerJob.value as? String) == localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")
                        && !app.staticTexts["cvResults.job.match.fixture-engineer-wide"].exists,
                "The direct match keeps its bilingual accessibility meaning without repeating the section chip", app: app)
            try require(governmentSector.exists && governmentSector.label.contains(localized("Government role", "وظيفة حكومية")) &&
                        privateSectorLabel.exists && privateSectorLabel.label.contains(localized("Private sector", "القطاع الخاص")),
                "Verified government and private-sector signals remain explicit on their rows", app: app)
            try require(governmentSector.frame.width >= 44 && privateSectorLabel.frame.width >= 44 &&
                        government.frame.height < 180 && privateSector.frame.height < 200,
                "Sector text stays visible and the standard-size fixture rows stay compact", app: app)
            let governmentEmployer = app.staticTexts["cvResults.job.employer.headcount:sa:fixture-government"]
            let governmentCity = app.staticTexts["cvResults.job.city.headcount:sa:fixture-government"]
            let governmentAge = app.staticTexts["cvResults.job.postingAge.headcount:sa:fixture-government"]
            try require(governmentEmployer.exists && governmentCity.exists && governmentAge.exists && !governmentAge.label.isEmpty,
                "Employer, city and posting age have separate readable row fields", app: app)
            try require(!item("cvResults.linkedin", app: app).exists && !item("cvResults.externalBoards", app: app).exists,
                "The CV results do not send jobseekers to external search screens", app: app)
            try checkCVResultsTitle(app)
            captureCV("home-cv-first-screen-" + language, app: app)
            let filters = app.buttons["cvResults.filters"]
            let cityFilter = app.buttons["cvResults.removeCityFilter"]
            let sectorFilter = app.buttons["cvResults.removeSectorFilter"]
            let clearFilters = app.buttons["cvResults.clearFilters"]
            try require(!cityFilter.exists && !sectorFilter.exists && !clearFilters.exists,
                "Inactive filters do not crowd the results", app: app)
            try selectCVFilter(app.buttons[localized("Government", "القطاع الحكومي")], from: filters, app: app)
            try wait("Government narrows the loaded jobs immediately", app: app) {
                government.exists && !privateSector.exists && sectorFilter.exists &&
                    (sectorFilter.value as? String) == localized("Government", "القطاع الحكومي")
            }
            try selectCVFilter(app.buttons[localized("Private sector", "القطاع الخاص")], from: filters, app: app)
            try wait("Private jobs exclude government and unconfirmed employers", app: app) {
                privateSector.exists && !government.exists && !matchingJob.exists
            }
            try require(privateSector.label.contains("SAR"), "The card has the employer's published currency", app: app)
            let rowPay = app.staticTexts["cvResults.pay.headcount:sa:fixture-private"]
            try revealCVResult(privateSector, app: app)
            try require(whole(privateSector, app: app) && whole(rowPay, app: app) &&
                        cvResultsViewport(app).contains(privateSector.frame) && cvResultsViewport(app).contains(rowPay.frame),
                "The complete private result and its pay fit between the active filters and glass tab bar", app: app)
            try checkPinnedCVFilters(app)
            captureCV("home-cv-sector-filter-" + language, app: app)
            try tap(privateSector, app: app)
            let availability = app.staticTexts[localized("Application availability unverified",
                "لم يتم التحقق مما إذا كان التقديم متاحًا")]
            try require(availability.exists, "A listed posting explains that application availability is unverified", app: app)
            let matchReason = app.staticTexts["discovery.detail.cvMatch"]
            try reveal(matchReason, app: app)
            try require(matchReason.label.localizedCaseInsensitiveContains("Software Engineer") &&
                        matchReason.label.contains(localized("equivalent", "مكافئ")),
                "The detail identifies the equivalent title and the original CV role", app: app)
            let cityReason = app.staticTexts["discovery.detail.cvCity"]
            try require(cityReason.exists, "The matched city is identified separately from the role", app: app)
            let pay = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
                "discovery.detail.publishedPay", "SAR")).firstMatch
            try require(pay.exists,
                "The exact posting's published pay is available in the app", app: app)
            if language == "ar" {
                try require(pay.label.contains("من") && pay.label.contains("إلى"),
                    "Arabic explicitly distinguishes the low and high amounts", app: app)
            }
            captureCV("home-cv-match-reason-" + language, app: app)
            try chromeTap(app.navigationBars[localized("Opportunity", "فرصة")].buttons.firstMatch, app: app)
            try selectCVFilter(app.buttons[localized("All sectors", "كل القطاعات")], from: filters, app: app)
            let cityOption = app.buttons[localized("Riyadh", "الرياض")]
            try selectCVFilter(cityOption, from: filters, app: app)
            try wait("The CV city filter keeps Riyadh and removes a job in Jeddah", app: app) {
                cityFilter.exists && (cityFilter.value as? String) == localized("Riyadh", "الرياض") &&
                    !sectorFilter.exists && privateSector.exists && widerJob.exists && !matchingJob.exists
            }
            let pinnedCityFrames = try checkPinnedCVFilters(app)
            let cityFilteredCredit = item("cvResults.sourceCredit", app: app)
            // The List may not expose its credit until the last rows scroll into view.
            let privateRowBeforeScroll = privateSector.frame.minY
            try revealCVResult(cityFilteredCredit, app: app)
            try require(privateSector.exists && privateRowBeforeScroll - privateSector.frame.minY > 30 &&
                        (cityFilter.value as? String) == localized("Riyadh", "الرياض"),
                "The normal-size jobs really scroll while the selected city remains readable", app: app)
            try require(cityFilteredCredit.label.contains("Headcount Labs") &&
                        cityFilteredCredit.label.contains("ODbL 1.0") &&
                        cvResultsViewport(app).contains(cityFilteredCredit.frame),
                "The source and licence are readable inside the city-filtered results", app: app)
            try checkPinnedCVFilters(app, unchangedFrom: pinnedCityFrames)
            captureCV("home-cv-city-filter-scrolled-" + language, app: app)
            try selectCVFilter(app.buttons[localized("Government", "القطاع الحكومي")], from: filters, app: app)
            try wait("Both active filters are visible beside the government results", app: app) {
                cityFilter.exists && sectorFilter.exists && clearFilters.exists &&
                    government.exists && !privateSector.exists
            }
            try require(cityFilter.label.hasPrefix(localized("Clear", "مسح")) &&
                        cityFilter.label.contains(localized("City", "المدينة")) &&
                        sectorFilter.label.hasPrefix(localized("Clear", "مسح")) &&
                        sectorFilter.label.contains(localized("Employer sector", "قطاع جهة العمل")) &&
                        clearFilters.label == localized("Clear search filters", "مسح مرشحات البحث") &&
                        (cityFilter.value as? String) == localized("Riyadh", "الرياض") &&
                        (sectorFilter.value as? String) == localized("Government", "القطاع الحكومي"),
                "Each active filter names its removal action and selected value in the current language", app: app)
            let controls = [cityFilter, sectorFilter, clearFilters]
            try require(controls.allSatisfy {
                whole($0, app: app) && $0.frame.width >= 43.999 && $0.frame.height >= 43.999 &&
                    $0.frame.maxY <= government.frame.minY
            }, "Filter controls have whole 44-point targets above the jobs on a narrow screen", app: app)
            try require(!cityFilter.frame.intersects(sectorFilter.frame) &&
                        !cityFilter.frame.intersects(clearFilters.frame) &&
                        !sectorFilter.frame.intersects(clearFilters.frame),
                "Independent filter controls do not overlap", app: app)
            if abs(cityFilter.frame.midY - sectorFilter.frame.midY) < 1 {
                try require(language == "ar" ? cityFilter.frame.midX > sectorFilter.frame.midX
                                            : cityFilter.frame.midX < sectorFilter.frame.midX,
                    "Side-by-side filters follow the current reading direction", app: app)
            }
            try checkPinnedCVFilters(app)
            captureCV("home-cv-active-filters-" + language, app: app)
            try tap(sectorFilter, app: app)
            try wait("Removing only the sector keeps the CV city active", app: app) {
                cityFilter.exists && !sectorFilter.exists && clearFilters.exists &&
                    government.exists && privateSector.exists && widerJob.exists
            }
            try selectCVFilter(app.buttons[localized("Government", "القطاع الحكومي")], from: filters, app: app)
            try tap(cityFilter, app: app)
            try wait("Removing only the city keeps the government sector active", app: app) {
                !cityFilter.exists && sectorFilter.exists && clearFilters.exists &&
                    government.exists && !privateSector.exists
            }
            try selectCVFilter(cityOption, from: filters, app: app)
            try require(cityFilter.exists && sectorFilter.exists, "Both filters are active before clearing", app: app)
            try tap(clearFilters, app: app)
            try wait("One clear action removes both filters and restores the loaded results", app: app) {
                !cityFilter.exists && !sectorFilter.exists && !clearFilters.exists &&
                    government.exists && privateSector.exists && widerJob.exists
            }
            // The prefetched match makes the list longer. Scroll only after asserting it was loaded.
            try reveal(otherJob, app: app)
            let relatedMatch = app.staticTexts["cvResults.job.match.fixture-cv-other"]
            try require(relatedMatch.exists &&
                        relatedMatch.label == localized("Related jobs in Saudi Arabia", "وظائف ذات صلة في السعودية"),
                "The short related badge retains its full localized accessibility label", app: app)
            let attribution = item("cvResults.sourceCredit", app: app)
            try reveal(attribution, app: app)
            try require(attribution.label.contains("Headcount Labs") &&
                         attribution.frame.maxY <= app.tabBars.firstMatch.frame.minY + 1,
                "Provider credit can be read above the floating tab bar", app: app)
            captureCV("home-cv-results-" + language, app: app)
            app.terminate()
        }
    }

    func testManualSearchRowsKeepTheirOwnAccessibilityLabels() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(currentSearch: true)
            defer { app.terminate() }
            try tap(app.buttons["discovery.search"], app: app)
            let outcome = app.buttons["discovery.searchOutcome"]
            try wait("The manual search reports its result", app: app, timeout: 20) { outcome.exists }
            try tap(outcome, app: app)
            let row = app.buttons["discovery.job.fixture-bulk-1"]
            try reveal(row, app: app)
            let direct = localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")
            try require(row.label.contains("Synthetic role 01") && row.label.contains("Synthetic employer")
                        && !row.label.contains(direct) && (row.value as? String) != direct,
                        "The manual result keeps its own label without CV match context", app: app)
            captureCV("area02-manual-result", app: app)
            try tap(row, app: app)
            try wait("The same manual result link opens an opportunity", app: app) {
                app.navigationBars[localized("Opportunity", "فرصة")].exists
            }
        }
    }

    func testCVFirstViewportSectorAndAgeEnglish() throws { try verifyCVFirstViewportSectorAndAge("en") }
    func testCVFirstViewportSectorAndAgeArabic() throws { try verifyCVFirstViewportSectorAndAge("ar") }

    private func verifyCVFirstViewportSectorAndAge(_ language: String) throws {
        try configure(language)
        let app = try launchIsolatedGuest(cvCoverage: "1", contentSize: "UICTContentSizeCategoryL")
        defer { app.terminate() }
        guard app.frame.width >= 390 else { throw XCTSkip("This regular-size density baseline requires at least 390 points") }
        try chooseHomeCV("CV-Reader-Realistic.pdf", app: app)
        let id = "fixture-cv-paged"
        let rowID = "discovery.job." + id
        let list = app.collectionViews["cvResults.list"]
        let rows = list.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.job."))
        let row = rows[rowID]
        let sectors = row.staticTexts.matching(identifier: "cvResults.job.sector." + id)
        let ages = row.staticTexts.matching(identifier: "cvResults.job.postingAge." + id)
        try wait("The initial Search viewport settles with the paged fictional match", app: app, timeout: 45) {
            app.tabBars.buttons[localized("Search", "البحث")].isSelected
                && list.exists && row.exists && sectors.count == 1 && ages.count == 1
                && !item("cvResults.loading", app: app).exists
        }
        captureCV("area02-untouched-first-viewport", app: app)

        let bounds = cvResultsViewport(app), bar = app.tabBars.element.frame
        let save = list.buttons["discovery.quickSave." + id]
        try require(save.isHittable && bounds.contains(save.frame)
                    && (save.frame.maxX <= row.frame.minX + 1 || save.frame.minX >= row.frame.maxX - 1),
                    "At regular size the save target stays beside the visible posting", app: app)
        let onScreen = rows.allElementsBoundByIndex.map { (id: $0.identifier, frame: $0.frame) }.filter {
            [$0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height].allSatisfy(\.isFinite)
                && $0.frame.width > 0 && $0.frame.height > 0 && bounds.intersects($0.frame)
        }.sorted { $0.frame.minY < $1.frame.minY }
        let fullyVisible = onScreen.filter { bounds.contains($0.frame) }
        let sector = sectors.element, age = ages.element
        let sectorFrame = sector.frame, ageFrame = age.frame
        let lineDelta = abs(sectorFrame.midY - ageFrame.midY)
        func coordinates(_ frame: CGRect) -> [String: CGFloat] {
            ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height]
        }
        let evidence: [String: Any] = [
            "language": language, "viewport": coordinates(bounds), "tabBar": coordinates(bar),
            "expectedFirstRow": rowID, "visibleRows": onScreen.map(\.id), "fullyVisibleRowCount": fullyVisible.count,
            "sector": ["label": sector.label, "frame": coordinates(sectorFrame)],
            "age": ["label": age.label, "frame": coordinates(ageFrame)], "centerYDelta": lineDelta
        ]
        let json = try JSONSerialization.data(withJSONObject: evidence, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
        attachment.name = "area02-first-viewport-geometry-" + language
        attachment.lifetime = .keepAlways
        add(attachment)

        let expectedSector = localized("Employer sector · Not specified", "قطاع جهة العمل · غير محدد")
        let expectedAge = localized("yesterday", "أمس")
        let direct = localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")
        let heading = list.staticTexts[direct]
        try require(heading.exists && bounds.contains(heading.frame)
                    && (row.value as? String) == direct
                    && !row.staticTexts["cvResults.job.match." + id].exists,
                    "The visible section heading and accessible row value identify a direct match", app: app)
        let divider = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "·"))
        try require(onScreen.first?.id == rowID && fullyVisible.first?.id == rowID
                    && row.label.contains("Software Engineer, Product"),
                    "The same fixture posting is wholly visible as the first card, before any result scrolling", app: app)
        try require(sector.label == expectedSector && age.label == expectedAge
                    && row.label.contains(expectedSector) && row.label.contains(expectedAge)
                    && !row.label.replacingOccurrences(of: expectedSector, with: "").contains("·") && divider.count == 0,
                    "Sector and age are separate accessible facts without an extra spoken age divider", app: app)
        try require(bounds.contains(sectorFrame) && bounds.contains(ageFrame) && lineDelta <= 2,
                    "Regular-size sector and age share one visible line; vertical centers differ by \(lineDelta) points", app: app)
    }

    private func cvResultsViewport(_ app: XCUIApplication) -> CGRect {
        let lists = app.collectionViews.matching(identifier: "cvResults.list")
        guard lists.count == 1 else { return .null }
        return viewport(app).intersection(lists.element.frame)
    }

    @discardableResult
    private func checkPinnedCVFilters(_ app: XCUIApplication, unchangedFrom previous: [CGRect]? = nil) throws -> [CGRect] {
        let controls = ["cvResults.removeCityFilter", "cvResults.removeSectorFilter", "cvResults.editFilters", "cvResults.clearFilters"]
            .map { app.buttons[$0] }.filter(\.exists)
        let bounds = cvResultsViewport(app)
        // XCTest may report a 44-point SwiftUI target as 43.99999999999997.
        try require(controls.count >= 2 && bounds.height > 120 && controls.allSatisfy {
            whole($0, app: app) && $0.frame.width >= 43.999 && $0.frame.height >= 43.999 &&
                $0.frame.maxY <= bounds.minY
        }, "All active filter actions fit together above a separate usable results viewport", app: app)
        let frames = controls.map(\.frame)
        for index in frames.indices {
            try require(frames.dropFirst(index + 1).allSatisfy { !frames[index].intersects($0) },
                "Pinned filter actions remain separate touch targets", app: app)
        }
        if let previous {
            try require(previous.count == frames.count && zip(previous, frames).allSatisfy { pair in
                abs(pair.0.minX - pair.1.minX) < 1 && abs(pair.0.minY - pair.1.minY) < 1 &&
                    abs(pair.0.width - pair.1.width) < 1 && abs(pair.0.height - pair.1.height) < 1
            }, "Selected filter values stay in place while the job content actually scrolls", app: app)
        }
        return frames
    }

    private func revealCVResult(_ element: XCUIElement, app: XCUIApplication, forward: Bool = true) throws {
        for _ in 0..<24 {
            let bounds = cvResultsViewport(app)
            try require(!bounds.isNull && bounds.width > 44 && bounds.height > 120,
                "Result scrolling stays below active filters and above the glass tab bar", app: app)
            if whole(element, app: app) && bounds.contains(element.frame) { return }
            let frame = element.exists ? element.frame : .null
            let offset = frame.isNull ? bounds.height * (forward ? 1 : -1) : frame.midY - bounds.midY
            let distance = min(180, min(bounds.height * 0.45, max(28, abs(offset)))) * (offset < 0 ? -1 : 1)
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let from = origin.withOffset(CGVector(dx: bounds.midX - app.frame.minX,
                                                  dy: bounds.midY - app.frame.minY + distance / 2))
            let to = origin.withOffset(CGVector(dx: bounds.midX - app.frame.minX,
                                                dy: bounds.midY - app.frame.minY - distance / 2))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        try require(false, "The result field must be wholly readable inside the results viewport", app: app)
    }

    private func checkCVResultsTitle(_ app: XCUIApplication) throws {
        let title = localized("Saudi jobs", "وظائف السعودية")
        let navigation = app.navigationBars[title]
        let heading = navigation.staticTexts[title]
        try require(heading.exists && navigation.frame.contains(heading.frame) &&
                    navigation.buttons.allElementsBoundByIndex.allSatisfy { !$0.frame.intersects(heading.frame) },
            "The understandable results title stays inside its bar without overlapping controls", app: app)
    }

    func testCVFiltersAndResultsStayReadableAtAccessibilitySizes() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "1",
                                             contentSize: "UICTContentSizeCategoryAccessibilityXXXL")
            try tab("Start", "البداية", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
            let filters = app.buttons["cvResults.filters"]
            try wait("Fictional CV import still opens jobs automatically at the largest text size", app: app, timeout: 35) {
                app.tabBars.buttons[localized("Search", "البحث")].isSelected && filters.exists
            }
            try checkCVResultsTitle(app)
            try selectCVFilter(app.buttons[localized("Private sector", "القطاع الخاص")], from: filters, app: app)
            let cityOption = app.buttons[localized("Riyadh", "الرياض")]
            try selectCVFilter(cityOption, from: filters, app: app)
            let city = app.buttons["cvResults.removeCityFilter"]
            let sector = app.buttons["cvResults.removeSectorFilter"]
            let clear = app.buttons["cvResults.clearFilters"]
            try wait("Both selected values remain explicit at the largest text size", app: app) {
                city.exists && sector.exists && (city.value as? String) == localized("Riyadh", "الرياض") &&
                    (sector.value as? String) == localized("Private sector", "القطاع الخاص")
            }
            let pinnedFrames = try checkPinnedCVFilters(app)
            let privateJobID = "headcount:sa:fixture-private"
            let title = app.staticTexts["cvResults.job.title." + privateJobID]
            try revealCVResult(title, app: app)
            let pay = app.staticTexts["cvResults.pay." + privateJobID]
            try require(pay.exists, "The large-text row exposes its published-pay anchor", app: app)
            let payBeforeScroll = pay.frame.minY
            try require(cvResultsViewport(app).height >= pay.frame.height + 44,
                        "The largest-text results leave room for the posted pay and a touch target", app: app)
            captureCV("home-cv-active-filters-accessibility", app: app)
            for field in ["title", "employer", "city", "match", "sector", "postingAge"] {
                let value = app.staticTexts["cvResults.job." + field + ".headcount:sa:fixture-private"]
                try revealCVResult(value, app: app)
                try require(!value.label.isEmpty && whole(value, app: app) && cvResultsViewport(app).contains(value.frame),
                    "The large-text row keeps its readable " + field, app: app)
            }
            try revealCVResult(pay, app: app)
            try require(pay.label.contains("SAR") && whole(pay, app: app) && cvResultsViewport(app).contains(pay.frame),
                "Published pay remains fully reachable between the pinned filters and glass tab bar at large text", app: app)
            try require(payBeforeScroll - pay.frame.minY > 30 && (city.value as? String) == localized("Riyadh", "الرياض") &&
                        (sector.value as? String) == localized("Private sector", "القطاع الخاص"),
                "Large-text job content really scrolls while both selected filter values remain readable", app: app)
            try checkPinnedCVFilters(app, unchangedFrom: pinnedFrames)
            captureCV("home-cv-row-accessibility", app: app)
            let row = app.buttons["discovery.job." + privateJobID]
            let save = app.buttons["discovery.quickSave." + privateJobID]
            try revealCVResult(save, app: app)
            let saveFrame = save.frame
            // Allow the native list's horizontal insets and disclosure indicator.
            try require(save.isHittable && min(saveFrame.width, saveFrame.height) >= 43.999
                        && row.frame.width >= cvResultsViewport(app).width - 48
                        && saveFrame.minY >= row.frame.maxY - 1,
                        "At accessibility size the card uses the available width and Save stays tappable below it", app: app)
            captureCV("home-cv-save-below-row-accessibility", app: app)
            try selectCVFilter(app.buttons[localized("Jeddah", "جدة")], from: filters, app: app)
            let selectedCities = localized("Riyadh · Jeddah", "الرياض · جدة")
            let cityNames = city.staticTexts[selectedCities]
            try wait("Every selected city is visible by name without opening the large-text filter menu", app: app) {
                (city.value as? String) == selectedCities && cityNames.exists && whole(cityNames, app: app) &&
                    city.frame.contains(cityNames.frame) && filters.isHittable && clear.isHittable
            }
            try checkPinnedCVFilters(app)
            captureCV("home-cv-multiple-cities-accessibility-" + language, app: app)
            try tap(clear, app: app, forward: false)
            try wait("Clear remains a single action at the largest text size", app: app) {
                !city.exists && !sector.exists && !clear.exists
            }
            app.terminate()
        }
    }

    func testAhmadCVFindsLiveSaudiJobsWithoutAnotherAction() throws {
        guard let folder = ProcessInfo.processInfo.environment["CAREER_CV_READER_FILES_FOLDER"],
              folder.hasPrefix("Career Finder CV QA "), folder.count < 80 else {
            throw XCTSkip("Stage Ahmad's CV in the simulator Files provider first")
        }
        language = "en"
        phase = "live-cv-search"
        fixtureID = UUID().uuidString
        filesFolder = folder
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        let choose = app.buttons["home.addCV"]
        try wait("The production guest home offers CV search", app: app, timeout: 25) {
            choose.exists && choose.isHittable
        }
        try tap(choose, app: app)
        try chooseFileInFiles("Ahmad Operations CV.pdf", app: app)
        let resultsTitle = app.navigationBars[localized("Saudi jobs", "وظائف السعودية")]
        let listings = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.job."))
        try wait("The production app searches live Saudi listings after the CV is chosen", app: app, timeout: 60) {
            resultsTitle.exists && app.descendants(matching: .any)
                .matching(identifier: "cvResults.loading").count == 0
        }
        let labels = listings.allElementsBoundByIndex.map(\.label)
        let evidence = XCTAttachment(string: "Live Saudi listing rows visible to the app: \(labels.count)\n" + labels.joined(separator: "\n"))
        evidence.name = "ahmad-live-saudi-listing-count"
        evidence.lifetime = .keepAlways
        add(evidence)
        try require(listings.count > 0,
                    "The live CV search must show real Saudi listings, not synthetic fixtures", app: app)
        captureCV("ahmad-live-saudi-results", app: app)
    }

    func testArabicHomeShowsLocalizedCVFirstAction() throws {
        language = "ar"
        phase = "cv-reader"
        fixtureID = UUID().uuidString
        let app = try launchIsolatedGuest()
        try tab("Start", "البداية", app: app)
        let action = app.buttons["home.addCV"]
        let description = "أضف سيرتك الذاتية للعثور على وظائف حديثة في القطاعين الحكومي والخاص."
        let actionLabel = "ابحث عن وظائف بسيرتي الذاتية"
        try wait("The Arabic Start screen presents the CV import action", app: app) {
            action.exists && action.label.contains(actionLabel)
                && app.staticTexts[description].exists
        }
        try require(action.label.contains(actionLabel) && app.staticTexts[description].exists,
                    "The primary CV action and supporting description are localized in Arabic", app: app)
    }

    func testArabicProfileRendersMultiwordBrandsAndSentencePunctuation() throws {
        language = "ar"
        phase = "mixed-script"
        fixtureID = UUID().uuidString
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(ar)", "-AppleLocale", "ar_JO",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        app.launchEnvironment["CAREER_UI_APPLICATION_HISTORY"] = "cv-details"
        app.launch()
        defer { app.terminate() }
        try wait("The mixed-script case uses isolated offline acceptance", app: app, timeout: 15) {
            item("acceptance.offline", app: app).exists
        }
        try tab("Apply", "التقديم", app: app)
        try openProfile(app)
        let notice = item("profile.linkedinSuggestion.customService", app: app)
        try reveal(notice, app: app)
        let expected = "لعرض اقتراحات \u{2068}LinkedIn\u{2069}، اربط الهاتف بمساحة عمل في \u{2068}Career Finder\u{2069}. تبقى خدمتك المخصصة وملفها الشخصي منفصلين."
        try require(notice.label == expected,
            "The rendered Arabic profile has one Career Finder isolate with its period outside", app: app)
        try capture("arabic-mixed-script-profile", anchor: notice, app: app)
        let text = XCTAttachment(string: String(reflecting: notice.label))
        text.name = "arabic-mixed-script-profile-exact-label"
        text.lifetime = .keepAlways
        add(text)
    }

    func testCVResultsEditCityAndSectorInOneSheet() throws {
        for language in ["en", "ar"] {
            for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
                try configure(language)
                try exerciseCVFilterSheet(contentSize: size)
            }
        }
    }

    private func exerciseCVFilterSheet(contentSize: String) throws {
        let app = try launchIsolatedGuest(cvCoverage: "1", contentSize: contentSize)
        defer { app.terminate() }
        try tab("Start", "البداية", app: app)
        try tap(app.buttons["home.addCV"], app: app)
        try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)

        let search = app.tabBars.buttons[localized("Search", "البحث")]
        let filters = app.buttons["cvResults.filters"]
        let city = app.buttons["cvResults.removeCityFilter"]
        let sector = app.buttons["cvResults.removeSectorFilter"]
        let clear = app.buttons["cvResults.clearFilters"]
        let cityJeddah = app.buttons["cvResults.city.Jeddah"]
        let privateJob = app.buttons["discovery.job.headcount:sa:fixture-private"]
        let governmentJob = app.buttons["discovery.job.headcount:sa:fixture-government"]
        let jeddahJob = app.buttons["discovery.job.fixture-engineer"]
        let selected = localized("Selected", "محدد")
        try wait("Import opens Saudi CV results without another search action", app: app, timeout: 35) {
            search.isSelected && filters.exists && jeddahJob.exists
        }

        try openCVFilters(from: filters, app: app)
        for choice in [app.buttons["cvResults.sector.Private sector"], app.buttons["cvResults.city.Riyadh"], cityJeddah] {
            try tap(choice, app: app)
            try wait("The choice is selected while the same editor stays open", app: app) {
                (choice.value as? String) == selected && app.buttons["cvResults.filters.done"].exists
            }
        }
        captureCV("area50-filter-sheet-\(contentSize)", app: app)
        try closeCVFilters(app)

        let cities = localized("Riyadh · Jeddah", "الرياض · جدة")
        let privateSector = localized("Private sector", "القطاع الخاص")
        try wait("The same results show both named cities and the selected sector", app: app) {
            search.isSelected && city.staticTexts[cities].exists && (sector.value as? String) == privateSector &&
                privateJob.exists && !governmentJob.exists
        }
        let edit = app.buttons["cvResults.editFilters"]
        try openCVFilters(from: contentSize == "UICTContentSizeCategoryL" ? edit : filters, app: app)
        try reveal(cityJeddah, app: app)
        try require((cityJeddah.value as? String) == selected, "Reopening preserves the city selection", app: app)
        try tap(cityJeddah, app: app)
        try wait("One city can be removed in the editor", app: app) {
            (cityJeddah.value as? String) == localized("Not selected", "غير محدد")
        }
        try closeCVFilters(app)
        try wait("Removing Jeddah preserves Riyadh and the private-sector filter", app: app) {
            (city.value as? String) == localized("Riyadh", "الرياض") && (sector.value as? String) == privateSector
        }
        try tap(clear, app: app)
        try wait("Clear All removes both restrictions with one tap", app: app) {
            !city.exists && !sector.exists && search.isSelected &&
                filters.label.contains(localized("All Saudi cities", "كل مدن السعودية"))
        }
        try revealCVResult(jeddahJob, app: app)
    }

    func testCVResultsCityChoiceAndReset() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "1")
            try tab("Start", "البداية", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
            let filters = app.buttons["cvResults.filters"]
            let city = app.buttons["cvResults.removeCityFilter"]
            let sector = app.buttons["cvResults.removeSectorFilter"]
            let riyadh = app.buttons["discovery.job.fixture-engineer-wide"]
            let jeddah = app.buttons["discovery.job.fixture-engineer"]
            let allCities = app.buttons[localized("All Saudi cities", "كل مدن السعودية")]
            let jeddahOption = app.buttons[localized("Jeddah", "جدة")]
            let riyadhOption = app.buttons[localized("Riyadh", "الرياض")]
            try wait("A guest CV upload opens accepted Saudi jobs without a manual search", app: app, timeout: 35) {
                app.tabBars.buttons[localized("Search", "البحث")].isSelected && filters.exists && riyadh.exists
            }
            try require(!city.exists && filters.label.contains(localized("All Saudi cities", "كل مدن السعودية")),
                        "The default stays Saudi-wide despite the fictional Riyadh CV", app: app)
            captureCV("area20-saudi-wide", app: app)

            try selectCVFilter(jeddahOption, from: filters, app: app)
            try wait("Selecting Jeddah narrows the loaded Saudi results", app: app) {
                (city.value as? String) == localized("Jeddah", "جدة") && jeddah.exists && !riyadh.exists
            }
            let edit = app.buttons["cvResults.editFilters"]
            try require(edit.exists && edit.label == localized("Edit search filters", "تعديل مرشحات البحث"),
                        "The active city filter offers a visible edit action", app: app)
            try selectCVFilter(riyadhOption, from: edit, app: app)
            try openCVFilters(from: filters, app: app)
            try wait("Both canonical city choices are selected in the editor", app: app) {
                (jeddahOption.value as? String) == localized("Selected", "محدد") &&
                    (riyadhOption.value as? String) == localized("Selected", "محدد") && allCities.exists
            }
            captureCV("area20-multiple-city-editor-" + language, app: app)
            try closeCVFilters(app)
            try wait("Both cities remain in the same accepted search with one compact city control", app: app) {
                let names = city.value as? String ?? ""
                return city.exists && names.contains(localized("Jeddah", "جدة")) &&
                    names.contains(localized("Riyadh", "الرياض")) && riyadh.exists && jeddah.exists
            }
            try require(app.buttons.matching(identifier: "cvResults.removeCityFilter").count == 1,
                        "Multiple cities keep one removable city control", app: app)
            try require(city.staticTexts[localized("Jeddah · Riyadh", "جدة · الرياض")].exists,
                        "Two selected cities are visible without reopening the menu", app: app)
            try checkPinnedCVFilters(app)
            captureCV("area20-multiple-cities-selected-" + language, app: app)

            try selectCVFilter(jeddahOption, from: filters, app: app)
            try wait("Toggling Jeddah off preserves Riyadh and its results", app: app) {
                (city.value as? String) == localized("Riyadh", "الرياض") && riyadh.exists && !jeddah.exists
            }
            try selectCVFilter(riyadhOption, from: filters, app: app)
            try wait("Removing the final city restores Saudi-wide scope", app: app) {
                !city.exists && riyadh.exists && jeddah.exists &&
                    filters.label.contains(localized("All Saudi cities", "كل مدن السعودية"))
            }

            try selectCVFilter(jeddahOption, from: filters, app: app)
            try selectCVFilter(riyadhOption, from: filters, app: app)
            try selectCVFilter(allCities, from: filters, app: app)
            try wait("The explicit Saudi-wide choice clears every selected city", app: app) {
                !city.exists && riyadh.exists && jeddah.exists
            }
            captureCV("area20-reset-saudi-wide-" + language, app: app)

            try selectCVFilter(jeddahOption, from: filters, app: app)
            try selectCVFilter(riyadhOption, from: filters, app: app)
            try tap(city, app: app)
            try wait("The single pinned clear-city control resets multiple cities", app: app) { !city.exists }
            try selectCVFilter(app.buttons[localized("Government", "القطاع الحكومي")], from: filters, app: app)
            try selectCVFilter(jeddahOption, from: filters, app: app)
            try selectCVFilter(riyadhOption, from: filters, app: app)
            try selectCVFilter(allCities, from: filters, app: app)
            try require(!city.exists && sector.exists,
                        "Clearing all cities preserves the independently chosen sector", app: app)
            try tap(app.buttons["cvResults.clearFilters"], app: app)
            try require(!city.exists && !sector.exists, "Clear all resets the remaining restriction", app: app)
            app.terminate()
        }
    }

    func testHomeCVFindsTheRequestedTrainingProgram() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "tamheer")
            try tab("Start", "البداية", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            let file = localized("CV-Reader-Tamheer.pdf", "CV-Reader-Tamheer-Ar.pdf")
            try chooseFileInFiles(file, app: app)
            let match = app.buttons["discovery.job.headcount:sa:fixture-accountant-tamheer"]
            try wait("Importing a CV finds the requested program and occupation", app: app, timeout: 35) {
                match.exists &&
                    app.staticTexts[localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")].exists
            }
            try require(match.label.contains("محاسب") && match.label.contains(localized("Tamheer", "تمهير")) &&
                        !app.buttons["discovery.job.headcount:sa:fixture-accountant-co-op"].exists &&
                        !app.buttons["discovery.job.headcount:sa:fixture-software-tamheer"].exists,
                "The CV gets an Arabic accounting job labeled Tamheer without other programs or occupations", app: app)
            captureCV("home-cv-tamheer-match-" + language, app: app)
            try tap(match, app: app)
            let detail = app.navigationBars[localized("Opportunity", "فرصة")]
            try wait("The selected Tamheer posting opens in detail", app: app) { detail.exists }
            let posting = item("discovery.externalPosting", app: app)
            try reveal(posting, app: app)
            try require(posting.label == localized("Apply on the employer’s website", "التقديم عبر موقع جهة العمل"),
                        "The employer posting remains the application action", app: app)
            let disclosure = app.staticTexts["discovery.detail.program.eligibility"]
            try reveal(disclosure, app: app)
            try require(disclosure.label.contains(localized("Tamheer", "تمهير")) &&
                        disclosure.label.contains(localized("Your eligibility is unverified.", "لم يتم التحقق من أهليتك.")),
                "The program title keeps personal eligibility unverified in both languages", app: app)
            let guidance = item("discovery.detail.program.guidance", app: app)
            try reveal(guidance, app: app)
            try require(guidance.label == localized("Official Tamheer rules (HRDF)", "شروط تمهير الرسمية لدى هدف"),
                        "Public program rules are a separate action", app: app)
            captureCV("home-cv-tamheer-guidance-" + language, app: app)
            app.terminate()
        }
    }

    func testHomeCVExplainsWhenOnlyRelatedJobsAreAvailable() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "related-only")
            try tab("Start", "البداية", app: app)
            try tap(app.buttons["home.addCV"], app: app)
            try chooseFileInFiles("CV-Reader-Realistic.pdf", app: app)
            let status = app.staticTexts["cvResults.matchStatus"]
            let related = app.buttons["discovery.job.fixture-cv-other"]
            try wait("A related Saudi opening loads automatically after CV import", app: app, timeout: 30) {
                status.exists && related.exists
            }
            try require(status.label == localized("No direct CV matches from the past 30 days in the sources we checked.",
                                                    "لم نجد في المصادر التي فحصناها وظائف تطابق سيرتك مباشرةً ونُشرت خلال آخر ٣٠ يومًا.") &&
                        app.staticTexts[localized("Related jobs in Saudi Arabia", "وظائف ذات صلة في السعودية")].exists &&
                        !app.staticTexts[localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")].exists,
                "The CV results distinguish a related opening from a direct match", app: app)
            let relatedMatch = app.staticTexts["cvResults.job.match.fixture-cv-other"]
            try require(relatedMatch.exists &&
                        relatedMatch.label == localized("Related jobs in Saudi Arabia", "وظائف ذات صلة في السعودية"),
                "The related result itself carries the bilingual related-match label", app: app)
            captureCV("home-cv-related-only-" + language, app: app)
            app.terminate()
        }
    }

    private func openCVFilters(from trigger: XCUIElement, app: XCUIApplication) throws {
        try chromeTap(trigger, app: app)
        modalNavigationTitle = localized("Search filters", "مرشحات البحث")
        try wait("The filter editor opens", app: app) { app.buttons["cvResults.filters.done"].exists }
    }

    private func closeCVFilters(_ app: XCUIApplication) throws {
        let done = app.buttons["cvResults.filters.done"]
        try chromeTap(done, app: app)
        try wait("Done returns to CV results", app: app) { !done.exists && app.buttons["cvResults.filters"].exists }
        modalNavigationTitle = nil
    }

    private func selectCVFilter(_ option: XCUIElement, from trigger: XCUIElement, app: XCUIApplication) throws {
        try openCVFilters(from: trigger, app: app)
        try tap(option, app: app)
        try closeCVFilters(app)
    }

    private func showStart(_ app: XCUIApplication) throws {
        if !app.tabBars.buttons[localized("Start", "البداية")].isSelected {
            try tab("Start", "البداية", app: app)
        }
    }

    private func chooseHomeCV(_ filename: String, replacing: Bool = false, app: XCUIApplication,
                              forward: Bool = true) throws {
        try showStart(app)
        if replacing {
            try openHomeCVReplacement(app)
        } else {
            try tap(app.buttons["home.addCV"], app: app, forward: forward)
        }
        try chooseFileInFiles(filename, app: app)
    }

    private func openHomeCVReplacement(_ app: XCUIApplication) throws {
        try tap(app.buttons["home.savedSearchCV"], app: app)
        let change = app.buttons["home.changeSearchCV"]
        try wait("The saved CV menu offers a replacement", app: app) { change.exists && change.isHittable }
        try chromeTap(change, app: app)
    }

    private func requireHomeCVMatch(_ app: XCUIApplication, jobID: String = "fixture-engineer-wide") throws {
        try wait("The selected CV opens Search without another action", app: app, timeout: 60) {
            app.tabBars.buttons[self.localized("Search", "البحث")].isSelected
        }
        try wait("The matching section contains the expected fictional job", app: app, timeout: 45) {
            app.staticTexts[self.localized("Jobs matching your CV", "وظائف تناسب سيرتك الذاتية")].exists
                && app.buttons["discovery.job." + jobID].exists
        }
        try require(!app.buttons["application.review.submit"].exists, "Finding jobs does not open an application submission", app: app)
    }

    private func showSavedHomeCV(_ filename: String, app: XCUIApplication, forward: Bool = true) throws {
        try showStart(app)
        let saved = app.buttons["home.savedSearchCV"]
        try reveal(saved, app: app, forward: forward)
        try require(saved.label.contains(filename), "Home retains the selected CV filename", app: app)
    }

    func testHomeStructuredPDFPersistsProfileAndReopensSearch() throws {
        try configure("en")
        var app = try launchIsolatedGuest(cvCoverage: "1")
        try openProfile(app, fromHome: true)
        try enter("application.city", value: "Jeddah", app: app)
        try nav("Save", app: app)
        try wait("The existing profile field is saved", app: app) { self.modalIsClosed("Application profile", app: app) }
        modalNavigationTitle = nil

        let filename = "CV-Home-Structured.pdf"
        try chooseHomeCV(filename, app: app, forward: false)
        try requireHomeCVMatch(app)
        try showSavedHomeCV(filename, app: app)
        app.terminate()

        app = try launchIsolatedGuest(cvCoverage: "1")
        try openProfile(app, fromHome: true)
        let firstName = try profileValue("application.firstName", app: app, forward: false)
        let email = try profileValue("application.email", app: app, forward: true)
        let city = try profileValue("application.city", app: app, forward: true)
        let resume = item("application.resume.currentFilename", app: app)
        try reveal(resume, app: app)
        try require(firstName == "Ada" && email == "ada@example.test" && city == "Jeddah" && resume.label == filename,
                    "Cold reopen keeps the PDF and fills missing fields while preserving the manually saved city", app: app)
        try require(!item("profile.cvReview.reselect", app: app).exists, "The original PDF remains available on this phone", app: app)
        captureCV("home-retained-pdf-after-relaunch", app: app)
        try nav("Cancel", app: app)
        try wait("The application profile closes", app: app) { self.modalIsClosed("Application profile", app: app) }
        modalNavigationTitle = nil
        try showSavedHomeCV(filename, app: app, forward: false)
        try tap(app.buttons["home.addCV"], app: app, forward: false)
        try requireHomeCVMatch(app)
        try require(!app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists,
                    "The saved search opens results without picking the PDF again", app: app)
        app.terminate()
    }

    func testHomeSavedCVCancelsFilesReplacementAcrossRelaunch() throws {
        for locale in ["en", "ar"] {
            try configure(locale)
            let filename = "CV-Home-Structured.pdf"
            var app = try launchIsolatedGuest(cvCoverage: "1")
            defer { app.terminate() }
            try chooseHomeCV(filename, app: app)
            try requireHomeCVMatch(app, jobID: "fixture-engineer-wide")
            try showSavedHomeCV(filename, app: app)
            try openHomeCVReplacement(app)
            try dismissFilesPicker(app)

            let files = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            try wait("Files Cancel returns to Start without starting a new CV read", app: app, timeout: 15) {
                !files.exists && app.tabBars.buttons[localized("Start", "البداية")].isSelected
                    && app.buttons["home.savedSearchCV"].exists
                    && !item("home.readingCV", app: app).exists
                    && !item("home.cvSearchIssue", app: app).exists
            }
            try showSavedHomeCV(filename, app: app)
            captureCV("home-files-cancel-retained-cv", app: app)
            app.terminate()

            app = try launchIsolatedGuest(cvCoverage: "1")
            try openProfile(app, fromHome: true)
            let firstName = try profileValue("application.firstName", app: app, forward: false)
            let email = try profileValue("application.email", app: app, forward: true)
            let resume = item("application.resume.currentFilename", app: app)
            try reveal(resume, app: app)
            try require(firstName == "Ada" && email == "ada@example.test" && resume.label == filename,
                        "The original CV and profile survive Files Cancel and a cold relaunch", app: app)
            let profileTitle = localized("Application profile", "ملف التقديم")
            try nav(localized("Cancel", "إلغاء"), app: app)
            try wait("The unchanged profile closes", app: app) { self.modalIsClosed(profileTitle, app: app) }
            modalNavigationTitle = nil

            try showSavedHomeCV(filename, app: app, forward: false)
            try tap(app.buttons["home.addCV"], app: app, forward: false)
            try requireHomeCVMatch(app, jobID: "fixture-engineer-wide")
            try require(!app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists,
                        "The persisted Software Engineer CV still opens its match without choosing another file", app: app)
            captureCV("home-files-cancel-retained-match-after-relaunch", app: app)
        }
    }

    func testHomeCVReplacementKeepsOnlyNewRoleWhileOldSearchPending() throws {
        for locale in ["en", "ar"] {
            try configure(locale)
            let original = "CV-Home-Structured.pdf"
            let replacement = "CV-Home-Accountant.pdf"
            let accountant = "discovery.job.headcount:sa:fixture-replacement-accountant"
            var app = try launchIsolatedGuest(cvCoverage: "result-return-pending")
            defer { app.terminate() }

            let began = ProcessInfo.processInfo.systemUptime
            try chooseHomeCV(original, app: app)
            let old = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try wait("The first CV has a visible result while its employer page is pending", app: app, timeout: 45) {
                old.exists
            }
            try require(ProcessInfo.processInfo.systemUptime - began < 240,
                        "The original source's 300-second fixture has not completed", app: app)
            try showSavedHomeCV(original, app: app)
            try chooseHomeCV(replacement, replacing: true, app: app)
            let current = app.buttons[accountant]
            try wait("The replacement CV shows its own role while the employer page is pending", app: app, timeout: 45) {
                current.exists
            }
            try require(ProcessInfo.processInfo.systemUptime - began < 240
                        && current.label.contains("Accountant") && !old.exists,
                        "The replaced Software Engineer result is absent from the Accountant search", app: app)
            captureCV("area17-new-results-" + locale, app: app)
            try showSavedHomeCV(replacement, app: app)
            try openProfile(app, fromHome: true)
            let resume = item("application.resume.currentFilename", app: app)
            try reveal(resume, app: app)
            try require(resume.label == original,
                        "Replacing the search CV preserves the original application PDF", app: app)
            try nav(localized("Cancel", "إلغاء"), app: app)
            app.terminate()

            app = try launchIsolatedGuest(cvCoverage: "result-return-pending")
            try showSavedHomeCV(replacement, app: app)
            try tap(app.buttons["home.addCV"], app: app)
            let reopened = app.buttons[accountant]
            try wait("Cold reopen searches with the replacement CV", app: app, timeout: 45) {
                reopened.exists
            }
            let reopenedOld = app.buttons["discovery.job.headcount:sa:fixture-return-01"]
            try require(reopened.label.contains("Accountant") && !reopenedOld.exists,
                        "Only the replacement role returns after relaunch", app: app)
            captureCV("area17-reopened-results-" + locale, app: app)
            try showSavedHomeCV(replacement, app: app)
            try openProfile(app, fromHome: true)
            let reopenedResume = item("application.resume.currentFilename", app: app)
            try reveal(reopenedResume, app: app)
            try require(reopenedResume.label == original,
                        "Cold reopen retains the original application PDF alongside the new search CV", app: app)
            captureCV("area17-replacement-pending-" + locale, app: app)
        }
    }

    func testHomeBulletedWorkHistoryFindsJobs() throws {
        for (language, filename) in [("en", "CV-Home-Bulleted-Experience.pdf"),
                                     ("ar", "CV-Home-Bulleted-Experience-Arabic.txt")] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "1")
            try chooseHomeCV(filename, app: app)
            try requireHomeCVMatch(app)
            try showSavedHomeCV(filename, app: app)
            app.terminate()
        }
    }

    func testHomePartialPDFSearchShowsReadWarning() throws {
        try configure("en")
        let app = try launchIsolatedGuest(cvCoverage: "1")
        try chooseHomeCV("CV-Home-Partial.pdf", app: app)
        try requireHomeCVMatch(app)
        let warning = app.staticTexts["cvResults.partialCV"]
        try require(warning.exists && warning.label.contains("Only part of your CV could be read"),
                    "A 13-page CV with its role on page one shows a partial read while finding jobs", app: app)
        captureCV("home-partial-cv-results", app: app)
        app.terminate()
    }

    func testHomeUnreadableRoleStaysOnStartWithoutSaving() throws {
        for language in ["en", "ar"] {
            try configure(language)
            let app = try launchIsolatedGuest(cvCoverage: "1")
            try tab("Search", "البحث", app: app)
            let notice = item("discovery.sourceScope", app: app)
            try wait("Manual search offers only available paths", app: app) {
                notice.exists && notice.label.contains(localized("search is unavailable", "غير متاح"))
                    && !item("discovery.search", app: app).exists
            }
            try tap(app.buttons[localized("Back to Start", "العودة إلى البداية")], app: app)
            for filename in ["CV-Home-Role-On-Page-13.pdf", "CV-Home-Blank.pdf"] {
                try chooseHomeCV(filename, app: app)
                let issue = app.staticTexts["home.cvSearchIssue"]
                try wait("An unreadable role keeps Start open: " + filename, app: app, timeout: 35) {
                    issue.exists && issue.label.contains(localized("Choose a clearer file.", "اختر ملفًا أوضح."))
                        && app.tabBars.buttons[localized("Start", "البداية")].isSelected
                }
                try require(!app.buttons["home.savedSearchCV"].exists && !app.buttons["discovery.job.fixture-engineer"].exists,
                            "A CV without a recognized role is neither saved nor shown as a match", app: app)
                captureCV("home-unreadable-role-" + language + "-" + filename, app: app)
            }
            app.terminate()
        }
    }

    func testHomeRejectedPDFReplacementPreservesOriginal() throws {
        try configure("en")
        let app = try launchIsolatedGuest(cvCoverage: "1")
        let original = "CV-Home-Structured.pdf"
        try chooseHomeCV(original, app: app)
        try requireHomeCVMatch(app)
        let files = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        let issue = app.staticTexts["home.cvSearchIssue"]
        for (filename, expected) in [("CV-Home-Malformed.pdf", "This PDF could not be read"),
                                     ("CV-Home-Locked.pdf", "without a password"),
                                     ("CV-Home-Different-Identity.pdf", "differs from your saved profile")] {
            try chooseHomeCV(filename, replacing: true, app: app)
            try wait("The rejected replacement reports its own issue: " + filename, app: app, timeout: 30) {
                guard !files.exists, app.tabBars.buttons["Start"].isSelected,
                      issue.exists, issue.label.contains(expected) else { return false }
                let bounds = self.viewport(app)
                return [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite)
                    && bounds.width > 0 && bounds.height > 120
            }
            try reveal(issue, app: app, forward: false)
            try showSavedHomeCV(original, app: app)
        }
        try tap(app.buttons["home.addCV"], app: app)
        try requireHomeCVMatch(app)
        app.terminate()
    }

    func testHomeArabicScannedCVFindsAndRetainsTrainingSearch() throws {
        try configure("ar")
        let app = try launchIsolatedGuest(cvCoverage: "tamheer")
        let filename = "CV-Home-Arabic-Scan.pdf"
        try chooseHomeCV(filename, app: app)
        try requireHomeCVMatch(app, jobID: "headcount:sa:fixture-accountant-tamheer")
        captureCV("home-arabic-scan-training-match", app: app)
        try showSavedHomeCV(filename, app: app)
        app.terminate()
    }

    func testHomeMarkdownCVUsesCandidateFieldsForSearch() throws {
        try configure("en")
        let app = try launchIsolatedGuest(cvCoverage: "1")
        let filename = "CV-Home-Mixed.md"
        try chooseHomeCV(filename, app: app)
        try requireHomeCVMatch(app)
        try showSavedHomeCV(filename, app: app)
        try openProfile(app, fromHome: true)
        let email = try profileValue("application.email", app: app, forward: false)
        let city = try profileValue("application.city", app: app, forward: true)
        let title = try profileValue("application.headline", app: app, forward: true)
        try require(email == "candidate@example.test" && city == "الرياض" && title == "Software Engineer",
                    "The Markdown CV retains the candidate contact, city and job title from its bilingual header", app: app)
        captureCV("markdown-candidate-profile", app: app)
        app.terminate()
    }

    func testHomeNestedRasterPDFFindsRole() throws {
        try configure("en")
        let app = try launchIsolatedGuest(cvCoverage: "1")
        let filename = "CV-Home-Nested-Raster.pdf"
        try chooseHomeCV(filename, app: app)
        try requireHomeCVMatch(app)
        try showSavedHomeCV(filename, app: app)
        app.terminate()
    }

    func testHomeCVSearchReadsWordPhotoAndText() throws {
        try configure("en")
        var app = try launchIsolatedGuest(cvCoverage: "1")
        for (index, filename) in ["CV-Word.docx", "CV-Photo.png", "CV-Text.txt"].enumerated() {
            try chooseHomeCV(filename, replacing: index > 0, app: app)
            try requireHomeCVMatch(app)
            app.terminate()
            app = try launchIsolatedGuest(cvCoverage: "1")
            try showSavedHomeCV(filename, app: app)
        }
        try tap(app.buttons["home.addCV"], app: app)
        try requireHomeCVMatch(app)
        app.terminate()
    }

    private func cancelPicker(_ app: XCUIApplication) throws {
        let choose = item("application.resume.picker", app: app)
        try tap(choose, app: app)
        try dismissFilesPicker(app)
    }

    private func dismissFilesPicker(_ app: XCUIApplication) throws {
        let files = app.navigationBars.matching(identifier: "FullDocumentManagerViewControllerNavigationBar").element
        let tabs = app.tabBars.matching(identifier: "DOC.browsingModeTabBar").element
        let recents = tabs.buttons.matching(NSPredicate(format: "label == %@", localized("Recents", "الحديثة"))).element
        try wait("Files Recents is available", app: app, timeout: 20) { files.exists && whole(recents, app: app, chrome: true) }
        recents.tap()
        let cancel = files.buttons.matching(NSPredicate(format: "label == %@", localized("Cancel", "إلغاء"))).element
        try wait("The exact Files Cancel is wholly visible and hittable", app: app, timeout: 20) {
            whole(cancel, app: app, chrome: true)
        }
        try require(whole(cancel, app: app, chrome: true), "Only the real Files Cancel can close the picker", app: app)
        cancel.tap()
        try wait("The OS Files picker closes after Cancel", app: app, timeout: 10) { !files.exists }
    }

    private func enter(_ id: String, value: String, app: XCUIApplication) throws {
        let field = item(id, app: app)
        try tap(field, app: app, forward: false)
        field.typeText(value)
        let done = app.buttons.matching(NSPredicate(format: "label == %@", localized("Done typing", "انتهيت من الكتابة"))).element
        if done.exists { done.tap() }
        try require((field.value as? String) == value, "Typed profile value stays exact", app: app)
    }

    private func appendTo(_ id: String, value: String, app: XCUIApplication) throws -> String {
        let field = item(id, app: app)
        try tap(field, app: app, forward: false)
        let previous = try XCTUnwrap(field.value as? String)
        field.typeText(value)
        let done = app.buttons.matching(NSPredicate(format: "label == %@", localized("Done typing", "انتهيت من الكتابة"))).element
        if done.exists { done.tap() }
        let edited = try XCTUnwrap(field.value as? String)
        try require(edited != previous && edited.contains(value), "An imported field can be edited in the draft", app: app)
        return edited
    }

    private func profileValue(_ id: String, app: XCUIApplication, forward: Bool) throws -> String {
        let field = item(id, app: app)
        try reveal(field, app: app, forward: forward)
        if id == "application.country" { return field.label }
        return try XCTUnwrap(field.value as? String, "The visible profile field has a value: \(id)")
    }

    private func captureCV(_ name: String, app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "cv-reader-\(language)-\(name)"
        image.lifetime = .keepAlways
        add(image)
    }

    func testNewProfileOffersCVBeforeManualEntry() throws {
        language = "en"
        phase = "cv-entry"
        fixtureID = UUID().uuidString
        let app = try launchIsolatedGuest()
        try openProfile(app)
        let choose = item("application.resume.picker", app: app)
        let contact = item("profile.enterContactDetails", app: app)
        let name = item("application.firstName", app: app)
        try require(choose.isHittable && contact.isHittable && choose.frame.maxY <= contact.frame.minY,
                    "A fresh profile offers the PDF picker before the manual shortcut", app: app)
        contact.tap()
        try wait("The manual shortcut reveals the first field", app: app, timeout: 5) {
            name.exists && name.isHittable
        }
    }

    func testTextPDFAutoFillReplaceCancelAndSavedMetadata() throws {
        try configure("en")
        let app = try launch()
        try openProfile(app)
        let metadata = item("profile.cvReview.reselect", app: app)
        try reveal(metadata, app: app)
        try require(metadata.label.contains("Choose the PDF again"), "Cloud-only saved CV gives a truthful reselect path", app: app)
        captureCV("saved-metadata", app: app)
        try enter("application.city", value: "Jeddah", app: app)
        try selectPDF("CV-Reader-Realistic.pdf", app: app)
        try require(item("profile.cvImport.undo", app: app).exists,
                    "The imported details can be undone before Save", app: app)
        let phone = item("application.phone", app: app)
        try reveal(phone, app: app, forward: false)
        try wait("PDFKit fills the empty phone before Save", app: app, timeout: 15) {
            phone.exists && (phone.value as? String) == "+966 501234567"
        }
        let keptFirst = try profileValue("application.firstName", app: app, forward: false)
        let keptEmail = try profileValue("application.email", app: app, forward: true)
        let keptCity = try profileValue("application.city", app: app, forward: true)
        let countryA = try profileValue("application.country", app: app, forward: true)
        try require(countryA.contains("Saudi"), "PDF A fills the empty country", app: app)
        try require(keptFirst == "Synthetic" && keptEmail == "synthetic@example.invalid" && keptCity == "Jeddah",
                    "Existing and manually entered fields are preserved", app: app)
        let linkedInA = try profileValue("application.linkedin", app: app, forward: true)
        try require(linkedInA.hasPrefix("https://www.linkedin.com/in/ada-noor"),
                    "The LinkedIn field shows the imported link before Save", app: app)
        captureCV("text-prefilled-a", app: app)
        let editedPhone = try appendTo("application.phone", value: "0", app: app)
        try cancelPicker(app)
        try require(item("application.resume.currentFilename", app: app).label == "CV-Reader-Realistic.pdf",
                    "Cancel retains the selected snapshot", app: app)
        try require(try profileValue("application.phone", app: app, forward: false) == editedPhone,
                    "Cancel keeps the manual edit to an imported field", app: app)
        try selectPDF("CV-Reader-B.pdf", app: app)
        let nameB = try profileValue("application.firstName", app: app, forward: false)
        let emailB = try profileValue("application.email", app: app, forward: true)
        let phoneB = try profileValue("application.phone", app: app, forward: true)
        let cityB = try profileValue("application.city", app: app, forward: true)
        let countryB = try profileValue("application.country", app: app, forward: true)
        let linkedInB = try profileValue("application.linkedin", app: app, forward: true)
        try require(nameB == "Synthetic" && cityB == "Jeddah" && emailB == "synthetic@example.invalid",
                    "PDF B keeps the original and typed profile values", app: app)
        try require(phoneB == editedPhone, "PDF B keeps the manually edited imported phone", app: app)
        try require(countryB != countryA, "PDF B clears the untouched imported country", app: app)
        try require(linkedInB.isEmpty || linkedInB == "LinkedIn profile (optional)",
                    "PDF B clears the untouched imported LinkedIn field", app: app)
        captureCV("text-replaced-b", app: app)
        try nav("Cancel", app: app)
        let keep = app.buttons["Save draft on this phone"]
        try wait("The edited profile can be kept locally", app: app) { keep.exists }
        keep.tap()
        try wait("The closed English profile sheet releases the home screen", app: app, timeout: 10) {
            modalIsClosed(localized("Application profile", "ملف التقديم"), app: app)
        }
        try openProfile(app)
        let savedPhone = try profileValue("application.phone", app: app, forward: false)
        let savedFilename = item("application.resume.currentFilename", app: app)
        try reveal(savedFilename, app: app, forward: true)
        try require(savedFilename.label == "CV-Reader-B.pdf" && savedPhone == editedPhone,
                    "The edited profile and PDF snapshot survive reopening", app: app)
    }

    func testArabicScannedPDFAutoFillUndoAndSavedRead() throws {
        try configure("ar")
        let app = try launch()
        try openProfile(app)
        try selectPDF("CV-Reader-Scan.pdf", app: app)
        let city = item("application.city", app: app)
        try reveal(city, app: app, forward: false)
        try wait("Vision fills the scanned CV city before Save", app: app, timeout: 30) {
            city.exists && (city.value as? String) == "الرياض"
        }
        let name = try profileValue("application.firstName", app: app, forward: false)
        let email = try profileValue("application.email", app: app, forward: true)
        try require(name == "Synthetic" && email == "synthetic@example.invalid",
                    "Arabic scan keeps existing profile entries", app: app)
        captureCV("arabic-scan-prefilled", app: app)
        try tap(item("profile.cvImport.undo", app: app), app: app)
        let undoneCity = try profileValue("application.city", app: app, forward: false)
        try require(undoneCity.isEmpty || undoneCity == city.placeholderValue,
                    "Undo removes the imported city", app: app)
        let filename = item("application.resume.currentFilename", app: app)
        try reveal(filename, app: app, forward: true)
        try require(filename.label == "CV-Reader-Scan.pdf", "Undo retains the selected PDF", app: app)
        captureCV("arabic-scan-undone", app: app)
        try nav("إلغاء", app: app)
        let keep = app.buttons["حفظ المسودة على هذا الهاتف"]
        try wait("The Arabic draft can be kept locally", app: app) { keep.exists }
        keep.tap()
        try wait("The closed Arabic profile sheet releases the home screen", app: app, timeout: 10) {
            modalIsClosed(localized("Application profile", "ملف التقديم"), app: app)
        }
        try openProfile(app)
        try tap(item("profile.cvReview.read", app: app), app: app)
        try reveal(city, app: app, forward: false)
        try wait("A saved local PDF can be read again", app: app, timeout: 30) {
            city.exists && (city.value as? String) == "الرياض"
        }
        captureCV("arabic-saved-reread", app: app)
    }

    func testLegacySavedPDFReadsOnOpenOnceAndRespectsUndoAndClear() throws {
        func nameIsBlank(_ field: XCUIElement) -> Bool {
            guard field.exists, let placeholder = field.placeholderValue, !placeholder.isEmpty else { return false }
            guard let value = field.value else { return true }
            guard let name = value as? String else { return false }
            return name.isEmpty || name == placeholder
        }

        try configure("en")
        let app = try launchIsolatedGuest()
        try openProfile(app)
        try enter("application.city", value: "Tabuk", app: app)
        try selectPDF("CV-Reader-Realistic.pdf", app: app, forward: false)
        try wait("The normal new Files import fills a fictional name", app: app, timeout: 15) {
            (item("application.firstName", app: app).value as? String) == "Ada"
        }
        try tap(item("profile.cvImport.undo", app: app), app: app)
        try nav("Save", app: app)
        try wait("The local PDF and manual city save", app: app) {
            modalIsClosed("Application profile", app: app)
        }

        // This one isolated relaunch models a PDF saved by a reader without the new marker.
        app.terminate()
        app.launchEnvironment["CAREER_UI_CV_LEGACY_REOPEN"] = "1"
        app.launch()
        app.launchEnvironment.removeValue(forKey: "CAREER_UI_CV_LEGACY_REOPEN")
        try tab("Apply", "التقديم", app: app)
        try openProfile(app)
        try wait("Opening the legacy saved PDF fills the empty name without a tap", app: app, timeout: 20) {
            (item("application.firstName", app: app).value as? String) == "Ada"
        }
        try require(try profileValue("application.city", app: app, forward: true) == "Tabuk",
                    "The rescue keeps the manual city instead of replacing it", app: app)
        captureCV("legacy-open-prefilled", app: app)
        try tap(item("profile.cvImport.undo", app: app), app: app)
        try nav("Cancel", app: app)
        try wait("Undo restores the original profile and closes without a Save prompt", app: app) {
            modalIsClosed("Application profile", app: app)
        }

        try openProfile(app)
        let first = item("application.firstName", app: app)
        let read = item("profile.cvReview.read", app: app)
        try reveal(read, app: app)
        try require(read.exists && !item("profile.cvImport.undo", app: app).exists,
                    "A completed rescue leaves an explicit reread choice on reopen", app: app)
        try reveal(first, app: app, forward: false)
        try require(nameIsBlank(first), "Undo remains cleared on repeat open", app: app)
        try tap(read, app: app)
        try reveal(first, app: app, forward: false)
        try wait("An explicit reread can refill the same saved PDF", app: app, timeout: 20) {
            (first.value as? String) == "Ada"
        }
        try tap(first, app: app, forward: false)
        first.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        try require(nameIsBlank(first), "The imported name can be cleared intentionally", app: app)
        try nav("Save", app: app)
        try wait("Manual clear saves", app: app) { modalIsClosed("Application profile", app: app) }
        try openProfile(app)
        try reveal(read, app: app)
        try require(read.exists && !item("profile.cvImport.undo", app: app).exists,
                    "The saved PDF remains available without automatic refill", app: app)
        try reveal(first, app: app, forward: false)
        try require(nameIsBlank(first), "A manually cleared name stays clear on reopen", app: app)
        try require(try profileValue("application.city", app: app, forward: true) == "Tabuk",
                    "The manually entered city remains saved", app: app)
        captureCV("legacy-clear-preserved", app: app)
    }

    func testWrappedExpertisePDFSkillsSurvivePrimarySave() throws {
        try configure("en")
        let app = try launchIsolatedGuest()
        try openProfile(app)
        try selectPDF("CV-Reader-Expertise.pdf", app: app)
        let expected = "Ceramics production, Training schedules, Batch planning and quality review, Kiln maintenance, Inventory checks, Client handoffs, Safety inspections, Blender, Krita, Inkscape, GIMP, Rhino, AutoCAD"
        try require(try profileValue("application.skills", app: app, forward: true) == expected,
                    "The real Files PDF fills exactly seven expertise items and six named tools", app: app)
        captureCV("expertise-before-save", app: app)
        try nav("Save", app: app)
        try wait("Primary Save closes the guest profile", app: app, timeout: 15) {
            modalIsClosed("Application profile", app: app)
        }

        app.terminate()
        modalNavigationTitle = nil
        app.launch()
        try wait("The saved guest draft reloads offline", app: app, timeout: 15) {
            item("acceptance.offline", app: app).exists
        }
        try tab("Apply", "التقديم", app: app)
        try openProfile(app)
        try require(try profileValue("application.skills", app: app, forward: true) == expected,
                    "Primary Save retains the exact source-backed skills after a cold reload", app: app)
        let filename = item("application.resume.currentFilename", app: app)
        try reveal(filename, app: app, forward: false)
        try require(filename.label == "CV-Reader-Expertise.pdf",
                    "The same selected PDF remains attached after primary Save", app: app)
        captureCV("expertise-after-reload", app: app)
    }

    func testPhysicalToolLinesFillDistinctSkillsFromFiles() throws {
        try configure("en")
        let app = try launchIsolatedGuest()
        try openProfile(app)
        try selectPDF("CV-Reader-Tools-Lines.pdf", app: app)
        try require(try profileValue("application.skills", app: app, forward: true) == "Swift, Git, SQL",
                    "Plain Tools lines fill distinct Skills without inventing a joined name", app: app)
        captureCV("distinct-tool-lines-before-save", app: app)
        try nav("Save", app: app)
        try wait("Primary Save closes the profile with distinct tool names", app: app, timeout: 15) {
            modalIsClosed("Application profile", app: app)
        }
    }

    func testLaterCandidateContactPDFPrimarySaveAndColdReload() throws {
        try configure("en")
        let app = try launchIsolatedGuest()
        try openProfile(app)
        let first = item("application.firstName", app: app)
        try require((first.value as? String) != "Mira", "The isolated guest has no candidate profile", app: app)
        try selectPDF("CV-Reader-Later-Contact.pdf", app: app)
        try reveal(first, app: app, forward: true)
        try wait("The real selected PDF fills its later candidate name", app: app, timeout: 20) {
            first.exists && (first.value as? String) == "Mira"
        }
        let before = [
            try profileValue("application.lastName", app: app, forward: true),
            try profileValue("application.email", app: app, forward: true),
            try profileValue("application.phone", app: app, forward: true),
            try profileValue("application.city", app: app, forward: true),
            try profileValue("application.country", app: app, forward: true),
            try profileValue("application.linkedin", app: app, forward: true),
            try profileValue("application.website", app: app, forward: true)
        ]
        try require(before[0] == "Example" && before[1] == "mira@example.test"
            && before[2] == "+966 501234567" && before[3] == "Jeddah" && before[4].contains("Saudi")
            && before[5] == "https://www.linkedin.com/in/mira-example"
            && before[6] == "https://example.com/portfolio/mira",
            "Only the candidate contact values appear before primary Save", app: app)
        captureCV("later-contact-before-save", app: app)
        try nav("Save", app: app)
        try wait("Primary Save closes the guest profile", app: app, timeout: 15) {
            modalIsClosed("Application profile", app: app)
        }

        app.terminate()
        modalNavigationTitle = nil
        app.launch()
        try wait("The saved guest draft reloads offline", app: app, timeout: 15) {
            item("acceptance.offline", app: app).exists
        }
        try tab("Apply", "التقديم", app: app)
        try openProfile(app)
        let after = [
            try profileValue("application.firstName", app: app, forward: true),
            try profileValue("application.lastName", app: app, forward: true),
            try profileValue("application.email", app: app, forward: true),
            try profileValue("application.phone", app: app, forward: true),
            try profileValue("application.city", app: app, forward: true),
            try profileValue("application.country", app: app, forward: true),
            try profileValue("application.linkedin", app: app, forward: true),
            try profileValue("application.website", app: app, forward: true)
        ]
        try require(after[0] == "Mira" && after[1] == "Example" && after[2] == "mira@example.test"
            && after[3] == "+966 501234567" && after[4] == "Jeddah" && after[5].contains("Saudi")
            && after[6] == "https://www.linkedin.com/in/mira-example"
            && after[7] == "https://example.com/portfolio/mira",
            "Primary Save retains the candidate fields after a cold reload", app: app)
        let filename = item("application.resume.currentFilename", app: app)
        try reveal(filename, app: app, forward: false)
        try require(filename.label == "CV-Reader-Later-Contact.pdf",
            "The exact selected PDF remains attached after primary Save", app: app)
        captureCV("later-contact-after-reload", app: app)

        try tap(item("profile.cvSections", app: app), app: app)
        modalNavigationTitle = "CV sections"
        let sectionFields = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "profile.cvSection."))
        let candidate = sectionFields.matching(NSPredicate(format: "label == %@", "Contact me")).element
        let references = sectionFields.matching(NSPredicate(format: "label == %@", "References")).element
        try reveal(candidate, app: app)
        let candidateText = try XCTUnwrap(candidate.value as? String)
        try reveal(references, app: app)
        let referenceText = try XCTUnwrap(references.value as? String)
        try require(referenceText.contains("bea-reviewer") && referenceText.contains("/portfolio/bea")
            && !referenceText.contains("mira-example") && !referenceText.contains("/portfolio/mira")
            && candidateText.contains("mira-example") && candidateText.contains("/portfolio/mira")
            && !candidateText.contains("bea-reviewer") && !candidateText.contains("/portfolio/bea"),
            "Recruiter links remain only in their original References section", app: app)
        captureCV("later-contact-original-sections", app: app)
    }

    func testArabicCorruptTextPDFWarnsWithoutInventingContactDetails() throws {
        try configure("ar")
        let app = try launch()
        try openProfile(app)
        try enter("application.city", value: "Jeddah", app: app)

        let email = item("application.email", app: app)
        try require((email.value as? String) == "synthetic@example.invalid",
                    "The synthetic fixture starts with an existing email", app: app)
        try tap(email, app: app, forward: false)
        email.press(forDuration: 1.1)
        let selectAll = app.menuItems.matching(NSPredicate(format:
            "label == %@", "تحديد الكل")).element
        try wait("The real text editing menu offers Select All", app: app, timeout: 10) {
            selectAll.exists && selectAll.isHittable
        }
        selectAll.tap()
        email.typeText(XCUIKeyboardKey.delete.rawValue)
        let done = app.buttons.matching(NSPredicate(format: "label == %@", "انتهيت من الكتابة")).element
        if done.exists { done.tap() }
        let emptyEmail = email.value as? String ?? ""
        try require(emptyEmail.isEmpty || emptyEmail == email.placeholderValue,
                    "The email is empty before importing the selected PDF", app: app)

        let phone = item("application.phone", app: app)
        let emptyPhone = phone.value as? String ?? ""
        try require(emptyPhone.isEmpty || emptyPhone == phone.placeholderValue,
                    "The phone is empty before importing the selected PDF", app: app)
        try selectPDF("CV-Reader-Corrupt-Ar.pdf", app: app)

        let partial = item("profile.cvReview.partial", app: app)
        try reveal(partial, app: app)
        try wait("The on-device Arabic review warns that only part of the PDF was read", app: app, timeout: 60) {
            partial.exists && partial.label == "أمكن قراءة جزء فقط من هذه السيرة الذاتية على هذا الجهاز. تحقق من التفاصيل بمقارنتها بملف \u{2068}PDF\u{2069} بنفسك."
        }
        captureCV("corrupt-arabic-partial-warning", app: app)
        try require(try profileValue("application.email", app: app, forward: false) == "testing@example.test",
                    "The readable synthetic email fills the previously empty field", app: app)
        let city = try profileValue("application.city", app: app, forward: false)
        let firstName = try profileValue("application.firstName", app: app, forward: false)
        let headline = try profileValue("application.headline", app: app, forward: true)
        try require(city == "Jeddah" && firstName == "Synthetic",
                    "Existing edited city and synthetic name remain unchanged", app: app)
        try require(headline == "مهندسة برمجيات",
            "Arabic Vision recovers the visibly readable role from the damaged text layer", app: app)
        let importedPhone = try profileValue("application.phone", app: app, forward: false)
        try require(importedPhone.isEmpty || importedPhone == phone.placeholderValue,
                    "The corrupt Unicode layer does not invent a phone number", app: app)
        captureCV("corrupt-arabic-contact-fields", app: app)
    }

    func testChooseCVValueForAnExistingFieldAndUndo() throws {
        try configure("en")
        var app = try launchIsolatedGuest()
        try openProfile(app)
        try enter("application.firstName", value: "Synthetic", app: app)
        try enter("application.email", value: "synthetic@example.invalid", app: app)
        try selectPDF("CV-Reader-Realistic.pdf", app: app, forward: false)
        try tap(item("profile.cvReview.expand", app: app), app: app)
        let useName = item("profile.cvReview.use.firstName", app: app)
        try reveal(useName, app: app)
        try require(useName.label.contains("First or single name") && useName.label.contains("Ada"),
                    "The choice identifies the field and CV value to VoiceOver", app: app)
        try tap(useName, app: app)
        try require(try profileValue("application.firstName", app: app, forward: true) == "Ada",
                    "The chosen CV name replaces the current draft name", app: app)
        try require(try profileValue("application.email", app: app, forward: true) == "synthetic@example.invalid",
                    "The untouched account email stays in the draft", app: app)

        try tap(item("profile.cvImport.undo", app: app), app: app, forward: false)
        // Undo collapses the review and can leave the contact field above the visible rows.
        try require(try profileValue("application.firstName", app: app, forward: false) == "Synthetic",
                    "Undo restores the value present before the choice", app: app)
        try tap(item("profile.cvReview.read", app: app), app: app, forward: false)
        try tap(item("profile.cvReview.expand", app: app), app: app)
        try tap(item("profile.cvReview.use.email", app: app), app: app)
        try nav("Save", app: app)
        try wait("The profile closes after saving the chosen CV value", app: app) {
            modalIsClosed("Application profile", app: app)
        }
        app.terminate()
        app = try launchIsolatedGuest()
        try openProfile(app)
        try require(try profileValue("application.email", app: app, forward: true) == "a.example@example.test",
                    "The selected email survives Save and reopening", app: app)
        try require(try profileValue("application.firstName", app: app, forward: false) == "Synthetic",
                    "The restored name is still saved", app: app)
    }

    func testCVLocationChoiceKeepsCityAndCountryTogether() throws {
        for selectedLanguage in ["en", "ar"] {
            try configure(selectedLanguage)
            let app = try launchIsolatedGuest()
            try openProfile(app)
            try selectPDF("CV-Reader-Paris.pdf", app: app)
            try tap(item("profile.cvReview.expand", app: app), app: app)
            try require(try profileValue("application.city", app: app, forward: true) == "Paris",
                        "The original CV fills the Paris city", app: app)
            let france = localized("France", "فرنسا")
            let saudiArabia = localized("Saudi Arabia", "السعودية")
            try require(try profileValue("application.country", app: app, forward: true).contains(france),
                        "The original CV fills the France country", app: app)
            try nav(localized("Save", "حفظ"), app: app)
            try wait("The original profile saves before a new CV is selected", app: app) {
                modalIsClosed(localized("Application profile", "ملف التقديم"), app: app)
            }

            try openProfile(app)
            try selectPDF("CV-Reader-Realistic.pdf", app: app)
            try tap(item("profile.cvReview.expand", app: app), app: app)
            let choice = item("profile.cvReview.use.location", app: app)
            try reveal(choice, app: app)
            try require(choice.label.contains("Riyadh") && choice.label.contains(saudiArabia),
                        "The single location choice tells VoiceOver both imported values", app: app)
            try require(!item("profile.cvReview.use.city", app: app).exists
                        && !item("profile.cvReview.use.country", app: app).exists,
                        "The complete CV location has one apply action", app: app)
            captureCV("cv-location-choice", app: app)
            try tap(choice, app: app)
            try require(try profileValue("application.city", app: app, forward: false) == "Riyadh",
                        "The selected city is applied from the new CV", app: app)
            try require(try profileValue("application.country", app: app, forward: true).contains(saudiArabia),
                        "The selected location applies the matching country in the same choice", app: app)
            try tap(item("profile.cvImport.undo", app: app), app: app)
            try require(try profileValue("application.city", app: app, forward: false) == "Paris",
                        "Undo restores the previous city", app: app)
            try require(try profileValue("application.country", app: app, forward: true).contains(france),
                        "Undo restores the previous country", app: app)

            try tap(item("profile.cvReview.read", app: app), app: app)
            try tap(item("profile.cvReview.expand", app: app), app: app)
            try tap(item("profile.cvReview.use.location", app: app), app: app)
            let editedCity = try appendTo("application.city", value: " East", app: app)
            try selectPDF("CV-Reader-B.pdf", app: app)
            try require(try profileValue("application.city", app: app, forward: false) == editedCity,
                        "Replacing the CV preserves the manually edited city", app: app)
            try require(try profileValue("application.country", app: app, forward: true).contains(saudiArabia),
                        "Replacing the CV keeps the country paired with the manually edited city", app: app)
            app.terminate()
        }
    }

    func testCVSectionWordingAndEditingSurviveReopening() throws {
        try configure("en")
        var app = try launch()
        try openProfile(app)
        try selectPDF("CV-Reader-Realistic.pdf", app: app)
        let open = item("profile.cvSections", app: app)
        try tap(open, app: app)
        modalNavigationTitle = "CV sections"
        let summaryFilter = NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
                                        "profile.cvSection.", "Professional Summary")
        let summary = app.descendants(matching: .any).matching(summaryFilter).firstMatch
        try reveal(summary, app: app)
        try require(summary.value as? String == "Built synthetic systems for testing.",
                    "The summary is filled with its original wording", app: app)
        summary.tap()
        summary.typeText(" Updated.")
        let done = app.buttons["Done typing"]
        let keyboard = app.keyboards.firstMatch
        try wait("Done typing is reachable from a CV section", app: app) {
            done.exists && done.isHittable && keyboard.exists
        }
        try require(min(done.frame.width, done.frame.height) >= 44,
                    "The CV section has a full-size Done typing action", app: app)
        captureCV("section-keyboard", app: app)
        done.tap()
        try wait("Done typing closes the keyboard in the CV section", app: app) {
            !done.exists && (!keyboard.exists || !keyboard.frame.intersects(app.frame))
        }
        let edited = try XCTUnwrap(summary.value as? String)
        try require(edited.contains("Updated."), "A CV section can be edited", app: app)
        try chromeTap(app.navigationBars["CV sections"].buttons.element(boundBy: 0), app: app)
        modalNavigationTitle = "Application profile"
        try nav("Cancel", app: app)
        let keep = app.buttons["Save draft on this phone"]
        try wait("Saving the edited sections is offered", app: app) { keep.exists }
        keep.tap()
        try wait("The profile closes after saving the edited CV sections", app: app) {
            modalIsClosed("Application profile", app: app)
        }
        app.terminate()
        app = try launch()
        try openProfile(app)
        try tap(item("profile.cvSections", app: app), app: app)
        modalNavigationTitle = "CV sections"
        try wait("The CV sections editor reopens", app: app) {
            navigationBars("CV sections", app: app).count == 1
        }
        let reopened = app.descendants(matching: .any).matching(summaryFilter).firstMatch
        try reveal(reopened, app: app)
        try require(reopened.value as? String == edited, "The saved section keeps the edited text after relaunch", app: app)
    }

    func testRealisticPDFCityFlowsThroughExplicitSearchAndActionableZero() throws {
        try configure("en")
        phase = "cv-search"
        let app = try launch(riyadhBoardSuggestion: true)
        try openProfile(app)
        try selectPDF("CV-Reader-Realistic.pdf", app: app)

        let review = item("profile.cvReview.expand", app: app)
        try wait("The selected synthetic PDF offers its on-device detail review", app: app, timeout: 15) { review.exists }
        try tap(review, app: app)
        let reviewCity = app.staticTexts.matching(NSPredicate(format:
            "identifier == %@ AND label == %@", "profile.cvReview.city", "Riyadh")).element
        try reveal(reviewCity, app: app)
        try require(reviewCity.exists && reviewCity.label == "Riyadh",
                    "The CV review names its source-backed city", app: app)
        try require(try profileValue("application.city", app: app, forward: false) == "Riyadh",
                    "The empty application city is filled from the actual selected PDF", app: app)
        let targetRoles = item("application.targetRoles", app: app)
        try reveal(targetRoles, app: app)
        try require(["", "Target roles, separated by commas"].contains(targetRoles.value as? String ?? ""),
                    "The PDF headline does not silently become a target role", app: app)
        captureCV("reviewed-imported-city", app: app)

        try nav("Cancel", app: app)
        let keep = app.buttons["Save draft on this phone"]
        try wait("The imported city and exact PDF can be saved as a phone draft", app: app) { keep.exists }
        keep.tap()
        modalNavigationTitle = nil
        try tab("Search", "البحث", app: app)
        let location = item("discovery.location", app: app)
        try wait("Search still has its own unfilled location", app: app) {
            location.exists && ["", "Location text (optional)"].contains(location.value as? String ?? "")
        }
        try require(!item("discovery.profileRoles", app: app).exists,
                    "No target role is inferred from the CV headline", app: app)
        let keyword = item("discovery.keywords", app: app)
        try tap(keyword, app: app, forward: false)
        keyword.typeText("software")
        let done = app.buttons["Done typing"]
        if done.exists { done.tap() }
        let city = item("discovery.profileCity", app: app)
        try tap(city, app: app, forward: false)
        try require((location.value as? String) == "Riyadh",
                    "The saved city enters Search only after the user's explicit choice", app: app)
        let empty = item("discovery.empty", app: app)
        try reveal(empty, app: app)
        try require(empty.label.contains("Start a job search"),
                    "Choosing the city must not search employer boards", app: app)
        captureCV("city-chosen-before-search", app: app)

        try tap(item("discovery.search", app: app), app: app, forward: false)
        let outcome = item("discovery.searchOutcome", app: app)
        try wait("The explicit offline search returns a complete zero with a visible route to options", app: app, timeout: 20) {
            outcome.exists && outcome.label.contains("No matches")
        }
        try tap(outcome, app: app, forward: false)
        let saudiBoards = item("discovery.saudiBoardSuggestion", app: app)
        try wait("The zero-result view offers a concrete Saudi employer-board search", app: app) { saudiBoards.exists }
        try reveal(saudiBoards, app: app)
        try require(saudiBoards.isEnabled, "The Saudi-board recovery is actionable", app: app)
        captureCV("actionable-riyadh-zero", app: app)
    }
}
