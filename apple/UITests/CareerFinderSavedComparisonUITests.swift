import XCTest

/// Separate synthetic Saved-only acceptance. Comparison does not edit records,
/// select Apply jobs, or perform a service request. The Arabic return test
/// opens only the seeded synthetic posting and comes back without reading a page.
@MainActor
class SavedComparisonUITestCase: XCTestCase {
    enum ObservationFailure: Error { case failed }
    var fixtureID = ""
    var language = "en"
    var phase = ""
    var comparisonMode = "two-openings"
    var largeText = false
    var modalTitle: String?
    var failureCount = 0
    let a = "local-comparison-a"
    let b = "local-comparison-b"
    let c = "local-comparison-c"
    let role = "Service Designer"
    let employer = "Synthetic Harbor Studio"
    let otherEmployer = "Synthetic Beacon Studio"
    override func setUpWithError() throws { continueAfterFailure = false }
    func localized(_ en: String, _ ar: String) -> String { language == "ar" ? ar : en }
    var savedListTitle: String {
        largeText ? localized("Saved", "المحفوظات") : localized("Saved opportunities", "الفرص المحفوظة")
    }
    func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
    }
    func countDigit(_ value: Int) -> String {
        // The fixture uses only zero, one and two. Keep its expected glyphs
        // independent of the app's locale formatter.
        language == "ar" ? ["٠", "١", "٢"][value] : String(value)
    }
    var expectedDateLocale: Locale { Locale(identifier: language == "ar" ? "ar@numbers=arab" : language) }
    func button(_ id: String, app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@", id)).element
    }
    func item(_ id: String, app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", id)).element
    }
    func row(_ city: String, app: XCUIApplication) -> XCUIElement {
        let title = city == "Amman" ? "Support coordinator" : role
        let displayCity = city == "Riyadh" ? localized("Riyadh", "الرياض") : city
        // The same real navigation link exists in both builds. Exclude the
        // candidate's separately identified Compare action, never choose first.
        return app.buttons.matching(NSPredicate(format:
            "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@ AND NOT (identifier BEGINSWITH %@)",
            title, employer, displayCity, "saved.comparison.")).element
    }
    func fact(_ id: String, _ suffix: String, app: XCUIApplication) -> XCUIElement {
        item("saved.comparison." + id + "." + suffix, app: app)
    }
    func bars(_ title: String, app: XCUIApplication) -> XCUIElementQuery {
        app.navigationBars.matching(NSPredicate(format: "identifier == %@", title))
    }
    func navigationBarCount(_ title: String, in hierarchy: String) -> Int {
        let identifier = "identifier: '\(title)'"
        return hierarchy.split(separator: "\n").filter {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("NavigationBar,") && $0.contains(identifier)
        }.count
    }
    func viewport(_ app: XCUIApplication) -> CGRect {
        let frame = app.frame
        var top = frame.minY + 8, bottom = frame.maxY - 8
        if let modalTitle {
            let query = bars(modalTitle, app: app)
            guard query.count == 1 else { return .null }
            let bar = query.element.frame
            guard finite(bar) else { return .null }
            top = max(top, bar.maxY + 4)
        } else {
            guard app.navigationBars.count <= 1, app.tabBars.count <= 1 else { return .null }
            if app.navigationBars.count == 1 { top = max(top, app.navigationBars.element.frame.maxY + 4) }
            if app.tabBars.count == 1 { bottom = min(bottom, app.tabBars.element.frame.minY - 8) }
            let controls = item("saved.comparison.controls", app: app)
            if controls.exists, finite(controls.frame) { bottom = min(bottom, controls.frame.minY) }
        }
        return CGRect(x: frame.minX + 8, y: top, width: frame.width - 16, height: bottom - top)
    }
    func finite(_ frame: CGRect) -> Bool {
        [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite) && frame.width > 0 && frame.height > 0
    }
    func fits(_ element: XCUIElement, app: XCUIApplication, chrome: Bool = false) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame, bounds = chrome ? app.frame : viewport(app)
        return finite(frame) && finite(bounds) && bounds.height > 120 && bounds.contains(frame)
    }
    func whole(_ element: XCUIElement, app: XCUIApplication, chrome: Bool = false) -> Bool {
        fits(element, app: app, chrome: chrome) && element.isHittable
    }
    func comparisonControlIsReachable(_ element: XCUIElement, app: XCUIApplication) -> Bool {
        let controls = item("saved.comparison.controls", app: app)
        guard controls.exists, whole(element, app: app, chrome: true), app.tabBars.count == 1 else { return false }
        return controls.frame.contains(element.frame) && element.frame.maxY <= app.tabBars.element.frame.minY
    }
    func record(_ name: String, app: XCUIApplication, anchor: XCUIElement? = nil) {
        let prefix = "saved-comparison-\(language)-\(phase)-\(name)"
        let png = XCTAttachment(screenshot: app.screenshot()); png.name = prefix; png.lifetime = .keepAlways; add(png)
        let ax = XCTAttachment(string: app.debugDescription); ax.name = prefix + "-original-AX"; ax.lifetime = .keepAlways; add(ax)
        var ids = ["saved.filter", "saved.comparison.controls", "saved.comparison.count", "saved.comparison.open", "saved.comparison.clear", "saved.comparison.close"]
        for id in [a, b, c] { ids.append("saved.comparison.select." + id) }
        for id in [a, b] {
            for field in ["title", "location", "source", "checkedAt", "stage", "followUp", "employer"] {
                ids.append("saved.comparison." + id + "." + field)
            }
        }
        var elements: [[String: String]] = []
        for id in ids {
            let query = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", id))
            guard query.count == 1 else { elements.append(["identifier": id, "count": String(query.count)]); continue }
            let element = query.element
            elements.append(["identifier": id, "count": "1", "type": String(describing: element.elementType),
                "frame": String(describing: element.frame), "label": element.label, "value": element.value as? String ?? "",
                "enabled": String(element.isEnabled), "selected": String(element.isSelected), "liveHittable": String(element.isHittable)])
        }
        var value: [String: Any] = ["schemaVersion": 1, "fixtureID": fixtureID, "language": language, "phase": phase,
            "appFrame": String(describing: app.frame), "contentViewport": String(describing: viewport(app)),
            "keyboardExists": app.keyboards.count != 0, "elements": elements,
            "scope": "Contextual same-content/phone/locale comparison. No cross-phase pixel-alignment, keyboard, VoiceOver, provider or release acceptance."]
        if let anchor {
            value["captureAnchor"] = ["label": anchor.label, "identifier": anchor.identifier,
                "frame": String(describing: anchor.frame), "liveHittable": String(anchor.isHittable)]
        }
        if let bytes = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: bytes, encoding: .utf8) {
            let geometry = XCTAttachment(string: string); geometry.name = prefix + "-geometry"; geometry.lifetime = .keepAlways; add(geometry)
        }
    }
    func require(_ value: Bool, _ message: String, app: XCUIApplication) throws {
        if !value { failureCount += 1; record("failure-\(failureCount)", app: app); XCTFail(message); throw ObservationFailure.failed }
        XCTAssertTrue(value, message)
    }
    func wait(_ message: String, app: XCUIApplication, timeout: TimeInterval = 5,
              inFlightGrace: TimeInterval = 0, _ condition: () -> Bool) throws {
        let started = ProcessInfo.processInfo.systemUptime, deadline = started + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            let matched = condition(), finished = ProcessInfo.processInfo.systemUptime
            if finished > deadline + inFlightGrace {
                print("Saved-comparison observation finished after its deadline in \(finished - started)s: matched=\(matched), grace=\(inFlightGrace)s: \(message)")
            }
            // An AX snapshot started within the observation window may finish
            // just after it. Only call sites that opt in accept that result.
            if matched && finished <= deadline + inFlightGrace {
                print("Saved-comparison observation passed in \(finished - started)s: \(message)")
                return
            }
            if finished >= deadline { break }
            RunLoop.current.run(until: Date().addingTimeInterval(min(0.1, deadline - finished)))
        }
        try require(false, message + " (no accepted observation inside \(Int(timeout)) seconds)", app: app)
    }
    func scroll(_ distance: CGFloat, app: XCUIApplication) throws {
        let bounds = viewport(app), frame = app.frame
        try require(finite(bounds) && bounds.height > 120, "Scrolling needs the current finite content viewport", app: app)
        let amount = min(abs(distance), min(180, bounds.height * 0.45)) * (distance < 0 ? -1 : 1)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: bounds.midX - frame.minX, dy: bounds.midY - frame.minY + amount / 2))
        let to = origin.withOffset(CGVector(dx: bounds.midX - frame.minX, dy: bounds.midY - frame.minY - amount / 2))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.25)
    }
    func reveal(_ element: XCUIElement, app: XCUIApplication, forward: Bool = true, disabledObservation: Bool = false) throws {
        for _ in 0..<24 {
            if disabledObservation ? fits(element, app: app) : whole(element, app: app) { return }
            let bounds = viewport(app), frame = element.exists ? element.frame : .zero
            let known = finite(frame)
            let overflow = frame.minY < bounds.minY ? frame.minY - bounds.minY
                : frame.maxY > bounds.maxY ? frame.maxY - bounds.maxY : frame.midY - bounds.midY
            let distance = known ? min(180, max(80, abs(overflow) * 0.6)) * (overflow < 0 ? -1 : 1)
                : (forward ? 180 : -180)
            try scroll(distance, app: app)
        }
        try require(false, "The exact requested element must be wholly observable", app: app)
    }
    func tap(_ element: XCUIElement, app: XCUIApplication, forward: Bool = true) throws {
        try reveal(element, app: app, forward: forward)
        try require(whole(element, app: app), "A touch needs fresh whole geometry and current live hittability", app: app)
        element.tap()
    }
    /// A Saved card at the largest text can be taller than the content area.
    /// Controls that fit still use whole bounds. A naturally tall row keeps its
    /// identity and receives the tap on the visible intersection.
    func tapReadableRow(_ element: XCUIElement, app: XCUIApplication) throws {
        for attempt in 0..<24 {
            let bounds = viewport(app)
            guard element.exists, finite(bounds), bounds.height > 120 else {
                if attempt < 23 { try scroll(170, app: app) }
                continue
            }
            let frame = element.frame
            guard finite(frame) else {
                if attempt < 23 { try scroll(170, app: app) }
                continue
            }
            if frame.height <= bounds.height && frame.width <= bounds.width {
                try tap(element, app: app)
                return
            }
            let visible = frame.intersection(bounds)
            if finite(visible) && visible.width >= 44 && visible.height >= 44 {
                let origin = app.coordinate(withNormalizedOffset: .zero)
                origin.withOffset(CGVector(dx: visible.midX - app.frame.minX, dy: visible.midY - app.frame.minY)).tap()
                return
            }
            if attempt < 23 { try scroll((frame.midY < bounds.midY ? -1 : 1) * 170, app: app) }
        }
        try require(false, "The exact saved row needs a readable visible part", app: app)
    }
    func chromeTap(_ element: XCUIElement, app: XCUIApplication) throws {
        try wait("The unique navigation/menu control is whole and hittable", app: app) { whole(element, app: app, chrome: true) }
        try require(whole(element, app: app, chrome: true), "The navigation/menu control remains valid before one touch", app: app)
        element.tap()
    }
    func capture(_ name: String, anchor: XCUIElement, app: XCUIApplication, companions: [XCUIElement] = []) throws {
        try reveal(anchor, app: app)
        try require(whole(anchor, app: app), "The original capture has a current whole visible anchor", app: app)
        for companion in companions { try require(whole(companion, app: app), "The requested facts are whole in the same original capture", app: app) }
        try require(app.keyboards.count == 0, "This Saved-only journey does not focus or type into a field", app: app)
        record(name, app: app, anchor: anchor)
    }
    func launch() throws -> XCUIApplication {
        modalTitle = nil
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_JO" : "en_US",
            "-UIPreferredContentSizeCategoryName", largeText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        app.launchEnvironment["CAREER_UI_SAVED_COMPARISON"] = comparisonMode
        app.launch()
        try wait("The launched app identifies isolated offline acceptance", app: app) { item("acceptance.offline", app: app).exists }
        try require(app.tabBars.buttons.count == 4, "The real four-tab navigation remains intact", app: app)
        try chromeTap(app.tabBars.buttons.matching(NSPredicate(format: "label == %@", localized("Saved", "المحفوظات"))).element, app: app)
        try wait("Saved opens its actual shortlist", app: app) { bars(savedListTitle, app: app).count == 1 }
        return app
    }
    func showApplied(_ app: XCUIApplication) throws {
        try selectSavedFilter(localized("Applied", "تم التقديم"), app: app)
    }
    func selectedSavedFilter(_ app: XCUIApplication) -> String {
        let filter = button("saved.filter", app: app)
        guard filter.exists else { return "" }
        return normalized(filter.label + " " + (filter.value as? String ?? ""))
    }
    func selectSavedFilter(_ title: String, app: XCUIApplication) throws {
        try tap(button("saved.filter", app: app), app: app, forward: false)
        let label = NSPredicate(format: "label == %@", title)
        let option = app.buttons.matching(label).element
        try wait("The filter menu exposes the requested option", app: app) { option.exists }
        if !whole(option, app: app, chrome: true) {
            let menu = app.collectionViews.containing(label)
            try require(menu.count == 1 && menu.element.isHittable, "The system filter menu can scroll", app: app)
            menu.element.swipeUp()
        }
        try chromeTap(option, app: app)
        try wait("Saved shows the chosen filter", app: app, inFlightGrace: 10) {
            selectedSavedFilter(app).contains(title)
        }
    }
    func assertArabicAppliedHeading(_ app: XCUIApplication) throws {
        let heading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "فرص التقديم ·")).element
        try capture("saved-applied-count", anchor: heading, app: app)
        try require(normalized(heading.label) == "فرص التقديم · ٢",
            "The two Applied Saved openings use Arabic-Indic digits in the visible and spoken heading", app: app)
    }
    func assertCount(_ expected: Int, app: XCUIApplication) throws {
        let count = item("saved.comparison.count", app: app)
        let open = button("saved.comparison.open", app: app)
        if expected == 0 {
            let clear = button("saved.comparison.clear", app: app)
            try wait("Saved hides the comparison panel until a job is selected", app: app) {
                !count.exists && !open.exists && !clear.exists
            }
            return
        }
        let number = countDigit(expected)
        let value = localized(number + " of 2 selected", "تم اختيار " + number + " من ٢")
        try wait("The bottom comparison bar shows \(expected) above the tab bar", app: app) {
            comparisonControlIsReachable(count, app: app) && normalized(count.label) == value
        }
        if expected == 1 {
            try require(!open.exists, "Compare two appears only when two jobs are selected", app: app)
        }
    }
    func choose(_ id: String, selected: Bool, count: Int, app: XCUIApplication, forward: Bool = true) throws {
        let control = button("saved.comparison.select." + id, app: app)
        try tap(control, app: app, forward: forward)
        if !control.exists { try reveal(control, app: app, forward: forward) }
        try wait("The exact row's Compare action reflects its touch", app: app) { control.exists && control.isSelected == selected }
        try assertCount(count, app: app)
    }
    func day(_ year: Int, _ month: Int, _ day: Int) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        let value = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        let formatter = DateFormatter(); formatter.locale = expectedDateLocale; formatter.calendar = calendar
        formatter.dateStyle = .medium; formatter.timeStyle = .none
        return formatter.string(from: value)
    }
    func checked() -> String {
        let value = ISO8601DateFormatter().date(from: "2026-11-21T18:00:00Z")!
        let formatter = DateFormatter(); formatter.locale = expectedDateLocale; formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateStyle = .medium; formatter.timeStyle = .short
        return formatter.string(from: value)
    }
    func compare(_ app: XCUIApplication, prefix: String, order: [String]) throws {
        let open = button("saved.comparison.open", app: app)
        try require(comparisonControlIsReachable(open, app: app), "Compare two stays reachable above the tab bar", app: app)
        let savedRow = [a, b, c].map { button("saved.comparison.select." + $0, app: app) }
            .first { whole($0, app: app) }
        let savedFrame = savedRow?.frame
        try chromeTap(open, app: app)
        let comparisonTitle = localized("Compare two openings", "مقارنة فرصتين")
        modalTitle = comparisonTitle
        try wait("The real comparison sheet opens with its own navigation and content", app: app) {
            let hierarchy = app.debugDescription
            return navigationBarCount(comparisonTitle, in: hierarchy) == 1
                && hierarchy.contains("identifier: 'saved.comparison.content'")
        }
        // The sheet preserves actual touch order. Traverse that same order so
        // an earlier lazy row is not sought by scrolling farther forward.
        try require(order == [b, a] || order == [a, b], "The expected pair order matches the actual selection sequence", app: app)
        let riyadh = (a, localized("Riyadh", "الرياض"), localized("Applied", "تم التقديم"), day(2030, 1, 10), "Synthetic Harbor board", checked())
        let jeddah = (b, "Jeddah", localized("Interview", "مقابلة"), day(2030, 2, 20), localized("Not recorded", "غير مسجّل"), localized("Not recorded", "غير مسجّل"))
        for (id, city, stage, followUp, source, check) in (order == [b, a] ? [jeddah, riyadh] : [riyadh, jeddah]) {
            let title = fact(id, "title", app: app)
            try reveal(title, app: app)
            try require(normalized(title.label) == role, "The compared role retains its original title", app: app)
            for (suffix, value) in [("location", city), ("source", source), ("checkedAt", check), ("stage", stage), ("followUp", followUp)] {
                let valueElement = fact(id, suffix, app: app)
                try reveal(valueElement, app: app)
                try require(normalized(valueElement.label + " " + (valueElement.value as? String ?? "")).contains(value),
                    "The exact row keeps its own \(suffix), including explicit unknown values", app: app)
                if suffix == "checkedAt" {
                    try capture(prefix + (id == a ? "-riyadh-facts" : "-jeddah-facts"), anchor: valueElement, app: app,
                        companions: [title, fact(id, "location", app: app), fact(id, "source", app: app)])
                }
            }
            let link = fact(id, "employer", app: app)
            try reveal(link, app: app)
            try require(whole(link, app: app), "Each opening keeps one reachable employer-link control; it is never activated", app: app)
            // Each row has two contextual captures. They do not force every
            // fact into one viewport or impose a cross-phase scroll pose.
            try capture(prefix + (id == a ? "-riyadh-tracking" : "-jeddah-tracking"), anchor: link, app: app,
                companions: [fact(id, "stage", app: app), fact(id, "followUp", app: app)])
        }
        let close = button("saved.comparison.close", app: app)
        try wait("Back to Saved has a visible touch target below the comparison title", app: app) {
            whole(close, app: app, chrome: true) && finite(close.frame.intersection(viewport(app)))
        }
        // The system includes the obstructed top inset in this button's AX frame.
        let touchFrame = close.frame.intersection(viewport(app)), appFrame = app.frame
        try require(whole(close, app: app, chrome: true) && finite(touchFrame) && appFrame.contains(touchFrame),
                    "The Back to Saved touch stays on the visible control below the title", app: app)
        // The localized label is leading-aligned. Touch its visible side of the row.
        let labelInset = touchFrame.width / 8
        let touchX = language == "ar" ? touchFrame.maxX - labelInset : touchFrame.minX + labelInset
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: touchX - appFrame.minX, dy: touchFrame.midY - appFrame.minY)).tap()
        let closedTitle = modalTitle!
        try wait("Back to Saved dismisses the actual sheet", app: app) {
            bars(closedTitle, app: app).count == 0 && !item("saved.comparison.content", app: app).exists
        }
        modalTitle = nil
        if let savedRow, let savedFrame {
            try wait("Back keeps the observed Saved row in position", app: app) {
                savedRow.exists && abs(savedRow.frame.minY - savedFrame.minY) <= 12
            }
        }
        try assertCount(2, app: app)
    }
    func begin(language: String, phase: String, note: String? = nil) {
        self.language = language; self.phase = phase; fixtureID = UUID().uuidString
        XCUIDevice.shared.orientation = .portrait
        print("Saved-comparison fixture \(fixtureID), \(language), \(phase)")
        let value: [String: Any] = ["schemaVersion": 1, "fixtureID": fixtureID, "language": language, "phase": phase,
            "expectedRequests": 0, "networkImplementation": false, "receiptFile": "saved-comparison-fixture.json",
            "expectedBookmarks": 3, "expectedPrivateRecords": 2, "expectedSavedRows": 3,
            "expectedPhoneDraftUnchanged": true, "expectedStoredComparisonSelection": false,
            "note": note ?? "Raw original receipt and phone-draft SHA must be verified separately. Local seeded records are not provider receipts. Comparison scope switching is covered by host tests; no keyboard or employer action is performed here."]
        let bytes = try! JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(string: String(data: bytes, encoding: .utf8)!)
        attachment.name = "saved-comparison-\(language)-\(phase)-fixture-expectation"; attachment.lifetime = .keepAlways; add(attachment)
    }
    func before(language: String) throws {
        begin(language: language, phase: "before")
        let app = try launch()
        try require(!button("saved.comparison.open", app: app).exists, "The genuine before app has no comparison action", app: app)
        try showApplied(app)
        try capture("saved-riyadh", anchor: row("Riyadh", app: app), app: app)
        try capture("saved-jeddah", anchor: row("Jeddah", app: app), app: app)
        app.terminate()
    }
    func after(language: String) throws {
        begin(language: language, phase: "after")
        var app = try launch()
        try assertCount(0, app: app)
        try choose(a, selected: true, count: 1, app: app)
        record("one-selected", app: app, anchor: item("saved.comparison.count", app: app))
        try choose(b, selected: true, count: 2, app: app)
        let third = button("saved.comparison.select." + c, app: app)
        // A deliberately disabled control is inspected geometrically only.
        // No touch is admitted without the separate whole + live-hit gate.
        try reveal(third, app: app, disabledObservation: true)
        try require(fits(third, app: app) && !third.isEnabled, "A third distinct opening is visibly disabled at the two-selection limit", app: app)
        try choose(a, selected: false, count: 1, app: app, forward: false)
        try choose(a, selected: true, count: 2, app: app)
        try showApplied(app)
        if language == "ar" {
            try assertArabicAppliedHeading(app)
        }
        try capture("saved-riyadh", anchor: row("Riyadh", app: app), app: app)
        try capture("saved-jeddah", anchor: row("Jeddah", app: app), app: app)
        try compare(app, prefix: "comparison", order: [b, a])
        let filter = button("saved.filter", app: app)
        try reveal(filter, app: app, forward: false)
        try require(selectedSavedFilter(app).contains(localized("Applied", "تم التقديم")),
            "Closing comparison preserves the chosen Saved filter", app: app)
        let open = button("saved.comparison.open", app: app)
        try require(comparisonControlIsReachable(open, app: app), "Returning leaves Compare two above the tab bar", app: app)
        record("returned-saved", app: app, anchor: open)
        app.terminate()
        app = try launch()
        try assertCount(0, app: app)
        try capture("restart-saved", anchor: row("Riyadh", app: app), app: app)
        try choose(a, selected: true, count: 1, app: app)
        try choose(b, selected: true, count: 2, app: app)
        try compare(app, prefix: "restart-comparison", order: [a, b])
        let clear = button("saved.comparison.clear", app: app)
        try require(comparisonControlIsReachable(clear, app: app), "Clear selection stays reachable above the tab bar", app: app)
        try chromeTap(clear, app: app)
        try assertCount(0, app: app)
        try choose(c, selected: true, count: 1, app: app)
        try showApplied(app)
        try require(!button("saved.comparison.select." + c, app: app).exists,
                    "The Applied filter hides the selected opening without an applied record", app: app)
        try assertCount(1, app: app)
        try choose(a, selected: true, count: 2, app: app)
        try require(button("saved.comparison.open", app: app).isEnabled,
                    "A second choice in another filter completes the comparison", app: app)
        app.terminate()
    }
}

