#if CAREER_SAVED_COMPARISON_LAYOUT
import XCTest

/// Opt-in visual checks for the actual Saved comparison sheet. The normal
/// feature acceptance and its helpers remain unchanged in their original file.
@MainActor
final class CareerFinderSavedComparisonLayoutUITests: SavedComparisonUITestCase {
    private var accessibilityText = false
    private var longNames = false
    private var requestedSize = "UICTContentSizeCategoryL"

    override func launch() throws -> XCUIApplication {
        modalTitle = nil
        let app = XCUIApplication()
        let contentSize = accessibilityText ? "UICTContentSizeCategoryAccessibilityXXXL" : requestedSize
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(language))",
            "-AppleLocale", language == "ar" ? "ar_JO" : "en_US", "-UIPreferredContentSizeCategoryName", contentSize]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        app.launchEnvironment["CAREER_UI_SAVED_COMPARISON"] = "two-openings"
        if longNames { app.launchEnvironment["CAREER_UI_SAVED_COMPARISON_LONG"] = language == "ar" ? "ar" : "1" }
        app.launch()
        try wait("The layout check opens the actual isolated Saved fixture", app: app) {
            item("acceptance.offline", app: app).exists
        }
        try require(app.tabBars.buttons.count == 4, "The actual four-tab app is present", app: app)
        try chromeTap(app.tabBars.buttons.matching(NSPredicate(format: "label == %@", localized("Saved", "المحفوظات"))).element, app: app)
        let title = contentSize.hasPrefix("UICTContentSizeCategoryAccessibility")
            ? localized("Saved", "المحفوظات") : localized("Saved opportunities", "الفرص المحفوظة")
        try wait("The actual Saved screen is open", app: app) { bars(title, app: app).count == 1 }
        return app
    }

    private func exercise(language: String, accessibilityText: Bool) throws {
        self.accessibilityText = accessibilityText
        begin(language: language, phase: accessibilityText ? "layout-accessibility" : "layout-standard")
        let app = try launch()
        try choose(b, selected: true, count: 1, app: app)
        try choose(a, selected: true, count: 2, app: app, forward: false)
        if accessibilityText {
            try selectSavedFilter(localized("Follow-ups", "المتابعات"), app: app)
        }
        try showApplied(app)
        let open = button("saved.comparison.open", app: app)
        try require(comparisonControlIsReachable(open, app: app),
                    "Compare two is reachable above the tab bar at the requested text size", app: app)
        record("comparison-ready", app: app, anchor: open)
        try chromeTap(open, app: app)
        modalTitle = localized("Compare two openings", "مقارنة فرصتين")
        try wait("The actual comparison sheet is open", app: app) {
            bars(modalTitle!, app: app).count == 1 && item("saved.comparison.content", app: app).exists
        }
        let cases = [
            (b, "Jeddah", localized("Interview", "مقابلة"), day(2030, 2, 20),
             localized("Not recorded", "غير مسجّل"), localized("Not recorded", "غير مسجّل")),
            (a, localized("Riyadh", "الرياض"), localized("Applied", "تم التقديم"), day(2030, 1, 10),
             "Synthetic Harbor board", checked())
        ]
        let suffixes = ["title", "location", "source", "checkedAt", "stage", "followUp", "employer"]

        if !accessibilityText {
            // No scrolling is performed before these checks. Both complete
            // openings must fit in the natural sheet opening at standard text.
            for (id, _, _, _, _, _) in cases {
                for suffix in suffixes + ["company"] {
                    let element = fact(id, suffix, app: app)
                    try require(whole(element, app: app),
                        "Both openings keep their whole \(suffix) in the first comparison viewport", app: app)
                }
                try require(normalized(fact(id, "company", app: app).label) == employer,
                    "Each column retains the actual employer", app: app)
            }
            for suffix in suffixes {
                let left = fact(b, suffix, app: app).frame
                let right = fact(a, suffix, app: app).frame
                try require(language == "ar" ? left.minX >= right.maxX : left.maxX <= right.minX,
                    "The two \(suffix) cells are separate and follow the app's reading direction", app: app)
                try require(abs(left.minY - right.minY) <= 2,
                    "The two \(suffix) values share a comparison row", app: app)
            }
        }

        for (id, city, stage, followUp, source, check) in cases {
            let title = fact(id, "title", app: app)
            if accessibilityText { try reveal(title, app: app) }
            try require(whole(title, app: app) && normalized(title.label) == role,
                "Each opening retains its wholly readable original role", app: app)
            if accessibilityText { try capture(id + "-title", anchor: title, app: app) }
            for (suffix, value) in [("location", city), ("source", source), ("checkedAt", check),
                                    ("stage", stage), ("followUp", followUp)] {
                let element = fact(id, suffix, app: app)
                if accessibilityText { try reveal(element, app: app) }
                try require(whole(element, app: app)
                    && normalized(element.label + " " + (element.value as? String ?? "")).contains(value),
                    "The correct opening retains its readable \(suffix)", app: app)
                if !accessibilityText && suffix != "location" {
                    try require(normalized(element.label).contains(city),
                        "A shared-row accessible fact identifies its own location", app: app)
                }
                if accessibilityText && suffix == "checkedAt" {
                    try capture(id + "-checked", anchor: element, app: app)
                }
            }
            let link = fact(id, "employer", app: app)
            if accessibilityText { try reveal(link, app: app) }
            try require(whole(link, app: app) && link.frame.height >= 44,
                "Each opening retains a whole employer-link target at least44points high", app: app)
            try require(normalized(link.label).contains(city),
                "Each employer link identifies its own original location", app: app)
            if accessibilityText { try capture(id + "-link", anchor: link, app: app) }
        }
        if !accessibilityText {
            let companions = [b, a].flatMap { id in suffixes.map { suffix in fact(id, suffix, app: app) } }
            try capture("both-openings", anchor: fact(b, "title", app: app), app: app, companions: companions)
        }
        let close = button("saved.comparison.close", app: app)
        let visibleClose = close.frame.intersection(viewport(app)), appFrame = app.frame
        try require(whole(close, app: app, chrome: true) && finite(visibleClose) && appFrame.contains(visibleClose),
            "Back to Saved has a visible touch area below the comparison title", app: app)
        let touchX = language == "ar" ? visibleClose.maxX - visibleClose.width / 8 : visibleClose.minX + visibleClose.width / 8
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: touchX - appFrame.minX, dy: visibleClose.midY - appFrame.minY)).tap()
        let closedTitle = modalTitle!
        try wait("Closing comparison returns to the mounted Saved screen", app: app) {
            bars(closedTitle, app: app).count == 0 && !item("saved.comparison.content", app: app).exists
        }
        modalTitle = nil
        try require(comparisonControlIsReachable(open, app: app), "Compare two stays reachable after returning", app: app)
        try assertCount(2, app: app)
        let filter = button("saved.filter", app: app)
        try reveal(filter, app: app, forward: false)
        try require(whole(filter, app: app)
            && normalized(filter.label + " " + (filter.value as? String ?? "")).contains(localized("Applied", "تم التقديم")),
            "The Applied filter remains selected", app: app)
        app.terminate()
    }

    func testStandardEnglishShowsBothOpenings() throws { try exercise(language: "en", accessibilityText: false) }
    func testStandardArabicShowsBothOpenings() throws { try exercise(language: "ar", accessibilityText: false) }
    func testAccessibilityEnglishKeepsFactsReachable() throws { try exercise(language: "en", accessibilityText: true) }
    func testAccessibilityArabicKeepsFactsReachable() throws { try exercise(language: "ar", accessibilityText: true) }

    private func inspectLongNames(language: String, size: String) throws {
        longNames = true
        requestedSize = size
        begin(language: language, phase: "long-" + size)
        let app = try launch()
        try choose(b, selected: true, count: 1, app: app)
        try choose(a, selected: true, count: 2, app: app, forward: false)
        try showApplied(app)
        try chromeTap(button("saved.comparison.open", app: app), app: app)
        modalTitle = localized("Compare two openings", "مقارنة فرصتين")
        try wait("The long-name comparison opens", app: app) {
            bars(modalTitle!, app: app).count == 1 && item("saved.comparison.content", app: app).exists
        }
        let first = fact(b, "title", app: app), second = fact(a, "title", app: app)
        let titleFragment = localized("Accessible Public Career Tools", "لأدوات توظيف عامة")
        let companyFragment = localized("Product and Research Studio in Saudi Arabia", "للمنتجات والأبحاث المهنية")
        try reveal(first, app: app)
        try require(first.label.contains(titleFragment),
                    "The first long title is exposed", app: app)
        let firstFrame = first.frame
        record("long-first-opening", app: app, anchor: first)
        try reveal(second, app: app)
        try require(second.label.contains(titleFragment),
                    "The second long title is reachable", app: app)
        let secondFrame = second.frame
        let twoColumns = language == "ar" ? firstFrame.minX >= secondFrame.maxX
            : firstFrame.maxX <= secondFrame.minX
        try require(twoColumns == (size == "UICTContentSizeCategoryL"),
                    "Standard text keeps two columns; XXXL uses full-width cards", app: app)
        record("long-second-opening", app: app, anchor: second)
        // The second card is mounted after its title is revealed. Visit its
        // facts first, then scroll backward to the first card in a lazy List.
        for id in (size == "UICTContentSizeCategoryL" ? [b, a] : [a, b]) {
            let company = fact(id, "company", app: app)
            try reveal(company, app: app, forward: id == a || size == "UICTContentSizeCategoryL")
            try require(whole(company, app: app)
                && company.label.contains(companyFragment),
                "Each employer name wraps and remains readable", app: app)
            let link = fact(id, "employer", app: app)
            try reveal(link, app: app)
            try require(whole(link, app: app) && link.frame.height >= 44,
                        "Each employer link remains reachable with a 44 point target", app: app)
            record("long-" + id + "-employer", app: app, anchor: link)
        }
        app.terminate()
    }

    func testLongNamesStandardEnglish() throws { try inspectLongNames(language: "en", size: "UICTContentSizeCategoryL") }
    func testLongNamesStandardArabic() throws { try inspectLongNames(language: "ar", size: "UICTContentSizeCategoryL") }
    func testLongNamesXXXLargeEnglish() throws { try inspectLongNames(language: "en", size: "UICTContentSizeCategoryXXXL") }
    func testLongNamesXXXLargeArabic() throws { try inspectLongNames(language: "ar", size: "UICTContentSizeCategoryXXXL") }
    func testLongNamesAccessibilityEnglish() throws { try inspectLongNames(language: "en", size: "UICTContentSizeCategoryAccessibilityXXXL") }
    func testLongNamesAccessibilityArabic() throws { try inspectLongNames(language: "ar", size: "UICTContentSizeCategoryAccessibilityXXXL") }
}
#endif