// The before-only class is absent from ordinary candidate test discovery.
// This condition selects test support only; it never changes the app view.
#if CAREER_SAVED_COMPARISON_BEFORE
@MainActor
final class CareerFinderSavedComparisonBeforeUITests: SavedComparisonUITestCase {
    func testBeforeEnglish() throws { try before(language: "en") }
    func testBeforeArabic() throws { try before(language: "ar") }
}
#else
@MainActor
final class CareerFinderSavedComparisonAfterUITests: SavedComparisonUITestCase {
    func testAfterEnglish() throws { try after(language: "en") }
    func testAfterArabic() throws { try after(language: "ar") }

    private func closedFilter(_ language: String) throws {
        comparisonMode = "closed-filter"
        begin(language: language, phase: "closed-filter")
        let app = try launch()
        let active = row("Riyadh", app: app)
        let closed = row("Jeddah", app: app)
        try require(selectedSavedFilter(app).contains(localized("Active", "نشطة")),
                    "Saved starts with Active jobs", app: app)
        try capture("active-rows", anchor: active, app: app)
        try require(!closed.exists, "Active hides the opportunity marked Closed", app: app)

        let closedTitle = localized("Closed", "مغلقة")
        try selectSavedFilter(closedTitle, app: app)
        try capture("closed-rows", anchor: closed, app: app)
        try require(!active.exists && normalized(closed.label).contains(closedTitle),
                    "Closed shows the marked opportunity without an active row", app: app)

        try selectSavedFilter(localized("All", "الكل"), app: app)
        try reveal(active, app: app)
        try reveal(closed, app: app)
        try require(closed.exists, "All keeps the closed opportunity available", app: app)
        try tapReadableRow(closed, app: app)
        let edit = button("record.edit", app: app)
        try reveal(edit, app: app)
        try require(edit.isHittable, "The closed opportunity still opens its private record", app: app)
        app.terminate()
    }

    func testSavedSeparatesActiveAndClosedEnglish() throws { try closedFilter("en") }
    func testSavedSeparatesActiveAndClosedArabic() throws { try closedFilter("ar") }

    func testArabicAppliedHeadingUsesEasternTwo() throws {
        begin(language: "ar", phase: "applied-heading")
        let app = try launch()
        try showApplied(app)
        try assertArabicAppliedHeading(app)
        app.terminate()
    }

    private func sameCityLabels(_ language: String, largeText: Bool = false) throws {
        comparisonMode = "same-city"
        self.largeText = largeText
        begin(language: language, phase: "same-city-labels")
        let app = try launch()
        try choose(b, selected: true, count: 1, app: app)
        try choose(a, selected: true, count: 2, app: app)
        try showApplied(app)
        try chromeTap(button("saved.comparison.open", app: app), app: app)
        modalTitle = localized("Compare two openings", "مقارنة فرصتين")
        try wait("The same-city comparison opens", app: app) { item("saved.comparison.content", app: app).exists }
        let context = localized("Opportunity", "فرصة")
        let city = localized("Riyadh", "الرياض")
        var linkLabels: [String] = []
        for (id, position, company) in [(b, 1, otherEmployer), (a, 2, employer)] {
            let stage = fact(id, "stage", app: app)
            try reveal(stage, app: app)
            let number = countDigit(position)
            let stageLabel = normalized(stage.label)
            try require(stageLabel.contains(context + " " + number) && stageLabel.contains(role)
                && stageLabel.contains(company) && stageLabel.contains(city),
                "Each same-city fact names its distinct opening, role, employer and location", app: app)
            let link = fact(id, "employer", app: app)
            try reveal(link, app: app)
            let label = normalized(link.label)
            try require(label.contains(role) && label.contains(company) && label.contains(city),
                "Each same-city employer link names the role, its own employer and location", app: app)
            linkLabels.append(label)
        }
        try require(linkLabels[0] != linkLabels[1], "Same-city employer links have distinct accessible names", app: app)
        app.terminate()
    }
    func testSameCityFactsEnglish() throws { try sameCityLabels("en") }
    func testSameCityFactsArabic() throws { try sameCityLabels("ar") }
    func testSameCityEmployerLinksLargeTextEnglish() throws { try sameCityLabels("en", largeText: true) }
    func testSameCityEmployerLinksLargeTextArabic() throws { try sameCityLabels("ar", largeText: true) }

    private func spokenCompareLabels(_ language: String) throws {
        begin(language: language, phase: "spoken-compare-labels")
        let app = try launch()
        for (id, title, city) in [(a, role, localized("Riyadh", "الرياض")),
                                  (b, role, "Jeddah"), (c, "Support coordinator", "Amman")] {
            let control = button("saved.comparison.select." + id, app: app)
            try reveal(control, app: app)
            let expected = localized("Compare \(title) at \(employer) in \(city)",
                                     "قارن \(title) لدى \(employer) في \(city)")
            try require(normalized(control.label) == expected,
                        "The Compare action speaks this row's exact role, employer and localized built-in place", app: app)
        }
        app.terminate()
    }
    func testSpokenCompareLabelsEnglish() throws { try spokenCompareLabels("en") }
    func testSpokenCompareLabelsArabic() throws { try spokenCompareLabels("ar") }

    private func systemShareGeometry(_ hierarchy: String, in appFrame: CGRect) -> (popup: CGRect, dismissal: CGRect?)? {
        // Multiline AX labels can continue at column zero. Only real element
        // headers can end the popup's indented subtree.
        let lines = hierarchy.split(separator: "\n").filter { line in
            let parts = line.split(separator: ",", maxSplits: 2)
            guard parts.count == 3 else { return false }
            let address = parts[1].drop(while: { $0.isWhitespace })
            return address.hasPrefix("0x") && address.count > 2 && address.dropFirst(2).allSatisfy(\.isHexDigit)
        }
        func matches(_ line: Substring, type: String, identifier: String) -> Bool {
            line.drop(while: { $0.isWhitespace }).hasPrefix(type + ",")
                && line.contains("identifier: '\(identifier)'")
        }
        func frame(_ line: Substring) -> CGRect? {
            guard let start = line.range(of: "{{"), let end = line.range(of: "}}"),
                  start.upperBound < end.lowerBound else { return nil }
            let fields = line[start.upperBound..<end.lowerBound].split { "{} ,".contains($0) }
            let values = fields.compactMap { Double($0) }
            guard fields.count == 4, values.count == 4 else { return nil }
            let frame = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
            return finite(frame) ? frame : nil
        }
        let popups = lines.indices.filter { matches(lines[$0], type: "Other", identifier: "ActivityListView") }
        guard popups.count == 1, let index = popups.first, let popup = frame(lines[index]),
              appFrame.contains(popup) else { return nil }
        let indent = lines[index].prefix(while: { $0.isWhitespace }).count
        let descendants = lines.dropFirst(index + 1).prefix { $0.prefix(while: { $0.isWhitespace }).count > indent }
        let copyCells = descendants.filter {
            matches($0, type: "Cell", identifier: "actionGroupCell") && $0.contains("label: 'Copy'")
        }
        guard copyCells.count == 1, let cell = copyCells.first, let copy = frame(cell),
              popup.insetBy(dx: -1, dy: -1).contains(copy), appFrame.contains(copy) else { return nil }
        let dismissal = lines.filter {
            matches($0, type: "Other", identifier: "PopoverDismissRegion") && $0.contains("label: 'dismiss popup'")
        }
        return (popup, dismissal.count == 1 ? dismissal.first.flatMap(frame) : nil)
    }

    func testSavedOpeningSharesPublicDetailsAndCanCancel() throws {
        begin(language: "en", phase: "share")
        let app = try launch()
        try tap(row("Riyadh", app: app), app: app)
        try wait("The selected Saved opening is on screen", app: app) { bars("Saved opportunity", app: app).count == 1 }
        try tap(app.buttons["Share job with a friend"], app: app)
        let lines = [role, employer, "Synthetic Harbor board"]
        let address = "https://example.com/synthetic/saved-comparison/riyadh"
        try wait("The share preview shows each public line and the URL", app: app) {
            lines.enumerated().allSatisfy { index, line in
                app.staticTexts["jobShare.line.\(index)"].label == line
            } && app.staticTexts["jobShare.url"].label == address
        }
        try require(app.links.matching(NSPredicate(format: "label == %@", "Open employer posting")).count == 1,
            "The employer posting is a link", app: app)
        try require(app.buttons["jobShare.send"].exists
            && app.links.matching(NSPredicate(format: "identifier == %@", "jobShare.send")).count == 0,
            "Share is a button and is not a link", app: app)
        try require(app.links.matching(NSPredicate(format: "label == %@", address)).count == 0,
            "The preview URL is text and is not a second destination", app: app)
        try capture("public-preview", anchor: app.staticTexts["jobShare.url"], app: app,
            companions: lines.indices.map { app.staticTexts["jobShare.line.\($0)"] })
        try tap(app.buttons["Share job link"], app: app)

        // Observe the system's Copy action without choosing it or any destination.
        let sheet = app.otherElements["ActivityListView"]
        // The full native accessibility hierarchy includes the remote system action list.
        let appFrame = app.frame
        try wait("The system share sheet offers a visible Copy action", app: app,
                 timeout: 20, inFlightGrace: 10) {
            systemShareGeometry(app.debugDescription, in: appFrame) != nil
        }
        record("system-share-sheet", app: app)
        let currentFrame = app.frame
        if let presentation = systemShareGeometry(app.debugDescription, in: currentFrame), let region = presentation.dismissal {
            let outside = CGPoint(x: region.midX, y: (region.minY + presentation.popup.minY) / 2)
            try require(region.contains(outside) && currentFrame.contains(outside) && !presentation.popup.contains(outside),
                        "The cancellation touch stays outside the share sheet", app: app)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: outside.x - currentFrame.minX, dy: outside.y - currentFrame.minY)).tap()
        } else {
            try chromeTap(sheet.buttons["Close"], app: app)
        }
        try wait("Cancelling returns to the same public preview", app: app) {
            let hierarchy = app.debugDescription
            return !hierarchy.contains("identifier: 'ActivityListView'")
                && navigationBarCount("Saved opportunity", in: hierarchy) == 1
                && lines.enumerated().allSatisfy { index, line in
                    hierarchy.contains("identifier: 'jobShare.line.\(index)', label: '\(line)'")
                }
                && hierarchy.contains("identifier: 'jobShare.url', label: '\(address)'")
        }
    }

    func testArabicReturnFromSyntheticEmployerLinkKeepsSavedIdentity() throws {
        try returnFromSyntheticEmployerLink(language: "ar", largeText: false)
    }
    func testEnglishReturnFromSyntheticEmployerLinkKeepsSavedIdentity() throws {
        try returnFromSyntheticEmployerLink(language: "en", largeText: false)
    }
    func testArabicReturnFromSyntheticEmployerLinkKeepsSavedIdentityAtLargestText() throws {
        try returnFromSyntheticEmployerLink(language: "ar", largeText: true)
    }
    func testEnglishReturnFromSyntheticEmployerLinkKeepsSavedIdentityAtLargestText() throws {
        try returnFromSyntheticEmployerLink(language: "en", largeText: true)
    }

    private func returnFromSyntheticEmployerLink(language: String, largeText: Bool) throws {
        let identity = "https://example.com/synthetic/saved-comparison/riyadh"
        let otherIdentities = ["jeddah", "amman", "second-riyadh"].map {
            "https://example.com/synthetic/saved-comparison/" + $0
        }
        self.largeText = largeText
        let size = largeText ? "Largest text" : "Standard text"
        begin(language: language, phase: largeText ? "employer-return-accessibility" : "employer-return", note:
            "\(size). The Riyadh row stays the exact title, employer and city control. When that card fits, the test requires its full bounds. When it is taller than the content area, the test taps the visible intersection, at least 44 by 44 points, and still requires full bounds for controls that fit, including the employer link. Saved detail opens only https://example.com/synthetic/saved-comparison/riyadh, leaves the app, and returns to that posting. Share job with a friend is a disclosure; after that tap expands it, the preview shows the role, employer, board and public URL. The fixture stays offline. The test does not read a browser page, choose a destination, or contact an employer. Back keeps the same comparison selection.")
        let app = try launch()
        try choose(a, selected: true, count: 1, app: app)
        try tapReadableRow(row("Riyadh", app: app), app: app)
        let detailTitle = localized("Saved opportunity", "فرصة محفوظة")
        let listTitle = savedListTitle
        let englishDetail = "Saved opportunity"
        try wait("The Saved detail is the selected posting", app: app) {
            bars(detailTitle, app: app).count == 1 && (language == "en" || bars(englishDetail, app: app).count == 0)
        }
        try reveal(item("saved.posting.open", app: app), app: app)
        let postingLabel = localized("Open employer posting", "فتح إعلان جهة العمل")
        let linkQuery = app.links.matching(NSPredicate(format: "label == %@", postingLabel))
        let buttonQuery = app.buttons.matching(NSPredicate(format: "label == %@", postingLabel))
        try wait("The saved posting exposes one synthetic employer link", app: app) {
            let sameControl = linkQuery.count == 1 && buttonQuery.count == 1 && linkQuery.element.frame.equalTo(buttonQuery.element.frame)
            return linkQuery.count + buttonQuery.count == 1 || sameControl
        }
        let link = linkQuery.count == 1 ? linkQuery.element : buttonQuery.element
        try reveal(link, app: app)
        if largeText {
            try require(whole(link, app: app) && link.frame.height >= 44,
                "The employer link stays whole and at least 44 points at the largest text", app: app)
        }
        try require(URL(string: identity)?.host == "example.com" && identity.hasPrefix("https://example.com/synthetic/"),
            "The only posting target is the seeded synthetic URL", app: app)
        try tap(link, app: app)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        try require(safari.wait(for: .runningForeground, timeout: 30),
            "The synthetic posting opens Safari so return can be observed", app: app)
        app.activate()
        try wait("Return stays on the selected Saved posting", app: app, timeout: 8, inFlightGrace: 10) {
            app.state == .runningForeground && bars(detailTitle, app: app).count == 1
                && (language == "en" || bars(englishDetail, app: app).count == 0)
        }
        let back = app.navigationBars[detailTitle].buttons[listTitle]
        try wait("Back navigation is present after return", app: app, timeout: 20, inFlightGrace: 10) {
            fits(back, app: app, chrome: true)
        }
        let barMidX = app.navigationBars[detailTitle].frame.midX
        if language == "ar" {
            try require(back.frame.midX > barMidX, "Arabic navigation keeps the back control on the trailing side", app: app)
        } else {
            try require(back.frame.midX < barMidX, "English navigation keeps the back control on the leading side", app: app)
        }
        try tap(app.buttons[localized("Share job with a friend", "مشاركة الوظيفة مع صديق")], app: app)
        try requireReturnedPreview(identity, others: otherIdentities, app: app)
        try chromeTap(back, app: app)
        try wait("Return lands on the same Saved list", app: app) {
            bars(detailTitle, app: app).count == 0 && bars(listTitle, app: app).count == 1
        }
        try assertCount(1, app: app)
        let selected = button("saved.comparison.select." + a, app: app)
        let other = button("saved.comparison.select." + b, app: app)
        try reveal(selected, app: app, forward: false)
        let selectedState = selected.isSelected
        try reveal(other, app: app)
        try require(selectedState && other.exists && !other.isSelected,
            "The selected saved posting remains the only comparison selection", app: app)
    }

    private func requireReturnedPreview(_ identity: String, others: [String], app: XCUIApplication) throws {
        let privateMarks = ["2030", "٢٠٣٠", "Private", "ملاحظة"]
        let url = app.staticTexts["jobShare.url"]
        let lines = (0..<3).map { app.staticTexts["jobShare.line.\($0)"] }
        try wait("The returned preview shows the selected synthetic posting", app: app, inFlightGrace: 20) {
            url.exists && url.label == identity && lines.allSatisfy { $0.exists }
        }
        let shown = lines.map(\.label) + [url.label]
        try require(shown.contains(role) && shown.contains(employer),
            "The preview names the selected role and employer", app: app)
        try require(shown.allSatisfy { line in
            others.allSatisfy { !line.contains($0) } && privateMarks.allSatisfy { !line.contains($0) }
        }, "Return keeps only the selected public posting, with no follow-up or private note", app: app)
    }

    func testSharePreviewStaysPublicAtLargestTextEnglish() throws { try sharePreviewAtLargestText("en") }
    func testSharePreviewStaysPublicAtLargestTextArabic() throws { try sharePreviewAtLargestText("ar") }

    private func sharePreviewAtLargestText(_ language: String) throws {
        largeText = true
        begin(language: language, phase: "share-accessibility", note:
            "Largest text, Saved detail only. The public preview is title, employer, board and the synthetic URL. The employer link is measured and not opened. No share destination is chosen.")
        let app = try launch()
        try tapReadableRow(row("Riyadh", app: app), app: app)
        let detailTitle = localized("Saved opportunity", "فرصة محفوظة")
        try wait("The largest-text Saved detail is open", app: app) { bars(detailTitle, app: app).count == 1 }
        try reveal(item("saved.posting.open", app: app), app: app)
        let postingLabel = localized("Open employer posting", "فتح إعلان جهة العمل")
        let linkQuery = app.links.matching(NSPredicate(format: "label == %@", postingLabel))
        let buttonQuery = app.buttons.matching(NSPredicate(format: "label == %@", postingLabel))
        try wait("The employer posting is one link", app: app) {
            let sameControl = buttonQuery.count == 1 && linkQuery.element.frame.equalTo(buttonQuery.element.frame)
            return linkQuery.count == 1 && (buttonQuery.count == 0 || sameControl)
        }
        let employerLink = linkQuery.element
        try reveal(employerLink, app: app)
        try require(whole(employerLink, app: app) && employerLink.frame.height >= 44,
            "The employer link stays whole and at least 44 points at the largest text", app: app)
        try tap(app.buttons[localized("Share job with a friend", "مشاركة الوظيفة مع صديق")], app: app)
        let lines = [role, employer, "Synthetic Harbor board"]
        let address = "https://example.com/synthetic/saved-comparison/riyadh"
        try wait("The largest-text preview keeps each public line and the URL", app: app) {
            lines.enumerated().allSatisfy { index, line in
                app.staticTexts["jobShare.line.\(index)"].label == line
            } && app.staticTexts["jobShare.url"].label == address
        }
        let url = app.staticTexts["jobShare.url"]
        try reveal(url, app: app)
        try require(whole(url, app: app) && url.frame.width <= viewport(app).width,
            "The public URL wraps inside the row at the largest text", app: app)
        let send = app.buttons["jobShare.send"]
        try reveal(send, app: app)
        try require(whole(send, app: app) && send.frame.height >= 44
            && app.links.matching(NSPredicate(format: "identifier == %@", "jobShare.send")).count == 0,
            "Share stays a whole 44-point button and is not a link", app: app)
        try require(app.links.matching(NSPredicate(format: "label == %@", address)).count == 0,
            "The preview URL is text and is not a second destination", app: app)
        let privateMarks = ["2030", "٢٠٣٠", "Private", "ملاحظة"]
        let shown = lines.indices.map { app.staticTexts["jobShare.line.\($0)"].label } + [url.label]
        try require(shown.allSatisfy { line in privateMarks.allSatisfy { !line.contains($0) } },
            "The public preview does not include the saved follow-up or a private note", app: app)
        app.terminate()
    }
}
#endif

/// Area 32: the actual Saved list, isolated offline records, and optional display-only organization.
@MainActor
final class CareerFinderSavedOrganizationUITests: SavedComparisonUITestCase {
    override func launch() throws -> XCUIApplication {
        modalTitle = nil
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US",
            "-UIPreferredContentSizeCategoryName", largeText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = fixtureID
        app.launchEnvironment["CAREER_UI_SAVED_COMPARISON"] = "organization"
        app.launch()
        try wait("Isolated offline Saved organization fixture", app: app) { item("acceptance.offline", app: app).exists }
        try require(app.tabBars.buttons.count == 4, "Existing four-tab flow remains intact", app: app)
        try chromeTap(app.tabBars.buttons.matching(NSPredicate(format: "label == %@", localized("Saved", "المحفوظات"))).element, app: app)
        try wait("Saved organization opens through the real tab", app: app) { button("saved.organization", app: app).exists }
        return app
    }
    private func savedRow(_ index: Int, app: XCUIApplication) -> XCUIElement {
        button(String(format: "saved.row.local-organization-%03d", index), app: app)
    }
    private func organize(_ title: String, app: XCUIApplication) throws {
        try tap(button("saved.organization", app: app), app: app, forward: false)
        let option = app.buttons.matching(NSPredicate(format: "label == %@", title)).element
        try wait("Organization menu exposes \(title)", app: app) { option.exists }
        for _ in 0..<6 where !whole(option, app: app, chrome: true) { try scroll(170, app: app) }
        try chromeTap(option, app: app)
    }
    private func snapshot(_ name: String, app: XCUIApplication) {
        let label = "saved-organization-\(language)-\(largeText ? "AXXXL" : "normal")-\(name)"
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = label; screenshot.lifetime = .keepAlways; add(screenshot)
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = label + "-AX"; hierarchy.lifetime = .keepAlways; add(hierarchy)
    }
    private func organizationValue(_ app: XCUIApplication) -> String {
        let organizer = button("saved.organization", app: app)
        return normalized(organizer.label + " " + (organizer.value as? String ?? ""))
    }
    private func runOrganization(arabic: Bool, accessible: Bool) throws {
        language = arabic ? "ar" : "en"; largeText = accessible
        fixtureID = UUID().uuidString; phase = "area32"
        print("Saved organization fixtureID=\(fixtureID) locale=\(language) largeText=\(largeText)")
        var app = try launch()
        try require(whole(button("saved.organization", app: app), app: app), "Organization is reachable without setup", app: app)
        if accessible {
            try require(button("saved.organization", app: app).frame.height < 250,
                "The large-text organizer leaves room for the Saved list", app: app)
        }
        try require(organizationValue(app).contains(localized("Job title", "المسمى الوظيفي")), "Default is title order", app: app)
        if arabic {
            try wait("Arabic title order starts with the Arabic payroll role", app: app) { savedRow(119, app: app).exists }
            snapshot("default-title-controls", app: app)
            try reveal(savedRow(119, app: app), app: app)
        } else {
            try wait("Both title-sorted saved roles are present", app: app) {
                savedRow(0, app: app).exists && savedRow(1, app: app).exists
            }
            try require(savedRow(0, app: app).frame.minY < savedRow(1, app: app).frame.minY,
                "Title order puts Accountant 2 before Accountant 10", app: app)
        }
        snapshot("default-title", app: app)

        try organize(localized("Employer", "جهة العمل"), app: app)
        try wait("Employer sort is visible", app: app) { organizationValue(app).contains(localized("Employer", "جهة العمل")) }
        if arabic {
            try wait("Arabic employer order keeps the Arabic employer visible", app: app) { savedRow(119, app: app).exists }
        } else {
            try wait("The first two Beacon roles are visible", app: app) {
                savedRow(1, app: app).exists && savedRow(5, app: app).exists
            }
            try require(savedRow(1, app: app).frame.minY < savedRow(5, app: app).frame.minY
                && !savedRow(0, app: app).exists,
                "Employer order puts Beacon before Cedar and reverses the title order", app: app)
            try require(normalized(savedRow(1, app: app).label).contains("Accountant 10"), "Sort preserves original title", app: app)
        }
        snapshot("employer-sort", app: app)

        try organize(localized("Group by employer", "تجميع حسب جهة العمل"), app: app)
        let group = item(arabic ? "saved.employerGroup.employer:شركة تجريبية" : "saved.employerGroup.employer:synthetic beacon", app: app)
        try wait("Optional employer group and count appear", app: app) { group.exists }
        try require(normalized(group.label).contains(arabic ? "شركة تجريبية" : "Synthetic Beacon")
            && normalized(group.label).contains(arabic ? "٣٠" : "30"),
            "The employer group counts existing active rows", app: app)
        try require(organizationValue(app).contains(localized("Grouped by employer", "مجمّعة حسب جهة العمل")), "Current grouping remains explicit", app: app)
        snapshot("employer-groups", app: app)

        try organize(localized("Reset organization", "إعادة ضبط التنظيم"), app: app)
        try wait("Reset returns title order without grouping", app: app) {
            organizationValue(app).contains(localized("Job title", "المسمى الوظيفي"))
                && organizationValue(app).contains(localized("No grouping", "بدون تجميع")) && !group.exists
        }
        try selectSavedFilter(localized("Follow-ups", "المتابعات"), app: app)
        try require(!button("saved.organization", app: app).exists, "Follow-ups preserves its date-first view", app: app)
        try wait("Earliest dated follow-up is present", app: app) { savedRow(1, app: app).exists }
        if savedRow(0, app: app).exists {
            try require(savedRow(1, app: app).frame.minY < savedRow(0, app: app).frame.minY,
                "Follow-up dates take priority over title order", app: app)
        } else {
            for _ in 0..<8 where !savedRow(0, app: app).exists { try scroll(170, app: app) }
            try require(savedRow(0, app: app).exists,
                "Later dated follow-up appears after scrolling forward from the earliest one", app: app)
        }
        snapshot("follow-up-order", app: app)
        try selectSavedFilter(localized("All", "الكل"), app: app)

        let searchButton = app.navigationBars.buttons[localized("Search", "بحث")]
        if searchButton.exists && searchButton.isHittable { searchButton.tap() }
        let field = app.searchFields.firstMatch
        try require(field.waitForExistence(timeout: 5) && field.isHittable, "Existing Saved search is available", app: app)
        field.tap(); field.typeText("Payroll\n")
        try wait("Search finds an old mixed-language saved job", app: app) { savedRow(119, app: app).exists }
        try require(normalized(savedRow(119, app: app).label).contains("محاسب الرواتب"), "Search preserves the Arabic title", app: app)
        try require(!savedRow(0, app: app).exists && !savedRow(1, app: app).exists, "The query filters only the displayed collection", app: app)
        snapshot("find-old-row", app: app)

        try tapReadableRow(savedRow(119, app: app), app: app)
        try wait("The older saved job opens its real detail", app: app) {
            app.navigationBars[localized("Saved opportunity", "فرصة محفوظة")].exists
                && app.staticTexts["محاسب الرواتب Payroll"].exists
        }
        snapshot("opened-old-row", app: app)
        try chromeTap(app.navigationBars.buttons.firstMatch, app: app)
        try wait("Back returns to the matching Saved job", app: app) { savedRow(119, app: app).exists }

        app.terminate()
        app = try launch()
        if arabic {
            try wait("Cold reopen retains the Arabic saved role", app: app) { savedRow(119, app: app).exists }
            let savedTab = app.tabBars.buttons.matching(NSPredicate(format: "label == %@", localized("Saved", "المحفوظات"))).element
            try require((savedTab.value as? String ?? "").contains("١٢٠"),
                "Cold reopen retains the 120 saved roles at the largest Arabic text", app: app)
        } else {
            try wait("Cold reopen retains the original saved role", app: app) { savedRow(0, app: app).exists }
            try require(normalized(savedRow(0, app: app).label).contains(localized("You marked: Applied", "وضعت علامة: تم التقديم")),
                "Organization never turns a manual status into a provider submission", app: app)
        }
        snapshot("reopened", app: app)
        app.terminate()
    }
    func testEnglishSavedOrganization() throws { try runOrganization(arabic: false, accessible: false) }
    func testArabicLargestTextSavedOrganization() throws { try runOrganization(arabic: true, accessible: true) }
    func testSaudiCityNarrowsTheLargeSavedListAndPreservesSearch() throws {
        for locale in ["en", "ar"] {
            language = locale; largeText = locale == "ar"
            fixtureID = UUID().uuidString; phase = "saved-city"
            let app = try launch()
            defer { app.terminate() }
            let riyadh = localized("Riyadh", "الرياض")
            let jeddah = localized("Jeddah", "جدة")
            let payroll = savedRow(119, app: app)
            let count = item("saved.opportunityCount", app: app)
            try selectSavedFilter(localized("All", "الكل"), app: app)
            try wait("All 120 jobs are available before choosing a city", app: app) {
                count.exists && count.label.contains(self.localized("120", "١٢٠"))
            }
            func selectCity(_ name: String) throws {
                try organize(localized("City", "المدينة"), app: app)
                let option = app.buttons.matching(NSPredicate(format: "label == %@", name)).element
                try wait("The city menu contains \(name)", app: app) { option.exists }
                for _ in 0..<6 where !whole(option, app: app, chrome: true) { try scroll(170, app: app) }
                try chromeTap(option, app: app)
                try wait("The organizer exposes the selected city", app: app) { organizationValue(app).contains(name) }
            }

            try selectCity(riyadh)
            try wait("Riyadh narrows the list to 60 jobs", app: app) {
                count.exists && count.label.contains(self.localized("60", "٦٠"))
            }
            let searchButton = app.navigationBars.buttons[localized("Search", "بحث")]
            if searchButton.exists && searchButton.isHittable { searchButton.tap() }
            let field = app.searchFields.firstMatch
            try require(field.waitForExistence(timeout: 5) && field.isHittable, "Saved search still works after the city choice", app: app)
            field.tap(); field.typeText("Payroll\n")
            let clearCity = button("saved.empty.clearCity", app: app)
            try wait("The Jeddah role is outside the Riyadh selection", app: app) { clearCity.exists && !payroll.exists }
            try tap(clearCity, app: app)
            try wait("Clearing the city retains the search and restores the matching job", app: app) {
                payroll.exists && !organizationValue(app).contains(riyadh) && !savedRow(0, app: app).exists
            }

            try selectCity(jeddah)
            try tapReadableRow(payroll, app: app)
            try wait("The matching Saved detail opens", app: app) { app.staticTexts["محاسب الرواتب Payroll"].exists }
            try chromeTap(app.navigationBars.buttons.firstMatch, app: app)
            try wait("Back restores the selected city and the matching job", app: app) {
                payroll.exists && organizationValue(app).contains(jeddah)
            }
            try organize(localized("Reset organization", "إعادة ضبط التنظيم"), app: app)
            try wait("Reset clears the city without changing the search", app: app) {
                payroll.exists && !organizationValue(app).contains(jeddah) && !savedRow(0, app: app).exists
            }
        }
    }
    func testTrackingStageSortEnglishAndArabic() throws {
        for locale in ["en", "ar"] {
            language = locale; largeText = false; fixtureID = UUID().uuidString; phase = "area32-stage"
            let app = try launch()
            defer { app.terminate() }
            try selectSavedFilter(localized("All", "الكل"), app: app)
            let searchButton = app.navigationBars.buttons[localized("Search", "بحث")]
            if searchButton.exists && searchButton.isHittable { searchButton.tap() }
            let field = app.searchFields.firstMatch
            try require(field.waitForExistence(timeout: 5) && field.isHittable, "Saved search is reachable", app: app)
            field.tap(); field.typeText("Fictional role 2\n")
            let closed = savedRow(2, app: app), unmarked = savedRow(20, app: app)
            try wait("The query retains marked and unmarked fictional jobs", app: app) {
                closed.exists && unmarked.exists && closed.frame.minY < unmarked.frame.minY
            }
            try organize(localized("Application stage", "مرحلة الطلب"), app: app)
            try wait("Tracking-stage sort is selected in this language", app: app) {
                organizationValue(app).contains(self.localized("Application stage", "مرحلة الطلب"))
                    && unmarked.exists && self.whole(unmarked, app: app)
            }
            let savedStage = item("saved.stageGroup.0", app: app)
            try require(normalized(savedStage.label).contains(localized("Saved for later", "محفوظة للرجوع إليها")),
                "The first stage has a localized heading", app: app)
            try require(!whole(closed, app: app) || unmarked.frame.minY < closed.frame.minY,
                "Unmarked jobs precede the job the user marked Closed", app: app)
            snapshot("tracking-stage-first", app: app)
            try reveal(closed, app: app)
            let closedStage = item("saved.stageGroup.4", app: app)
            try reveal(closedStage, app: app, forward: false)
            try require(normalized(closedStage.label) == "\(localized("Closed", "مغلقة")) · \(countDigit(1))",
                "The Closed heading exposes the one matching record", app: app)
            try require(normalized(closed.label).contains(localized("You marked: Closed", "وضعت علامة: مغلقة")),
                "Sorting preserves the private Closed mark and does not create an application receipt", app: app)
            snapshot("tracking-stage-closed", app: app)
            try organize(localized("Job title", "المسمى الوظيفي"), app: app)
            try wait("Title order restores one list without stage headings", app: app) {
                closed.exists && unmarked.exists && closed.frame.minY < unmarked.frame.minY
                    && !savedStage.exists && !closedStage.exists
            }
        }
    }
}
