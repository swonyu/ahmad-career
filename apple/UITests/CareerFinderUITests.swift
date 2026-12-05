import XCTest
import Vision

@MainActor
func revealChatPromptChip(_ chip: XCUIElement, in app: XCUIApplication) {
    let strip = app.scrollViews["chat.quickPrompts"]
    XCTAssertTrue(strip.waitForExistence(timeout: 5), "Chat prompts must have a horizontal strip")
    for _ in 0..<12 {
        guard chip.exists else { break }
        let viewport = strip.frame
        let frame = chip.frame
        if viewport.contains(frame) && chip.isHittable { return }
        if frame.midX < viewport.midX {
            strip.swipeRight(velocity: .slow)
        } else {
            strip.swipeLeft(velocity: .slow)
        }
    }
    XCTFail("The Chat prompt must be fully visible and tappable: \(chip.identifier)")
}

final class CareerFinderUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(id: String = UUID().uuidString, largeText: Bool = false, availability: String? = nil, orphanRecord: Bool = false, connectedBookmark: Bool = false, languages: String = "(en)", recoverableRetry: Bool = false, rateLimitDelay: String? = nil, linkedInSuggestion: Bool = false, linkedInStatus: String? = nil, homeSignInStatus: String? = nil, discoverySupport: Bool = false, discoveryDates: Bool = false, employerLabels: Bool = false, currentSearchApply: String? = nil, riyadhBoardSuggestion: Bool = false, saudiEmployerChoice: Bool = false, savedSaudiCity: String? = nil, savedCVSearch: Bool = false, retainedStaleRows: Bool = false, externalPostingIntercept: Bool = false, syntheticSearchAd: Bool = false, savedComparison: Bool = false, profileComparison: Bool = false, dueFollowUp: Bool = false, applicationHistory: String? = nil, appleIntelligenceReason: String? = nil, siriSearch: String? = nil, adMobDemo: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-career-ui-acceptance", "-AppleLanguages", languages, "-AppleLocale", "en_US"]
        app.launchEnvironment["CAREER_UI_TEST_ID"] = id
        if let availability { app.launchEnvironment["CAREER_UI_APPLICATION_AVAILABILITY"] = availability }
        if orphanRecord { app.launchEnvironment["CAREER_UI_ORPHAN_RECORD"] = "1" }
        if connectedBookmark { app.launchEnvironment["CAREER_UI_CONNECTED_BOOKMARK"] = "1" }
        if dueFollowUp {
            app.launchEnvironment["CAREER_UI_DUE_FOLLOWUP"] = "today"
            app.launchArguments += ["-career.display.appearance.acceptance." + id, "dark"]
        }
        if linkedInSuggestion { app.launchEnvironment["CAREER_UI_LINKEDIN_SUGGESTION"] = "1" }
        if let linkedInStatus { app.launchEnvironment["CAREER_UI_LINKEDIN_STATUS"] = linkedInStatus }
        if let homeSignInStatus { app.launchEnvironment["CAREER_UI_HOME_SIGN_IN_STATUS"] = homeSignInStatus }
        if discoverySupport { app.launchEnvironment["CAREER_UI_DISCOVERY_SUPPORT_FIXTURE"] = "1" }
        if discoveryDates { app.launchEnvironment["CAREER_UI_DISCOVERY_DATES"] = "1" }
        if employerLabels { app.launchEnvironment["CAREER_UI_DISCOVERY_EMPLOYER_LABELS"] = "1" }
        if riyadhBoardSuggestion { app.launchEnvironment["CAREER_UI_RIYADH_BOARD_SUGGESTION"] = "1" }
        if saudiEmployerChoice { app.launchEnvironment["CAREER_UI_SAUDI_EMPLOYER_CHOICE"] = "1" }
        if let savedSaudiCity { app.launchEnvironment["CAREER_UI_SAVED_SAUDI_CITY"] = savedSaudiCity }
        if savedCVSearch {
            app.launchEnvironment["CAREER_UI_SAVED_CV_SEARCH"] = "1"
            app.launchArguments += ["-career.display.appearance.acceptance." + id, "dark"]
        }
        if retainedStaleRows { app.launchEnvironment["CAREER_UI_DISCOVERY_RETAINED_STALE"] = "1" }
        if externalPostingIntercept { app.launchEnvironment["CAREER_UI_INTERCEPT_EXTERNAL_POSTING"] = "1" }
        if savedComparison { app.launchEnvironment["CAREER_UI_SAVED_COMPARISON"] = "two-openings" }
        if profileComparison { app.launchEnvironment["CAREER_UI_PROFILE_COMPARISON"] = "1" }
        if let currentSearchApply { app.launchEnvironment["CAREER_UI_CURRENT_SEARCH_APPLY"] = currentSearchApply }
        if let applicationHistory { app.launchEnvironment["CAREER_UI_APPLICATION_HISTORY"] = applicationHistory }
        if let appleIntelligenceReason { app.launchEnvironment["CAREER_UI_APPLE_INTELLIGENCE_REASON"] = appleIntelligenceReason }
        if let siriSearch { app.launchEnvironment["CAREER_UI_OPEN_SIRI_SEARCH"] = siriSearch }
        if syntheticSearchAd { app.launchEnvironment["CAREER_UI_SYNTHETIC_SEARCH_AD"] = "1" }
        if adMobDemo {
            app.launchEnvironment["CAREER_UI_ADMOB_TEST_BANNER"] = "1"
            app.launchEnvironment["CAREER_UI_ADMOB_EEA"] = ProcessInfo.processInfo.environment["CAREER_RUN_ADMOB_EEA"]
        }
        if recoverableRetry { app.launchEnvironment["CAREER_UI_DISCOVERY_RETRY_ONCE"] = "1" }
        if let rateLimitDelay { app.launchEnvironment["CAREER_UI_DISCOVERY_RATE_LIMIT_ONCE"] = rateLimitDelay }
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        else if currentSearchApply != nil { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"] }
        app.launch()
        XCTAssertTrue(app.staticTexts["acceptance.offline"].waitForExistence(timeout: 10), "Acceptance must use an isolated offline workspace")
        return app
    }
    @MainActor
    private func tab(_ name: String, in app: XCUIApplication) {
        let closeSettings = app.buttons["settings.close"]
        if name == "Settings" || name == "الإعدادات" {
            if !closeSettings.exists {
                let gear = app.buttons["navigation.settings"]
                XCTAssertTrue(gear.waitForExistence(timeout: 5) && gear.isHittable)
                gear.tap()
            }
            XCTAssertTrue(closeSettings.waitForExistence(timeout: 5))
            return
        }
        if closeSettings.exists { closeSettings.tap() }
        let matchingTabs = app.tabBars.buttons.matching(identifier: name)
        let button = matchingTabs.element(boundBy: 0)
        // Check the current matching collection before live hittability.
        // Keep one unique tab and the same five-second deadline before
        // the unchanged navigation tap.
        let readiness = waitForObservation(timeout: 5) {
            matchingTabs.count == 1 && button.isHittable
        }
        if readiness != .completed {
            captureObservation("tab-not-reachable", app: app, details: "Tab: \(name)")
        }
        XCTAssertTrue(button.exists, "Missing tab: \(name)")
        XCTAssertTrue(readiness == .completed && button.isHittable, "Tab must be reachable: \(name)")
        button.tap()
    }
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 10, navigationPadding: CGFloat = 8) {
        for attempt in 0...swipes {
            let exists = element.exists
            let viewport = contentViewport(in: app, navigationPadding: navigationPadding)
            let frame = exists ? element.frame : .null
            if exists && element.isHittable {
                // A clipped row can report hittable while its text or tap point
                // sits under the navigation or tab bar. Require readable bounds.
                if frame.minY >= viewport.minY && frame.maxY <= viewport.maxY { return }
            }
            if attempt == swipes { break }
            if exists && frame.midY.isFinite && frame.height > 0 {
                XCTAssertGreaterThan(viewport.height, 120, "A control needs a usable content viewport")
                let downward = frame.midY < viewport.midY
                let distance = min(180, viewport.height * 0.36, max(44, abs(frame.midY - viewport.midY)))
                let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                let from = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + (downward ? -distance / 2 : distance / 2)))
                let to = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + (downward ? distance / 2 : -distance / 2)))
                // Stop the scroll on release so long text can settle between the two bars.
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
            } else { app.swipeUp() }
        }
        capture("control-not-fully-reachable", app: app)
        print(app.debugDescription)
        XCTFail("Expected a reachable control inside the visible content: \(element)")
    }
    /// A lazy list drops the top row after the test scrolls down through long
    /// employer rows. Swiping up looks further down. A short downward drag
    /// brings the top action back without dismissing the sheet.
    @MainActor
    private func revealTowardTop(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 4) {
        for attempt in 0...swipes {
            if element.exists {
                let viewport = contentViewport(in: app)
                let frame = element.frame
                if element.isHittable && frame.minY >= viewport.minY && frame.maxY <= viewport.maxY { return }
            }
            if attempt == swipes { break }
            let viewport = contentViewport(in: app)
            let distance = min(180, max(viewport.height * 0.36, 1))
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY - distance / 2))
            let to = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + distance / 2))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        capture("top-control-not-reachable", app: app)
        print(app.debugDescription)
        XCTFail("Expected the top control after bounded downward swipes: \(element)")
    }
    @MainActor
    private func tapVisibleText(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 25) {
        // A large Dynamic Type title can be taller than the visible text area.
        // Tap the readable portion while keeping reveal's full-bounds rule for controls.
        for attempt in 0...swipes {
            if element.exists {
                let visible = element.frame.intersection(contentViewport(in: app))
                if !visible.isNull && visible.width >= 44 && visible.height >= 44 {
                    app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: visible.midX - app.frame.minX, dy: visible.midY - app.frame.minY)).tap()
                    return
                }
            }
            if attempt < swipes { app.swipeUp() }
        }
        capture("text-not-tappable", app: app)
        XCTFail("Expected a readable part of the long title inside the visible content: \(element)")
    }
    @MainActor
    private func contentViewport(in app: XCUIApplication, includingNavigation: Bool = false, navigationPadding: CGFloat = 8) -> CGRect {
        var top = app.frame.minY + 12, bottom = app.frame.maxY - 12
        let navigation = app.navigationBars.firstMatch, tabs = app.tabBars.firstMatch
        if !includingNavigation && navigation.exists && navigation.isHittable {
            top = max(top, navigation.frame.maxY + navigationPadding)
        }
        if tabs.exists && tabs.isHittable { bottom = min(bottom, tabs.frame.minY - 12) }
        return CGRect(x: app.frame.minX + 12, y: top, width: app.frame.width - 24, height: bottom - top)
    }
    @MainActor
    private func revealInApplicationContent(_ target: XCUIElement, app: XCUIApplication) {
        let scroll = app.scrollViews["applications.content"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        for _ in 0..<24 {
            var viewport = scroll.frame.intersection(app.frame)
            let navigation = app.navigationBars.firstMatch, tabs = app.tabBars.firstMatch
            let top = max(viewport.minY, navigation.exists ? navigation.frame.maxY + 8 : viewport.minY + 8)
            var bottom = min(viewport.maxY, tabs.exists ? tabs.frame.minY - 8 : viewport.maxY - 8)
            let reviewAction = app.buttons["applications.review"]
            let action = reviewAction.exists ? reviewAction : app.buttons["applications.manual"]
            if action.exists && action.isHittable && !scroll.buttons[action.identifier].exists {
                bottom = min(bottom, action.frame.minY - 12)
            }
            viewport = CGRect(x: viewport.minX + 12, y: top, width: viewport.width - 24, height: bottom - top)
            XCTAssertGreaterThan(viewport.height, 120, "Application content must have a usable touch viewport")
            let targetFrame = target.exists ? target.frame : .null
            let visible = targetFrame.intersection(viewport)
            if !visible.isNull && visible.height >= min(targetFrame.height, 44) && target.isHittable {
                // Action labels must be fully visible; long explanatory headings may span a screen.
                if target.elementType != .button || targetFrame.minY >= viewport.minY && targetFrame.maxY <= viewport.maxY { return }
            }
            let downward = !targetFrame.isNull && targetFrame.midY < viewport.midY
            let distance = min(180, viewport.height * 0.36)
            let center = viewport.midY
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: viewport.midX, dy: center + (downward ? -distance / 2 : distance / 2)))
            let to = origin.withOffset(CGVector(dx: viewport.midX, dy: center + (downward ? distance / 2 : -distance / 2)))
            // Stop before lifting so momentum can't carry the row past the fixed bottom action.
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        capture("application-control-not-reachable", app: app)
        print(app.debugDescription)
        XCTFail("Expected an application control inside the visible scroll area: \(target)")
    }
    @MainActor
    private func hasVisibleHittableFrame(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        // XCTest can retain keyboard keys with an infinite, empty frame during
        // dismissal. Do not ask that non-visible element for a hit point.
        guard frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0 else { return false }
        let viewport = app.frame
        guard viewport.origin.x.isFinite, viewport.origin.y.isFinite,
              viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0,
              frame.intersects(viewport) else { return false }
        return element.isHittable
    }
    private struct UIObservationTrace {
        let stage: String
        let startedAt: TimeInterval
        let completedAt: TimeInterval
        let matched: Bool?
    }
    @MainActor
    private func reportObservationTrace(_ name: String, deadline: TimeInterval, timeout: TimeInterval,
                                        traces: [UIObservationTrace]) {
        let origin = deadline - timeout
        for (index, trace) in traces.enumerated() {
            let match = trace.matched.map { $0 ? "true" : "false" } ?? "n/a"
            print("UI observation \(name) #\(index + 1): stage=\(trace.stage); start=\(trace.startedAt - origin); end=\(trace.completedAt - origin); matched=\(match); late=\(trace.completedAt > deadline)")
        }
    }
    @MainActor
    private func typingKeyIsVisible(in app: XCUIApplication,
                                    deadline: TimeInterval? = nil,
                                    record: ((UIObservationTrace) -> Void)? = nil) -> Bool {
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return false }
        // One fresh app snapshot supplies the current viewport and keyboard
        // hierarchy. No snapshot or attribute survives this observation.
        let snapshotStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, snapshotStartedAt >= deadline { return false }
        let currentSnapshot = try? app.snapshot()
        let snapshotCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "app snapshot", startedAt: snapshotStartedAt,
                                   completedAt: snapshotCompletedAt, matched: currentSnapshot != nil))
        if let deadline, snapshotCompletedAt > deadline { return false }
        guard let appSnapshot = currentSnapshot else { return false }

        let viewportStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, viewportStartedAt >= deadline { return false }
        let viewport = appSnapshot.frame
        let validViewport = viewport.origin.x.isFinite && viewport.origin.y.isFinite &&
            viewport.width.isFinite && viewport.height.isFinite &&
            viewport.width > 0 && viewport.height > 0
        let viewportCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "snapshot viewport", startedAt: viewportStartedAt,
                                   completedAt: viewportCompletedAt, matched: validViewport))
        if let deadline, viewportCompletedAt > deadline { return false }
        guard validViewport else { return false }

        let identityStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, identityStartedAt >= deadline { return false }
        var pending: [any XCUIElementSnapshot] = [appSnapshot]
        var keyboards: [any XCUIElementSnapshot] = []
        var traversalExpired = false
        while let current = pending.popLast() {
            if let deadline, ProcessInfo.processInfo.systemUptime >= deadline {
                traversalExpired = true
                break
            }
            if current.elementType == .keyboard { keyboards.append(current) }
            pending.append(contentsOf: current.children)
        }
        var keysByIdentifier: [String: [any XCUIElementSnapshot]] = [:]
        if !traversalExpired, keyboards.count == 1 {
            pending = keyboards[0].children
            while let current = pending.popLast() {
                if let deadline, ProcessInfo.processInfo.systemUptime >= deadline {
                    traversalExpired = true
                    break
                }
                // Group every actual key before looking at geometry. Empty
                // identifiers and duplicated identifiers cannot identify a key.
                if current.elementType == .key, !current.identifier.isEmpty {
                    keysByIdentifier[current.identifier, default: []].append(current)
                }
                pending.append(contentsOf: current.children)
            }
        }
        func priority(_ identifier: String) -> Int {
            identifier == "delete" ? 0 : identifier == "space" ? 1 : 2
        }
        let identifiers = keysByIdentifier.keys.filter { keysByIdentifier[$0]?.count == 1 }.sorted {
            let left = priority($0), right = priority($1)
            return left == right ? $0 < $1 : left < right
        }
        let uniqueIdentity = !traversalExpired && keyboards.count == 1 && !identifiers.isEmpty
        let identityCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "keyboard key identity", startedAt: identityStartedAt,
                                   completedAt: identityCompletedAt, matched: uniqueIdentity))
        print("UI keyboard identity: keyboards=\(keyboards.count); delete=\(keysByIdentifier["delete"]?.count ?? 0); space=\(keysByIdentifier["space"]?.count ?? 0); uniqueIdentifiers=\(identifiers.count)")
        if let deadline, identityCompletedAt > deadline { return false }
        guard uniqueIdentity else { return false }

        let geometryStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, geometryStartedAt >= deadline { return false }
        var candidateIdentifier: String?
        for identifier in identifiers {
            if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { break }
            guard let matches = keysByIdentifier[identifier], matches.count == 1,
                  let key = matches.first, key.elementType == .key,
                  key.identifier == identifier else { continue }
            let frame = key.frame
            let validGeometry = frame.origin.x.isFinite && frame.origin.y.isFinite &&
                frame.width.isFinite && frame.height.isFinite &&
                frame.width > 0 && frame.height > 0 && frame.intersects(viewport)
            if validGeometry {
                candidateIdentifier = identifier
                break
            }
        }
        let geometryCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "snapshot key geometry", startedAt: geometryStartedAt,
                                   completedAt: geometryCompletedAt, matched: candidateIdentifier != nil))
        if let deadline, geometryCompletedAt > deadline { return false }
        guard let identifier = candidateIdentifier else { return false }
        print("UI keyboard candidate: identifier=\(String(reflecting: identifier))")
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return false }

        // Resolve the same exact identifier under this app's actual keyboards.
        // The freshly evaluated result must be unique, and its handle is bound
        // to that accessibility element rather than to a result index. A
        // duplicated delete identifier is never coalesced or selected by order.
        // Snapshot and live reads are separate, not an atomic AX transaction.
        let bindingStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, bindingStartedAt >= deadline { return false }
        let liveKeys = app.keyboards.keys
            .matching(NSPredicate(format: "identifier == %@", identifier))
            .allElementsBoundByAccessibilityElement
        let bindingCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "live key binding", startedAt: bindingStartedAt,
                                   completedAt: bindingCompletedAt, matched: liveKeys.count == 1))
        if let deadline, bindingCompletedAt > deadline { return false }
        guard liveKeys.count == 1 else { return false }
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return false }
        let hitStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, hitStartedAt >= deadline { return false }
        let hittable = liveKeys[0].isHittable
        let hitCompletedAt = ProcessInfo.processInfo.systemUptime
        record?(UIObservationTrace(stage: "live key hittability", startedAt: hitStartedAt,
                                   completedAt: hitCompletedAt, matched: hittable))
        if let deadline, hitCompletedAt > deadline { return false }
        return hittable
    }
    @MainActor
    private func revealForTyping(_ field: XCUIElement, in app: XCUIApplication) -> Bool {
        guard field.waitForExistence(timeout: 5) else {
            XCTFail("The field must exist before a real typing interaction"); return false
        }
        // SwiftUI searchable fields occupy the navigation bar, unlike Form fields.
        // Include that region only for an actual search field; keyboard/accessory
        // exclusion still applies through the same viewport calculation.
        let fieldType = field.elementType
        let includingNavigation = fieldType == .searchField
        let scrollableInput = fieldType == .textField || fieldType == .textView || fieldType == .secureTextField
        var containingScroll: XCUIElement?
        var resolvedScrollQuery = false
        for attempt in 0...10 {
            let viewport = profileViewport(in: app, includingNavigation: includingNavigation)
            let frame = field.frame
            let finite = frame.minX.isFinite && frame.minY.isFinite
                && frame.width.isFinite && frame.height.isFinite
            if finite && !frame.isEmpty && viewport.contains(frame) && field.isHittable { return true }
            guard attempt < 10, viewport.height > 120 else { break }
            // Correct an identified Form/List input's observed overflow on its
            // own scroll surface. Navigation search fields keep their existing
            // path because their editor is outside the list's content hierarchy.
            if scrollableInput && finite && !frame.isEmpty && frame.height <= viewport.height,
               frame.minX >= viewport.minX && frame.maxX <= viewport.maxX,
               frame.minY < viewport.minY || frame.maxY > viewport.maxY {
                if !resolvedScrollQuery {
                    let identifier = field.identifier
                    if !identifier.isEmpty {
                        containingScroll = app.collectionViews.containing(fieldType, identifier: identifier).firstMatch
                    }
                    resolvedScrollQuery = true
                }
                if let scroll = containingScroll, scroll.exists {
                    // Cache only the query relationship; resolve current bounds
                    // again for every admitted drag, never a retained viewport.
                    let surface = scroll.frame.intersection(viewport).insetBy(dx: 4, dy: 4)
                    if !surface.isNull, surface.minX.isFinite, surface.minY.isFinite,
                       surface.width.isFinite, surface.height.isFinite,
                       surface.width > 16, surface.height > 48,
                       let x = [surface.minX + 8, surface.maxX - 8].first(where: {
                           $0 <= frame.minX - 8 || $0 >= frame.maxX + 8
                       }) {
                        let downward = frame.minY < viewport.minY
                        let correction = downward ? viewport.minY - frame.minY + 8 : frame.maxY - viewport.maxY + 8
                        let containmentRoom = downward ? viewport.maxY - frame.maxY : frame.minY - viewport.minY
                        // Keep the existing coarse reach for distant inputs.
                        // Near an edge, use observed overflow with a 32-point
                        // pan floor; the opposite edge and surface still cap it.
                        let maximumDistance = min(min(180, viewport.height * 0.36), surface.height - 16)
                        let distance = min(max(32, correction), min(maximumDistance, containmentRoom))
                        if distance >= 32 {
                            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                            let from = origin.withOffset(CGVector(dx: x, dy: surface.midY + (downward ? -distance / 2 : distance / 2)))
                            let to = origin.withOffset(CGVector(dx: x, dy: surface.midY + (downward ? distance / 2 : -distance / 2)))
                            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
                            continue
                        }
                    }
                }
            }
            // A field can be hittable while its tap center is under the keyboard
            // accessory. Scroll inside the actual content viewport before tapping.
            let downward = finite && frame.midY < viewport.midY
            let distance = min(180, viewport.height * 0.36)
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + (downward ? -distance / 2 : distance / 2)))
            let to = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + (downward ? distance / 2 : -distance / 2)))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        captureObservation("typing-target-obscured", app: app,
                           details: "Field=\(field.frame); typing viewport=\(profileViewport(in: app, includingNavigation: includingNavigation))")
        XCTFail("The whole field must be reachable above the keyboard and its accessory before tapping")
        return false
    }
    @MainActor
    private func waitForObservation(timeout: TimeInterval, _ observation: () -> Bool) -> XCTWaiter.Result {
        // Observe immediately without an outer XCTest waiter cancelling nested
        // accessibility reads. Keep the caller's admission and acceptance window:
        // an in-flight read may finish later, but a late result never passes.
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var traces: [UIObservationTrace] = []
        defer { reportObservationTrace("bounded condition", deadline: deadline, timeout: timeout, traces: traces) }
        while ProcessInfo.processInfo.systemUptime < deadline {
            let observationStartedAt = ProcessInfo.processInfo.systemUptime
            let ready = observation()
            let observedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "condition", startedAt: observationStartedAt,
                                             completedAt: observedAt, matched: ready))
            if ready && observedAt <= deadline { return .completed }
            let remaining = deadline - observedAt
            guard remaining > 0 else { break }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: min(0.05, remaining)))
        }
        return .timedOut
    }
    @MainActor
    private func waitForObservation(timeout: TimeInterval, name: String,
                                    _ observation: (TimeInterval, inout [UIObservationTrace]) -> Bool) -> XCTWaiter.Result {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var traces: [UIObservationTrace] = []
        defer { reportObservationTrace(name, deadline: deadline, timeout: timeout, traces: traces) }
        while ProcessInfo.processInfo.systemUptime < deadline {
            let observationStartedAt = ProcessInfo.processInfo.systemUptime
            let ready = observation(deadline, &traces)
            let observedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "condition", startedAt: observationStartedAt,
                                             completedAt: observedAt, matched: ready))
            if ready && observedAt <= deadline { return .completed }
            let remaining = deadline - observedAt
            guard remaining > 0 else { break }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: min(0.05, remaining)))
        }
        return .timedOut
    }
    @MainActor
    private func selectAllChoice(in app: XCUIApplication, deadline: TimeInterval? = nil,
                                 traces: inout [UIObservationTrace]) -> XCUIElement? {
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return nil }
        let names = ["Select All", "تحديد الكل"]
        let types = [NSNumber(value: XCUIElement.ElementType.menuItem.rawValue),
                     NSNumber(value: XCUIElement.ElementType.button.rawValue)]
        let predicate = NSPredicate(format: "elementType IN %@ AND (label IN %@ OR identifier IN %@)", types, names, names)
        // Evaluate the existing two accepted element types as one query. Each
        // returned handle is bound to its AX element, not a later result index.
        let queryStartedAt = ProcessInfo.processInfo.systemUptime
        if let deadline, queryStartedAt >= deadline { return nil }
        let choices = app.descendants(matching: .any).matching(predicate).allElementsBoundByAccessibilityElement
        let queryCompletedAt = ProcessInfo.processInfo.systemUptime
        traces.append(UIObservationTrace(stage: "Select All candidates", startedAt: queryStartedAt,
                                         completedAt: queryCompletedAt, matched: !choices.isEmpty))
        if let deadline, queryCompletedAt > deadline { return nil }
        for choice in choices {
            if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return nil }
            let existenceStartedAt = ProcessInfo.processInfo.systemUptime
            if let deadline, existenceStartedAt >= deadline { return nil }
            let exists = choice.exists
            let existenceCompletedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "Select All existence", startedAt: existenceStartedAt,
                                             completedAt: existenceCompletedAt, matched: exists))
            if let deadline, existenceCompletedAt > deadline { return nil }
            guard exists else { continue }
            if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { return nil }
            let hitStartedAt = ProcessInfo.processInfo.systemUptime
            if let deadline, hitStartedAt >= deadline { return nil }
            let hittable = choice.isHittable
            let hitCompletedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "Select All hittability", startedAt: hitStartedAt,
                                             completedAt: hitCompletedAt, matched: hittable))
            if let deadline, hitCompletedAt > deadline { return nil }
            if hittable { return choice }
        }
        return nil
    }
    @MainActor
    private func restoredSettingsPoseIsVisible(in app: XCUIApplication, deadline: TimeInterval,
                                               traces: inout [UIObservationTrace]) -> Bool {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
        let snapshotStartedAt = ProcessInfo.processInfo.systemUptime
        guard snapshotStartedAt < deadline else { return false }
        let currentSnapshot = try? app.snapshot()
        let snapshotCompletedAt = ProcessInfo.processInfo.systemUptime
        traces.append(UIObservationTrace(stage: "Settings app snapshot", startedAt: snapshotStartedAt,
                                         completedAt: snapshotCompletedAt, matched: currentSnapshot != nil))
        guard snapshotCompletedAt <= deadline, let snapshot = currentSnapshot else { return false }

        let viewportStartedAt = ProcessInfo.processInfo.systemUptime
        guard viewportStartedAt < deadline else { return false }
        let viewport = snapshot.frame
        let validViewport = viewport.origin.x.isFinite && viewport.origin.y.isFinite &&
            viewport.width.isFinite && viewport.height.isFinite &&
            viewport.width > 0 && viewport.height > 0
        let viewportCompletedAt = ProcessInfo.processInfo.systemUptime
        traces.append(UIObservationTrace(stage: "Settings viewport", startedAt: viewportStartedAt,
                                         completedAt: viewportCompletedAt, matched: validViewport))
        guard viewportCompletedAt <= deadline, validViewport else { return false }

        @MainActor
        func snapshotTree(_ root: any XCUIElementSnapshot) -> [any XCUIElementSnapshot]? {
            var elements = [root], index = 0
            while index < elements.count {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                elements.append(contentsOf: elements[index].children)
                index += 1
            }
            return elements
        }
        let identityStartedAt = ProcessInfo.processInfo.systemUptime
        guard identityStartedAt < deadline else { return false }
        let elements = snapshotTree(snapshot) ?? []
        let tabBars = elements.filter { $0.elementType == .tabBar }
        let darkChoices = elements.filter {
            $0.elementType == .button && $0.identifier == "settings.appearance.dark"
        }
        let expectedNames = ["Start", "Search", "Apply", "Saved", "Settings"]
        var currentTabs: [any XCUIElementSnapshot] = []
        if tabBars.count == 1, let descendants = snapshotTree(tabBars[0]) {
            currentTabs = descendants.filter { $0.elementType == .button }
        }
        let validIdentity = tabBars.count == 1 && darkChoices.count == 1 &&
            darkChoices[0].isSelected && currentTabs.count == expectedNames.count &&
            Set(currentTabs.map { $0.label }) == Set(expectedNames) &&
            currentTabs.first(where: { $0.label == "Settings" })?.isSelected == true
        let identityCompletedAt = ProcessInfo.processInfo.systemUptime
        traces.append(UIObservationTrace(stage: "Settings identity and selection", startedAt: identityStartedAt,
                                         completedAt: identityCompletedAt, matched: validIdentity))
        guard identityCompletedAt <= deadline, validIdentity else { return false }

        let geometryStartedAt = ProcessInfo.processInfo.systemUptime
        guard geometryStartedAt < deadline else { return false }
        let validGeometry = currentTabs.allSatisfy { tab in
            let frame = tab.frame
            return frame.origin.x.isFinite && frame.origin.y.isFinite &&
                frame.width.isFinite && frame.height.isFinite &&
                frame.width > 0 && frame.height > 0 && viewport.contains(frame)
        }
        let geometryCompletedAt = ProcessInfo.processInfo.systemUptime
        traces.append(UIObservationTrace(stage: "Settings tab geometry", startedAt: geometryStartedAt,
                                         completedAt: geometryCompletedAt, matched: validGeometry))
        guard geometryCompletedAt <= deadline, validGeometry else { return false }

        for name in expectedNames {
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  let tab = currentTabs.first(where: { $0.label == name }) else { return false }
            let bindingStartedAt = ProcessInfo.processInfo.systemUptime
            guard bindingStartedAt < deadline else { return false }
            // element requires exactly one match when the live query resolves.
            // Avoid a separate enumeration followed by an index-bound requery.
            let liveTab = app.tabBars.buttons.matching(NSPredicate(
                format: "label == %@ AND identifier == %@", name, tab.identifier
            )).element
            let bindingCompletedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "Settings \(name) live binding", startedAt: bindingStartedAt,
                                             completedAt: bindingCompletedAt, matched: nil))
            guard bindingCompletedAt <= deadline, ProcessInfo.processInfo.systemUptime < deadline else { return false }
            let hitStartedAt = ProcessInfo.processInfo.systemUptime
            guard hitStartedAt < deadline else { return false }
            let hittable = liveTab.isHittable
            let hitCompletedAt = ProcessInfo.processInfo.systemUptime
            traces.append(UIObservationTrace(stage: "Settings \(name) hittability", startedAt: hitStartedAt,
                                             completedAt: hitCompletedAt, matched: hittable))
            guard hitCompletedAt <= deadline, hittable else { return false }
        }
        return true
    }
    @MainActor
    private func waitForTypingKey(in app: XCUIApplication,
                                  observationName: String = "keyboard readiness") -> XCTWaiter.Result {
        // XCUI reads wait for their own accessibility replies. An outer XCTest
        // waiter can time out inside isHittable and interrupt those nested reads.
        // Allow slow hosted accessibility replies without cancelling a read.
        // The keyboard and its unique, hittable key still have to be observed.
        let timeout: TimeInterval = 15
        let keyboardDeadline = ProcessInfo.processInfo.systemUptime + timeout
        var readiness = XCTWaiter.Result.timedOut
        var keyboardTraces: [UIObservationTrace] = []
        while ProcessInfo.processInfo.systemUptime < keyboardDeadline {
            let observationStartedAt = ProcessInfo.processInfo.systemUptime
            let keyIsReady = self.typingKeyIsVisible(in: app, deadline: keyboardDeadline) { keyboardTraces.append($0) }
            let observedAt = ProcessInfo.processInfo.systemUptime
            keyboardTraces.append(UIObservationTrace(stage: "keyboard condition", startedAt: observationStartedAt,
                                                      completedAt: observedAt, matched: keyIsReady))
            if keyIsReady && observedAt <= keyboardDeadline {
                readiness = .completed
                break
            }
            let remaining = keyboardDeadline - observedAt
            guard remaining > 0 else { break }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: min(0.05, remaining)))
        }
        reportObservationTrace(observationName, deadline: keyboardDeadline, timeout: timeout, traces: keyboardTraces)
        return readiness
    }
    @MainActor
    private func replace(_ field: XCUIElement, with text: String, in app: XCUIApplication, clearWith clearButton: XCUIElement? = nil) {
        guard revealForTyping(field, in: app) else { return }
        field.tap()
        // A cold system keyboard can still be opening after the field is focused.
        // Wait for that presentation before starting the unchanged real-key gate.
        let presentationStarted = ProcessInfo.processInfo.systemUptime
        let keyboardPresented = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        let presentationEnded = ProcessInfo.processInfo.systemUptime
        if !keyboardPresented {
            // Capture the screen before querying accessibility again.
            let screenSampleStarted = ProcessInfo.processInfo.systemUptime
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            let screenSampleEnded = ProcessInfo.processInfo.systemUptime
            screenshot.name = "keyboard-presentation-timeout-screen"
            screenshot.lifetime = .keepAlways
            add(screenshot)

            let fieldSampleStarted = ProcessInfo.processInfo.systemUptime
            let fieldSnapshot = try? field.snapshot()
            let fieldSampleEnded = ProcessInfo.processInfo.systemUptime
            let fieldDetails = fieldSnapshot.map {
                "Identifier: \($0.identifier). UI focus: \($0.hasFocus). Enabled: \($0.isEnabled). Frame: \($0.frame)."
            } ?? "The field snapshot could not be read."
            let hierarchySampleStarted = ProcessInfo.processInfo.systemUptime
            let hierarchy = app.debugDescription
            let hierarchySampleEnded = ProcessInfo.processInfo.systemUptime
            let evidence = XCTAttachment(string: """
                Keyboard wait returned false after \(presentationEnded - presentationStarted) seconds.
                Screen capture requested \(screenSampleStarted - presentationEnded) seconds after the wait.
                Screen capture completed \(screenSampleEnded - presentationEnded) seconds after the wait.
                Field snapshot requested \(fieldSampleStarted - presentationEnded) seconds after the wait.
                Field snapshot completed \(fieldSampleEnded - presentationEnded) seconds after the wait.
                \(fieldDetails)
                Accessibility hierarchy requested \(hierarchySampleStarted - presentationEnded) seconds after the wait.
                Accessibility hierarchy completed \(hierarchySampleEnded - presentationEnded) seconds after the wait.

                \(hierarchy)
                """)
            evidence.name = "keyboard-presentation-timeout-focus-and-AX"
            evidence.lifetime = .keepAlways
            add(evidence)
        }
        XCTAssertTrue(keyboardPresented, "The native keyboard must appear before checking its typing key")
        guard keyboardPresented else { return }
        let readiness = waitForTypingKey(in: app)
        if readiness != .completed { print(app.debugDescription) }
        XCTAssertEqual(readiness, .completed, "A real keyboard key must be visible before typing")
        guard readiness == .completed else { return }
        let placeholder = field.placeholderValue
        let isSecure = field.elementType == .secureTextField
        guard let value = field.value as? String else {
            capture("replacement-value-unavailable", app: app)
            print(app.debugDescription)
            XCTFail("The actual field value must be readable before editing"); return
        }
        let previous = value == placeholder ? "" : value
        if isSecure {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + text)
        } else {
            if !previous.isEmpty {
                if let clearButton {
                    // The service-address row offers a real user-facing Clear action.
                    // Dismiss the floating keyboard toolbar before revealing its full target.
                    finishTyping(in: app)
                    XCTAssertTrue(clearButton.waitForExistence(timeout: 5), "The field's Clear action must exist")
                    reveal(clearButton, in: app)
                    XCTAssertTrue(clearButton.isEnabled && clearButton.isHittable, "The visible Clear action must be enabled")
                    clearButton.tap()
                } else {
                    // A tap can place the caret inside existing text. Use the real
                    // Select All action rather than assuming backward-delete starts at the end.
                    field.press(forDuration: 1.1)
                    let selectionReady = waitForObservation(timeout: 5, name: "Select All readiness") { deadline, traces in
                        self.selectAllChoice(in: app, deadline: deadline, traces: &traces) != nil
                    }
                    if selectionReady != .completed {
                        capture("replacement-select-all-unavailable", app: app)
                        print(app.debugDescription)
                    }
                    XCTAssertEqual(selectionReady, .completed, "Existing text must expose a reachable Select All edit action")
                    var selectionTraces: [UIObservationTrace] = []
                    guard let selectAll = selectAllChoice(in: app, traces: &selectionTraces) else {
                        XCTFail("Missing reachable Select All edit action"); return
                    }
                    selectAll.tap()
                    field.typeText(XCUIKeyboardKey.delete.rawValue)
                }
                var lastClearValue = "No value observation completed"
                let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    let observed = field.value
                    lastClearValue = String(reflecting: observed)
                    guard let value = observed as? String else { return false }
                    // A multiline TextField can expose its placeholder only after Clear.
                    return value.isEmpty || value == placeholder || value == field.placeholderValue
                }, object: nil)
                let clearResult = XCTWaiter.wait(for: [cleared], timeout: 5)
                if clearResult != .completed {
                    capture("replacement-did-not-clear-whole-field", app: app)
                    print("Last actual field value after clearing: \(lastClearValue)")
                    print(app.debugDescription)
                }
                XCTAssertEqual(clearResult, .completed,
                               "The native editing action must clear the whole field before replacement")
                if clearButton != nil {
                    field.tap()
                    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5),
                                  "The native keyboard must reappear after clearing before checking its typing key")
                    let reopenedDeadline = ProcessInfo.processInfo.systemUptime + 5
                    let keyboardAfterClear = waitForObservation(timeout: 5) {
                        self.typingKeyIsVisible(in: app, deadline: reopenedDeadline)
                    }
                    XCTAssertEqual(keyboardAfterClear, .completed,
                                   "A real keyboard key must be visible after clearing before replacement")
                }
            }
            if !text.isEmpty { field.typeText(text) }
        }
        if !isSecure {
            var lastEditedValue = "No value observation completed"
            let editResult = waitForObservation(timeout: 5) {
                // Each evaluation reads the real AX value once. Placeholder/type
                // queries can consume this bounded wait after a keyboard change.
                let observed = field.value
                lastEditedValue = String(reflecting: observed)
                guard let value = observed as? String else { return false }
                // Entered text may legitimately equal the placeholder itself.
                return text.isEmpty ? (value.isEmpty || value == placeholder) : value == text
            }
            if editResult != .completed {
                capture("replacement-did-not-match-exact-value", app: app)
                print("Expected exact field value: \(String(reflecting: text)); last observed: \(lastEditedValue)")
                print(app.debugDescription)
            }
            XCTAssertEqual(editResult, .completed,
                           "Typing must update this field to the exact requested value")
        }
    }
    @MainActor
    private func finishTyping(in app: XCUIApplication, layoutSnapshot: String? = nil) {
        let englishDone = app.buttons["Done typing"]
        let done = englishDone.exists ? englishDone : app.buttons["انتهيت من الكتابة"]
        guard done.exists else {
            if let layoutSnapshot {
                capture(layoutSnapshot + "-missing", app: app)
                XCTFail("The message editor must expose Done typing")
            } else {
                XCTAssertFalse(app.keyboards.keys.allElementsBoundByIndex.contains { self.hasVisibleHittableFrame($0, in: app) },
                               "An open editor keyboard must expose its Done action")
            }
            return
        }
        XCTAssertTrue(hasVisibleHittableFrame(done, in: app), "Done typing must be reachable")
        if let layoutSnapshot {
            let keyboard = app.keyboards.firstMatch
            let firstKey = keyboard.keys.allElementsBoundByIndex.map(\.frame)
                .filter { !$0.isEmpty && $0.intersects(app.frame) }.map(\.minY).min()
            let frame = done.frame
            print("\(layoutSnapshot): Done typing \(frame), first key y=\(String(describing: firstKey))")
            capture(layoutSnapshot, app: app)
            XCTAssertNotNil(firstKey, "The system typing keys must be visible")
            XCTAssertTrue(app.frame.contains(frame), "Done typing must fit within the screen")
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44, "Done typing needs a 44-point target")
            XCTAssertLessThanOrEqual(frame.maxY, (firstKey ?? keyboard.frame.minY) + 1,
                                     "Done typing must sit above the keyboard keys")
        }
        done.tap()
        let keyboards = app.keyboards
        let keys = app.keyboards.keys
        let actions = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Done typing", "انتهيت من الكتابة"))
        // Resolve current collections inside each bounded observation: an absent
        // retained firstMatch can retry while the keyboard is already gone.
        // Keep all three dismissal requirements as separate five-second gates.
        let observations: [(String, () -> Bool)] = [
            ("keyboard container", { !keyboards.allElementsBoundByIndex.contains { self.hasVisibleHittableFrame($0, in: app) } }),
            ("typing keys", { !keys.allElementsBoundByIndex.contains { self.hasVisibleHittableFrame($0, in: app) } }),
            ("Done actions", { actions.count == 0 || !actions.allElementsBoundByIndex.contains { self.hasVisibleHittableFrame($0, in: app) } })
        ]
        for (stage, isDismissed) in observations {
            var lastObserved = false
            let result = waitForObservation(timeout: 5) {
                lastObserved = isDismissed()
                return lastObserved
            }
            if result != .completed {
                captureObservation("keyboard-dismissal-incomplete", app: app,
                                   details: "Dismissal stage: \(stage); last observed dismissed: \(lastObserved)")
            }
            XCTAssertEqual(result, .completed,
                           "Finish dismissing \(stage) before moving to the next field")
            guard result == .completed else { return }
        }
    }
    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor
    private func captureObservation(_ name: String, app: XCUIApplication, details: String) {
        capture(name, app: app)
        let evidence = XCTAttachment(string: details + "\n\n" + app.debugDescription)
        evidence.name = "\(name)-geometry-and-original-AX"; evidence.lifetime = .keepAlways; add(evidence)
    }
    @MainActor
    private func profileViewport(in app: XCUIApplication, includingNavigation: Bool = false) -> CGRect {
        var viewport = contentViewport(in: app, includingNavigation: includingNavigation)
        let keyboard = app.keyboards.firstMatch
        var bottom = viewport.maxY
        if keyboard.exists && keyboard.isHittable { bottom = min(bottom, keyboard.frame.minY - 8) }
        for title in ["Done typing", "انتهيت من الكتابة"] {
            let accessory = app.toolbars.containing(.button, identifier: title).firstMatch
            if hasVisibleHittableFrame(accessory, in: app) {
                bottom = min(bottom, accessory.frame.minY - 8)
            }
            let done = app.buttons[title]
            if hasVisibleHittableFrame(done, in: app) { bottom = min(bottom, done.frame.minY - 8) }
        }
        viewport.size.height = max(0, bottom - viewport.minY)
        return viewport
    }
    @MainActor
    private func assertProfileLabel(_ app: XCUIApplication, fieldID: String, title: String,
                                    value: String, screenshot: String, keyboardExpected: Bool = false,
                                    fieldOverride: XCUIElement? = nil) {
        let field = fieldOverride ?? app.textFields[fieldID], label = app.staticTexts[fieldID + ".label"]
        // Scroll the actual label/field pair together, including the real keyboard
        // boundary. Retain the original pose/AX before any final failure.
        for _ in 0..<20 {
            let viewport = profileViewport(in: app)
            let pair = label.exists && field.exists ? label.frame.union(field.frame) : CGRect.null
            if !pair.isNull && pair.width > 0 && pair.height > 0 && viewport.contains(pair) && field.isHittable { break }
            if viewport.height <= 120 { break }
            guard !pair.isNull, pair.width > 0, pair.height > 0 else { break }
            // Correct only the observed overflow. A fixed large swipe can fling
            // this already-small pair past the opposite boundary on every attempt.
            let correction: CGFloat
            if pair.minY < viewport.minY { correction = viewport.minY - pair.minY + 8 }
            else if pair.maxY > viewport.maxY { correction = viewport.maxY - pair.maxY - 8 }
            else { break }
            let scroll = fieldOverride == nil
                ? app.collectionViews.containing(.textField, identifier: fieldID).firstMatch
                : app.collectionViews.containing(field.elementType, identifier: fieldID).firstMatch
            guard scroll.exists else { break }
            let surface = scroll.frame.intersection(viewport).insetBy(dx: 4, dy: 4)
            guard !surface.isNull, surface.width > 16, surface.height > 40 else { break }
            // The recorded 10-point drag did not pan; keep near-edge corrections
            // above that observed dead zone while retaining the surface-based cap.
            let distance = min(max(32, abs(correction)), min(80, surface.height * 0.25))
            // Stay on this Form's visible padding, outside the editable value,
            // and hold the end of the real drag so it does not become a fling.
            let x = max(surface.minX + 8, min(pair.minX - 8, surface.maxX - 8))
            let downward = correction > 0
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: x, dy: surface.midY + (downward ? -distance / 2 : distance / 2)))
            let to = origin.withOffset(CGVector(dx: x, dy: surface.midY + (downward ? distance / 2 : -distance / 2)))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let viewport = profileViewport(in: app)
        captureObservation(screenshot, app: app,
                           details: "field=\(fieldID)\nlabel=\(label.frame)\nfieldFrame=\(field.frame)\nviewport=\(viewport)\nkeyboardExpected=\(keyboardExpected)")
        XCTAssertTrue(label.exists && field.exists && field.isHittable, "Both visible field name and editable value must be reachable")
        XCTAssertEqual(label.label, title, "The persistent field label must use the selected language")
        XCTAssertEqual(field.label, title, "The native field keeps its original accessible name")
        XCTAssertEqual(field.value as? String, value, "Adding a visible label must not alter the user's exact value")
        XCTAssertGreaterThan(label.frame.height, 0)
        XCTAssertTrue(viewport.contains(label.frame) && viewport.contains(field.frame), "The full label and value must fit above navigation/keyboard boundaries")
        XCTAssertLessThanOrEqual(label.frame.maxY, field.frame.minY + 1, "The separate label must not overlap the editable value")
        if keyboardExpected {
            XCTAssertTrue(app.keyboards.firstMatch.exists && app.keyboards.firstMatch.isHittable, "The retained pose must include the actual editing keyboard")
        }
    }
    @MainActor
    private func assertProfileReadingDirection(_ app: XCUIApplication, fieldID: String, rightToLeft: Bool,
                                               fieldOverride: XCUIElement? = nil) {
        // Observe the already-captured label pose without moving focus or scrolling.
        // The caller supplies the expected language direction independently of the app.
        let labelFrame = app.staticTexts[fieldID + ".label"].frame
        let fieldFrame = (fieldOverride ?? app.textFields[fieldID]).frame
        let navigation = app.navigationBars[rightToLeft ? "ملف التقديم" : "Application profile"]
        let cancelFrame = navigation.buttons[rightToLeft ? "إلغاء" : "Cancel"].frame
        let saveFrame = navigation.buttons[rightToLeft ? "حفظ" : "Save"].frame
        let frames = [labelFrame, fieldFrame, cancelFrame, saveFrame]
        XCTAssertTrue(frames.allSatisfy { frame in
            !frame.isNull && !frame.isEmpty && frame.minX.isFinite && frame.minY.isFinite
                && frame.width.isFinite && frame.height.isFinite
        }, "Profile direction must be checked against real, finite label, field and navigation frames")
        if rightToLeft {
            XCTAssertEqual(labelFrame.maxX, fieldFrame.maxX, accuracy: 2,
                           "The Arabic persistent label must align with the field's right edge")
            XCTAssertGreaterThan(cancelFrame.midX, saveFrame.midX,
                                 "Arabic profile cancellation must appear to the right of Save")
        } else {
            XCTAssertEqual(labelFrame.minX, fieldFrame.minX, accuracy: 2,
                           "The English persistent label must align with the field's left edge")
            XCTAssertLessThan(cancelFrame.midX, saveFrame.midX,
                              "English profile cancellation must appear to the left of Save")
        }
    }
    @MainActor
    private func assertHostedBrowserReturn(_ app: XCUIApplication, code: XCUIElement,
                                           connectionTitle: String, doneTitle: String,
                                           screenshot: String) {
        let enteredCode = code.value as? String ?? ""
        captureObservation(screenshot + "-before-browser", app: app,
                           details: "Unsent code AX value: \(String(reflecting: enteredCode)); placeholder: \(String(reflecting: code.placeholderValue)); connect enabled: \(app.buttons["connection.connect"].isEnabled)")
        XCTAssertFalse(enteredCode.isEmpty || enteredCode == code.placeholderValue,
                       "The return check requires an existing unsent synthetic code")
        let signIn = app.buttons["connection.signIn"]; top(app); reveal(signIn, in: app)
        XCTAssertTrue(signIn.isEnabled && signIn.isHittable)
        signIn.tap()
        let browser = app.otherElements["hostedService.browser"]
        let appeared = browser.waitForExistence(timeout: 10)
        // App launch-language overrides do not change Safari's system language.
        // Find its own standard Done control in either supported device language,
        // without confusing it with the Arabic connection form's Done button.
        let doneQuery = browser.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "تم"]))
        // A cold Safari remote service took over 14 seconds to expose controls
        // in the retained runner recording. Keep checking the real unique,
        // localized Done action through service startup.
        let toolbarReady = waitForObservation(timeout: 20) {
            doneQuery.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.count == 1
        }
        // Keep original screen and AX evidence even when a remote Safari
        // accessibility hierarchy differs from this expected lookup.
        capture(screenshot, app: app)
        let observed = XCTAttachment(string: app.debugDescription)
        observed.name = "\(screenshot)-original-AX"; observed.lifetime = .keepAlways; add(observed)
        XCTAssertTrue(appeared, "Observe the actual visible Safari controller, not its empty presentation anchor")
        XCTAssertEqual(app.state, .runningForeground, "Hosted setup must keep this app in the foreground")
        XCTAssertEqual(toolbarReady, .completed, "Safari needs one reachable standard localized Done action")
        let choices = doneQuery.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        XCTAssertEqual(choices.count, 1)
        guard let browserDone = choices.first, choices.count == 1 else { return }
        XCTAssertTrue(app.frame.contains(browserDone.frame), "Safari's complete Done control must fit in the app window")
        let connection = app.navigationBars[connectionTitle]
        XCTAssertFalse(connection.buttons[doneTitle].isHittable,
                       "The underlying connection Done must not be the browser's visible action")
        // Presentation and return only: never sign in, create a code, pair the
        // phone, mutate an account, or submit an employer application here.
        // Safari's circular Done control overlaps the address AX frame.
        // XCTest chose an outside corner in the retained event; touch the
        // verified control's center while preserving the actual Done action.
        browserDone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !browser.exists && connection.exists && connection.buttons[doneTitle].isHittable
        }, object: nil)
        let returnedState = XCTWaiter.wait(for: [returned], timeout: 5)
        if returnedState != .completed {
            capture("\(screenshot)-return-failed", app: app)
            let failure = XCTAttachment(string: app.debugDescription)
            failure.name = "\(screenshot)-return-original-AX"; failure.lifetime = .keepAlways; add(failure)
        }
        XCTAssertEqual(returnedState, .completed, "Safari must disappear before the connection form is considered restored")
        XCTAssertEqual(app.state, .runningForeground)
        reveal(code, in: app)
        XCTAssertTrue(code.exists && code.isHittable)
        // SecureField may expose a mask. This proves visible pending-code
        // retention; it does not expose or claim to compare plaintext secrets.
        XCTAssertEqual(code.value as? String, enteredCode, "The visible pending-code representation must remain unchanged")
        XCTAssertFalse(app.textFields["connection.address"].exists, "Returning must preserve the default hosted destination")
        let connect = app.buttons["connection.connect"]; reveal(connect, in: app)
        XCTAssertTrue(connect.isEnabled && connect.isHittable, "The retained code must keep the connection action available")
        capture("\(screenshot)-returned", app: app)
    }

    @MainActor
    private func element(_ id: String, app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    @MainActor
    private func top(_ app: XCUIApplication) { for _ in 0..<4 { app.swipeDown() } }
    @MainActor
    private func addLocalOpportunity(in app: XCUIApplication, title: String, company: String = "Example employer") {
        let add = app.buttons["home.addOpportunity"]; reveal(add, in: app); add.tap()
        for (id, value) in [("opportunity.url", "https://careers.example.com/jobs/private-record"), ("opportunity.title", title), ("opportunity.company", company)] {
            let field = app.textFields[id]; reveal(field, in: app); replace(field, with: value, in: app)
            // One native typing event can still be delivering characters when
            // typeText returns. Observe its exact result without typing again.
            let entered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                field.exists && (field.value as? String) == value
            }, object: nil)
            let entry = XCTWaiter.wait(for: [entered], timeout: 5)
            if entry != .completed {
                capture("opportunity-input-incomplete-\(id)", app: app)
                print(app.debugDescription)
            }
            XCTAssertEqual(entry, .completed, "The single typing event must deliver the exact fixture text within the readiness window")
            XCTAssertEqual(field.value as? String, value, "The intended field must receive the exact fixture text")
            finishTyping(in: app)
        }
        app.buttons["opportunity.save"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }
    @MainActor
    private func submitKey(named name: String, in app: XCUIApplication) -> XCUIElement? {
        let wanted = name.lowercased()
        let keys = app.keyboards.keys.allElementsBoundByIndex + app.keyboards.buttons.allElementsBoundByIndex
        // UIKit exposes “Next:” as the identifier and “التالي” as the label on an Arabic keyboard.
        let names = [wanted, wanted + ":", wanted == "next" ? "التالي" : "تم"]
        return keys.first { names.contains($0.identifier.lowercased()) || names.contains($0.label.lowercased()) }
    }

    /// Type through the active keyboard so the next field receives text only if
    /// the preceding Return actually moved focus. iOS 27 does not report
    /// `hasFocus` for this text field even while its caret is visible.
    @MainActor
    private func typeReturn(on field: XCUIElement, text: String, begin: Bool = false, in app: XCUIApplication) {
        if begin { reveal(field, in: app); field.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "\(field.identifier) needs a keyboard before Return")
        app.typeText(text)
        XCTAssertEqual(field.value as? String, text, "Return must target \(field.identifier)")
        let action = field.identifier == "opportunity.location" ? "done" : "next"
        guard let returnKey = submitKey(named: action, in: app) else {
            print(app.keyboards.debugDescription)
            XCTFail("\(field.identifier) needs its keyboard \(action) action")
            return
        }
        XCTAssertTrue(app.frame.contains(returnKey.frame), "The keyboard Return must be onscreen")
        // XCTest can translate a visible RTL keyboard key to the wrong point.
        // Send Return to the active native keyboard after observing its key.
        app.typeText("\n")
    }

    @MainActor
    private func chooseMenu(_ label: String, in app: XCUIApplication) {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
        var choice: XCUIElement?
        let ready = waitForObservation(timeout: 5) {
            choice = matches.allElementsBoundByIndex.first(where: \.isHittable)
            return choice != nil
        }
        guard ready == .completed, let choice else {
            captureObservation("menu-choice-unreachable", app: app, details: "Menu choice: \(label)")
            XCTFail("Missing reachable menu choice: \(label)")
            return
        }
        choice.tap()
    }
    @MainActor
    private func searchFromKeyboard(in app: XCUIApplication, usingReturnKey: Bool = false) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let keyReadiness = waitForTypingKey(in: app, observationName: "search submit keyboard readiness")
        if keyReadiness != .completed { print(app.debugDescription) }
        XCTAssertEqual(keyReadiness, .completed, "A real keyboard key must be visible before submitting")
        guard keyReadiness == .completed else { return }
        guard typingKeyIsVisible(in: app) else {
            print(app.debugDescription)
            XCTFail("No reachable keyboard key was presented"); return
        }
        let search = app.buttons["discovery.keyboardSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(hasVisibleHittableFrame(search, in: app), "Search must be reachable while the keyboard is open")
        if usingReturnKey {
            app.textFields["discovery.keywords"].typeText("\n")
        } else {
            search.tap()
        }
        // Query the current collections: resolving a retained, vanished element retries
        // internally and can consume the wait before the absence has been reported.
        var lastVisibleTypingKey: Bool?
        var lastVisibleSearchAction: Bool?
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let keys = app.keyboards.keys.allElementsBoundByIndex
            let toolbarActions = app.buttons.matching(identifier: "discovery.keyboardSearch").allElementsBoundByIndex
            lastVisibleTypingKey = keys.contains { self.hasVisibleHittableFrame($0, in: app) }
            lastVisibleSearchAction = toolbarActions.contains { self.hasVisibleHittableFrame($0, in: app) }
            return lastVisibleTypingKey == false && lastVisibleSearchAction == false
        }, object: nil)
        let dismissal = XCTWaiter.wait(for: [dismissed], timeout: 5)
        if dismissal != .completed {
            captureObservation("search-keyboard-dismissal-incomplete", app: app,
                               details: "Visible typing key: \(String(describing: lastVisibleTypingKey)); visible search action: \(String(describing: lastVisibleSearchAction))")
        }
        XCTAssertEqual(dismissal, .completed, "Submitting a search must dismiss the visible keyboard and its toolbar")
    }

    @MainActor
    func testFreshStartAndFiveTabs() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["Start"].isSelected)
        XCTAssertTrue(app.buttons["home.discover"].exists)
        XCTAssertFalse(app.staticTexts["Ahmad Career"].exists)
        capture("01-fresh-start", app: app)
        let language = app.descendants(matching: .any).matching(identifier: "home.language").firstMatch
        reveal(language, in: app)
        XCTAssertTrue(language.isHittable, "Language choice must be visible from Start")
        let firstBoards = app.buttons["home.chooseBoards"]; reveal(firstBoards, in: app); firstBoards.tap()
        let boardSheet = app.navigationBars["Employer boards"]
        XCTAssertTrue(boardSheet.waitForExistence(timeout: 5), "Start must open the board picker")
        XCTAssertTrue(app.buttons["Use suggested boards"].waitForExistence(timeout: 5))
        boardSheet.buttons["Done"].tap()
        XCTAssertEqual(waitForObservation(timeout: 5) { !boardSheet.exists }, .completed,
                       "Closing board setup must return to Start")
        tab("Search", in: app)
        XCTAssertTrue(app.textFields["discovery.keywords"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discovery.search"].exists)
        capture("02-discovery-empty", app: app)
        tab("Saved", in: app)
        XCTAssertTrue(app.staticTexts["No saved jobs yet"].waitForExistence(timeout: 5))
        tab("Settings", in: app)
        XCTAssertTrue(app.buttons["settings.profile"].waitForExistence(timeout: 5))
        app.buttons["settings.profile"].tap()
        XCTAssertTrue(app.buttons["profile.applicationProfile"].waitForExistence(timeout: 5))
        tab("Apply", in: app)
        XCTAssertTrue(app.buttons["applications.profile"].waitForExistence(timeout: 5))
        let manual = app.buttons["applications.manual"]
        XCTAssertTrue(manual.exists && manual.isEnabled && manual.isHittable)
        XCTAssertEqual(manual.label, "Search jobs")
        XCTAssertFalse(app.staticTexts["Confirmed submissions include a provider receipt."].exists,
                       "The search action must not repeat the manual guide’s receipt explanation")
        XCTAssertTrue(app.staticTexts["A confirmed application includes a provider receipt. Opening a job link or preparing a draft never counts as a submission."].exists)
        manual.tap()
        XCTAssertTrue(app.textFields["discovery.keywords"].waitForExistence(timeout: 5),
                      "A guest can search for a job without connecting an application service")
        tab("Apply", in: app)
        capture("03-application-workspace-empty", app: app)
    }

    @MainActor
    func testFirstRunHomeDarkEnglishArabicSearchAndCVPaths() {
        for (language, searchTab, profileTitle, profileSection, setupTitle) in [
            ("(en)", "Search", "Application profile", "Profile and résumé", "Set up my profile"),
            ("(ar)", "البحث", "ملف التقديم", "الملف الشخصي والسيرة الذاتية", "إعداد ملفي الشخصي")
        ] {
            let id = UUID().uuidString
            var app = launch(id: id, languages: language)
            let suffix = language == "(ar)" ? "ar" : "en"
            capture("home-dark-before-" + suffix, app: app)
            XCTAssertTrue(app.staticTexts[profileSection].exists, "The first-run section names both the profile and CV")
            let missingCV = app.buttons["home.addCV"]
            XCTAssertEqual(missingCV.label, language == "(ar)" ? "اختيار سيرتك الذاتية بصيغة PDF" : "Choose your PDF CV")
            XCTAssertTrue(missingCV.isHittable && contentViewport(in: app, navigationPadding: 0).contains(missingCV.frame),
                          "The full CV action must be visible on Start without scrolling")
            missingCV.tap()
            let files = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(files.waitForExistence(timeout: 20), "One Home tap opens the existing system PDF picker")
            let recents = app.tabBars["DOC.browsingModeTabBar"].buttons.matching(
                NSPredicate(format: "label IN %@", ["Recents", "الحديثة"])).element
            XCTAssertTrue(recents.waitForExistence(timeout: 10))
            recents.tap()
            let cancel = files.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "إلغاء"]))
            XCTAssertTrue(cancel.element.waitForExistence(timeout: 10))
            XCTAssertEqual(cancel.count, 1)
            XCTAssertTrue(cancel.element.isHittable)
            capture("home-dark-cv-files-" + suffix, app: app)
            cancel.element.tap()
            XCTAssertTrue(app.navigationBars[profileTitle].waitForExistence(timeout: 5),
                          "Cancelling Files returns to the same profile editor")
            app.navigationBars[profileTitle].buttons[language == "(ar)" ? "إلغاء" : "Cancel"].tap()
            XCTAssertTrue(app.buttons["home.addCV"].isHittable,
                          "Cancelling selection leaves the Home CV need unchanged")
            app.terminate()
            app = launch(id: id, languages: language)
            XCTAssertTrue(app.buttons["home.addCV"].isHittable,
                          "The unsatisfied CV row remains actionable after relaunch")
            let profile = app.buttons["home.applicationProfile"]
            XCTAssertEqual(profile.label, setupTitle, "The first-run action describes the full editor rather than only one field")
            reveal(profile, in: app); profile.tap()
            XCTAssertTrue(app.navigationBars[profileTitle].waitForExistence(timeout: 5))
            let picker = app.buttons["application.resume.picker"]
            reveal(picker, in: app)
            XCTAssertTrue(picker.isHittable, "The first-run profile must lead to a reachable PDF CV action")
            capture("home-dark-cv-action-" + suffix, app: app)
            app.navigationBars[profileTitle].buttons[language == "(ar)" ? "إلغاء" : "Cancel"].tap()
            let discover = app.buttons["home.discover"]
            reveal(discover, in: app); discover.tap()
            XCTAssertTrue(app.tabBars.buttons[searchTab].isSelected, "The first-run search action opens the native Search tab")
            XCTAssertTrue(app.textFields["discovery.keywords"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testLinkedInSuggestionFillsOnlySelectedDraftFieldsOffline() {
        let id = UUID().uuidString
        var app = launch(id: id, availability: "disabled", linkedInSuggestion: true)
        let profile = app.buttons["home.applicationProfile"]
        reveal(profile, in: app); profile.tap()
        let name = app.textFields["application.firstName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        guard revealForTyping(name, in: app) else { return }
        name.tap()
        let keyboardReady = waitForTypingKey(in: app)
        XCTAssertEqual(keyboardReady, .completed, "The keyboard must be visible before entering the name")
        guard keyboardReady == .completed else { return }
        name.typeText("My name")
        XCTAssertEqual(waitForObservation(timeout: 5) { name.value as? String == "My name" }, .completed)
        finishTyping(in: app)
        let review = app.buttons["profile.linkedinSuggestion.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        reveal(review, in: app); review.tap()
        let offeredName = app.switches["profile.linkedinSuggestion.givenName"]
        let offeredFamily = app.switches["profile.linkedinSuggestion.familyName"]
        XCTAssertTrue(offeredName.waitForExistence(timeout: 5))
        XCTAssertTrue(offeredFamily.exists)
        XCTAssertEqual(offeredName.value as? String, "0", "An existing name is not selected for replacement")
        XCTAssertEqual(offeredFamily.value as? String, "1", "A blank family name is selected by default")
        XCTAssertFalse(app.switches["profile.linkedinSuggestion.verifiedEmail"].exists,
                       "A LinkedIn member without verified email can still review name suggestions")
        let apply = app.buttons["profile.linkedinSuggestion.apply"]
        reveal(apply, in: app); apply.tap()
        XCTAssertEqual(app.textFields["application.firstName"].value as? String, "My name")
        XCTAssertEqual(app.textFields["application.lastName"].value as? String, "Example")
        XCTAssertTrue(["", "Email"].contains(app.textFields["application.email"].value as? String ?? ""))
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save draft on this phone"].waitForExistence(timeout: 5))
        app.buttons["Save draft on this phone"].tap()
        app.terminate()
        app = launch(id: id, availability: "disabled", linkedInSuggestion: true)
        let reopened = app.buttons["home.applicationProfile"]
        reveal(reopened, in: app); reopened.tap()
        XCTAssertEqual(app.textFields["application.firstName"].value as? String, "My name")
        XCTAssertEqual(app.textFields["application.lastName"].value as? String, "Example")
    }

    @MainActor
    func testLinkedInNameOnlySuggestionArabicOffline() {
        let app = launch(availability: "disabled", languages: "(ar)", linkedInSuggestion: true)
        let profile = app.buttons["home.applicationProfile"]
        reveal(profile, in: app); profile.tap()
        let review = app.buttons["profile.linkedinSuggestion.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertEqual(review.label, "مراجعة اقتراحات LinkedIn")
        reveal(review, in: app); review.tap()
        XCTAssertEqual(app.switches["profile.linkedinSuggestion.givenName"].value as? String, "1")
        XCTAssertEqual(app.switches["profile.linkedinSuggestion.familyName"].value as? String, "1")
        XCTAssertFalse(app.switches["profile.linkedinSuggestion.verifiedEmail"].exists)
        let apply = app.buttons["profile.linkedinSuggestion.apply"]
        XCTAssertEqual(apply.label, "إضافة التفاصيل المحددة إلى مسودتي")
        reveal(apply, in: app); apply.tap()
        XCTAssertEqual(app.textFields["application.firstName"].value as? String, "LinkedIn name")
        XCTAssertEqual(app.textFields["application.lastName"].value as? String, "Example")
    }

    @MainActor
    private func linkedInEditorForm(in app: XCUIApplication) -> XCUIElement {
        // The editor is the foreground Form; Home's list remains mounted behind
        // its sheet and must never receive the test's scroll gestures.
        let forms = app.collectionViews
        XCTAssertGreaterThanOrEqual(forms.count, 2)
        return forms.element(boundBy: forms.count - 1)
    }

    @MainActor
    private func linkedInVisibleSlice(_ element: XCUIElement, in app: XCUIApplication) -> CGRect {
        guard element.exists else { return .null }
        let frame = element.frame
        guard frame.origin.x.isFinite, frame.origin.y.isFinite, frame.width.isFinite,
              frame.height.isFinite, frame.width > 0, frame.height > 0 else { return .null }
        return frame.intersection(contentViewport(in: app))
    }

    @MainActor
    private func reachLinkedInEditorControl(_ element: XCUIElement, in app: XCUIApplication,
                                            scrollDown: Bool, limit: Int = 24) -> CGRect {
        let form = linkedInEditorForm(in: app)
        for attempt in 0...limit {
            let visible = linkedInVisibleSlice(element, in: app)
            if !visible.isNull && visible.width >= 44 && visible.height >= 44 && element.isHittable { return visible }
            if attempt < limit {
                if scrollDown { form.swipeDown() } else { form.swipeUp() }
            }
        }
        capture("linkedin-largest-control-unreachable", app: app)
        XCTFail("LinkedIn editor control is not reachable in its Form: \(element)")
        return .null
    }

    @MainActor
    private func tapLinkedInEditorControl(_ element: XCUIElement, in app: XCUIApplication) {
        let visible = reachLinkedInEditorControl(element, in: app, scrollDown: false)
        XCTAssertFalse(visible.isNull)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: visible.midX - app.frame.minX, dy: visible.midY - app.frame.minY)).tap()
    }

    @MainActor
    func testLinkedInNameOnlySuggestionLargestTextReachesEnglishAndArabicDraft() {
        for language in ["(en)", "(ar)"] {
            let app = launch(largeText: true, availability: "disabled", languages: language, linkedInSuggestion: true)
            let profile = app.buttons["home.applicationProfile"]
            reveal(profile, in: app); profile.tap()
            let review = app.buttons["profile.linkedinSuggestion.review"]
            tapLinkedInEditorControl(review, in: app)
            let given = app.switches["profile.linkedinSuggestion.givenName"]
            let family = app.switches["profile.linkedinSuggestion.familyName"]
            _ = reachLinkedInEditorControl(given, in: app, scrollDown: false)
            XCTAssertEqual(given.value as? String, "1")
            _ = reachLinkedInEditorControl(family, in: app, scrollDown: false)
            XCTAssertEqual(family.value as? String, "1")
            let apply = app.buttons["profile.linkedinSuggestion.apply"]
            tapLinkedInEditorControl(apply, in: app)
            XCTAssertTrue(app.navigationBars[language == "(ar)" ? "ملف التقديم" : "Application profile"].exists)
            // Removing the large suggestion rows can retain a lower scroll
            // anchor. Find the review row by scrolling this Form upward first.
            _ = reachLinkedInEditorControl(review, in: app, scrollDown: true)
            let first = app.textFields["application.firstName"]
            _ = reachLinkedInEditorControl(first, in: app, scrollDown: false)
            XCTAssertEqual(first.value as? String, "LinkedIn name")
            let last = app.textFields["application.lastName"]
            _ = reachLinkedInEditorControl(last, in: app, scrollDown: false)
            XCTAssertEqual(last.value as? String, "Example")
            capture(language == "(ar)" ? "linkedin-largest-arabic-draft" : "linkedin-largest-english-draft", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testSavedCVOpensEditableSearchAtLargestText() {
        for arabic in [false, true] {
            let cityName = arabic ? "الرياض" : "Riyadh"
            let expectedRole = arabic ? "مهندس برمجيات" : "Software Engineer"
            let app = launch(largeText: true, languages: arabic ? "(ar)" : "(en)",
                             savedSaudiCity: cityName, savedCVSearch: true)
            let action = app.buttons["home.discover"]
            XCTAssertEqual(action.label, arabic ? "ابحث عن وظائف بسيرتي الذاتية" : "Find jobs from my CV")
            XCTAssertTrue(action.isHittable)
            XCTAssertEqual(app.tabBars.buttons.count, 5)
            XCTAssertFalse(app.buttons["home.addCV"].exists)
            capture(arabic ? "simple-home-ar" : "simple-home-en", app: app)
            action.tap()
            let role = element("discovery.keywords", app: app), city = app.textFields["discovery.location"]
            XCTAssertTrue(role.waitForExistence(timeout: 10))
            XCTAssertEqual(role.value as? String, expectedRole)
            XCTAssertEqual(city.value as? String, cityName)
            XCTAssertFalse(app.buttons["discovery.searchOutcome"].exists)
            capture(arabic ? "simple-search-ar" : "simple-search-en", app: app)
            tab(arabic ? "البداية" : "Start", in: app)
            XCTAssertEqual(action.label, arabic ? "البحث عن وظائف" : "Search jobs")
            app.terminate()
        }
    }

    @MainActor
    func testLargestTextWrappedTitleSubmitsWithSearchKey() {
        for (language, tabTitle, title, searchLabel, doneLabel) in [
            ("en", "Search", "Senior Software Quality Engineering Lead", "Search jobs", "Done typing"),
            ("ar", "البحث", "مهندس أول لضمان جودة البرمجيات", "البحث عن وظائف", "انتهيت من الكتابة")
        ] {
            let app = launch(largeText: true, languages: "(\(language))")
            tab(tabTitle, in: app)
            let role = element("discovery.keywords", app: app)
            reveal(role, in: app)
            role.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed)
            role.typeText(title)
            XCTAssertEqual(role.value as? String, title)
            let city = app.textFields["discovery.location"]
            XCTAssertGreaterThan(role.frame.height, city.frame.height * 1.4, "Long input should wrap at the largest text size")

            let search = app.buttons["discovery.keyboardSearch"], done = app.buttons[doneLabel]
            let keyboard = app.keyboards.firstMatch
            let typingTop = keyboard.keys.allElementsBoundByIndex.map(\.frame)
                .filter { !$0.isEmpty && $0.intersects(app.frame) }.map(\.minY).min() ?? keyboard.frame.minY
            capture("search-keyboard-largest-\(language)", app: app)
            for (action, label) in [(search, searchLabel), (done, doneLabel)] {
                XCTAssertTrue(action.exists, "Expect \(label) while editing Search")
                guard action.exists else { continue }
                let frame = action.frame
                print("Search typing layout \(language): \(label) \(frame), first typing row \(typingTop)")
                XCTAssertEqual(action.label, label)
                XCTAssertTrue(hasVisibleHittableFrame(action, in: app) && app.frame.contains(frame))
                XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44, "\(label) needs a 44-point target")
                XCTAssertLessThanOrEqual(frame.maxY, typingTop + 1, "\(label) must stay above the keys")
            }
            finishTyping(in: app)
            XCTAssertEqual(role.value as? String, title, "Done must preserve typed criteria")
            revealTowardTop(role, in: app)
            role.tap()
            role.typeText("\n")
            let outcome = app.buttons["discovery.searchOutcome"]
            reveal(outcome, in: app)
            XCTAssertTrue(outcome.exists, "Return must run the search")
            revealTowardTop(role, in: app)
            XCTAssertEqual(role.value as? String, title)
            app.terminate()
        }
    }

    @MainActor
    private func openOptionalTools(_ app: XCUIApplication) {
        let settings = app.buttons["settings.tools"]
        revealTowardTop(settings, in: app)
        settings.tap()
        XCTAssertTrue(app.navigationBars["Optional tools"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func assertEmployerTools(labels: Bool, analysis: Bool, app: XCUIApplication) {
        let labelsSwitch = app.switches["tools.employerLabels"]
        let analysisSwitch = app.switches["tools.postingAnalysis"]
        XCTAssertTrue(labelsSwitch.waitForExistence(timeout: 5))
        XCTAssertEqual(labelsSwitch.value as? String, labels ? "1" : "0")
        XCTAssertEqual(analysisSwitch.value as? String, analysis ? "1" : "0")
    }

    @MainActor
    func testOptionalToolsPersistAndControlSearchVisibility() {
        let id = UUID().uuidString
        let app = launch(id: id, employerLabels: true)
        tab("Settings", in: app)
        openOptionalTools(app)
        assertEmployerTools(labels: true, analysis: true, app: app)
        app.switches["tools.employerLabels"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.switches["tools.postingAnalysis"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        assertEmployerTools(labels: false, analysis: false, app: app)
        app.terminate()

        let relaunched = launch(id: id, employerLabels: true)
        tab("Settings", in: relaunched)
        openOptionalTools(relaunched)
        assertEmployerTools(labels: false, analysis: false, app: relaunched)
        tab("Search", in: relaunched)
        let search = relaunched.buttons["discovery.search"]
        reveal(search, in: relaunched)
        search.tap()
        let row = element("discovery.job.fixture-design", app: relaunched)
        reveal(row, in: relaunched)
        XCTAssertFalse(row.label.contains("Startup"))
        row.tap()
        XCTAssertTrue(relaunched.navigationBars["Opportunity"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("discovery.detail.employerType", app: relaunched).exists)
        let save = relaunched.buttons["discovery.saveOpportunity"]
        reveal(save, in: relaunched)
        XCTAssertFalse(relaunched.buttons["discovery.analyzePosting"].exists)
        XCTAssertTrue(save.isHittable)
        capture("optional-tools-hidden", app: relaunched)
    }

    @MainActor
    func testOptionalToolsStayWithTheActiveWorkspace() {
        let app = launch(availability: "disabled")
        tab("Settings", in: app)
        openOptionalTools(app)
        assertEmployerTools(labels: true, analysis: true, app: app)
        app.switches["tools.employerLabels"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        assertEmployerTools(labels: false, analysis: true, app: app)

        func switchWorkspace(_ label: NSPredicate) {
            app.navigationBars["Optional tools"].buttons.firstMatch.tap()
            let data = app.buttons["settings.data"]
            reveal(data, in: app)
            data.tap()
            let other = app.buttons.matching(label).firstMatch
            reveal(other, in: app)
            other.tap()
            app.navigationBars["Phone data"].buttons.firstMatch.tap()
            openOptionalTools(app)
        }
        switchWorkspace(NSPredicate(format: "label == %@", "Open unpaired phone workspace"))
        assertEmployerTools(labels: true, analysis: true, app: app)
        app.switches["tools.postingAnalysis"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        assertEmployerTools(labels: true, analysis: false, app: app)
        switchWorkspace(NSPredicate(format: "label BEGINSWITH %@", "Open saved workspace"))
        assertEmployerTools(labels: false, analysis: true, app: app)
    }

    @MainActor
    func testOpeningScreenOffersBothLoginsAndKeepsGuestAccess() {
        for (languages, google, linkedin, back) in [("(en)", "Sign in with Google", "Sign in with LinkedIn", "Done"),
                                                    ("(ar)", "تسجيل الدخول باستخدام Google", "تسجيل الدخول باستخدام LinkedIn", "تم")] {
            let app = launch(largeText: true, languages: languages)
            let g = app.buttons["home.login.google"], li = app.buttons["home.login.linkedin"]
            XCTAssertTrue(g.waitForExistence(timeout: 5))
            XCTAssertEqual(g.label, google)
            XCTAssertEqual(li.label, linkedin)
            XCTAssertTrue(g.isHittable && li.isHittable)
            XCTAssertGreaterThanOrEqual(g.frame.height, 44)
            XCTAssertLessThan(g.frame.height, 120, "The largest text size must keep both sign-in choices on the opening screen")
            XCTAssertLessThan(li.frame.height, 120, "The largest text size must keep both sign-in choices on the opening screen")
            XCTAssertEqual(g.frame.width, li.frame.width, accuracy: 1)
            capture(languages == "(ar)" ? "login-large-ar" : "login-large-en", app: app)
            let code = app.buttons["home.login.code"]
            reveal(code, in: app); code.tap()
            let codeField = app.secureTextFields["connection.code"]
            XCTAssertTrue(codeField.waitForExistence(timeout: 5))
            XCTAssertTrue(codeField.isHittable, "Home code entry must be visible at accessibility text sizes")
            app.navigationBars.buttons[back].tap()
            let find = app.buttons["home.discover"]
            reveal(find, in: app)
            capture(languages == "(ar)" ? "home-search-largest-ar" : "home-search-largest-en", app: app)
            find.tap()
            XCTAssertTrue(app.textFields["discovery.keywords"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testOpeningScreenRecoversIndividualSignInMethods() {
        let cases = [
            ("(en)", "google", "Google sign-in is currently unavailable.", "Couldn’t check sign-in availability.", "Done"),
            ("(ar)", "linkedin", "تسجيل الدخول باستخدام \u{2068}LinkedIn\u{2069} غير متاح حاليًا.", "تعذّر التحقق من توفر تسجيل الدخول.", "تم")
        ]
        for (language, provider, message, failureMessage, done) in cases {
            let app = launch(languages: language, homeSignInStatus: "failed,\(provider),failed,available")
            let failed = app.staticTexts["home.login.checkFailed"]
            let retry = app.buttons["home.login.retry"]
            let unavailable = app.buttons["home.login." + provider]
            let alternative = app.buttons["home.login." + (provider == "google" ? "linkedin" : "google")]
            let outage = app.staticTexts["home.login.unavailable." + provider]
            XCTAssertTrue(failed.waitForExistence(timeout: 5))
            XCTAssertEqual(failed.label, failureMessage)
            XCTAssertTrue(unavailable.isEnabled && alternative.isEnabled, "An unknown result keeps the sign-in choices usable")

            reveal(retry, in: app); retry.tap()
            XCTAssertTrue(outage.waitForExistence(timeout: 5))
            XCTAssertEqual(outage.label, message)
            XCTAssertFalse(failed.exists)
            XCTAssertFalse(unavailable.isEnabled)
            XCTAssertTrue(alternative.isEnabled)
            capture("sign-in-outage-" + provider, app: app)

            let code = app.buttons["home.login.code"]
            reveal(code, in: app); code.tap()
            XCTAssertTrue(app.secureTextFields["connection.code"].waitForExistence(timeout: 5))
            app.navigationBars.buttons[done].tap()

            reveal(retry, in: app); retry.tap()
            XCTAssertTrue(failed.waitForExistence(timeout: 5))
            XCTAssertTrue(outage.exists && !unavailable.isEnabled, "A failed retry keeps the last confirmed outage")
            XCTAssertTrue(alternative.isEnabled)

            reveal(retry, in: app); retry.tap()
            XCTAssertEqual(waitForObservation(timeout: 5) { !retry.exists && unavailable.isEnabled && alternative.isEnabled },
                           .completed)
            app.terminate()
        }
    }

    @MainActor
    func testHomeProviderButtonsOpenSafariAndReturnToStart() {
        for (language, provider) in [("(en)", "google"), ("(ar)", "linkedin")] {
            let app = launch(languages: language)
            let login = app.buttons["home.login." + provider]
            XCTAssertTrue(login.waitForExistence(timeout: 5) && login.isHittable)
            capture(provider == "google" ? "login-standard-en" : "login-standard-ar", app: app)
            login.tap()
            let safari = app.otherElements["hostedService.browser"]
            XCTAssertTrue(safari.waitForExistence(timeout: 12))
            let done = safari.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "تم"])).firstMatch
            XCTAssertEqual(waitForObservation(timeout: 20) { done.exists && done.isHittable }, .completed)
            // Safari's default activation point overlaps the address bar on iOS 27.
            done.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertEqual(waitForObservation(timeout: 10) { !safari.exists && login.isHittable }, .completed)
            app.terminate()
        }
    }

    @MainActor
    func testLinkedInSignInEntryFollowsProviderStatusOffline() {
        var app = launch(linkedInStatus: "available")
        var profile = app.buttons["home.applicationProfile"]
        reveal(profile, in: app); profile.tap()
        let signIn = app.buttons["profile.linkedinSuggestion.signIn"]
        reveal(signIn, in: app)
        let connect = app.buttons["profile.linkedinSuggestion.connect"]
        XCTAssertTrue(connect.exists)
        reveal(connect, in: app); connect.tap()
        XCTAssertTrue(app.secureTextFields["connection.code"].waitForExistence(timeout: 5),
                      "The LinkedIn entry hands off to the ordinary one-time phone pairing flow")
        XCTAssertTrue(app.buttons["connection.signIn"].exists)
        app.navigationBars.buttons["Done"].tap()
        app.terminate()

        app = launch(linkedInStatus: "disabled")
        profile = app.buttons["home.applicationProfile"]
        reveal(profile, in: app); profile.tap()
        let checkAvailability = app.buttons["profile.linkedinSuggestion.checkAvailability"]
        reveal(checkAvailability, in: app)
        XCTAssertFalse(app.buttons["profile.linkedinSuggestion.signIn"].exists,
                       "A disabled hosted provider cannot offer a sign-in action")
        XCTAssertFalse(app.buttons["profile.linkedinSuggestion.connect"].exists)
        XCTAssertTrue(checkAvailability.isHittable)
    }

    @MainActor
    func testApplicationDraftSurvivesCancelAndRelaunch() {
        let id = UUID().uuidString
        var app = launch(id: id)
        let profile = app.buttons["home.applicationProfile"]; reveal(profile, in: app); profile.tap()
        let name = app.textFields["application.firstName"]
        let opened = name.waitForExistence(timeout: 5)
        if !opened { capture("profile-initial-open-failure", app: app); print(app.debugDescription) }
        XCTAssertTrue(opened, "One tap on Start must open the application profile before any draft editing")
        XCTAssertTrue(["", "First or single name"].contains(name.value as? String ?? ""), "A fresh profile must not contain another person's name")
        replace(name, with: "Taylor", in: app)
        replace(app.textFields["application.email"], with: "taylor@example.com", in: app)
        finishTyping(in: app)
        let city = app.textFields["application.city"]; reveal(city, in: app)
        replace(city, with: "Riyadh", in: app)
        finishTyping(in: app)
        let roles = app.textFields["application.targetRoles"]; reveal(roles, in: app)
        replace(roles, with: "Research", in: app)
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save draft on this phone"].waitForExistence(timeout: 5))
        app.buttons["Save draft on this phone"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id)
        let reopened = app.buttons["home.applicationProfile"]; reveal(reopened, in: app); reopened.tap()
        XCTAssertTrue(app.textFields["application.firstName"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["application.firstName"].value as? String, "Taylor")
        XCTAssertEqual(app.textFields["application.email"].value as? String, "taylor@example.com")
        capture("04-restored-phone-profile-draft", app: app)
        assertProfileLabel(app, fieldID: "application.firstName", title: "First or single name",
                           value: "Taylor", screenshot: "04a-restored-first-name-label")
        assertProfileReadingDirection(app, fieldID: "application.firstName", rightToLeft: false)
        assertProfileLabel(app, fieldID: "application.email", title: "Email",
                           value: "taylor@example.com", screenshot: "04b-restored-email-label")
        let restoredCity = app.textFields["application.city"]; reveal(restoredCity, in: app)
        assertProfileLabel(app, fieldID: "application.city", title: "City (optional)",
                           value: "Riyadh", screenshot: "04c-restored-city-label")
        assertProfileReadingDirection(app, fieldID: "application.city", rightToLeft: false)
        let restoredRoles = element("application.targetRoles", app: app); reveal(restoredRoles, in: app)
        assertProfileLabel(app, fieldID: "application.targetRoles", title: "Target roles, separated by commas",
                           value: "Research", screenshot: "04d-restored-target-roles-label", fieldOverride: restoredRoles)
        assertProfileReadingDirection(app, fieldID: "application.targetRoles", rightToLeft: false,
                                      fieldOverride: restoredRoles)
    }

    @MainActor
    func testLinkedInProfileDraftAndExternalSearchChoice() {
        let id = UUID().uuidString
        var app = launch(id: id)
        let open = app.buttons["home.applicationProfile"]; reveal(open, in: app); open.tap()
        let field = app.textFields["application.linkedin"]
        reveal(field, in: app)
        XCTAssertTrue(["", "LinkedIn profile (optional)"].contains(field.value as? String ?? ""), "A new user has no seeded LinkedIn identity")
        replace(field, with: "https://sa.linkedin.com/in/example-profile/?tracking=discard#about", in: app)
        app.buttons["Done typing"].tap()
        XCTAssertTrue(app.buttons["application.openLinkedIn"].exists || app.links["application.openLinkedIn"].exists,
                      "A valid saved profile offers an explicit external open action")
        let roles = app.textFields["application.targetRoles"]; reveal(roles, in: app)
        replace(roles, with: "Research", in: app)
        finishTyping(in: app)
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id)
        let reopened = app.buttons["home.applicationProfile"]; reveal(reopened, in: app); reopened.tap()
        let restored = element("application.linkedin", app: app); reveal(restored, in: app)
        XCTAssertEqual(restored.value as? String, "https://www.linkedin.com/in/example-profile", "A saved LinkedIn link is canonical and survives relaunch")
        capture("16-linkedin-profile-link", app: app)
        app.navigationBars.buttons["Cancel"].tap()
        tab("Search", in: app)
        let profileRoles = app.buttons["discovery.profileRoles"]; reveal(profileRoles, in: app); profileRoles.tap()
        let role = app.buttons["discovery.profileRole.0"]; reveal(role, in: app); role.tap()
        XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, "Research")
        XCTAssertTrue(["", "Location text (optional)"].contains(app.textFields["discovery.location"].value as? String ?? ""))
        XCTAssertEqual(app.switches["discovery.remote"].value as? String, "0", "Choosing a role must not infer remote eligibility")
        capture("30-profile-role-shortcut", app: app)
        reveal(profileRoles, in: app); profileRoles.tap()
        let search = element("discovery.linkedin", app: app); reveal(search, in: app)
        XCTAssertTrue(search.isHittable, "LinkedIn search must be a deliberate external action")
        capture("17-linkedin-search-choice", app: app)
    }

    @MainActor
    private func verifySavedProfileSearchHandoff(language: String) {
        let arabic = language == "(ar)"
        let city = arabic ? "الرياض" : "Riyadh"
        let roles = arabic ? "محاسب، محلل بيانات" : "Research, Designer"
        let chosenRole = arabic ? "محلل بيانات" : "Designer"
        let manualCity = arabic ? "جدة" : "Jeddah"
        let id = UUID().uuidString
        var app = launch(id: id, languages: language)
        let edit = app.buttons["home.applicationProfile"]; reveal(edit, in: app); edit.tap()
        replace(app.textFields["application.city"], with: city, in: app)
        finishTyping(in: app)
        let targets = app.textFields["application.targetRoles"]; reveal(targets, in: app)
        replace(targets, with: roles, in: app)
        finishTyping(in: app)
        app.navigationBars.buttons[arabic ? "حفظ" : "Save"].tap()

        tab(arabic ? "البحث" : "Search", in: app)
        let explanation = element("discovery.profileSearchExplanation", app: app)
        XCTAssertTrue(explanation.exists, "A saved profile explains that Search still requires an explicit action")
        XCTAssertTrue(explanation.label.contains(arabic ? "لا يبدأ ملف التقديم" : "do not start a search"))
        let keyword = app.textFields["discovery.keywords"]
        let location = app.textFields["discovery.location"]
        XCTAssertTrue(["", arabic ? "المسمى الوظيفي أو كلمة مفتاحية" : "Job title or keyword"].contains(keyword.value as? String ?? ""))
        XCTAssertTrue(["", arabic ? "نص الموقع (اختياري)" : "Location text (optional)"].contains(location.value as? String ?? ""),
                      "Saving a profile must not silently copy its city into Search")
        let initial = element("discovery.empty", app: app); reveal(initial, in: app)
        XCTAssertTrue(initial.label.contains(arabic ? "ابدأ البحث عن وظائف" : "Start a job search"),
                      "Opening Search must not run a provider search")

        let savedCity = app.buttons["discovery.profileCity"]; revealTowardTop(savedCity, in: app, swipes: 8)
        XCTAssertTrue(savedCity.label.contains(city), "The explicit action identifies the saved city")
        savedCity.tap()
        XCTAssertEqual(location.value as? String, city)
        revealTowardTop(keyword, in: app)
        XCTAssertTrue(["", arabic ? "المسمى الوظيفي أو كلمة مفتاحية" : "Job title or keyword"].contains(keyword.value as? String ?? ""),
                      "Choosing the city leaves the job title for the user")
        XCTAssertFalse(savedCity.exists, "A filled location must not offer to replace itself")
        let chooser = app.buttons["discovery.profileRoles"]; revealTowardTop(chooser, in: app); chooser.tap()
        XCTAssertTrue(app.buttons["discovery.profileRole.0"].exists)
        let secondRole = app.buttons["discovery.profileRole.1"]; reveal(secondRole, in: app)
        XCTAssertEqual(secondRole.label, chosenRole, "Multiple saved roles require an explicit choice")
        secondRole.tap()
        revealTowardTop(keyword, in: app)
        XCTAssertEqual(keyword.value as? String, chosenRole)
        reveal(location, in: app)
        XCTAssertEqual(location.value as? String, city, "Choosing a role leaves the chosen location intact")
        let remote = app.switches["discovery.remote"]; reveal(remote, in: app)
        XCTAssertEqual(remote.value as? String, "0", "Profile work modes do not change the Search filter")
        reveal(initial, in: app)
        XCTAssertTrue(initial.label.contains(arabic ? "ابدأ البحث عن وظائف" : "Start a job search"),
                      "Copying saved search terms must not run a search")

        app.terminate(); app = launch(id: id, languages: language)
        tab(arabic ? "البحث" : "Search", in: app)
        XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, chosenRole)
        XCTAssertEqual(app.textFields["discovery.location"].value as? String, city)
        XCTAssertFalse(app.buttons["discovery.profileCity"].exists)
        replace(app.textFields["discovery.location"], with: manualCity, in: app)
        finishTyping(in: app)
        XCTAssertFalse(app.buttons["discovery.profileCity"].exists, "A manual location must never be replaced by a profile suggestion")
        XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, chosenRole)
        app.terminate(); app = launch(id: id, languages: language)
        tab(arabic ? "البحث" : "Search", in: app)
        XCTAssertEqual(app.textFields["discovery.location"].value as? String, manualCity,
                       "A prior manually edited Search draft survives relaunch")
        XCTAssertFalse(app.buttons["discovery.profileCity"].exists)
    }

    @MainActor func testEnglishSavedProfileSearchHandoff() { verifySavedProfileSearchHandoff(language: "(en)") }
    @MainActor func testArabicSavedProfileSearchHandoff() { verifySavedProfileSearchHandoff(language: "(ar)") }

    @MainActor
    private func verifySavedSaudiCityStartsOneSearch(language: String) {
        let arabic = language == "(ar)"
        let city = arabic ? "الرياض" : "Riyadh"
        let app = launch(languages: language, riyadhBoardSuggestion: true, savedSaudiCity: city)
        tab(arabic ? "البحث" : "Search", in: app)
        let location = app.textFields["discovery.location"]
        XCTAssertTrue(["", arabic ? "نص الموقع (اختياري)" : "Location text (optional)"].contains(location.value as? String ?? ""),
                      "Saving the profile never silently fills or starts Search")
        let savedCity = app.buttons["discovery.profileCity"]
        revealTowardTop(savedCity, in: app)
        let title = arabic ? "ابحث في صفحات وظائف جهات العمل السعودية المذكورة" : "Search listed Saudi employer boards"
        XCTAssertEqual(waitForObservation(timeout: 10) { savedCity.label.contains(title) }, .completed,
                       "The loaded directory offers the explicit Saudi board shortcut")
        XCTAssertTrue(savedCity.label.contains(city))
        XCTAssertFalse(app.buttons["discovery.searchOutcome"].exists, "Opening Search still does not fetch roles")
        XCTAssertTrue(app.buttons["discovery.chooseBoards"].label.contains(arabic ? "مجموعة مقترحة" : "suggested selection"))
        savedCity.tap()
        let outcome = app.buttons["discovery.searchOutcome"]
        XCTAssertTrue(outcome.waitForExistence(timeout: 20), "One tap runs the offline public employer-board search")
        revealTowardTop(location, in: app)
        XCTAssertEqual(location.value as? String, city)
        XCTAssertFalse(savedCity.exists, "The chosen city does not offer to replace itself")
        XCTAssertTrue(app.buttons["discovery.chooseBoards"].label.contains(arabic ? "٣" : "3"),
                      "Only the three validated Saudi boards are selected")
        let result = app.buttons["discovery.job.fixture-tamara-riyadh"]
        reveal(result, in: app)
        XCTAssertTrue(result.exists, "The selected Saudi boards return the synthetic Riyadh role")
        capture("saved-saudi-city-one-tap-" + (arabic ? "ar" : "en"), app: app)
    }

    @MainActor func testEnglishSavedSaudiCityStartsOneSearch() { verifySavedSaudiCityStartsOneSearch(language: "(en)") }
    @MainActor func testArabicSavedSaudiCityStartsOneSearch() { verifySavedSaudiCityStartsOneSearch(language: "(ar)") }

    @MainActor
    func testCityOnlyProfileOffersExplicitSearchLocation() {
        let id = UUID().uuidString
        var app = launch(id: id)
        let edit = app.buttons["home.applicationProfile"]; reveal(edit, in: app); edit.tap()
        replace(app.textFields["application.city"], with: "Jeddah", in: app)
        finishTyping(in: app)
        app.navigationBars.buttons["Save"].tap()
        tab("Search", in: app)
        XCTAssertFalse(app.buttons["discovery.profileRoles"].exists, "A location-only profile has no role choice")
        let city = app.buttons["discovery.profileCity"]; reveal(city, in: app)
        XCTAssertTrue(city.label.contains("Jeddah"))
        city.tap()
        XCTAssertEqual(app.textFields["discovery.location"].value as? String, "Jeddah")
        let empty = element("discovery.empty", app: app); reveal(empty, in: app)
        XCTAssertTrue(empty.label.contains("Start a job search"), "A location-only choice must not run Search")
        let search = app.buttons["discovery.search"]; revealTowardTop(search, in: app); search.tap()
        let summary = element("discovery.summary", app: app)
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "The explicit search reaches the offline synthetic discovery service")
        reveal(summary, in: app)
        XCTAssertTrue(summary.label.contains("Jeddah"))

        tab("Start", in: app)
        let profile = app.buttons["home.applicationProfile"]; reveal(profile, in: app); profile.tap()
        replace(app.textFields["application.city"], with: "Riyadh", in: app)
        finishTyping(in: app)
        app.navigationBars.buttons["Save"].tap()
        tab("Search", in: app)
        XCTAssertEqual(app.textFields["discovery.location"].value as? String, "Jeddah",
                       "Changing the profile must not replace an earlier submitted Search location")
        XCTAssertFalse(app.buttons["discovery.profileCity"].exists)
        let earlier = element("discovery.summary", app: app); reveal(earlier, in: app)
        XCTAssertTrue(earlier.label.contains("Jeddah"), "The previous search remains visible after a profile edit")
        app.terminate(); app = launch(id: id)
        tab("Search", in: app)
        XCTAssertEqual(app.textFields["discovery.location"].value as? String, "Jeddah")
        XCTAssertTrue(element("discovery.summary", app: app).exists, "The earlier search survives relaunch")
    }

    @MainActor
    func testRevertingCheckpointedFollowUpKeepsTheSavedDayAfterRelaunch() {
        let id = UUID().uuidString
        let title = "Follow-up revert example"
        var app = launch(id: id)
        addLocalOpportunity(in: app, title: title)

        func openFollowUp() -> XCUIElement {
            tab("Saved", in: app)
            let row = app.staticTexts[title]
            reveal(row, in: app)
            row.tap()
            let edit = app.buttons["record.edit"]
            reveal(edit, in: app)
            edit.tap()
            let followUp = app.switches["record.hasFollowUp"]
            reveal(followUp, in: app)
            return followUp
        }

        var followUp = openFollowUp()
        XCTAssertEqual(followUp.value as? String, "0")
        followUp.switches.firstMatch.tap()
        XCTAssertEqual(followUp.value as? String, "1")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5)
                      || app.state == .runningBackgroundSuspended)
        app.terminate()
        app = launch(id: id)
        followUp = openFollowUp()
        XCTAssertEqual(followUp.value as? String, "1", "The interrupted draft must actually have been restored")
        followUp.switches.firstMatch.tap()
        XCTAssertEqual(followUp.value as? String, "0")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))

        app.terminate()
        app = launch(id: id)
        followUp = openFollowUp()
        XCTAssertEqual(followUp.value as? String, "0", "A reverted draft must not restore the discarded date")
    }

    @MainActor
    func testPrivateApplicationRecordPersistsAndCorrectionIsExplicit() {
        let id = UUID().uuidString, title = "Private record opportunity"
        var app = launch(id: id)
        addLocalOpportunity(in: app, title: title)
        tab("Saved", in: app); let row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        let edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
        let stage = element("record.stage", app: app); stage.tap(); chooseMenu("Applied", in: app)
        let followUp = app.switches["record.hasFollowUp"]; reveal(followUp, in: app)
        // SwiftUI exposes a full-row Switch wrapper and a separate native thumb.
        // Touch the visible control, then prove the selected state before saving.
        let followUpControl = followUp.switches.firstMatch
        XCTAssertTrue(followUpControl.waitForExistence(timeout: 5) && followUpControl.isHittable)
        followUpControl.tap()
        XCTAssertTrue(element("record.followUpDate", app: app).waitForExistence(timeout: 5))
        XCTAssertEqual(followUp.value as? String, "1", "The follow-up must be enabled before saving its date")
        let note = app.textViews["record.note"]; reveal(note, in: app); replace(note, with: "Prepare a thoughtful follow-up.", in: app)
        app.buttons["Done typing"].tap(); app.buttons["record.save"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id)
        tab("Saved", in: app); let restoredRow = app.staticTexts[title]; reveal(restoredRow, in: app); restoredRow.tap()
        let summary = element("record.stageSummary", app: app); reveal(summary, in: app)
        XCTAssertEqual(summary.label, "You marked: Applied")
        XCTAssertTrue(app.staticTexts["Prepare a thoughtful follow-up."].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Follow-up date · ")).firstMatch.exists,
                      "The selected follow-up date must survive relaunch")
        capture("18-private-record-restored", app: app)
        let reopen = app.buttons["record.edit"]; reveal(reopen, in: app); reopen.tap()
        element("record.stage", app: app).tap(); chooseMenu("Saved for later", in: app)
        let selectedStage = element("record.stage", app: app)
        let stageChoices = app.buttons.matching(NSPredicate(format: "label == %@", "Saved for later"))
        let stageSelection = waitForObservation(timeout: 5) {
            (selectedStage.value as? String) == "Saved for later" && stageChoices.count == 0
        }
        if stageSelection != .completed {
            captureObservation("record-stage-selection-incomplete", app: app,
                               details: "Expected selected value: Saved for later; label=\(selectedStage.label); value=\(String(describing: selectedStage.value))")
        }
        XCTAssertEqual(stageSelection, .completed, "One selection must close the menu and update the actual stage within five seconds")
        app.buttons["record.save"].tap()
        XCTAssertTrue(app.buttons["Keep application record"].waitForExistence(timeout: 5))
        app.buttons["Keep application record"].tap()
        app.navigationBars.buttons["Cancel"].tap(); app.buttons["Discard changes"].tap()
        XCTAssertEqual(element("record.stageSummary", app: app).label, "You marked: Applied", "Canceling a correction preserves the saved applied record")
        let again = app.buttons["record.edit"]; reveal(again, in: app); again.tap()
        element("record.stage", app: app).tap(); chooseMenu("Saved for later", in: app); app.buttons["record.save"].tap()
        app.buttons["Mark not applied"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
        XCTAssertEqual(element("record.stageSummary", app: app).label, "You marked: Saved for later")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        element("saved.filter", app: app).tap(); chooseMenu("Follow-ups", in: app)
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "The private follow-up remains available after an explicit applied-mark correction")
        capture("19-private-follow-up-filter", app: app)
        let retainedRow = app.staticTexts[title]; reveal(retainedRow, in: app); retainedRow.tap()
        let remove = app.buttons["saved.removeLink"]; reveal(remove, in: app); remove.tap()
        let confirm = app.buttons["opportunity.confirmRemove"]; reveal(confirm, in: app); confirm.tap()
        let removalClosed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !app.buttons["opportunity.confirmRemove"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [removalClosed], timeout: 5), .completed)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tab("Apply", in: app)
        let manual = app.buttons["applications.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 5) && manual.isEnabled && manual.isHittable)
        XCTAssertEqual(manual.label, "Open saved jobs", "A meaningful retained record remains reachable without its bookmark")
        manual.tap()
        let kept = app.staticTexts[title]; reveal(kept, in: app); kept.tap()
        XCTAssertTrue(app.staticTexts["Prepare a thoughtful follow-up."].exists)
        XCTAssertFalse(app.buttons["saved.removeLink"].exists, "Manual navigation must not restore a removed bookmark")
    }

    @MainActor
    func testSavedLinkRemovalAtLargestTextKeepsCancelReachable() {
        let id = UUID().uuidString
        let title = "Accessibility removal opportunity with a long role title for a broad and varied career path"
        let company = "An example employer with a long organization name for accessible confirmation checks"
        var app = launch(id: id); addLocalOpportunity(in: app, title: title, company: company)
        app.terminate(); app = launch(id: id, largeText: true)
        tab("Saved", in: app); let row = app.staticTexts[title]; tapVisibleText(row, in: app)
        let remove = app.buttons["saved.removeLink"]; reveal(remove, in: app, swipes: 25); remove.tap()
        let confirm = app.buttons["opportunity.confirmRemove"]; reveal(confirm, in: app, swipes: 25)
        let keep = app.buttons["opportunity.keepSaved"]; reveal(keep, in: app, swipes: 25)
        XCTAssertTrue(confirm.isHittable && keep.isHittable, "Both removal choices must remain reachable at the largest text size")
        capture("20-saved-link-removal-accessibility", app: app)
        keep.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Canceling preserves the saved opportunity")
        reveal(remove, in: app, swipes: 25); remove.tap()
        let finalConfirm = app.buttons["opportunity.confirmRemove"]; reveal(finalConfirm, in: app, swipes: 25); finalConfirm.tap()
        XCTAssertTrue(app.staticTexts["This opportunity is no longer available here."].waitForExistence(timeout: 5))
    }

    @MainActor
    func testProfileReadinessAndSimpleConnectionSetup() {
        let app = launch()
        let profile = app.buttons["home.applicationProfile"]; reveal(profile, in: app); profile.tap()
        replace(app.textFields["application.firstName"], with: "Alex", in: app)
        replace(app.textFields["application.email"], with: "invalid-email", in: app)
        finishTyping(in: app)
        let reuse = app.buttons["profile.reuse"]; reveal(reuse, in: app); reuse.tap()
        let copyName = app.buttons["profile.copy.firstName"]; reveal(copyName, in: app)
        XCTAssertEqual(copyName.value as? String, "Alex", "Only the chosen visible field is offered for copying")
        copyName.tap()
        let copied = app.staticTexts["profile.copy.confirmation"]
        // Form feedback below the copied fields may not exist in the accessibility
        // tree until real scrolling brings that row into view.
        reveal(copied, in: app)
        XCTAssertTrue(copied.waitForExistence(timeout: 5))
        capture("31-profile-contact-reuse", app: app)
        app.navigationBars.buttons["Save"].tap()
        tab("Apply", in: app)
        let email = element("profile.essential.email", app: app)
        let content = app.scrollViews["applications.content"]
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        // Scrolling past the readiness card may evict its rows from the lazy
        // accessibility tree, so an offscreen frame is not always queryable.
        for _ in 0..<8 { content.swipeUp() }
        revealTowardTop(email, in: app, swipes: 24)
        XCTAssertEqual(email.label, "Check your email")
        XCTAssertEqual(element("profile.essential.name", app: app).label, "Name added")
        XCTAssertEqual(element("profile.essential.resume", app: app).label, "PDF CV needed")
        capture("21-profile-readiness", app: app)
        let setup = app.buttons["applications.connect"]
        revealInApplicationContent(setup, app: app)
        XCTAssertTrue(setup.isEnabled && setup.isHittable, "The visible setup action must be enabled")
        setup.tap()
        let opened = app.navigationBars["Application connection"].waitForExistence(timeout: 5)
        if !opened { capture("connection-setup-did-not-open", app: app); print(app.debugDescription) }
        XCTAssertTrue(opened, "One tap on Connect application workspace must open connection setup")
        XCTAssertFalse(app.textFields["connection.address"].exists, "Default setup needs no service-address editing")
        let code = app.secureTextFields["connection.code"]; reveal(code, in: app); replace(code, with: "SYNTHETIC", in: app)
        app.buttons["Done typing"].tap()
        assertHostedBrowserReturn(app, code: code, connectionTitle: "Application connection",
                                  doneTitle: "Done", screenshot: "23-in-app-hosted-connection-browser")
        // Reopen the same browser after complete dismissal to exercise the
        // presentation state reset without signing in or sending the code.
        assertHostedBrowserReturn(app, code: code, connectionTitle: "Application connection",
                                  doneTitle: "Done", screenshot: "23a-in-app-hosted-connection-reopened")
        let advanced = app.buttons["Use another service"]; reveal(advanced, in: app); advanced.tap()
        let address = app.textFields["connection.address"]; reveal(address, in: app)
        replace(address, with: "https://custom.example.com", in: app, clearWith: app.buttons["connection.clearAddress"])
        finishTyping(in: app)
        top(app); reveal(code, in: app)
        XCTAssertTrue(["", "One-time connection code"].contains(code.value as? String ?? ""), "Changing destination clears the unsent code")
        let reset = app.buttons["Use Career Finder"]; reveal(reset, in: app); reset.tap()
        XCTAssertFalse(app.textFields["connection.address"].exists)
        capture("22-simple-default-connection", app: app)
        app.navigationBars.buttons["Done"].tap()
    }

    @MainActor
    func testOpportunityDraftKeepSaveAndRestore() {
        let id = UUID().uuidString
        var app = launch(id: id)
        app.buttons["home.addOpportunity"].tap()
        replace(app.textFields["opportunity.url"], with: "https://careers.example.com/jobs/designer", in: app)
        replace(app.textFields["opportunity.title"], with: "Product designer", in: app)
        finishTyping(in: app)
        let company = app.textFields["opportunity.company"]; reveal(company, in: app)
        replace(company, with: "Draft employer", in: app)
        finishTyping(in: app)
        let location = app.textFields["opportunity.location"]; reveal(location, in: app)
        replace(location, with: "Riyadh", in: app)
        app.navigationBars.buttons["Cancel"].tap()
        let keepButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Keep editing"))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            keepButtons.allElementsBoundByIndex.contains { $0.exists && $0.isHittable }
        }, object: nil)
        let readiness = XCTWaiter.wait(for: [ready], timeout: 8)
        if readiness != .completed { print(app.debugDescription) }
        XCTAssertEqual(readiness, .completed, "The visible Keep editing action must become tappable")
        guard let keepEditing = keepButtons.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) else {
            print(app.debugDescription)
            XCTFail("No reachable Keep editing action was presented"); return
        }
        capture("05a-explicit-keep-editing-choice", app: app)
        keepEditing.tap()
        // Editing the last row leaves a lower scroll pose. Return to the top
        // before reading the earlier fields, then inspect the draft in order.
        top(app)
        XCTAssertEqual(app.textFields["opportunity.title"].value as? String, "Product designer")
        XCTAssertEqual(app.textFields["opportunity.url"].value as? String, "https://careers.example.com/jobs/designer")
        reveal(app.textFields["opportunity.company"], in: app)
        XCTAssertEqual(app.textFields["opportunity.company"].value as? String, "Draft employer")
        reveal(app.textFields["opportunity.location"], in: app)
        XCTAssertEqual(app.textFields["opportunity.location"].value as? String, "Riyadh")
        app.navigationBars.buttons["Cancel"].tap()
        app.buttons["Save draft on this phone"].tap()
        app.terminate(); app = launch(id: id)
        app.buttons["home.addOpportunity"].tap()
        XCTAssertEqual(app.textFields["opportunity.title"].value as? String, "Product designer")
        XCTAssertEqual(app.textFields["opportunity.url"].value as? String, "https://careers.example.com/jobs/designer")
        reveal(app.textFields["opportunity.title"], in: app)
        assertProfileLabel(app, fieldID: "opportunity.title", title: "Role title",
                           value: "Product designer", screenshot: "05b-restored-opportunity-title-label")
        reveal(app.textFields["opportunity.company"], in: app)
        assertProfileLabel(app, fieldID: "opportunity.company", title: "Employer",
                           value: "Draft employer", screenshot: "05c-restored-opportunity-employer-label")
        reveal(app.textFields["opportunity.location"], in: app)
        assertProfileLabel(app, fieldID: "opportunity.location", title: "Location or remote",
                           value: "Riyadh", screenshot: "05d-restored-opportunity-location-label")
        // The restored draft is clean, so a whole-sheet downward swipe can dismiss it.
        // Let replace reveal the field directionally inside the content viewport.
        replace(app.textFields["opportunity.company"], with: "Example employer", in: app)
        app.buttons["opportunity.save"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        tab("Saved", in: app)
        XCTAssertTrue(app.staticTexts["Product designer"].waitForExistence(timeout: 5))
        capture("05-saved-manual-opportunity", app: app)
        tab("Start", in: app); app.buttons["home.addOpportunity"].tap()
        XCTAssertTrue(["", "Role title"].contains(app.textFields["opportunity.title"].value as? String ?? ""), "A successful add consumes only the submitted draft")
    }

    @MainActor
    func testInvalidJobLinkShowsItsCorrectionBesideTheField() {
        for language in ["(en)", "(ar)"] {
            let app = launch(languages: language)
            app.buttons["home.addOpportunity"].tap()
            let link = app.textFields["opportunity.url"]
            replace(link, with: "invalid.example", in: app)
            app.buttons["opportunity.save"].tap()
            let correction = app.staticTexts["opportunity.error"]
            XCTAssertTrue(correction.waitForExistence(timeout: 6))
            XCTAssertTrue(correction.isHittable)
            XCTAssertLessThanOrEqual(correction.frame.maxY, app.textFields["opportunity.title"].frame.minY,
                                     "The link correction belongs with the field it describes")
            XCTAssertEqual(link.value as? String, "invalid.example")
            capture("manual-link-error-" + (language == "(ar)" ? "ar" : "en"), app: app)
            replace(link, with: "https://careers.example.com/jobs/qa", in: app)
            XCTAssertFalse(correction.exists, "Editing the URL clears the earlier error")
            app.terminate()
        }
    }

    @MainActor
    func testApplyKeepsItsLocalizedConfirmationAfterEachManualAdd() {
        for (language, apply, confirmation) in [("(en)", "Apply", "Opportunity saved on this phone."),
                                                ("(ar)", "التقديم", "حُفظت الفرصة على هذا الهاتف.")] {
            let app = launch(languages: language)
            tab(apply, in: app)
            for number in 1...2 {
                let open = app.buttons["applications.addOpportunity"]
                reveal(open, in: app)
                open.tap()
                typeReturn(on: app.textFields["opportunity.url"], text: "https://example.com/jobs/\(number)", begin: true, in: app)
                typeReturn(on: app.textFields["opportunity.title"], text: "Role \(number)", in: app)
                typeReturn(on: app.textFields["opportunity.company"], text: "Example", in: app)
                typeReturn(on: app.textFields["opportunity.location"], text: "Riyadh", in: app)
                let save = app.navigationBars.buttons["opportunity.save"]
                XCTAssertTrue(save.isHittable)
                save.tap()
                XCTAssertTrue(save.waitForNonExistence(timeout: 8))
                let message = element("applications.message", app: app)
                reveal(message, in: app)
                XCTAssertEqual(message.label, confirmation)
            }
            app.terminate()
        }
    }

    /// One manual job-entry pass: Next and Done, correction clearing, leaving and returning, then dismissal.
    @MainActor
    func testManualOpportunityJourneyInEnglishAndArabic() {
        let link = "https://careers.example.com/jobs/journey"
        let nextLink = "https://careers.example.com/jobs/journey-next"
        let draftLink = "https://careers.example.com/jobs/journey-draft"
        let title = "مصمم منتجات"
        let company = "Synthetic employer"
        let location = "الرياض"
        let laterTitle = "مسودة لاحقة"
        let cases: [(languages: String, apply: String, saved: String, editor: String, cancel: String, saveDraft: String, discard: String, addLink: String, continued: String, duplicate: String)] = [
            ("(en)", "Apply", "Saved", "Add opportunity", "Cancel", "Save draft on this phone", "Discard draft", "Add a job link", "Continue job draft", "This opportunity is already in your workspace."),
            ("(ar)", "التقديم", "المحفوظات", "إضافة فرصة", "إلغاء", "حفظ المسودة على هذا الهاتف", "تجاهل المسودة", "إضافة رابط وظيفة", "متابعة مسودة الوظيفة", "هذه الفرصة موجودة بالفعل في مساحة عملك.")
        ]
        for item in cases {
            let id = UUID().uuidString
            var app = launch(id: id, largeText: true, languages: item.languages)
            let open = app.buttons["home.addOpportunity"]
            reveal(open, in: app); open.tap()
            let url = app.textFields["opportunity.url"]
            let role = app.textFields["opportunity.title"]
            let employer = app.textFields["opportunity.company"]
            let place = app.textFields["opportunity.location"]
            typeReturn(on: url, text: link, begin: true, in: app)
            typeReturn(on: role, text: title, in: app)
            typeReturn(on: employer, text: company, in: app)
            typeReturn(on: place, text: location, in: app)
            let dismissed = waitForObservation(timeout: 5) {
                !app.keyboards.allElementsBoundByIndex.contains { self.hasVisibleHittableFrame($0, in: app) }
            }
            XCTAssertEqual(dismissed, .completed, "Done must dismiss the keyboard")
            XCTAssertTrue(app.navigationBars[item.editor].exists, "Done must leave the form open")
            XCTAssertTrue(app.buttons["opportunity.save"].exists, "Done must not add the opportunity")
            XCTAssertFalse(app.buttons[item.saveDraft].exists, "Done must not save the draft")
            XCTAssertFalse(app.buttons[item.discard].exists, "Done must not discard the draft")

            app.navigationBars.buttons[item.cancel].tap()
            let saveDraft = app.buttons[item.saveDraft]
            XCTAssertTrue(saveDraft.waitForExistence(timeout: 5))
            saveDraft.tap()
            app.terminate()
            app = launch(id: id, largeText: true, languages: item.languages)
            let returned = app.buttons["home.addOpportunity"]
            reveal(returned, in: app)
            XCTAssertTrue(returned.isHittable)
            XCTAssertGreaterThanOrEqual(returned.frame.height, 44)
            XCTAssertEqual(returned.label, item.continued)
            returned.tap()
            XCTAssertEqual(app.textFields["opportunity.url"].value as? String, link)
            reveal(app.textFields["opportunity.title"], in: app)
            XCTAssertEqual(app.textFields["opportunity.title"].value as? String, title)
            reveal(app.textFields["opportunity.company"], in: app)
            XCTAssertEqual(app.textFields["opportunity.company"].value as? String, company)
            reveal(app.textFields["opportunity.location"], in: app)
            XCTAssertEqual(app.textFields["opportunity.location"].value as? String, location)
            app.navigationBars.buttons[item.cancel].tap()

            tab(item.apply, in: app)
            let first = app.buttons["applications.addFirstOpportunity"]
            revealInApplicationContent(first, app: app)
            XCTAssertTrue(first.isHittable)
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            XCTAssertEqual(first.label, item.continued)
            first.tap()
            reveal(app.textFields["opportunity.title"], in: app)
            XCTAssertEqual(app.textFields["opportunity.title"].value as? String, title)
            app.navigationBars.buttons[item.cancel].tap()
            tab(item.saved, in: app)
            let savedAdd = app.buttons["saved.addJobLink"]
            reveal(savedAdd, in: app)
            XCTAssertTrue(savedAdd.isHittable)
            XCTAssertGreaterThanOrEqual(savedAdd.frame.height, 44)
            XCTAssertEqual(savedAdd.label, item.continued)
            savedAdd.tap()
            let changedTitle = app.textFields["opportunity.title"]
            reveal(changedTitle, in: app); changedTitle.tap()
            app.typeText("x")
            XCTAssertNotEqual(changedTitle.value as? String, title,
                              "Editing the resumed draft must require an explicit dismissal choice")
            app.navigationBars.buttons[item.cancel].tap()
            let discard = app.buttons[item.discard]
            XCTAssertTrue(discard.waitForExistence(timeout: 5))
            discard.tap()
            let start = item.languages == "(ar)" ? "البداية" : "Start"
            tab(start, in: app)
            let cleared = app.buttons["home.addOpportunity"]
            reveal(cleared, in: app)
            XCTAssertEqual(cleared.label, item.addLink, "Discard removes the draft from the entry label")
            cleared.tap()
            let emptyURL = app.textFields["opportunity.url"]
            XCTAssertTrue(["", "https://…"].contains(emptyURL.value as? String ?? ""),
                          "Discard opens a form without the previous link")
            typeReturn(on: emptyURL, text: link, begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: title, in: app)
            typeReturn(on: app.textFields["opportunity.company"], text: company, in: app)
            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) { !app.navigationBars[item.editor].exists }, .completed,
                           "A complete link, role and employer can be added")

            let again = app.buttons["home.addOpportunity"]
            reveal(again, in: app)
            XCTAssertEqual(again.label, item.addLink)
            again.tap()
            typeReturn(on: app.textFields["opportunity.url"], text: link, begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: title, in: app)
            typeReturn(on: app.textFields["opportunity.company"], text: company, in: app)
            app.buttons["opportunity.save"].tap()
            let duplicate = app.staticTexts["opportunity.error"]
            let duplicateURL = app.textFields["opportunity.url"]
            XCTAssertEqual(waitForObservation(timeout: 6) {
                duplicate.exists && duplicate.label == item.duplicate && duplicateURL.isHittable
                    && duplicate.frame.minY >= duplicateURL.frame.maxY
                    && duplicate.frame.minY + 44 <= app.keyboards.firstMatch.frame.minY
            }, .completed, "A duplicate link correction belongs with the link")
            app.typeText("-next")
            XCTAssertEqual(duplicateURL.value as? String, nextLink,
                           "The duplicate-link correction must focus the link")
            XCTAssertEqual(waitForObservation(timeout: 6) { !duplicate.exists }, .completed,
                           "Editing the link clears the duplicate correction")
            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) { !app.navigationBars[item.editor].exists }, .completed,
                           "A different public link can be added after the correction")

            let third = app.buttons["home.addOpportunity"]
            reveal(third, in: app); third.tap()
            typeReturn(on: app.textFields["opportunity.url"], text: draftLink, begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: laterTitle, in: app)
            app.navigationBars.buttons[item.cancel].tap()
            let keepLater = app.buttons[item.saveDraft]
            XCTAssertTrue(keepLater.waitForExistence(timeout: 5))
            keepLater.tap()
            tab(item.saved, in: app)
            let toolbar = app.buttons["saved.addOpportunity"]
            XCTAssertTrue(toolbar.waitForExistence(timeout: 5))
            XCTAssertTrue(toolbar.isHittable)
            XCTAssertEqual(toolbar.label, item.continued)
            toolbar.tap()
            reveal(app.textFields["opportunity.title"], in: app)
            XCTAssertEqual(app.textFields["opportunity.title"].value as? String, laterTitle)
            app.navigationBars.buttons[item.cancel].tap()
            tab(item.apply, in: app)
            let header = app.buttons["applications.addOpportunity"]
            reveal(header, in: app)
            XCTAssertTrue(header.isHittable)
            XCTAssertGreaterThanOrEqual(header.frame.height, 44)
            XCTAssertEqual(header.label, item.continued)
            header.tap()
            XCTAssertTrue(app.navigationBars[item.editor].waitForExistence(timeout: 5))
            reveal(app.textFields["opportunity.title"], in: app)
            XCTAssertEqual(app.textFields["opportunity.title"].value as? String, laterTitle)
            app.terminate()
        }
    }

    @MainActor
    func testArabicManualKeyboardNextDoneAtLargestText() {
        let app = launch(largeText: true, languages: "(ar)")
        let open = app.buttons["home.addOpportunity"]
        reveal(open, in: app); open.tap()
        typeReturn(on: app.textFields["opportunity.url"], text: "https://careers.example.com/jobs/arabic-keyboard", begin: true, in: app)
        typeReturn(on: app.textFields["opportunity.title"], text: "مصمم منتجات", in: app)
        typeReturn(on: app.textFields["opportunity.company"], text: "جهة عمل تجريبية", in: app)
        typeReturn(on: app.textFields["opportunity.location"], text: "الرياض", in: app)
        XCTAssertEqual(waitForObservation(timeout: 5) { !app.keyboards.firstMatch.exists }, .completed)
        XCTAssertTrue(app.navigationBars["إضافة فرصة"].exists)
        XCTAssertTrue(app.buttons["opportunity.save"].exists)
    }

    @MainActor
    func testManualLinkAndMissingDetailCorrectionsAtLargestTextInEnglishAndArabic() {
        let completeLink = "https://careers.example.com/jobs/manual-correction"
        for (language, invalid, missing) in [
            ("(en)", "Use a complete public HTTPS job link.",
             "Add the role and employer so you can recognize this opportunity offline."),
            ("(ar)", "استخدم رابط HTTPS عامًا وكاملًا للوظيفة.",
             "أضف المسمى الوظيفي وجهة العمل لتتعرف على الفرصة دون اتصال.")
        ] {
            let app = launch(largeText: true, languages: language)
            let open = app.buttons["home.addOpportunity"]
            reveal(open, in: app); open.tap()
            let url = app.textFields["opportunity.url"]
            let title = app.textFields["opportunity.title"]
            let company = app.textFields["opportunity.company"]
            typeReturn(on: url, text: "http", begin: true, in: app)
            app.buttons["opportunity.save"].tap()
            let correction = app.staticTexts["opportunity.error"]
            XCTAssertEqual(waitForObservation(timeout: 6) {
                correction.exists && correction.label == invalid && url.isHittable
                    && correction.frame.minY >= url.frame.maxY
            }, .completed, "An invalid HTTPS link must return to its own correction")
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            app.typeText("s://careers.example.com/jobs/manual-correction")
            XCTAssertEqual(url.value as? String, completeLink)
            XCTAssertEqual(waitForObservation(timeout: 5) { !correction.exists }, .completed)

            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) {
                correction.exists && correction.label == missing && title.isHittable
                    && correction.frame.minY >= title.frame.maxY
            }, .completed, "The empty title must be identified beside its field")
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            app.typeText("Designer")
            XCTAssertEqual(title.value as? String, "Designer")
            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) {
                correction.exists && correction.label == missing && company.isHittable
                    && correction.frame.minY >= company.frame.maxY
            }, .completed, "The remaining empty employer must get the correction")
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            app.typeText("Synthetic employer")
            XCTAssertEqual(company.value as? String, "Synthetic employer")
            XCTAssertEqual(waitForObservation(timeout: 5) { !correction.exists }, .completed)
            app.buttons["opportunity.save"].tap()
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testLinkedOfflineOpportunityDraftSurvivesRelaunchInEnglishAndArabic() {
        let link = "https://careers.example.com/jobs/linked-offline-draft"
        let title = "Linked offline designer"
        for (language, cancel, saveDraft, continued, saved) in [
            ("(en)", "Cancel", "Save draft on this phone", "Continue job draft", "Saved"),
            ("(ar)", "إلغاء", "حفظ المسودة على هذا الهاتف", "متابعة مسودة الوظيفة", "المحفوظات")
        ] {
            let id = UUID().uuidString
            var app = launch(id: id, largeText: true, availability: "disabled", languages: language)
            let entry = app.buttons["home.addOpportunity"]
            reveal(entry, in: app); entry.tap()
            typeReturn(on: app.textFields["opportunity.url"], text: link, begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: title, in: app)
            typeReturn(on: app.textFields["opportunity.company"], text: "Synthetic employer", in: app)
            app.navigationBars.buttons[cancel].tap()
            app.buttons[saveDraft].tap()
            app.terminate()

            app = launch(id: id, largeText: true, availability: "disabled", languages: language)
            let returned = app.buttons["home.addOpportunity"]
            reveal(returned, in: app)
            XCTAssertEqual(returned.label, continued)
            returned.tap()
            XCTAssertEqual(app.textFields["opportunity.url"].value as? String, link)
            reveal(app.textFields["opportunity.title"], in: app)
            XCTAssertEqual(app.textFields["opportunity.title"].value as? String, title)
            app.terminate()

            app = launch(id: id, largeText: true, availability: "disabled", languages: language)
            let draftEntry = app.buttons["home.addOpportunity"]
            reveal(draftEntry, in: app); draftEntry.tap()
            XCTAssertEqual(app.textFields["opportunity.url"].value as? String, link)
            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) { !app.navigationBars.firstMatch.buttons[cancel].exists }, .completed,
                           "A connected offline add must close after preserving its phone copy")
            tab(saved, in: app)
            reveal(app.staticTexts[title], in: app)
            XCTAssertTrue(app.staticTexts[title].exists)
            app.terminate()

            app = launch(id: id, largeText: true, availability: "disabled", languages: language)
            tab(saved, in: app)
            reveal(app.staticTexts[title], in: app)
            XCTAssertTrue(app.staticTexts[title].exists,
                          "The phone copy must survive a linked offline relaunch")
            app.terminate()
        }
    }

    @MainActor
    func testDuplicateLinkCorrectionReturnsToURLAtLargestText() {
        let link = "https://careers.example.com/jobs/duplicate-focus"
        for (language, editor, message) in [
            ("(en)", "Add opportunity", "This opportunity is already in your workspace."),
            ("(ar)", "إضافة فرصة", "هذه الفرصة موجودة بالفعل في مساحة عملك.")
        ] {
            let app = launch(largeText: true, languages: language)
            for attempt in 0..<2 {
                let open = app.buttons["home.addOpportunity"]
                reveal(open, in: app); open.tap()
                typeReturn(on: app.textFields["opportunity.url"], text: link, begin: true, in: app)
                typeReturn(on: app.textFields["opportunity.title"], text: "Synthetic designer", in: app)
                typeReturn(on: app.textFields["opportunity.company"], text: "Synthetic employer", in: app)
                app.buttons["opportunity.save"].tap()
                if attempt == 0 {
                    XCTAssertEqual(waitForObservation(timeout: 6) { !app.navigationBars[editor].exists }, .completed)
                }
            }
            let url = app.textFields["opportunity.url"]
            let correction = app.staticTexts["opportunity.error"]
            XCTAssertTrue(correction.waitForExistence(timeout: 6), "The duplicate correction must render")
            XCTAssertEqual(correction.label, message, "The duplicate correction is localized")
            XCTAssertTrue(url.isHittable, "The editor must return to the URL after a duplicate")
            XCTAssertGreaterThanOrEqual(correction.frame.minY, url.frame.maxY)
            app.typeText("-next")
            XCTAssertEqual(url.value as? String, link + "-next", "Keyboard input must reach the link after correction")
            XCTAssertEqual(waitForObservation(timeout: 6) { !correction.exists }, .completed,
                           "Changing the duplicate URL clears its correction")
            app.buttons["opportunity.save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 6) { !app.navigationBars[editor].exists }, .completed,
                           "The corrected opportunity can be added")
            app.terminate()
        }
    }

    @MainActor
    func testSavedToolbarContinueTargetAtLargestText() {
        let app = launch(largeText: true)
        let open = app.buttons["home.addOpportunity"]
        reveal(open, in: app); open.tap()
        typeReturn(on: app.textFields["opportunity.url"], text: "https://careers.example.com/jobs/toolbar-draft", begin: true, in: app)
        typeReturn(on: app.textFields["opportunity.title"], text: "Synthetic designer", in: app)
        app.navigationBars.buttons["Cancel"].tap()
        app.buttons["Save draft on this phone"].tap()
        tab("Saved", in: app)
        let toolbar = app.buttons["saved.addOpportunity"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 5))
        XCTAssertTrue(toolbar.isHittable)
        XCTAssertEqual(toolbar.label, "Continue job draft")
        toolbar.tap()
        reveal(app.textFields["opportunity.title"], in: app)
        XCTAssertEqual(app.textFields["opportunity.title"].value as? String, "Synthetic designer")
    }

    @MainActor
    func testSavedToolbarTouchTargetAtLargestTextInBothLanguages() {
        for (language, saved, cancel, keep, continued) in [
            ("(en)", "Saved", "Cancel", "Save draft on this phone", "Continue job draft"),
            ("(ar)", "المحفوظات", "إلغاء", "حفظ المسودة على هذا الهاتف", "متابعة مسودة الوظيفة")
        ] {
            let app = launch(largeText: true, languages: language)
            let open = app.buttons["home.addOpportunity"]
            reveal(open, in: app); open.tap()
            typeReturn(on: app.textFields["opportunity.url"], text: "https://careers.example.com/jobs/toolbar-edge", begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: "Synthetic designer", in: app)
            app.navigationBars.buttons[cancel].tap()
            app.buttons[keep].tap()
            tab(saved, in: app)

            let toolbar = app.buttons["saved.addOpportunity"]
            XCTAssertTrue(toolbar.waitForExistence(timeout: 5) && toolbar.isHittable)
            XCTAssertEqual(toolbar.label, continued)
            let frame = toolbar.frame, navigation = app.navigationBars.firstMatch.frame
            let pointX = frame.midX
            // The native capsule extends beyond its AX child; probe both ends of its touch area.
            let top = frame.midY - 21, bottom = frame.midY + 21
            print("Saved toolbar geometry: language=\(language) toolbar=\(frame) navigation=\(navigation) top=\(top) bottom=\(bottom)")
            let geometry = XCTAttachment(string: "language=\(language) toolbar=\(frame) navigation=\(navigation) top=\(top) bottom=\(bottom)\n\n\(app.debugDescription)")
            geometry.name = "saved-toolbar-edges-" + language; geometry.lifetime = .keepAlways; add(geometry)
            capture("saved-toolbar-before-edges-" + language, app: app)
            var reached: [Bool] = []
            for y in [top, bottom] {
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: pointX - app.frame.minX, dy: y - app.frame.minY)).tap()
                let editorCancel = app.navigationBars.buttons[cancel]
                let opened = editorCancel.waitForExistence(timeout: 5)
                reached.append(opened)
                if opened {
                    let editor = app.textFields["opportunity.title"]
                    reveal(editor, in: app)
                    XCTAssertEqual(editor.value as? String, "Synthetic designer")
                    editorCancel.tap()
                    let saveDraft = app.buttons[keep]
                    if saveDraft.exists { saveDraft.tap() }
                    XCTAssertTrue(toolbar.waitForExistence(timeout: 5))
                }
            }
            XCTAssertEqual(reached, [true, true],
                           "The Saved toolbar accepts touches near both edges of a 44 pt region")
            app.terminate()
        }
    }

    @MainActor
    func testApplyAndSavedShowDraftContinuationAtLargestTextInBothLanguages() {
        let link = "https://careers.example.com/jobs/draft-entry-label"
        let title = "مصمم منتجات"
        for (language, apply, saved, start, cancel, keep, add, empty, continued, heading) in [
            ("(en)", "Apply", "Saved", "Start", "Cancel", "Save draft on this phone",
             "Add an opportunity", "Add a job link", "Continue job draft", "Your opportunities"),
            ("(ar)", "التقديم", "المحفوظات", "البداية", "إلغاء", "حفظ المسودة على هذا الهاتف",
             "إضافة فرصة", "إضافة رابط وظيفة", "متابعة مسودة الوظيفة", "فرصك")
        ] {
            let id = UUID().uuidString
            var app = launch(id: id, largeText: true, languages: language)
            tab(apply, in: app)
            let header = app.buttons["applications.addOpportunity"]
            revealInApplicationContent(header, app: app)
            XCTAssertEqual(header.label, add, "An empty Apply header still names Add")
            let first = app.buttons["applications.addFirstOpportunity"]
            revealInApplicationContent(first, app: app)
            XCTAssertEqual(first.label, empty)
            XCTAssertGreaterThanOrEqual(first.frame.height, 44)
            tab(saved, in: app)
            let savedEmpty = app.buttons["saved.addJobLink"]
            reveal(savedEmpty, in: app)
            XCTAssertEqual(savedEmpty.label, empty)
            XCTAssertGreaterThanOrEqual(savedEmpty.frame.height, 44)

            tab(start, in: app)
            let open = app.buttons["home.addOpportunity"]
            reveal(open, in: app); open.tap()
            typeReturn(on: app.textFields["opportunity.url"], text: link, begin: true, in: app)
            typeReturn(on: app.textFields["opportunity.title"], text: title, in: app)
            app.navigationBars.buttons[cancel].tap()
            let saveDraft = app.buttons[keep]
            XCTAssertTrue(saveDraft.waitForExistence(timeout: 5))
            saveDraft.tap()
            app.terminate()

            app = launch(id: id, largeText: true, languages: language)
            tab(apply, in: app)
            let continuedHeader = app.buttons["applications.addOpportunity"]
            revealInApplicationContent(continuedHeader, app: app)
            let sectionTitle = app.staticTexts[heading]
            XCTAssertTrue(sectionTitle.exists, "The Apply section title remains visible")
            XCTAssertEqual(continuedHeader.label, continued)
            XCTAssertTrue(continuedHeader.isHittable)
            XCTAssertGreaterThanOrEqual(continuedHeader.frame.height, 44)
            XCTAssertGreaterThanOrEqual(continuedHeader.frame.minY, sectionTitle.frame.maxY,
                                        "The complete continuation label gets its own large-text row")
            XCTAssertLessThanOrEqual(continuedHeader.frame.maxX, app.frame.maxX,
                                     "The continuation action fits inside the iPhone width")
            capture("apply-draft-continuation-" + (language == "(ar)" ? "ar" : "en"), app: app)
            continuedHeader.tap()
            let resumedTitle = app.textFields["opportunity.title"]
            reveal(resumedTitle, in: app)
            XCTAssertEqual(resumedTitle.value as? String, title)
            app.navigationBars.buttons[cancel].tap()

            tab(saved, in: app)
            let savedContinued = app.buttons["saved.addJobLink"]
            reveal(savedContinued, in: app)
            XCTAssertEqual(savedContinued.label, continued)
            XCTAssertGreaterThanOrEqual(savedContinued.frame.height, 44)
            let toolbar = app.buttons["saved.addOpportunity"]
            XCTAssertTrue(toolbar.isHittable)
            XCTAssertEqual(toolbar.label, continued)
            capture("saved-draft-continuation-" + (language == "(ar)" ? "ar" : "en"), app: app)
            savedContinued.tap()
            let savedTitle = app.textFields["opportunity.title"]
            reveal(savedTitle, in: app)
            XCTAssertEqual(savedTitle.value as? String, title)
            app.terminate()
        }
    }

    @MainActor
    func testOpportunityDiscardRequiresExplicitChoice() {
        let typed = "Discard this synthetic draft"
        for (language, cancel, discard, placeholder) in [
            ("(en)", "Cancel", "Discard draft", "Role title"),
            ("(ar)", "إلغاء", "تجاهل المسودة", "المسمى الوظيفي")
        ] {
            let id = UUID().uuidString
            var app = launch(id: id, languages: language)
            let open = app.buttons["home.addOpportunity"]
            reveal(open, in: app); open.tap()
            let role = app.textFields["opportunity.title"]
            reveal(role, in: app); role.tap()
            app.typeText(typed)
            XCTAssertEqual(role.value as? String, typed, "The draft must contain a real edit before discarding")
            app.navigationBars.buttons[cancel].tap()
            XCTAssertTrue(app.buttons[discard].waitForExistence(timeout: 5))
            app.buttons[discard].tap()
            app.terminate()

            app = launch(id: id, languages: language)
            let reopened = app.buttons["home.addOpportunity"]
            reveal(reopened, in: app); reopened.tap()
            let blankRole = app.textFields["opportunity.title"]
            reveal(blankRole, in: app)
            XCTAssertTrue(["", placeholder].contains(blankRole.value as? String ?? ""),
                          "Discard must leave an empty role after relaunch")
            XCTAssertNotEqual(blankRole.value as? String, typed)
            app.terminate()
        }
    }

    @MainActor
    func testSearchPrivacyDisclosureOpensClosesAndSearchStillWorks() {
        let confusing = "does not read your LinkedIn account"
        let confusingArabic = "لا يقرأ Career Finder حسابك على LinkedIn"
        for language in ["en", "ar"] {
            let arabic = language == "ar"
            let app = launch(largeText: true, languages: arabic ? "(ar)" : "(en)")
            tab(arabic ? "البحث" : "Search", in: app)
            XCTAssertEqual(app.tabBars.buttons.count, 5, "Search keeps the five native tabs")
            XCTAssertTrue(app.tabBars.buttons[arabic ? "البحث" : "Search"].isSelected)
            let search = app.buttons["discovery.search"]
            reveal(search, in: app)
            XCTAssertTrue(search.isHittable, "Search jobs stays reachable before the policy")
            let boards = app.buttons["discovery.chooseBoards"]
            reveal(boards, in: app)
            XCTAssertTrue(boards.isHittable, "Board choice stays reachable")
            let linkedIn = element("discovery.linkedin", app: app)
            reveal(linkedIn, in: app)
            XCTAssertTrue(linkedIn.isHittable, "External LinkedIn stays a reachable link")
            XCTAssertEqual(app.state, .runningForeground, "The LinkedIn link is not opened")
            let summaryText = arabic
                ? "يرسل هذا البحث مرشح العمل عن بُعد والموقع والكلمات والصفحات المختارة. ويتضمن رابط LinkedIn الكلمة المفتاحية والموقع فقط."
                : "This search sends the remote filter, location, words, and chosen boards. The LinkedIn link contains only the keyword and location."
            let summarySeen = waitForObservation(timeout: 8) {
                let summary = element("discovery.searchLeavesPhone", app: app)
                if summary.exists && summary.label == summaryText { return true }
                app.swipeUp()
                return false
            }
            XCTAssertEqual(summarySeen, .completed, "The short statement of what leaves the phone is visible")
            XCTAssertFalse(copyExists(arabic ? confusingArabic : confusing, in: app),
                           "The retired account-reading claim stays off the search screen")
            let remote = arabic
                ? "ورود عبارة «عن بُعد» لا يحدد الأماكن التي يمكنك العمل منها قانونيًا."
                : "Remote wording does not establish where you can legally work."
            let manual = arabic ? "سجلات يدوية" : "remain manual records"
            let separate = arabic
                ? "تسجيل الدخول الاختياري إلى LinkedIn منفصل عن هذا البحث."
                : "Optional LinkedIn sign-in is separate from this search."
            XCTAssertFalse(copyExists(remote, in: app), "The full policy starts closed")
            let disclosure = element("discovery.searchPrivacy", app: app)
            reveal(disclosure, in: app)
            XCTAssertGreaterThanOrEqual(disclosure.frame.height, 44, "The disclosure stays at least 44 points tall")
            XCTAssertEqual(disclosure.value as? String, arabic ? "مطوي" : "Collapsed")
            disclosure.tap()
            XCTAssertEqual(waitForObservation(timeout: 5) { copyExists(remote, in: app) && copyExists(manual, in: app) && copyExists(separate, in: app) },
                           .completed, "Opening shows the remote caveat, manual LinkedIn status, and separate sign-in")
            XCTAssertEqual(element("discovery.searchPrivacy", app: app).value as? String, arabic ? "موسّع" : "Expanded")
            XCTAssertFalse(copyExists(arabic ? confusingArabic : confusing, in: app),
                           "Opening the policy does not restore the retired account-reading claim")
            let opened = element("discovery.searchPrivacy", app: app)
            reveal(opened, in: app)
            opened.tap()
            XCTAssertEqual(waitForObservation(timeout: 5) { !copyExists(remote, in: app) && !copyExists(separate, in: app) },
                           .completed, "Closing hides the full policy again")
            XCTAssertEqual(element("discovery.searchPrivacy", app: app).value as? String, arabic ? "مطوي" : "Collapsed")
            let searchAgain = app.buttons["discovery.search"]
            revealTowardTop(searchAgain, in: app)
            searchAgain.tap()
            let role = element("discovery.job.fixture-design", app: app)
            for _ in 0..<12 where !role.exists { app.swipeUp() }
            XCTAssertTrue(role.exists && role.label.contains("Interface designer")
                          && role.label.contains("Synthetic employer"),
                          "Search still returns the selected synthetic posting")
            XCTAssertTrue(app.tabBars.buttons[arabic ? "البحث" : "Search"].isSelected, "Search stays on the Search tab")
            XCTAssertEqual(app.state, .runningForeground)
            app.terminate()
        }
    }

    @MainActor
    private func copyExists(_ fragment: String, in app: XCUIApplication) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch.exists
    }

    @MainActor
    private func verifySearchResultEmployerDates(arabic: Bool) {
        let app = launch(largeText: true, languages: arabic ? "(ar)" : "(en)", discoveryDates: true)
        tab(arabic ? "البحث" : "Search", in: app)
        let search = app.buttons["discovery.search"]; reveal(search, in: app); search.tap()
        let posted = element("discovery.job.fixture-design", app: app)
        for _ in 0..<12 where !posted.exists { app.swipeUp() }
        XCTAssertTrue(posted.exists)
        XCTAssertTrue(posted.label.contains("Remote · eligible locations to confirm")
            && posted.label.contains(arabic ? "تاريخ النشر" : "Posted")
            && !posted.label.contains(arabic ? "آخر تحديث من جهة العمل" : "Employer updated"),
            "A provider publication date stays distinct from its later update, beside the full location")
        capture(arabic ? "search-posted-large-ar" : "search-posted-large-en", app: app)
        tapVisibleText(app.staticTexts["Interface designer"], in: app)
        let detailTitle = app.navigationBars[arabic ? "فرصة" : "Opportunity"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "The result opens its detail")
        let publishedDetail = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", arabic ? "تاريخ النشر" : "Published")).firstMatch
        for _ in 0..<15 where !publishedDetail.exists { app.swipeUp() }
        XCTAssertTrue(publishedDetail.exists,
            "The posting detail retains its employer publication date")
        detailTitle.buttons.firstMatch.tap()

        let updated = element("discovery.job.fixture-engineer", app: app)
        for _ in 0..<12 where !updated.exists { app.swipeUp() }
        XCTAssertTrue(updated.exists)
        XCTAssertTrue(updated.label.contains("Toronto, Canada")
            && updated.label.contains(arabic ? "آخر تحديث من جهة العمل" : "Employer updated")
            && !updated.label.contains(arabic ? "تاريخ النشر" : "Posted"),
            "An employer update stays an update and keeps the city")
        capture(arabic ? "search-updated-large-ar" : "search-updated-large-en", app: app)
        tapVisibleText(app.staticTexts["Software engineer"], in: app)
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "The updated result opens its detail")
        let updatedDetail = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", arabic ? "آخر تحديث من جهة العمل" : "Employer updated")).firstMatch
        for _ in 0..<15 where !updatedDetail.exists { app.swipeUp() }
        XCTAssertTrue(updatedDetail.exists,
            "The posting detail uses the same update evidence")
        detailTitle.buttons.firstMatch.tap()

        for (id, city) in [("fixture-no-date", "Jeddah"), ("fixture-invalid-date", "Riyadh")] {
            let row = element("discovery.job." + id, app: app)
            for _ in 0..<12 where !row.exists { app.swipeUp() }
            XCTAssertTrue(row.exists)
            XCTAssertTrue(row.label.contains(city) && !row.label.contains(arabic ? "تاريخ النشر" : "Posted")
                && !row.label.contains(arabic ? "آخر تحديث من جهة العمل" : "Employer updated"),
                "Missing or invalid employer dates add no invented date beside the city")
        }
        capture(arabic ? "search-undated-large-ar" : "search-undated-large-en", app: app)
        app.terminate()
    }

    @MainActor
    func testSearchResultEmployerDatesLargeTextEnglish() { verifySearchResultEmployerDates(arabic: false) }

    @MainActor
    func testSearchResultEmployerDatesLargeTextArabic() { verifySearchResultEmployerDates(arabic: true) }

    @MainActor
    private func verifyDiscoveryEmployerLabels(arabic: Bool) {
        let app = launch(languages: arabic ? "(ar)" : "(en)", discoveryDates: true, employerLabels: true)
        tab(arabic ? "البحث" : "Search", in: app)
        let search = app.buttons["discovery.search"]; reveal(search, in: app); search.tap()
        let startup = arabic ? "شركة ناشئة · وفق إعلان جهة العمل" : "Startup · employer posting"
        let government = arabic ? "جهة عمل حكومية · وفق إعلان جهة العمل" : "Government employer · employer posting"
        let detailTitle = app.navigationBars[arabic ? "فرصة" : "Opportunity"]
        for (id, label) in [
            ("fixture-design", startup),
            ("fixture-engineer", government)
        ] {
            let row = element("discovery.job." + id, app: app)
            reveal(row, in: app)
            XCTAssertTrue(row.label.contains(label), "The result speaks the employer's explicit posting evidence")
            capture("employer-type-\(arabic ? "ar" : "en")-\(id)-result", app: app)
            row.tap()
            XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "The labelled result opens its posting detail")
            let detail = element("discovery.detail.employerType", app: app)
            XCTAssertTrue(detail.exists && detail.label.contains(label), "The detail keeps the same bilingual evidence label")
            capture("employer-type-\(arabic ? "ar" : "en")-\(id)-detail", app: app)
            detailTitle.buttons.firstMatch.tap()
        }
        let clientsOnly = element("discovery.job.fixture-no-date", app: app)
        reveal(clientsOnly, in: app)
        XCTAssertFalse(clientsOnly.label.contains(startup) || clientsOnly.label.contains(government),
            "Government clients and startup founders cannot classify the employer")
        clientsOnly.tap()
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))
        XCTAssertFalse(element("discovery.detail.employerType", app: app).exists,
            "The unsupported posting has no employer-type label in detail")
        app.terminate()
    }

    @MainActor
    func testPostingAnalysisReadsEmployerTextInBothLanguages() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", discoveryDates: true, employerLabels: true)
            tab(arabic ? "البحث" : "Search", in: app)
            let search = app.buttons["discovery.search"]
            reveal(search, in: app); search.tap()
            let row = element("discovery.job.fixture-design", app: app)
            tapVisibleText(row, in: app)
            let analyze = app.buttons["discovery.analyzePosting"]
            reveal(analyze, in: app); analyze.tap()
            let headings = arabic ? ["مقتطفات من الإعلان", "أبرز التفاصيل المختارة على هذا الجهاز"] :
                ["Excerpts from the posting", "Highlights selected on this iPhone"]
            let header = app.staticTexts.matching(NSPredicate(format: "label IN %@", headings)).firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 20))
            XCTAssertTrue(app.staticTexts["We are a startup building accessible planning tools."].exists)
            capture("source-highlights-" + (arabic ? "ar" : "en"), app: app)
            app.terminate()
        }
    }

    @MainActor
    func testDiscoveryEmployerLabelsEnglish() { verifyDiscoveryEmployerLabels(arabic: false) }

    @MainActor
    func testDiscoveryEmployerLabelsArabic() { verifyDiscoveryEmployerLabels(arabic: true) }

    @MainActor
    func testDiscoverySaveFlowsIntoSavedAndApply() {
        let app = launch(); tab("Search", in: app)
        app.buttons["discovery.search"].tap()
        let role = element("discovery.job.fixture-design", app: app)
        reveal(role, in: app); role.tap()
        let save = app.buttons["discovery.saveOpportunity"]; reveal(save, in: app); save.tap()
        XCTAssertTrue(element("discovery.saved", app: app).waitForExistence(timeout: 5))
        capture("06-discovered-role-saved", app: app)
        tab("Saved", in: app)
        let saved = app.staticTexts["Interface designer"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()
        let openApply = app.buttons["saved.openApply"]
        XCTAssertTrue(openApply.waitForExistence(timeout: 5) && openApply.isHittable,
                      "Open the workspace from the top of the saved posting without scrolling past the excerpt")
        XCTAssertFalse(app.buttons["saved.followUp.draft"].exists, "A bookmark alone is not evidence of an application")
        openApply.tap()
        XCTAssertTrue(app.tabBars.buttons["Apply"].isSelected)
        let selectors = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "applications.select.local-"))
        XCTAssertEqual(selectors.count, 1, "The discovered role must have one selectable row in the application workspace")
        guard selectors.count == 1 else { return }
        let select = selectors.element
        reveal(select, in: app)
        XCTAssertTrue(select.label.hasPrefix("Interface designer at Synthetic employer, Location: "),
                      "The discovered role, employer and location must be announced in the actual application workspace")
        capture("07-discovery-to-application-workspace", app: app)
    }

    @MainActor
    func testSavedDiscoveryPostingExcerptSurvivesOfflineRelaunch() {
        let fixtureID = UUID().uuidString
        let app = launch(id: fixtureID)
        tab("Search", in: app)
        app.buttons["discovery.search"].tap()
        let role = element("discovery.job.fixture-design", app: app)
        reveal(role, in: app)
        role.tap()
        let save = app.buttons["discovery.saveOpportunity"]
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(element("discovery.saved", app: app).waitForExistence(timeout: 5))
        app.terminate()

        let relaunched = launch(id: fixtureID)
        tab("Saved", in: relaunched)
        let saved = relaunched.staticTexts["Interface designer"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(relaunched.navigationBars["Saved opportunity"].waitForExistence(timeout: 5))
        let excerpt = relaunched.staticTexts["saved.posting.excerpt"]
        reveal(excerpt, in: relaunched)
        XCTAssertEqual(excerpt.label, "Synthetic job for offline UI acceptance. Review an employer's actual requirements before applying.")
        XCTAssertTrue(relaunched.staticTexts["Saved posting excerpt"].exists)
        let source = element("saved.posting.source", app: relaunched)
        reveal(source, in: relaunched)
        XCTAssertTrue(source.exists)
        let checked = element("saved.posting.checked", app: relaunched)
        reveal(checked, in: relaunched)
        XCTAssertTrue(checked.exists)
        let link = element("saved.posting.open", app: relaunched)
        reveal(link, in: relaunched)
        XCTAssertEqual(link.label, "Open employer posting")
        capture("saved-posting-after-offline-relaunch", app: relaunched)
    }

    /// The posting is the SwiftUI link that owns this identifier. A button query
    /// can name a different XCTest element, or none, and its frame is not the control.
    @MainActor
    private func revealEmployerPosting(_ id: String, in app: XCUIApplication) {
        let identified = app.descendants(matching: .any).matching(identifier: id)
        let viewportLimit = contentViewport(in: app).height
        for _ in 0..<24 {
            if identified.count == 1 {
                let control = identified.element
                let viewport = contentViewport(in: app)
                let frame = control.frame
                let finite = frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite && frame.height.isFinite
                    && frame.width >= 44 && frame.height >= 44 && frame.height < app.frame.height
                if control.isHittable && finite && employerPostingVisible(frame, in: viewport) { return }
                if finite {
                    let anchor = frame.height > viewport.height ? frame.minY : frame.midY
                    let reference = frame.height > viewport.height ? viewport.minY + 12 : viewport.midY
                    scrollReview(by: anchor - reference, in: viewport, on: app)
                    continue
                }
            } else if identified.count > 1 {
                break
            }
            app.swipeUp()
        }
        capture("employer-posting-not-reachable", app: app)
        print(app.debugDescription)
        let observed = identified.count == 1 ? "\(identified.element.elementType) \(identified.element.frame)" : "count \(identified.count)"
        XCTFail("Expected one employer link inside the visible review, not a button-query frame: \(id) \(observed) viewport \(viewportLimit)")
    }

    private func employerPostingVisible(_ frame: CGRect, in viewport: CGRect) -> Bool {
        if frame.height <= viewport.height {
            return frame.minY >= viewport.minY && frame.maxY <= viewport.maxY
        }
        let visible = frame.intersection(viewport)
        return visible.height >= 44 && frame.minY >= viewport.minY - 1 && frame.minY <= viewport.minY + 24
    }

    @MainActor
    private func scrollReview(by offset: CGFloat, in viewport: CGRect, on app: XCUIApplication) {
        let distance = min(180, viewport.height * 0.36, max(24, abs(offset)))
        let half = (offset < 0 ? -distance : distance) / 2
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let from = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + half))
        let to = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY - half))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    @MainActor
    func testManualSearchReviewShowsPrivateAppliedMarkOnlyOnThatPosting() {
        let app = launch()
        tab("Search", in: app)
        app.buttons["discovery.search"].tap()
        let designer = element("discovery.job.fixture-design", app: app)
        reveal(designer, in: app)
        designer.tap()
        let save = app.buttons["discovery.saveOpportunity"]
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(element("discovery.saved", app: app).waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        tab("Saved", in: app)
        app.staticTexts["Interface designer"].tap()
        let edit = app.buttons["record.edit"]
        reveal(edit, in: app)
        edit.tap()
        element("record.stage", app: app).tap()
        chooseMenu("Applied", in: app)
        app.buttons["record.save"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))

        tab("Search", in: app)
        let entry = app.buttons["discovery.currentSearchApply"]
        reveal(entry, in: app)
        entry.tap()
        let prior = app.staticTexts["discovery.currentSearchApply.prior"]
        reveal(prior, in: app)
        XCTAssertEqual(prior.label, "1 already applied or attempted")
        for (identifier, hasHistory) in [("fixture-design", true), ("fixture-engineer", false)] {
            let linkID = "discovery.currentSearchApply.employer." + identifier
            revealEmployerPosting(linkID, in: app)
            XCTAssertEqual(element(linkID, app: app).label.contains("Previous application or attempt"), hasHistory)
        }
        app.terminate()
    }

    @MainActor
    func testDiscoverySharePreviewKeepsThePublicPostingOnly() {
        let summary = "Synthetic job for offline UI acceptance. Review an employer's actual requirements before applying."
        let address = "https://jobs.lever.co/career-fixture/11111111-1111-4111-8111-111111111111"
        let lines = ["Interface designer", "Synthetic employer", "Synthetic employer"]
        for (language, largeText) in [("en", false), ("ar", false), ("en", true), ("ar", true)] {
            let arabic = language == "ar"
            let app = launch(largeText: largeText, languages: arabic ? "(ar)" : "(en)")
            tab(arabic ? "البحث" : "Search", in: app)
            app.buttons["discovery.search"].tap()
            let role = element("discovery.job.fixture-design", app: app)
            if largeText { tapVisibleText(role, in: app) } else { reveal(role, in: app); role.tap() }
            let detail = arabic ? "فرصة" : "Opportunity"
            XCTAssertTrue(app.navigationBars[detail].waitForExistence(timeout: 5), "Discovery detail opens the synthetic posting")
            let postingSummary = app.staticTexts[summary]
            for _ in 0..<10 where !postingSummary.exists { app.swipeUp() }
            XCTAssertEqual(postingSummary.label, summary, "The posting summary stays on the detail")
            let link = element("discovery.externalPosting", app: app)
            reveal(link, in: app)
            XCTAssertTrue(link.exists && link.isHittable && link.frame.height >= 44, "The employer posting is a link at least 44 points high")
            let share = app.buttons[arabic ? "مشاركة الوظيفة مع صديق" : "Share job with a friend"]
            reveal(share, in: app)
            share.tap()
            for (index, line) in lines.enumerated() {
                let text = app.staticTexts["jobShare.line.\(index)"]
                reveal(text, in: app)
                XCTAssertEqual(text.label, line)
                XCTAssertFalse(text.label.contains(summary), "The public line does not include the posting summary")
            }
            let url = app.staticTexts["jobShare.url"]
            reveal(url, in: app)
            XCTAssertEqual(url.label, address)
            XCTAssertFalse(url.label.contains(summary), "The public URL does not include the posting summary")
            XCTAssertLessThanOrEqual(url.frame.width, app.frame.width, "The public URL stays inside the screen")
            XCTAssertTrue(app.buttons["jobShare.send"].exists)
            XCTAssertEqual(app.links.matching(NSPredicate(format: "identifier == %@", "jobShare.send")).count, 0,
                           "Share stays a button and is not a second destination")
            XCTAssertEqual(app.state, .runningForeground, "The employer link and Share are not activated")
            app.terminate()
        }
    }

    @MainActor
    func testSparseSearchAdPlacementAndDailyLimitOffline() {
        let id = UUID().uuidString
        let app = launch(id: id, currentSearchApply: "full", syntheticSearchAd: true)
        tab("Search", in: app)
        app.buttons["discovery.search"].tap()
        let ad = element("discovery.ad.inline", app: app)
        reveal(ad, in: app)
        let sixth = element("discovery.job.fixture-bulk-6", app: app)
        let seventh = element("discovery.job.fixture-bulk-7", app: app)
        XCTAssertTrue(sixth.exists && seventh.exists)
        XCTAssertLessThanOrEqual(sixth.frame.maxY, ad.frame.minY + 2)
        XCTAssertLessThanOrEqual(ad.frame.maxY, seventh.frame.minY + 2)
        XCTAssertLessThan(ad.frame.height, 160, "The ad should remain a compact list card")
        XCTAssertLessThan(ad.frame.maxY, app.tabBars.firstMatch.frame.minY - 8)
        XCTAssertEqual(app.staticTexts["discovery.ad.label"].label, "Ad")
        XCTAssertGreaterThanOrEqual(app.buttons["discovery.ad.report"].frame.width, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["discovery.ad.report"].frame.height, 44)
        let beforeTap = ad.frame
        app.buttons["discovery.ad.open"].tap()
        XCTAssertEqual(element("discovery.ad.actions", app: app).label, "opened",
                       "The creative tap must fire only its own action")
        XCTAssertTrue(ad.exists && app.buttons["discovery.ad.open"].isHittable)
        XCTAssertEqual(ad.frame.minY, beforeTap.minY, accuracy: 2, "An impression must not remove or move the card")
        app.buttons["discovery.ad.report"].tap()
        XCTAssertEqual(element("discovery.ad.actions", app: app).label, "opened,reported",
                       "The report tap must fire only its own action once")
        capture("search-inline-ad-en", app: app)

        reveal(seventh, in: app)
        seventh.tap()
        let detail = app.navigationBars["Opportunity"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        detail.buttons.firstMatch.tap()
        reveal(ad, in: app)
        XCTAssertTrue(ad.exists, "The same results can still show their banner after returning from a job")

        top(app)
        revealTowardTop(app.buttons["discovery.search"], in: app)
        app.buttons["discovery.search"].tap()
        reveal(element("discovery.job.fixture-bulk-7", app: app), in: app)
        reveal(ad, in: app)
        XCTAssertTrue(ad.exists, "A second deliberate Search can use another daily impression")
        app.terminate()

        let relaunched = launch(id: id, currentSearchApply: "full", syntheticSearchAd: true)
        tab("Search", in: relaunched)
        relaunched.buttons["discovery.search"].tap()
        reveal(element("discovery.job.fixture-bulk-7", app: relaunched), in: relaunched)
        let thirdAd = element("discovery.ad.inline", app: relaunched)
        reveal(thirdAd, in: relaunched)
        XCTAssertTrue(thirdAd.exists, "A fresh Search after relaunch can use a third impression")
        for impression in 4...6 {
            top(relaunched)
            let search = relaunched.buttons["discovery.search"]
            revealTowardTop(search, in: relaunched)
            search.tap()
            let seventhJob = element("discovery.job.fixture-bulk-7", app: relaunched)
            reveal(seventhJob, in: relaunched)
            XCTAssertTrue(seventhJob.exists)
            if impression <= 5 {
                reveal(thirdAd, in: relaunched)
                XCTAssertTrue(thirdAd.exists, "Search \(impression) can show a banner")
            } else {
                XCTAssertFalse(thirdAd.exists, "A sixth Search still shows jobs and the five-ad cap hides the banner")
            }
        }
        relaunched.terminate()

        let empty = launch(currentSearchApply: "full")
        tab("Search", in: empty)
        empty.buttons["discovery.search"].tap()
        let emptySeventh = element("discovery.job.fixture-bulk-7", app: empty)
        reveal(emptySeventh, in: empty)
        XCTAssertFalse(element("discovery.ad.inline", app: empty).exists)
        let emptySixth = element("discovery.job.fixture-bulk-6", app: empty)
        XCTAssertTrue(emptySixth.exists)
        XCTAssertLessThan(emptySeventh.frame.minY - emptySixth.frame.maxY, 24,
                          "No inventory should leave no spacer between jobs")
        empty.terminate()
    }

    @MainActor
    func testSparseSearchAdArabicLabelOffline() {
        let app = launch(languages: "(ar)", currentSearchApply: "full", syntheticSearchAd: true)
        tab("البحث", in: app)
        app.buttons["discovery.search"].tap()
        let ad = element("discovery.ad.inline", app: app)
        reveal(ad, in: app)
        XCTAssertEqual(app.staticTexts["discovery.ad.label"].label, "إعلان")
        XCTAssertTrue(app.buttons["discovery.ad.report"].exists)
        XCTAssertGreaterThanOrEqual(app.buttons["discovery.ad.report"].frame.height, 44)
        capture("search-inline-ad-ar", app: app)
        app.terminate()
    }

    /// Uses the published privacy message with a Google demo ad unit on an isolated simulator.
    @MainActor
    func testPublishedConsentAllowsDeclineAndReopeningChoices() throws {
        guard ProcessInfo.processInfo.environment["CAREER_RUN_ADMOB_EEA"] == "1" else {
            throw XCTSkip("Run with the publisher app ID, Google's demo unit and UMP test geography")
        }
        let app = launch(currentSearchApply: "full", adMobDemo: true)
        let declineButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Do not consent"))
        guard declineButtons.firstMatch.waitForExistence(timeout: 30) else {
            capture("consent-first-screen", app: app)
            XCTFail("The published first screen must offer Do not consent. " + app.debugDescription)
            return
        }
        XCTAssertTrue(app.buttons["Consent"].exists)
        // iOS 27 can expose the same UMP web dialog twice in its accessibility tree.
        let decline = declineButtons.element(boundBy: max(0, declineButtons.count - 1))
        XCTAssertTrue(decline.isHittable)
        decline.tap()
        XCTAssertTrue(decline.waitForNonExistence(timeout: 8))
        tab("Settings", in: app)
        let privacy = app.buttons["settings.privacy"]
        reveal(privacy, in: app)
        privacy.tap()
        let options = app.buttons["settings.adPrivacyChoices"]
        reveal(options, in: app)
        options.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 12))
        capture("reopened-privacy-choices", app: app)
    }

    /// Opt-in, networked SDK smoke test. The ordinary acceptance suite remains
    /// fully offline and never requests a Google ad or uses publisher IDs.
    @MainActor
    func testAdMobDemoBannerAndArabicReportForm() throws {
        guard ProcessInfo.processInfo.environment["CAREER_RUN_ADMOB_DEMO"] == "1" else {
            throw XCTSkip("Run explicitly with CAREER_RUN_ADMOB_DEMO=1 and Google's demo unit")
        }
        let app = launch(languages: "(ar)", currentSearchApply: "full", adMobDemo: true)
        tab("البحث", in: app)
        app.buttons["discovery.search"].tap()
        // SwiftUI List creates the inline row only when its neighboring jobs
        // approach the viewport; wait for inventory with that region visible.
        reveal(element("discovery.job.fixture-bulk-7", app: app), in: app)
        let ad = element("discovery.ad.inline", app: app)
        XCTAssertTrue(ad.waitForExistence(timeout: 45), "A loaded Google demo creative should insert the row")
        reveal(ad, in: app)
        XCTAssertEqual(app.staticTexts["discovery.ad.label"].label, "إعلان")
        XCTAssertLessThan(ad.frame.height, 160)
        capture("admob-demo-ar", app: app)
        app.buttons["discovery.ad.report"].tap()
        XCTAssertTrue(app.staticTexts["الإبلاغ عن إعلان أو قائمة تسوّق"].waitForExistence(timeout: 30),
                      "The Report button must open Google's localized form inside the app")
        capture("admob-report-ar", app: app)
        app.terminate()
    }

    @MainActor
    func testDiscoveryFirstSaveFocusesTranslatedFeedbackOnce() {
        let cases = [
            ("(en)", "Search", "Opportunity", "Opportunity saved on this phone.", "Saved for application review"),
            ("(ar)", "البحث", "فرصة", "حُفظت الفرصة على هذا الهاتف.", "محفوظة لمراجعة التقديم")
        ]
        for (language, tabName, detailTitle, feedback, status) in cases {
            let app = launch(languages: language)
            tab(tabName, in: app)
            app.buttons["discovery.search"].tap()
            let role = element("discovery.job.fixture-design", app: app)
            reveal(role, in: app); role.tap()
            let save = app.buttons["discovery.saveOpportunity"]
            reveal(save, in: app)
            XCTAssertTrue(save.isHittable, "The first save starts as a button")
            save.tap()
            let saved = element("discovery.saved", app: app)
            let spoken = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                saved.exists && saved.label == feedback && !app.buttons["discovery.saveOpportunity"].exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [spoken], timeout: 5), .completed,
                           "First save moves the result onto the static status that replaced the button")
            XCTAssertEqual(app.staticTexts.matching(identifier: "discovery.saved").count, 1)
            XCTAssertFalse(app.staticTexts.matching(identifier: "discovery.saveFeedback").firstMatch.exists,
                           "The visible feedback must not become a second spoken element")
            app.navigationBars[detailTitle].buttons.firstMatch.tap()
            let returned = element("discovery.job.fixture-design", app: app)
            reveal(returned, in: app)
            XCTAssertTrue(returned.waitForExistence(timeout: 5))
            returned.tap()
            let again = element("discovery.saved", app: app)
            let stable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                again.exists && again.label == status && !app.buttons["discovery.saveOpportunity"].exists
                    && !app.staticTexts.matching(identifier: "discovery.saveFeedback").firstMatch.exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [stable], timeout: 5), .completed,
                           "Opening the saved role again keeps the status and does not repeat the save result")
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchAutoApplyShowsEntireOfflineManualSet() {
        for (language, largeText) in [("(en)", false), ("(ar)", false), ("(en)", true)] {
            let app = launch(largeText: largeText, availability: "disabled", languages: language, discoverySupport: true)
            tab(language == "(ar)" ? "البحث" : "Search", in: app)
            app.buttons["discovery.search"].tap()
            let entry = app.buttons["discovery.currentSearchApply"]
            reveal(entry, in: app)
            XCTAssertTrue(entry.exists && entry.isHittable)
            XCTAssertTrue(entry.label.contains(language == "(ar)" ? "مراجعة النتائج الحالية" : "Review current results"),
                          "An inactive provider must offer a truthful results review")
            entry.tap()
            let count = app.staticTexts["discovery.currentSearchApply.manual"]
            reveal(count, in: app)
            XCTAssertTrue(count.exists)
            XCTAssertTrue(count.label.contains("2"), "Both supported postings need employer links when the connected provider is inactive")
            let supported = app.staticTexts["discovery.currentSearchApply.supported"]
            reveal(supported, in: app)
            XCTAssertTrue(supported.exists && supported.label.contains("0"), "Posting support cannot override inactive workspace submission")
            XCTAssertFalse(element("discovery.currentSearchApply.profileCV", app: app).exists,
                           "Opening links on employer websites does not attach a profile CV")
            revealEmployerPosting("discovery.currentSearchApply.employer.fixture-design", in: app)
            revealEmployerPosting("discovery.currentSearchApply.employer.fixture-engineer", in: app)
            XCTAssertFalse(app.buttons["discovery.currentSearchApply.prepare"].exists,
                           "An inactive provider cannot present a submit or prepare action")
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchReviewKeepsNativeTabsInDarkEnglishAndArabic() {
        for (language, searchTab, settingsTab, savedTab, heading, screenshot) in [
            ("(en)", "Search", "Settings", "Saved", "Review this search", "current-search-review-dark-en"),
            ("(ar)", "البحث", "الإعدادات", "المحفوظات", "مراجعة نتائج هذا البحث", "current-search-review-dark-ar")
        ] {
            let app = launch(languages: language, currentSearchApply: "full")
            tab(settingsTab, in: app)
            let dark = app.buttons["settings.appearance.dark"]
            reveal(dark, in: app)
            dark.tap()
            XCTAssertTrue(dark.isSelected)
            tab(searchTab, in: app)
            app.buttons["discovery.search"].tap()
            let entry = app.buttons["discovery.currentSearchApply"]
            reveal(entry, in: app)
            entry.tap()
            XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 15))
            let total = app.staticTexts["discovery.currentSearchApply.results"]
            XCTAssertTrue(total.exists)
            let totalLabel = total.label
            let expected = language == "(ar)" ? "٢٥" : "25"
            let numbers = totalLabel.split(whereSeparator: { !$0.isNumber }).map(String.init)
            if numbers != [expected] { capture(screenshot + "-count", app: app) }
            XCTAssertEqual(numbers, [expected], "The accessible count in “\(totalLabel)” must include every page exactly once in this locale")
            let supported = app.staticTexts["discovery.currentSearchApply.supported"]
            XCTAssertEqual(total.frame.height, supported.frame.height, accuracy: 2)
            XCTAssertEqual(total.frame.midY, supported.frame.midY, accuracy: 2)
            XCTAssertEqual(total.frame.midX > supported.frame.midX, language == "(ar)")
            let search = app.tabBars.buttons[searchTab]
            XCTAssertTrue(search.exists && search.isSelected && search.isHittable,
                          "The actual Search tab must remain usable under the review destination")
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            XCTAssertFalse(prepare.isEnabled, "No search review may prepare before explicit consent")
            let profileCV = element("discovery.currentSearchApply.profileCV", app: app)
            reveal(profileCV, in: app)
            XCTAssertTrue(profileCV.label.contains("CV-A.pdf"))
            XCTAssertTrue(profileCV.label.contains(language == "(ar)" ? "تحقّق من نسخة من تطبيق «الملفات»" : "Verify a copy from Files"))
            app.swipeDown(velocity: .fast)
            capture(screenshot, app: app)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            let barTop = app.tabBars.firstMatch.frame.minY
            for _ in 0..<6 where consent.frame.maxY > barTop - 8 { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(consent.isHittable)
            XCTAssertLessThanOrEqual(consent.frame.maxY, barTop - 8, "The entire consent control must be readable above the tabs before deciding")
            consent.coordinate(withNormalizedOffset: CGVector(dx: language == "(ar)" ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertEqual(consent.value as? String, "1")
            reveal(prepare, in: app)
            XCTAssertTrue(prepare.isEnabled, "The primary action needs explicit set consent")
            let tabBar = app.tabBars.firstMatch
            for _ in 0..<6 where prepare.frame.maxY > tabBar.frame.minY - 8 {
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(prepare.isHittable)
            XCTAssertLessThanOrEqual(prepare.frame.maxY, tabBar.frame.minY - 8,
                                     "The complete action must clear the floating tab bar")
            capture(language == "(ar)" ? "current-search-review-action-dark-ar" : "current-search-review-action-dark-en", app: app)
            tab(savedTab, in: app)
            tab(searchTab, in: app)
            XCTAssertTrue(app.staticTexts[heading].exists,
                          "Returning to Search must retain the same frozen review destination")
            XCTAssertFalse(app.buttons["application.review.submit"].exists,
                           "Switching tabs cannot open or approve an application batch")
            let navigationButtons = app.navigationBars.buttons
            XCTAssertEqual(navigationButtons.count, 1, "The pushed review has one native back control")
            navigationButtons.firstMatch.tap()
            let searchScreen = app.navigationBars[language == "(ar)" ? "البحث عن وظائف" : "Search jobs"]
            XCTAssertTrue(searchScreen.waitForExistence(timeout: 6),
                          "Back must return to the original search. \(app.navigationBars.debugDescription)")
            top(app)
            let searchAgain = app.buttons["discovery.search"]
            reveal(searchAgain, in: app)
            XCTAssertTrue(searchAgain.isHittable)
            XCTAssertTrue(app.tabBars.buttons[searchTab].isSelected)
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchReviewUsesOneMetricColumnAtLargestTextInSystemAppearance() {
        for (language, tabTitle, fullScope) in [
            ("en", "Search", "All roles · Any location · Any work arrangement"),
            ("ar", "البحث", "جميع الوظائف · أي موقع · أي نمط عمل")
        ] {
            let app = launch(largeText: true, languages: "(\(language))", currentSearchApply: "full")
            tab(tabTitle, in: app)
            let search = app.buttons["discovery.search"]
            reveal(search, in: app)
            search.tap()
            let entry = app.buttons["discovery.currentSearchApply"]
            reveal(entry, in: app)
            entry.tap()
            let results = app.staticTexts["discovery.currentSearchApply.results"]
            let supported = app.staticTexts["discovery.currentSearchApply.supported"]
            XCTAssertTrue(results.waitForExistence(timeout: 15) && supported.exists)
            XCTAssertLessThan(abs(results.frame.midX - supported.frame.midX), 24,
                              "Accessibility text sizes should show metric cards in one column")
            XCTAssertGreaterThan(supported.frame.minY, results.frame.minY)
            XCTAssertTrue(app.tabBars.buttons[tabTitle].isSelected)
            let tabTop = app.tabBars.firstMatch.frame.minY
            print("Search review arrival \(language): results \(results.frame), tab bar y=\(tabTop)")
            capture("current-search-review-system-largest-\(language)", app: app)
            XCTAssertLessThanOrEqual(results.frame.maxY, tabTop, "The result count must be readable before scrolling")
            XCTAssertTrue(app.staticTexts[fullScope].exists, "The accessibility label must describe the complete search scope")
            app.terminate()
        }
    }

    @MainActor
    private func openSyntheticCurrentSearchApply(_ mode: String, arabic: Bool = false, expectedCount: Int = 25) -> XCUIApplication {
        let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: mode)
        tab(arabic ? "البحث" : "Search", in: app)
        let search = app.buttons["discovery.search"]
        reveal(search, in: app); search.tap()
        let entry = app.buttons["discovery.currentSearchApply"]
        reveal(entry, in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 10) && entry.isHittable)
        XCTAssertTrue(entry.label.contains(arabic ? "التقديم التلقائي على نتائج البحث الحالي" : "Auto Apply to current results"))
        entry.tap()
        let count = app.staticTexts["discovery.currentSearchApply.manual"]
        XCTAssertTrue(count.waitForExistence(timeout: 15), "The result metrics must load before review")
        let results = app.staticTexts["discovery.currentSearchApply.results"]
        let expected = expectedCount.formatted(.number.locale(Locale(identifier: arabic ? "ar@numbers=arab" : "en")))
        XCTAssertTrue(results.exists)
        let displayedCounts = results.label.split(whereSeparator: { !$0.isNumber }).map(String.init)
        XCTAssertEqual(displayedCounts, [expected], "The \(mode) fixture must show exactly \(expected) results")
        return app
    }

    @MainActor
    private func enableSyntheticApproval(_ control: XCUIElement, in app: XCUIApplication, swipes: Int = 10) {
        reveal(control, in: app, swipes: swipes)
        XCTAssertTrue(control.isHittable)
        // A SwiftUI Toggle's accessibility frame includes its long label. Tap
        // the visible switch itself, rather than the label's center point.
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(control.value as? String, "1")
    }

    private func assertPreparationCount(_ expected: Int, button: XCUIElement, arabic: Bool = false,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let label = button.label
        let expectedCount = expected.formatted(.number.locale(Locale(identifier: arabic ? "ar@numbers=arab" : "en")))
        let numbers = label.split(whereSeparator: { !$0.isNumber }).map(String.init)
        XCTAssertEqual(numbers, [expectedCount], "Prepare must show the next batch size in “\(label)”",
                       file: file, line: line)
    }

    @MainActor
    func testReviewChoicesIdentifyTheJobBeforeExpansion() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("full", arabic: arabic)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            prepare.tap()
            XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 20))
            let caption = arabic ? "خيارات التقديم" : "Application choices"
            let choices = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", caption)).firstMatch
            reveal(choices, in: app)
            XCTAssertTrue(choices.isHittable)
            XCTAssertTrue(choices.label.contains("Synthetic role") && choices.label.contains("Synthetic employer"),
                          "The collapsed choices control must identify which job receives these answers. Observed: \(choices.label)")
            let jobContext = String(choices.label.dropFirst(caption.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ·"))
            choices.tap()
            let consentField = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                               "application.review.consentStore.", jobContext)).firstMatch
            reveal(consentField, in: app)
            XCTAssertTrue(consentField.isHittable, "The expanded consent control must belong to the advertised job")
            app.terminate()
        }
    }

    @MainActor
    func testReviewRequiresNewConsentWhenAnotherJobBecomesEligible() {
        let app = openSyntheticCurrentSearchApply("cooldown-review", expectedCount: 2)
        enableSyntheticApproval(app.switches["discovery.currentSearchApply.consent"], in: app)
        let prepare = app.buttons["discovery.currentSearchApply.prepare"]
        reveal(prepare, in: app)
        prepare.tap()
        XCTAssertTrue(app.navigationBars["Review applications"].waitForExistence(timeout: 15))
        let approve = app.switches["application.review.approval"]
        let submit = app.buttons["application.review.submit"]
        reveal(approve, in: app, swipes: 25)
        enableSyntheticApproval(approve, in: app)
        reveal(submit, in: app)
        XCTAssertTrue(submit.isEnabled && submit.label.contains("1"), "The visible approval covers the first job")
        XCTAssertEqual(waitForObservation(timeout: 90) {
            submit.exists && submit.label.contains("2") && !submit.isEnabled
        }, .completed, "The same open review updates at the retry deadline and requires fresh consent")
        XCTAssertNotEqual(approve.value as? String, "1")
        enableSyntheticApproval(approve, in: app)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testPrefilledChoiceEditorMatchesShownReviewInEnglishAndArabic() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "prefilled-review")
            let continueReview = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "متابعة مراجعة" : "Continue review", "Synthetic role 01")).firstMatch
            func openReview() {
                tab(arabic ? "التقديم" : "Apply", in: app)
                reveal(continueReview, in: app)
                XCTAssertTrue(continueReview.isEnabled, "The isolated review must be available without Search consent")
                continueReview.tap()
                XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 20))
            }
            openReview()
            let shown = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Shown message")).firstMatch
            reveal(shown, in: app)
            XCTAssertTrue(shown.exists, "The synthetic review shows the server's message")
            let permission = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "إذن استخدام بيانات التقديم" : "Application data permission", arabic ? "نعم" : "Yes")).firstMatch
            reveal(permission, in: app)
            XCTAssertTrue(permission.exists, "The review displays the prefilled data permission")
            let contactChoice = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "فرص مستقبلية" : "Future opportunities", arabic ? "لا" : "No")).firstMatch
            reveal(contactChoice, in: app)
            XCTAssertTrue(contactChoice.exists, "The review displays the prefilled future-contact choice")
            let choices = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@",
                arabic ? "خيارات التقديم" : "Application choices")).firstMatch
            reveal(choices, in: app); choices.tap()
            let message = app.descendants(matching: .any)["application.review.message.synthetic-job-1"]
            reveal(message, in: app)
            XCTAssertEqual(message.value as? String, "Shown message")
            let storePermission = app.buttons["application.review.consentStore.synthetic-job-1"]
            reveal(storePermission, in: app)
            XCTAssertTrue(storePermission.staticTexts[arabic ? "أوافق" : "I agree"].exists,
                          "The editor must start with the displayed data permission")
            let futureContact = app.buttons["application.review.consentMarketing.synthetic-job-1"]
            reveal(futureContact, in: app)
            XCTAssertTrue(futureContact.staticTexts[arabic ? "لا" : "No"].exists,
                          "The editor must start with the displayed future-contact choice")
            let clearMessage = app.buttons["application.review.clearMessage.synthetic-job-1"]
            replace(message, with: "Updated message", in: app, clearWith: clearMessage)
            finishTyping(in: app, layoutSnapshot: arabic ? "application-review-keyboard-ar" : "application-review-keyboard-en")
            let yes = arabic ? "نعم" : "Yes"
            reveal(futureContact, in: app)
            futureContact.tap()
            let yesChoice = app.buttons.matching(NSPredicate(format: "label == %@", yes)).element
            XCTAssertTrue(yesChoice.waitForExistence(timeout: 5))
            yesChoice.tap()
            XCTAssertTrue(futureContact.staticTexts[yes].exists)

            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
            app.terminate()
            app.launch()
            openReview()
            let update = app.buttons["application.review.updateChoices"]
            guard update.waitForExistence(timeout: 5), update.isHittable else {
                captureObservation("application-review-edits-after-restart-missing", app: app,
                                   details: "Reopened the exact unapproved review after backgrounding and relaunching.")
                return XCTFail("A reopened review must restore the locally edited choices and offer Update.")
            }
            reveal(choices, in: app)
            if !message.exists { choices.tap() }
            reveal(message, in: app)
            XCTAssertEqual(message.value as? String, "Updated message")
            reveal(futureContact, in: app)
            XCTAssertTrue(futureContact.staticTexts[yes].exists, "The employer-specific choice must survive the restart")
            let approval = app.switches["application.review.approval"]
            reveal(approval, in: app)
            XCTAssertEqual(approval.value as? String, "0")
            XCTAssertFalse(approval.isEnabled, "Local edits must be reviewed again before approval is available")
            capture("application-review-edits-restored-\(arabic ? "ar" : "en")", app: app)
            update.tap()
            XCTAssertEqual(waitForObservation(timeout: 20) { !update.exists }, .completed,
                           "A new review must replace the edited choice state before checking its summary")
            let updated = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Updated message")).firstMatch
            revealTowardTop(updated, in: app, swipes: 8)
            XCTAssertTrue(updated.exists && updated.isHittable,
                          "Updating a synthetic review shows the edited message in the actual review summary")
            reveal(choices, in: app)
            if !message.exists { choices.tap() }
            XCTAssertEqual(message.value as? String, "Updated message")
            app.terminate()
        }
    }

    @MainActor
    func testReviewNeedingAnswersReopensAfterRelaunchWithoutApproval() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "reopen-required-review")
            let language = arabic ? "ar" : "en"
            let no = arabic ? "لا" : "No"
            let number = arabic ? "١" : "1"
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "متابعة مراجعة" : "Continue review", "Synthetic role 01")).firstMatch
            tab(arabic ? "التقديم" : "Apply", in: app)
            reveal(saved, in: app)
            guard saved.exists && saved.label.contains(arabic ? "وظائف تحتاج إلى إجابات" : "Jobs needing answers") else {
                return XCTFail("The exact review must be listed with its unanswered job")
            }
            capture("answers-needed-in-apply-\(language)", app: app)
            saved.tap()
            XCTAssertTrue(review.waitForExistence(timeout: 15))
            let choice = app.buttons["application.review.consentMarketing.synthetic-job-1"]
            reveal(choice, in: app)
            XCTAssertTrue(choice.staticTexts[arabic ? "لم تُحدَّد إجابة" : "Not answered"].exists)
            choice.tap()
            let noChoice = app.buttons.matching(NSPredicate(format: "label == %@", no)).element
            XCTAssertTrue(noChoice.waitForExistence(timeout: 5))
            noChoice.tap()
            XCTAssertTrue(choice.staticTexts[no].exists)
            let update = app.buttons["application.review.updateChoices"]
            XCTAssertTrue(update.waitForExistence(timeout: 5) && update.isHittable)

            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
            app.terminate()
            app.launch()
            tab(arabic ? "المحادثة" : "Chat", in: app)
            sendChatCommand(arabic ? "أكمل مراجعة طلباتي" : "Continue my application review", in: app)
            XCTAssertTrue(review.waitForExistence(timeout: 15), "Chat should reopen the same review with zero ready jobs")
            reveal(choice, in: app)
            XCTAssertTrue(choice.staticTexts[no].exists, "The exact employer answer must survive relaunch")
            XCTAssertTrue(update.exists && update.isHittable)
            let approval = app.switches["application.review.approval"]
            reveal(approval, in: app)
            XCTAssertFalse(approval.isEnabled)
            capture("answers-needed-restored-\(language)", app: app)
            update.tap()

            XCTAssertEqual(waitForObservation(timeout: 20) { !update.exists }, .completed)
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app)
            XCTAssertTrue(submit.exists && submit.label.contains(number), "Updating the answer prepares exactly one job")
            XCTAssertFalse(submit.isEnabled)
            reveal(approval, in: app)
            XCTAssertEqual(approval.value as? String, "0")
            capture("answers-needed-ready-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchCVRereviewClearsChoicesAndKeepsTheSameJob() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("cv-rereview", arabic: arabic, expectedCount: 1)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            XCTAssertTrue(prepare.isEnabled)
            prepare.tap()
            XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 20))
            let oldAnswer = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Old CV-A answer")).firstMatch
            reveal(oldAnswer, in: app)
            XCTAssertTrue(hasVisibleHittableFrame(oldAnswer, in: app), "The first review shows the original answer")
            let oldDetails = element("application.details.review.synthetic-plan-1.synthetic-job-1", app: app)
            reveal(oldDetails, in: app)
            oldDetails.tap()
            let oldCV = element("application.details.review.synthetic-plan-1.synthetic-job-1.resume", app: app)
            XCTAssertTrue(oldCV.label.contains("CV-A.pdf"), "The first review must show the original CV")
            let replaceCV = app.buttons["acceptance.replaceCV"]
            revealTowardTop(replaceCV, in: app)
            replaceCV.tap()
            let rereview = app.buttons["discovery.currentSearchApply.rereview"]
            XCTAssertTrue(rereview.waitForExistence(timeout: 20), "Saving CV-B must keep the same current-search batch available")
            reveal(rereview, in: app)
            rereview.tap()
            let continueReview = app.buttons["discovery.currentSearchApply.rereview.continue"]
            XCTAssertTrue(continueReview.waitForExistence(timeout: 5))
            let batchTitle = arabic ? "مراجعة هذه الدفعة" : "Review this batch"
            let heading = app.navigationBars[batchTitle].staticTexts[batchTitle]
            XCTAssertTrue(heading.exists, "The sheet needs a visible review heading")
            XCTAssertGreaterThan(heading.frame.width, continueReview.frame.width,
                                 "The next action must leave room for the review heading")
            XCTAssertEqual(continueReview.label, batchTitle)
            XCTAssertFalse(continueReview.isEnabled, "The old preparation consent cannot carry across CV replacement")
            let newMessage = element("discovery.currentSearchApply.rereview.message.synthetic-job-1", app: app)
            reveal(newMessage, in: app)
            XCTAssertEqual(newMessage.value as? String, "", "The old answer must be cleared")
            let storePermission = app.buttons["discovery.currentSearchApply.rereview.consentStore.synthetic-job-1"]
            reveal(storePermission, in: app)
            XCTAssertTrue(storePermission.staticTexts[arabic ? "لم تُحدَّد إجابة" : "Not answered"].exists)
            let futureContact = app.buttons["discovery.currentSearchApply.rereview.consentMarketing.synthetic-job-1"]
            reveal(futureContact, in: app)
            XCTAssertTrue(futureContact.staticTexts[arabic ? "لم تُحدَّد إجابة" : "Not answered"].exists)
            replace(newMessage, with: "New CV-B answer", in: app)
            finishTyping(in: app, layoutSnapshot: arabic ? "cv-replacement-review-keyboard-ar" : "cv-replacement-review-keyboard-en")
            reveal(storePermission, in: app)
            storePermission.tap(); chooseMenu(arabic ? "أوافق" : "I agree", in: app)
            reveal(futureContact, in: app)
            futureContact.tap(); chooseMenu(arabic ? "لا" : "No", in: app)
            XCTAssertFalse(continueReview.isEnabled, "The batch still needs an explicit new preparation consent")
            let newConsent = app.switches["discovery.currentSearchApply.rereview.consent"]
            reveal(newConsent, in: app)
            newConsent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertTrue(continueReview.isEnabled)
            continueReview.tap()
            XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 20),
                          "The same saved job must receive a new explicit review")
            let answer = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "New CV-B answer")).firstMatch
            revealTowardTop(answer, in: app, swipes: 8)
            XCTAssertTrue(answer.exists, "The replacement review must show the fresh answer")
            let newDetails = element("application.details.review.synthetic-plan-2.synthetic-job-1", app: app)
            reveal(newDetails, in: app)
            newDetails.tap()
            let newCV = element("application.details.review.synthetic-plan-2.synthetic-job-1.resume", app: app)
            XCTAssertTrue(newCV.label.contains("CV-B.pdf"), "The replacement review must show CV-B")
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app)
            XCTAssertTrue(submit.label.contains("1") && !submit.isEnabled,
                          "Exactly one unchanged job is reviewed; a new approval is required before sending")
            XCTAssertNotEqual(app.switches["application.review.approval"].value as? String, "1")
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchConsentVisualSwitchEnablesPrepare() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("prefilled-choices", arabic: arabic, expectedCount: 1)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(consent, in: app)
            XCTAssertTrue(consent.isEnabled && consent.isHittable, "The Search consent switch must accept a tap")
            XCTAssertFalse(prepare.isEnabled)
            let beforeFrame = consent.frame
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let visualOn = waitForObservation(timeout: 2) { (consent.value as? String) == "1" } == .completed
            let prepareAfterVisual = waitForObservation(timeout: 2) { prepare.isEnabled } == .completed
            if !visualOn || !prepareAfterVisual {
                captureObservation("search-consent-after-visual-tap", app: app,
                    details: "arabic=\(arabic); initialFrame=\(beforeFrame); currentFrame=\(consent.frame); switchEnabled=\(consent.isEnabled); switchValue=\(String(describing: consent.value)); prepareEnabled=\(prepareAfterVisual)")
            }
            var directOn = visualOn
            var prepareAfterDirect = prepareAfterVisual
            if !visualOn {
                consent.tap()
                directOn = waitForObservation(timeout: 2) { (consent.value as? String) == "1" } == .completed
                prepareAfterDirect = waitForObservation(timeout: 2) { prepare.isEnabled } == .completed
                captureObservation("search-consent-after-accessibility-tap", app: app,
                    details: "arabic=\(arabic); switchEnabled=\(consent.isEnabled); switchValue=\(String(describing: consent.value)); prepareEnabled=\(prepareAfterDirect)")
            }
            XCTAssertTrue(visualOn && prepareAfterVisual,
                "The visual switch tap must enable Prepare; accessibilityTapOn=\(directOn), accessibilityTapPrepare=\(prepareAfterDirect)")
            reveal(prepare, in: app)
            assertPreparationCount(1, button: prepare, arabic: arabic)
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchRequiresFreshPreparationConsentWhenCVChangesDuringRefresh() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("cv-refresh-before-preparation", arabic: arabic, expectedCount: 1)
            let cv = element("discovery.currentSearchApply.profileCV", app: app)
            reveal(cv, in: app)
            XCTAssertTrue(cv.label.contains("CV-A.pdf"))
            let consent = app.switches["discovery.currentSearchApply.consent"]
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            reveal(prepare, in: app)
            XCTAssertTrue(prepare.isEnabled)
            prepare.tap()

            let decision = waitForObservation(timeout: 15) {
                review.exists || (consent.exists && consent.value as? String == "0" && !prepare.isEnabled)
            }
            XCTAssertEqual(decision, .completed)
            XCTAssertFalse(review.exists, "The first preparation must stop when a replacement CV arrives")
            let issue = app.staticTexts["discovery.currentSearchApply.issue"]
            reveal(issue, in: app)
            XCTAssertTrue(issue.label.contains(arabic ? "راجع التفاصيل المحدّثة ثم أكّد مجددًا"
                : "Review the updated details and confirm again"))
            capture(arabic ? "cv-reconfirm-ar" : "cv-reconfirm-en", app: app)
            revealTowardTop(cv, in: app, swipes: 8)
            XCTAssertTrue(cv.label.contains("CV-B.pdf"))

            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            reveal(prepare, in: app)
            prepare.tap()
            XCTAssertTrue(review.waitForExistence(timeout: 15))
            let details = element("application.details.review.synthetic-plan-1.synthetic-job-1", app: app)
            reveal(details, in: app)
            details.tap()
            let reviewedCV = element("application.details.review.synthetic-plan-1.synthetic-job-1.resume", app: app)
            XCTAssertTrue(reviewedCV.label.contains("CV-B.pdf"))
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app)
            XCTAssertFalse(submit.isEnabled)
            XCTAssertEqual(app.switches["application.review.approval"].value as? String, "0")
            app.terminate()
        }
    }

    @MainActor
    private func prepareAndApproveSearchBatch(_ expected: Int, in app: XCUIApplication, arabic: Bool = false) {
        let prepare = app.buttons["discovery.currentSearchApply.prepare"]
        reveal(prepare, in: app)
        XCTAssertTrue(prepare.isEnabled && prepare.isHittable)
        assertPreparationCount(expected, button: prepare, arabic: arabic)
        prepare.tap()
        XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 20),
                      "Each batch must create its own review")
        let submit = app.buttons["application.review.submit"]
        // The approval section only appears in the accessibility tree after the list reveals it.
        for _ in 0..<60 where !submit.exists { app.swipeUp(velocity: .fast) }
        reveal(submit, in: app, swipes: 20)
        let count = submit.label.split(whereSeparator: { !$0.isNumber }).map(String.init)
        let localizedCount = expected.formatted(.number.locale(Locale(identifier: arabic ? "ar@numbers=arab" : "en")))
        XCTAssertEqual(count, [localizedCount], "The review must have the displayed batch size")
        XCTAssertFalse(submit.isEnabled, "A new exact-digest review requires explicit approval")
        let approval = app.switches["application.review.approval"]
        if arabic {
            reveal(approval, in: app, swipes: 30)
            approval.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
            XCTAssertEqual(approval.value as? String, "1")
        } else {
            enableSyntheticApproval(approval, in: app, swipes: 30)
        }
        reveal(submit, in: app, swipes: 20)
        XCTAssertTrue(submit.isEnabled && submit.isHittable)
        submit.tap()
        XCTAssertTrue(app.staticTexts["discovery.currentSearchApply.remaining"].waitForExistence(timeout: 20),
                      "The review sheet must return to the frozen run")
    }

    @MainActor
    func testCurrentSearchAutoApplyReviewsAll25InTwoExplicitOfflineBatches() {
        let app = openSyntheticCurrentSearchApply("full")
        enableSyntheticApproval(app.switches["discovery.currentSearchApply.consent"], in: app)
        let remaining = app.staticTexts["discovery.currentSearchApply.remaining"]
        prepareAndApproveSearchBatch(20, in: app)
        XCTAssertTrue(remaining.label.contains("5"))
        showSearchBatchActivity(in: app, receipt: "synthetic-attempt-1-0", title: "Synthetic role 01")
        capture("first-search-batch-activity", app: app)
        app.buttons["applications.batchActivity.done"].tap()
        XCTAssertTrue(app.staticTexts["discovery.currentSearchApply.remaining"].waitForExistence(timeout: 8))
        XCTAssertTrue(remaining.label.contains("5"), "Looking at receipts keeps the second batch in this search")
        prepareAndApproveSearchBatch(5, in: app)
        XCTAssertTrue(remaining.label.contains("0"))
        let approved = app.staticTexts["discovery.currentSearchApply.approved"]
        XCTAssertTrue(approved.exists && approved.label.contains("25"),
                      "Both batches must account for all 25 approved test attempts")
        XCTAssertFalse(app.buttons["discovery.currentSearchApply.prepare"].exists,
                       "A completed frozen set cannot be submitted again")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "discovery.currentSearchApply.employer.fixture-bulk-25").count, 0,
                       "Completed test attempts must not reappear as manual work")
        reveal(app.buttons["discovery.currentSearchApply.batchActivity"], in: app)
        XCTAssertFalse(app.buttons["discovery.currentSearchApply.stop"].exists, "The settled run has no remaining work to stop")
        capture("completed-search-batch", app: app)
        showSearchBatchActivity(in: app, receipt: "synthetic-attempt-2-0", title: "Synthetic role 21")
        capture("completed-search-batch-activity", app: app)
    }

    @MainActor
    func testArabicBatchActivityShowsTheApprovedPosting() {
        let app = openSyntheticCurrentSearchApply("prefilled-choices", arabic: true, expectedCount: 1)
        let consent = app.switches["discovery.currentSearchApply.consent"]
        reveal(consent, in: app)
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertEqual(consent.value as? String, "1")
        prepareAndApproveSearchBatch(1, in: app, arabic: true)
        showSearchBatchActivity(in: app, receipt: "synthetic-attempt-1-0", title: "Synthetic role 01", arabic: true)
        capture("search-batch-activity-ar", app: app)
        app.buttons["applications.batchActivity.done"].tap()
        XCTAssertTrue(app.staticTexts["discovery.currentSearchApply.approved"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.tabBars.buttons["البحث"].isSelected)
    }

    @MainActor
    private func showSearchBatchActivity(in app: XCUIApplication, receipt: String, title: String, arabic: Bool = false) {
        let action = app.buttons["discovery.currentSearchApply.batchActivity"]
        XCTAssertTrue(action.waitForExistence(timeout: 6), "Find receipts from this search while the review is still open")
        reveal(action, in: app)
        action.tap()
        XCTAssertTrue(app.navigationBars[arabic ? "نشاط الدفعة" : "Batch activity"].waitForExistence(timeout: 8))
        let status = app.staticTexts["application.state.attempt." + receipt]
        XCTAssertEqual(waitForObservation(timeout: 6) {
            status.exists && contentViewport(in: app).contains(status.frame)
        }, .completed, "The requested batch's first receipt is visible without scrolling")
        XCTAssertEqual(status.label, arabic ? "إيصال اختباري" : "Test receipt")
        XCTAssertTrue(app.buttons["applications.batchActivity.refresh"].exists)
        XCTAssertTrue(app.staticTexts[title].exists, "The receipt identifies the posting it belongs to")
        XCTAssertFalse(app.buttons["application.review.submit"].exists, "Viewing receipts cannot open a submission")
    }

    @MainActor
    func testCurrentSearchShowsTheNewBatchWhenAnEarlierAttemptArrives() {
        let app = openSyntheticCurrentSearchApply("batch-eligibility-refresh")
        enableSyntheticApproval(app.switches["discovery.currentSearchApply.consent"], in: app)
        prepareAndApproveSearchBatch(20, in: app)
        let prepare = app.buttons["discovery.currentSearchApply.prepare"]
        reveal(prepare, in: app)
        assertPreparationCount(5, button: prepare)
        prepare.tap()

        let review = app.navigationBars["Review applications"]
        let issue = app.staticTexts["discovery.currentSearchApply.issue"]
        XCTAssertEqual(waitForObservation(timeout: 15) { issue.exists || review.exists }, .completed)
        XCTAssertFalse(review.exists, "An earlier attempt should update the displayed batch before preparing it")
        reveal(issue, in: app)
        XCTAssertTrue(issue.label.contains("The next batch changed"))
        reveal(prepare, in: app)
        assertPreparationCount(4, button: prepare)
        XCTAssertTrue(prepare.isEnabled)
        capture("batch-reconciled-to-four", app: app)
        prepare.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        let submit = app.buttons["application.review.submit"]
        reveal(submit, in: app, swipes: 20)
        let numbers = submit.label.split(whereSeparator: { !$0.isNumber }).map(String.init)
        XCTAssertEqual(numbers, ["4"])
        XCTAssertFalse(submit.isEnabled, "A refreshed batch still requires explicit approval before it can send")
        XCTAssertFalse(element("application.details.review.synthetic-plan-2.synthetic-job-21", app: app).exists)
    }

    @MainActor
    func testCurrentSearchAutoApplyBlocksUnknownAndInsufficientCapacityBeforeDispatch() {
        for (mode, identifier) in [("missing", "discovery.currentSearchApply.capacityUnknown"),
                                   ("insufficient", "discovery.currentSearchApply.capacityRefused"),
                                   ("phone-capacity", "discovery.currentSearchApply.phoneCapacity")] {
            let app = openSyntheticCurrentSearchApply(mode)
            let supported = app.staticTexts["discovery.currentSearchApply.supported"]
            let manual = app.staticTexts["discovery.currentSearchApply.manual"]
            XCTAssertTrue(supported.waitForExistence(timeout: 15) && supported.label.contains("25"),
                          "A capacity limit cannot change which postings the active connector supports")
            XCTAssertTrue(manual.label.contains("0"))
            let warning = app.staticTexts[identifier]
            reveal(warning, in: app)
            XCTAssertTrue(warning.exists, "The full-set capacity result must be visible")
            let consent = app.switches["discovery.currentSearchApply.consent"]
            enableSyntheticApproval(consent, in: app)
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            XCTAssertFalse(prepare.isEnabled, "Unknown or inadequate full-set capacity forbids the first save request")
            XCTAssertFalse(app.buttons["application.review.submit"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testCurrentSearchAutoApplyStopsWhenProfileOrWorkspaceChangesDuringSaving() {
        for mode in ["stale-profile", "stale-workspace"] {
            let app = openSyntheticCurrentSearchApply(mode)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            enableSyntheticApproval(consent, in: app)
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app); XCTAssertTrue(prepare.isEnabled); prepare.tap()
            let issue = app.staticTexts["discovery.currentSearchApply.issue"]
            let appeared = issue.waitForExistence(timeout: 20)
            if !appeared {
                captureObservation("current-search-stale-missing-issue", app: app, details: "Mode: \(mode)")
            }
            XCTAssertTrue(appeared, "A changed scope or profile must halt before review")
            XCTAssertFalse(app.buttons["application.review.submit"].exists,
                           "No stale profile or workspace may produce an approval action")
            app.terminate()
        }
    }

    @MainActor
    func testRiyadhZeroOffersSaudiBoardsThenExplicitRoleWidening() {
        for (language, city, keywords, searchTab, buttonText) in [
            ("(en)", "Riyadh", "", "Search", "Search listed Saudi employer boards"),
            ("(ar)", "الرياض", "", "البحث", "البحث في لوحات جهات العمل السعودية المذكورة"),
            ("(en)", "Riyadh", "IT Manager", "Search", "Search listed Saudi employer boards"),
            ("(ar)", "الرياض", "IT Manager", "البحث", "البحث في لوحات جهات العمل السعودية المذكورة"),
            ("(en)", "Riyadh", "software", "Search", "Search listed Saudi employer boards"),
            ("(ar)", "الرياض", "software", "البحث", "البحث في لوحات جهات العمل السعودية المذكورة")
        ] {
            let app = launch(languages: language, riyadhBoardSuggestion: true)
            tab(searchTab, in: app)
            let suggestion = app.buttons["discovery.saudiBoardSuggestion"]
            XCTAssertFalse(suggestion.exists, "No board is selected before a completed search")
            if !keywords.isEmpty { replace(app.textFields["discovery.keywords"], with: keywords, in: app) }
            replace(app.textFields["discovery.location"], with: city, in: app)
            searchFromKeyboard(in: app)
            let outcome = app.buttons["discovery.searchOutcome"]
            XCTAssertTrue(outcome.waitForExistence(timeout: 5))
            XCTAssertEqual(outcome.label, language == "(ar)" ? "لا توجد نتائج مطابقة · عرض خيارات البحث" : "No matches · View search options")
            XCTAssertTrue(outcome.isHittable, "The completed search needs a visible answer next to the Search button")
            outcome.tap()
            let empty = element("discovery.empty", app: app)
            XCTAssertTrue(empty.waitForExistence(timeout: 5) && empty.isHittable, "The shortcut opens the zero result without manually scrolling")
            XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
            reveal(suggestion, in: app)
            XCTAssertEqual(suggestion.label, buttonText)
            capture("riyadh-board-suggestion-\(language == "(ar)" ? "ar" : "en")-\(keywords.isEmpty ? "blank" : keywords == "software" ? "second-zero" : "typed")", app: app)
            suggestion.tap()
            if keywords == "software" {
                let broaden = app.buttons["discovery.broadenRoleWords"]
                XCTAssertTrue(broaden.waitForExistence(timeout: 5), "A second completed zero needs a direct next action")
                top(app)
                let words = app.textFields["discovery.keywords"]
                XCTAssertTrue(words.waitForExistence(timeout: 5))
                XCTAssertEqual(words.value as? String, keywords,
                               "The first action keeps the entered role words even when the second search is empty")
                reveal(broaden, in: app)
                XCTAssertEqual(broaden.label, language == "(ar)" ? "البحث دون مسمى وظيفي أو كلمات مفتاحية" : "Search without job title or keywords")
                capture("riyadh-second-zero-\(language == "(ar)" ? "ar" : "en")", app: app)
                broaden.tap()
            }
            let role = element("discovery.job.fixture-tamara-riyadh", app: app)
            reveal(role, in: app)
            XCTAssertTrue(role.exists, "The explicit Saudi board search should show a synthetic Riyadh result")
            if keywords == "software" { capture("riyadh-broadened-\(language == "(ar)" ? "ar" : "en")", app: app) }
            top(app)
            XCTAssertTrue(app.textFields["discovery.location"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.textFields["discovery.location"].value as? String, city)
            if keywords == "software" {
                XCTAssertNotEqual(app.textFields["discovery.keywords"].value as? String, keywords,
                                  "Only the chosen second action removes the role words")
            } else if !keywords.isEmpty {
                XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, keywords)
            }
            app.terminate()
        }
    }

    @MainActor
    private func verifyPagedSearchKeepsItsPlace(arabic: Bool, withAd: Bool) {
        let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full", syntheticSearchAd: withAd)
        tab(arabic ? "البحث" : "Search", in: app)
        app.buttons["discovery.search"].tap()
        let outcome = app.buttons["discovery.searchOutcome"]
        XCTAssertTrue(outcome.waitForExistence(timeout: 10))
        outcome.tap()

        if withAd {
            let ad = element("discovery.ad.inline", app: app)
            reveal(ad, in: app)
            XCTAssertTrue(ad.isHittable)
        }
        let nextPage = app.buttons["discovery.loadMore"]
        reveal(nextPage, in: app, swipes: 30)
        nextPage.tap()
        let job = element("discovery.job.fixture-bulk-24", app: app)
        reveal(job, in: app)
        let snapshot = arabic ? "search-return-paged-ar" : "search-return-paged-en"
        let previousFrame = job.frame
        let previousOffset = previousFrame.minY - contentViewport(in: app).minY
        capture(snapshot + "-before", app: app)
        job.tap()

        let detail = app.navigationBars[arabic ? "فرصة" : "Opportunity"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Synthetic role 24"].exists)
        detail.buttons.firstMatch.tap()

        var returnedFrame: CGRect = .null
        let restored = waitForObservation(timeout: 5) {
            guard job.exists, job.isHittable else { return false }
            returnedFrame = job.frame
            let viewport = contentViewport(in: app)
            return viewport.contains(returnedFrame)
                && abs(returnedFrame.minY - viewport.minY - previousOffset) <= 44
        }
        print("\(snapshot): before \(previousFrame), returned \(returnedFrame)")
        capture(snapshot + "-after", app: app)
        XCTAssertEqual(restored, .completed, "Back must return to the same visible job without another swipe")
        app.terminate()
    }

    @MainActor
    func testPagedSearchReturnsToTheSameJobInEnglish() {
        verifyPagedSearchKeepsItsPlace(arabic: false, withAd: false)
    }

    @MainActor
    func testPagedSearchWithAdReturnsToTheSameJobInArabic() {
        verifyPagedSearchKeepsItsPlace(arabic: true, withAd: true)
    }

    @MainActor
    func testChatResultsReturnToEditableSearchFilters() {
        for arabic in [false, true] {
            let app = launch(largeText: true, languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full")
            let chat = arabic ? "المحادثة" : "Chat"
            let city = arabic ? "الرياض" : "Riyadh"
            let results = app.buttons["voice.results"]
            let filters = app.buttons["discovery.editFilters"]

            tab(chat, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف Synthetic في \(city)" : "Find Synthetic jobs in \(city)", in: app)
            reveal(results, in: app)
            results.tap()

            let job = element("discovery.job.fixture-bulk-1", app: app)
            reveal(job, in: app)
            let previousY = job.frame.minY
            job.tap()
            let detail = app.navigationBars[arabic ? "فرصة" : "Opportunity"]
            XCTAssertTrue(detail.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Synthetic role 01"].exists)
            detail.buttons.firstMatch.tap()
            XCTAssertEqual(waitForObservation(timeout: 5) {
                job.exists && job.isHittable && abs(job.frame.minY - previousY) <= 44
            }, .completed, "Back keeps the result visible")

            let suffix = arabic ? "ar" : "en"
            capture("search-filters-return-\(suffix)", app: app)
            XCTAssertTrue(filters.waitForExistence(timeout: 5) && filters.isHittable,
                          "Search filters should be one tap away from the result")
            XCTAssertEqual(filters.label, arabic ? "تعديل مرشحات البحث" : "Edit search filters")
            filters.tap()
            let role = element("discovery.keywords", app: app)
            let location = app.textFields["discovery.location"]
            let remote = app.switches["discovery.remote"]
            let shown = waitForObservation(timeout: 5) {
                [role, location, remote].allSatisfy {
                    $0.exists && $0.isHittable && contentViewport(in: app).contains($0.frame)
                }
            }
            if shown != .completed { captureObservation("search-filters-not-reachable", app: app, details: suffix) }
            XCTAssertEqual(shown, .completed)
            XCTAssertEqual((role.value as? String)?.lowercased(), "synthetic")
            XCTAssertEqual(location.value as? String, city)
            XCTAssertEqual(remote.value as? String, "0")
            XCTAssertFalse(app.keyboards.firstMatch.isHittable, "Jumping to the filters leaves the fields unfocused")
            capture("search-filters-restored-\(suffix)", app: app)

            tab(chat, in: app)
            reveal(results, in: app)
            XCTAssertTrue(results.isHittable, "The original Chat link still points to the same search")
            tab(arabic ? "البحث" : "Search", in: app)
            remote.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertEqual(remote.value as? String, "1")
            XCTAssertFalse(app.buttons["discovery.searchOutcome"].exists, "An unsent edit does not refresh Search results")
            tab(chat, in: app)
            XCTAssertFalse(results.exists, "Unsent filter changes invalidate the old Chat link")
            app.terminate()
        }
    }

    @MainActor
    func testLaterStaleBoardMarksOnlyItsRetainedFirstPageRow() {
        let app = launch(retainedStaleRows: true)
        tab("Search", in: app)
        app.buttons["discovery.search"].tap()
        let aID = "lever:global:synthetic-a:20000000-0000-4000-8000-000000000001"
        let bID = "lever:global:synthetic-b:20000000-0000-4000-8000-000000000002"
        let laterID = "lever:global:synthetic-b:20000000-0000-4000-8000-000000000003"
        let a = element("discovery.job." + aID, app: app)
        let b = element("discovery.job." + bID, app: app)
        let outcome = app.buttons["discovery.searchOutcome"]
        XCTAssertTrue(outcome.waitForExistence(timeout: 5))
        XCTAssertEqual(outcome.label, "View results · 2 of 3")
        outcome.tap()
        XCTAssertTrue(a.waitForExistence(timeout: 5) && a.isHittable, "The result shortcut brings the first opening into view")
        reveal(a, in: app)
        XCTAssertTrue(a.exists && a.label.contains("Original A title"))
        XCTAssertFalse(a.label.contains("Previous result · check employer"), "First-page result starts fresh")
        reveal(b, in: app)
        XCTAssertTrue(b.exists && b.label.contains("Original B title"))
        XCTAssertFalse(b.label.contains("Previous result · check employer"))
        let load = app.buttons["discovery.loadMore"]
        reveal(load, in: app); load.tap()
        let later = element("discovery.job." + laterID, app: app)
        reveal(later, in: app)
        XCTAssertTrue(later.waitForExistence(timeout: 5), "The second page appends its new row")
        top(app)
        reveal(outcome, in: app)
        XCTAssertEqual(outcome.label, "View employer board status")
        outcome.tap()
        let coverage = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Employer coverage and freshness")).firstMatch
        XCTAssertTrue(coverage.waitForExistence(timeout: 5) && coverage.isHittable, "An incomplete search opens employer coverage")
        reveal(a, in: app)
        XCTAssertTrue(a.label.contains("Original A title") && a.label.contains("Previous result · check employer"),
                      "Only the retained row from the stale board receives the previous-result warning")
        capture("retained-first-page-row-stale", app: app)
        reveal(b, in: app)
        XCTAssertTrue(b.label.contains("Original B title") && !b.label.contains("Previous result · check employer"),
                      "A different board with the same name remains fresh")
        app.terminate()
    }

    @MainActor
    private func verifyDiscoveryEmployerLink(arabic: Bool) {
        let id = UUID().uuidString
        print("Discovery external link acceptance ID: \(id)")
        let app = launch(id: id, languages: arabic ? "(ar)" : "(en)", retainedStaleRows: true,
                         externalPostingIntercept: true)
        tab(arabic ? "البحث" : "Search", in: app)
        app.buttons["discovery.search"].tap()
        let roleID = "lever:global:synthetic-a:20000000-0000-4000-8000-000000000001"
        let role = element("discovery.job." + roleID, app: app)
        reveal(role, in: app)
        role.tap()

        let link = element("discovery.externalPosting", app: app)
        reveal(link, in: app)
        XCTAssertEqual(link.label, arabic ? "التقديم عبر موقع جهة العمل" : "Apply on the employer’s website")
        capture(arabic ? "manual-employer-link-fresh-dark-ar" : "manual-employer-link-fresh-dark-en", app: app)
        link.tap()
        XCTAssertEqual(app.state, .runningForeground, "The offline fixture must intercept the external link")
        XCTAssertTrue(app.buttons["discovery.saveOpportunity"].exists, "Opening a posting must not save or mark it applied")

        let back = app.navigationBars[arabic ? "فرصة" : "Opportunity"].buttons.firstMatch
        XCTAssertTrue(back.exists)
        back.tap()
        let load = app.buttons["discovery.loadMore"]
        reveal(load, in: app)
        load.tap()
        reveal(role, in: app)
        XCTAssertTrue(role.label.contains(arabic ? "نتيجة سابقة" : "Previous result"),
                      "The later stale board must mark this same posting as historical")
        role.tap()

        reveal(link, in: app)
        XCTAssertEqual(link.label, arabic ? "فتح إعلان جهة العمل" : "Open employer posting")
        capture(arabic ? "manual-employer-link-stale-dark-ar" : "manual-employer-link-stale-dark-en", app: app)
        link.tap()
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.buttons["discovery.saveOpportunity"].exists)
        app.terminate()
    }

    @MainActor
    func testManualEmployerLinkFreshAndStaleEnglish() { verifyDiscoveryEmployerLink(arabic: false) }

    @MainActor
    func testManualEmployerLinkFreshAndStaleArabic() { verifyDiscoveryEmployerLink(arabic: true) }

    @MainActor
    func testSearchButtonIsAboveTabsAtLargestTextOnArrival() {
        for (language, tabTitle, searchLabel, remoteLabel) in [
            ("en", "Search", "Search jobs", "Remote roles only"),
            ("ar", "البحث", "البحث عن وظائف", "وظائف عن بُعد فقط")
        ] {
            let app = launch(largeText: true, languages: "(\(language))")
            tab(tabTitle, in: app)
            let search = app.buttons["discovery.search"]
            let remote = app.switches["discovery.remote"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            let tabBarTop = app.tabBars.firstMatch.frame.minY
            print("Search arrival layout \(language): primary \(search.frame), remote \(remote.frame), tab bar y=\(tabBarTop)")
            capture("search-arrival-largest-\(language)", app: app)
            XCTAssertTrue(search.isHittable && remote.isHittable)
            XCTAssertEqual(search.label, searchLabel)
            XCTAssertEqual(remote.label, remoteLabel)
            XCTAssertLessThanOrEqual(max(search.frame.maxY, remote.frame.maxY), tabBarTop)
            search.tap()
            reveal(element("discovery.summary", app: app), in: app)
            app.terminate()
        }
    }

    @MainActor
    func testDedicatedChatTabKeepsPrimaryDestinationsAndSettingsReachable() {
        for (language, titles) in [("(en)", ["Start", "Search", "Apply", "Saved", "Chat"]),
                                   ("(ar)", ["البداية", "البحث", "التقديم", "المحفوظات", "المحادثة"])] {
            let app = launch(largeText: true, languages: language)
            for title in titles {
                let button = app.tabBars.buttons[title]
                XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, "Tab must be directly reachable: \(title)")
            }
            let chat = titles[4]
            tab(titles[1], in: app)
            let searchBar = app.navigationBars[titles[1]]
            XCTAssertTrue(searchBar.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["navigation.settings"].isHittable)
            XCTAssertFalse(searchBar.buttons[chat].exists, "Search leaves the Chat entry in the tab bar")
            capture(language == "(ar)" ? "search-header-large-ar" : "search-header-large-en", app: app)
            tab(chat, in: app)
            XCTAssertTrue(app.navigationBars[chat].waitForExistence(timeout: 5))
            XCTAssertTrue(element("voice.question", app: app).exists)
            let gear = app.buttons["navigation.settings"]
            XCTAssertTrue(gear.isHittable)
            gear.tap()
            let settings = language == "(ar)" ? "الإعدادات" : "Settings"
            XCTAssertTrue(app.navigationBars[settings].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["settings.language.system"].exists)
            app.buttons["settings.close"].tap()
            XCTAssertTrue(waitForObservation(timeout: 5) { app.tabBars.buttons[chat].exists && app.tabBars.buttons[chat].isSelected } == .completed)
            capture(language == "(ar)" ? "dedicated-chat-large-ar" : "dedicated-chat-large-en", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatOpensTheFirstJobAndSavedAndCanClearItsConversation() {
        let app = launch()
        tab("Chat", in: app)
        let input = element("voice.question", app: app)
        let reply = app.staticTexts["voice.reply"]
        let send = app.buttons["voice.ask"]
        func ask(_ words: String) {
            revealTowardTop(input, in: app, swipes: 8)
            input.tap()
            input.typeText(words)
            reveal(send, in: app)
            XCTAssertTrue(send.isEnabled)
            send.tap()
        }

        ask("Find software engineer jobs in Toronto")
        XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label.contains("1 job matched") }, .completed)
        ask("Show me a movie like Dune")
        XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label.contains("Try asking me to find jobs") }, .completed)
        XCTAssertFalse(app.buttons["voice.results"].exists, "An unrelated request must leave the current job search alone")
        ask("Open the first result")
        XCTAssertTrue(app.navigationBars["Opportunity"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Software engineer"].exists)

        tab("Chat", in: app)
        let conversation = app.buttons["Conversation"]
        reveal(conversation, in: app)
        conversation.tap()
        let earlier = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
            "Find software engineer jobs in Toronto", "1 job matched")).firstMatch
        reveal(earlier, in: app)
        XCTAssertTrue(earlier.exists && earlier.label.contains("1 job matched"))
        ask("Show my saved jobs")
        XCTAssertEqual(waitForObservation(timeout: 8) { app.tabBars.buttons["Saved"].isSelected }, .completed)

        tab("Chat", in: app)
        let clear = app.buttons["voice.clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5) && clear.isHittable)
        clear.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Clear chat", "voice.clear")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertEqual(waitForObservation(timeout: 5) { !conversation.exists && !reply.exists }, .completed)
        ask("And in Dammam")
        XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label.contains("Try asking me to find jobs") }, .completed)
        tab("Search", in: app)
        if app.navigationBars["Opportunity"].exists { app.navigationBars["Opportunity"].buttons.firstMatch.tap() }
        let location = app.textFields["discovery.location"]
        revealTowardTop(location, in: app, swipes: 8)
        XCTAssertEqual(location.value as? String, "Toronto", "Clearing chat must preserve the actual Search filters")
    }

    @MainActor
    func testChatSavesTheReviewedFirstJobOnce() {
        for arabic in [false, true] {
            let id = UUID().uuidString
            let languages = arabic ? "(ar)" : "(en)"
            let app = launch(id: id, largeText: arabic, languages: languages)
            let chat = arabic ? "المحادثة" : "Chat"
            let saved = arabic ? "المحفوظات" : "Saved"
            let language = arabic ? "ar" : "en"
            tab(chat, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف في Toronto" : "Find jobs in Toronto", in: app)
            XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 12))
            let command = arabic ? "احفظ أول وظيفة" : "Save the first job"
            sendChatCommand(command, in: app)
            let preview = app.staticTexts["voice.reply"]
            let save = app.buttons["chat.saveOpportunity"]
            let showsCandidate = waitForObservation(timeout: 12) {
                preview.exists && preview.label.contains("Software engineer")
                    && preview.label.contains("Synthetic employer") && save.exists
            }
            if showsCandidate != .completed {
                captureObservation("chat-save-missing-\(language)", app: app,
                                   details: preview.exists ? preview.label : "No Chat reply")
                return XCTFail("Chat should show the exact first job and offer to save it")
            }
            let role = app.staticTexts["Software engineer"]
            tab(saved, in: app)
            XCTAssertFalse(role.exists, "A typed request previews a job before writing the bookmark")
            tab(chat, in: app)
            reveal(save, in: app)
            XCTAssertTrue(save.isHittable)
            capture("chat-save-preview-\(language)", app: app)
            save.tap()
            let openSaved = app.buttons["chat.openSavedJobs"]
            XCTAssertTrue(openSaved.waitForExistence(timeout: 12))
            XCTAssertFalse(save.exists, "A saved job offers Saved rather than a duplicate write")
            capture("chat-save-complete-\(language)", app: app)
            sendChatCommand(command, in: app)
            XCTAssertEqual(waitForObservation(timeout: 10) {
                preview.exists && preview.label.contains("Software engineer") && preview.label.contains("Synthetic employer")
            }, .completed)
            reveal(openSaved, in: app)
            XCTAssertTrue(openSaved.isHittable && !save.exists, "Repeating the Chat request only opens the existing saved job")
            openSaved.tap()
            XCTAssertTrue(app.tabBars.buttons[saved].isSelected)
            let detail = app.navigationBars[arabic ? "فرصة محفوظة" : "Saved opportunity"]
            XCTAssertTrue(detail.waitForExistence(timeout: 8))
            XCTAssertTrue(role.exists)
            detail.buttons.firstMatch.tap()
            reveal(role, in: app)
            XCTAssertTrue(role.waitForExistence(timeout: 8))
            XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Software engineer")).count, 1)
            app.terminate()

            let reopened = launch(id: id, largeText: arabic, languages: languages)
            tab(saved, in: reopened)
            reveal(reopened.staticTexts["Software engineer"], in: reopened)
            XCTAssertTrue(reopened.staticTexts["Software engineer"].waitForExistence(timeout: 8))
            capture("chat-saved-after-relaunch-\(language)", app: reopened)
            reopened.terminate()
        }
    }

    @MainActor
    func testChatOpensExactSavedJobAndKeepsFollowUpFilter() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)")
            let chat = arabic ? "المحادثة" : "Chat"
            let saved = arabic ? "المحفوظات" : "Saved"
            let followUps = arabic ? "المتابعات" : "Follow-ups"
            let language = arabic ? "ar" : "en"
            tab(chat, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف في Toronto" : "Find jobs in Toronto", in: app)
            XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 12))
            tapChatPrompt("saveFirst", in: app)
            let save = app.buttons["chat.saveOpportunity"]
            reveal(save, in: app)
            XCTAssertTrue(app.tabBars.buttons[chat].isSelected)
            XCTAssertFalse(app.buttons["chat.openSavedJobs"].exists, "The prompt shows the job for review before bookmarking it")
            save.tap()
            let open = app.buttons["chat.openSavedJobs"]
            XCTAssertTrue(open.waitForExistence(timeout: 12))

            tab(saved, in: app)
            let role = app.staticTexts["Software engineer"]
            XCTAssertTrue(role.waitForExistence(timeout: 5))
            let compare = app.buttons["saved.comparison.open"]
            let selectForComparison = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "saved.comparison.select.")).firstMatch
            guard !compare.exists && !selectForComparison.exists else {
                capture("saved-one-job-comparison-clutter-\(language)", app: app)
                return XCTFail("One saved job should be visible without two-job comparison controls")
            }
            capture("saved-one-job-\(language)", app: app)
            let filter = element("saved.filter", app: app)
            // The first Saved row sits flush below the expanded Arabic search bar.
            reveal(filter, in: app, navigationPadding: 0)
            filter.tap()
            chooseMenu(followUps, in: app)
            let empty = app.staticTexts[arabic ? "لا توجد متابعات لعرضها." : "No follow-ups to show."]
            XCTAssertTrue(empty.waitForExistence(timeout: 8))
            XCTAssertFalse(role.exists, "The existing filter hides an ordinary bookmark")
            tab(chat, in: app)
            reveal(open, in: app)
            open.tap()
            let detail = app.navigationBars[arabic ? "فرصة محفوظة" : "Saved opportunity"]
            guard detail.waitForExistence(timeout: 10) else {
                captureObservation("chat-saved-filter-blocks-detail-\(language)", app: app,
                                   details: "Saved is filtered to follow-ups and the bookmark has no date yet.")
                return XCTFail("Open saved job should show its exact detail regardless of the Saved filter")
            }
            XCTAssertTrue(app.tabBars.buttons[saved].isSelected)
            XCTAssertTrue(role.exists && app.staticTexts["Synthetic employer"].exists)
            capture("chat-saved-exact-detail-\(language)", app: app)

            let edit = app.buttons["record.edit"]
            reveal(edit, in: app); edit.tap()
            let followUp = app.switches["record.hasFollowUp"]
            reveal(followUp, in: app)
            followUp.switches.firstMatch.tap()
            XCTAssertTrue(element("record.followUpDate", app: app).waitForExistence(timeout: 5))
            let saveRecord = app.buttons["record.save"]
            XCTAssertTrue(saveRecord.isHittable); saveRecord.tap()
            XCTAssertEqual(waitForObservation(timeout: 10) { !saveRecord.exists && detail.exists }, .completed)
            let date = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
                arabic ? "تاريخ المتابعة" : "Follow-up date")).firstMatch
            reveal(date, in: app)
            XCTAssertTrue(date.exists && date.isHittable)
            capture("chat-saved-follow-up-date-\(language)", app: app)
            detail.buttons.firstMatch.tap()
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertTrue((filter.label + " " + (filter.value as? String ?? "")).contains(followUps))
            reveal(role, in: app)
            XCTAssertTrue(role.exists, "The saved follow-up appears under the retained filter")
            XCTAssertFalse(compare.exists || selectForComparison.exists, "A follow-up date does not create a second comparison candidate")
            capture("chat-saved-retained-filter-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatSaveReviewExpiresWithChangedSearch() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)")
            let chat = arabic ? "المحادثة" : "Chat"
            let search = arabic ? "البحث" : "Search"
            let command = arabic ? "احفظ أول نتيجة" : "Save the first result"
            let save = app.buttons["chat.saveOpportunity"]
            let reply = app.staticTexts["voice.reply"]
            tab(chat, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف في Toronto" : "Find jobs in Toronto", in: app)
            XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 12))
            sendChatCommand(command, in: app)
            XCTAssertTrue(save.waitForExistence(timeout: 10))
            tab(search, in: app)
            let remote = app.switches["discovery.remote"]
            reveal(remote, in: app)
            remote.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertEqual(remote.value as? String, "1")
            tab(chat, in: app)
            XCTAssertTrue(reply.exists && reply.label.contains("Software engineer"), "Keep the earlier conversation readable")
            XCTAssertFalse(save.exists, "Changed search filters invalidate the offered save")
            capture("chat-save-expired-\(arabic ? "ar" : "en")", app: app)
            sendChatCommand(command, in: app)
            let unavailable = arabic ? "شغّل البحث الحالي قبل حفظ أول وظيفة." : "Run a current search before saving the first job."
            XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == unavailable }, .completed)
            XCTAssertFalse(save.exists)
            tab(arabic ? "المحفوظات" : "Saved", in: app)
            XCTAssertFalse(app.staticTexts["Software engineer"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testInAppVoiceAssistantUsesSearchAndFollowUps() {
        let app = launch()
        tab("Chat", in: app)
        XCTAssertTrue(app.navigationBars["Chat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["voice.listen"].exists)
        let input = app.descendants(matching: .any)["voice.question"]
        let ask = app.buttons["voice.ask"]
        let reply = app.staticTexts["voice.reply"]
        func askFor(_ text: String, expecting response: String) {
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.tap()
            input.typeText(text)
            reveal(ask, in: app)
            XCTAssertTrue(ask.isEnabled)
            ask.tap()
            let outcome = waitForObservation(timeout: 12) { reply.exists && reply.label.contains(response) }
            if outcome != .completed {
                captureObservation("voice-reply-mismatch", app: app, details: "Question: \(text)\nReply: \(reply.exists ? reply.label : "(not visible)")")
            }
            XCTAssertEqual(outcome, .completed, "The assistant must answer \(text) with \(response)")
        }
        askFor("Find remote interface designer jobs", expecting: "1 job matched")
        askFor("Could you find software engineer jobs", expecting: "1 job matched")
        askFor("How many follow-ups are due", expecting: "No follow-ups due.")
        askFor("Could you explain the first listing?", expecting: "Synthetic job for offline UI acceptance")
        askFor("And in Toronto", expecting: "1 job matched")
        XCTAssertFalse(app.staticTexts["voice.engine"].exists, "The offline fallback cannot claim Apple Intelligence")
        capture("in-app-voice-assistant-search", app: app)
        let results = app.buttons["voice.results"]
        reveal(results, in: app)
        results.tap()
        XCTAssertTrue(waitForObservation(timeout: 5) { !app.navigationBars["Chat"].exists } == .completed)
        let job = element("discovery.job.fixture-engineer", app: app)
        XCTAssertTrue(job.waitForExistence(timeout: 5) && job.isHittable)
    }

    @MainActor
    func testInAppVoiceAssistantOpensCVProfile() {
        let app = launch(savedSaudiCity: "Riyadh", savedCVSearch: true)
        tab("Chat", in: app)
        let input = app.descendants(matching: .any)["voice.question"]
        let ask = app.buttons["voice.ask"]
        let reply = app.staticTexts["voice.reply"]
        func askAboutCV(expecting fragments: [String]) {
            reveal(input, in: app)
            input.tap()
            input.typeText("Could you check my CV?")
            reveal(ask, in: app)
            ask.tap()
            let outcome = waitForObservation(timeout: 10) {
                reply.exists && fragments.allSatisfy { reply.label.contains($0) }
            }
            XCTAssertEqual(outcome, .completed, "CV assistant reply: \(reply.exists ? reply.label : "(not visible)")")
        }
        askAboutCV(expecting: ["Name, email and PDF CV added"])
        let profile = app.buttons["voice.profile"]
        reveal(profile, in: app)
        profile.tap()
        let editor = app.navigationBars["Application profile"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        replace(app.textFields["application.email"], with: "", in: app)
        finishTyping(in: app)
        editor.buttons["Cancel"].tap()
        let save = app.buttons["Save draft on this phone"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(waitForObservation(timeout: 5) { !editor.exists } == .completed)
        askAboutCV(expecting: ["PDF CV added", "Add your email"])
    }

    @MainActor
    func testInAppVoiceAssistantParsesArabicAndRepliesInArabic() {
        let app = launch(languages: "(ar)")
        tab("المحادثة", in: app)
        XCTAssertTrue(app.navigationBars["المحادثة"].waitForExistence(timeout: 5))
        let input = app.descendants(matching: .any)["voice.question"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("أبغى وظيفة Software engineer في Toronto")
        let ask = app.buttons["voice.ask"]
        reveal(ask, in: app)
        ask.tap()
        let reply = app.staticTexts["voice.reply"]
        let outcome = waitForObservation(timeout: 12) { reply.exists && reply.label.contains("عُثر على وظيفة واحدة") }
        if outcome != .completed {
            captureObservation("voice-arabic-reply-mismatch", app: app, details: "Reply: \(reply.exists ? reply.label : "(not visible)")")
        }
        XCTAssertEqual(outcome, .completed)
        capture("in-app-voice-assistant-arabic", app: app)
        revealTowardTop(input, in: app, swipes: 8)
        input.tap()
        input.typeText("ابحث عن مطعم في الرياض")
        reveal(ask, in: app)
        ask.tap()
        let help = "اطلب البحث عن وظائف"
        XCTAssertEqual(waitForObservation(timeout: 12) { reply.exists && reply.label.contains(help) }, .completed)
        XCTAssertFalse(app.buttons["voice.results"].exists, "An unrelated Arabic request must not run a job search")
    }

    @MainActor
    private func chatComposerSnapshot(in app: XCUIApplication) -> (text: String?, canAsk: Bool)? {
        guard let root = try? app.snapshot() else { return nil }
        var pending: [any XCUIElementSnapshot] = [root]
        var fields: [any XCUIElementSnapshot] = []
        var canAsk: Bool?
        while let element = pending.popLast() {
            if element.elementType == .textField && element.identifier == "voice.question" { fields.append(element) }
            if element.elementType == .button && element.identifier == "voice.ask" {
                guard canAsk == nil else { return nil }
                canAsk = element.isEnabled
            }
            pending.append(contentsOf: element.children)
        }
        guard fields.count <= 1 else { return nil }
        return (fields.first?.value as? String, canAsk == true)
    }

    @MainActor
    private func sendChatCommand(_ command: String, in app: XCUIApplication) {
        let input = element("voice.question", app: app)
        let send = app.buttons["voice.ask"]
        revealTowardTop(input, in: app, swipes: 8)
        input.tap()
        input.typeText(command)
        let ready = waitForObservation(timeout: 20) {
            guard let composer = chatComposerSnapshot(in: app) else { return false }
            return composer.text == command && composer.canAsk
        }
        if ready != .completed { captureObservation("chat-command-not-ready", app: app, details: command) }
        XCTAssertEqual(ready, .completed, "Ask enables once the complete command appears")
        reveal(send, in: app)
        send.tap()
        let accepted = waitForObservation(timeout: 20) {
            guard let composer = chatComposerSnapshot(in: app) else { return false }
            return composer.text != command
        }
        if accepted != .completed { captureObservation("chat-command-not-accepted", app: app, details: command) }
        XCTAssertEqual(accepted, .completed, "Sending a command clears the composer")
    }

    @MainActor
    private func tapChatPrompt(_ id: String, in app: XCUIApplication) {
        let prompt = app.buttons["chat.prompt." + id]
        revealChatPromptChip(prompt, in: app)
        XCTAssertTrue(prompt.isEnabled)
        XCTAssertGreaterThanOrEqual(prompt.frame.height, 44)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Tapping a ready prompt starts with the keyboard closed")
        prompt.tap()
    }

    @MainActor
    func testChatQuickPromptsSendWithoutTypingAndKeepDraft() {
        for arabic in [false, true] {
            let app = launch(largeText: arabic, languages: arabic ? "(ar)" : "(en)")
            let language = arabic ? "ar" : "en"
            tab(arabic ? "المحادثة" : "Chat", in: app)
            XCTAssertFalse(app.staticTexts["chat.appleIntelligenceStatus"].exists, "An offline test session leaves the system status unreported")
            let introduction = app.staticTexts["chat.firstUse"]
            XCTAssertTrue(introduction.waitForExistence(timeout: 5))
            XCTAssertEqual(introduction.label, arabic ? "ابحث عن وظائف، أضف سيرتك الذاتية، أو تحقّق من المتابعات."
                                                     : "Find jobs, add your CV, or check follow-ups.")
            XCTAssertTrue(contentViewport(in: app, navigationPadding: 0).contains(introduction.frame),
                          "The first-use guidance must be visible at the largest text size")
            XCTAssertFalse(app.buttons["chat.prompt.saveFirst"].exists)
            XCTAssertFalse(app.buttons["chat.prompt.compareFirst"].exists)
            let followUps = app.buttons["chat.prompt.followUps"]
            revealChatPromptChip(followUps, in: app)
            let strip = app.scrollViews["chat.quickPrompts"]
            let message = element("voice.question", app: app)
            XCTAssertLessThanOrEqual(introduction.frame.maxY, strip.frame.minY,
                                     "The complete guide stays above the pinned prompts at the largest text size")
            XCTAssertLessThanOrEqual(strip.frame.maxY, message.frame.minY,
                                     "Prompt chips sit immediately above the pinned message field")
            XCTAssertTrue(message.isHittable, "Chat input stays reachable with the bottom prompts")
            XCTAssertEqual(followUps.label, arabic ? "المتابعات" : "Follow-ups",
                           "The accessible button name matches the visible prompt")
            capture("chat-quick-prompts-\(language)", app: app)

            tapChatPrompt("followUps", in: app)
            let reply = app.staticTexts["voice.reply"]
            let answer = arabic ? "لا توجد متابعات مستحقة." : "No follow-ups due."
            XCTAssertEqual(waitForObservation(timeout: 12) {
                guard reply.exists, reply.label == answer else { return false }
                return contentViewport(in: app, navigationPadding: 0).contains(reply.frame)
            }, .completed, "One tap sends the prompt and reveals the reply")
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertFalse(introduction.exists)
            let ask = app.buttons["voice.ask"]
            XCTAssertFalse(ask.exists && ask.isEnabled)
            capture("chat-quick-prompt-reply-\(language)", app: app)

            let input = element("voice.question", app: app)
            revealTowardTop(input, in: app, swipes: 12)
            input.tap()
            let draft = "Draft for later"
            input.typeText(draft)
            let done = app.buttons[arabic ? "انتهيت من الكتابة" : "Done typing"]
            XCTAssertTrue(done.waitForExistence(timeout: 5) && done.isHittable)
            done.tap()
            XCTAssertEqual(waitForObservation(timeout: 10) {
                guard let composer = chatComposerSnapshot(in: app), composer.text == draft, composer.canAsk else { return false }
                return !followUps.exists && !app.buttons["chat.prompt.findFromCV"].exists
                    && !app.buttons["chat.prompt.nextStep"].exists
                    && !app.buttons["chat.prompt.applicationStatus"].exists
            }, .completed, "An unsent draft stays in the composer with ready prompts out of the way")
            app.terminate()
        }
    }

    @MainActor
    func testChatKeepsQuickPromptsAvailableWithLimitedFeatures() {
        let cases = [
            ("en", "disabled", "Chat", "Check iPhone Settings for more Chat features. Quick prompts still work.", "No follow-ups due."),
            ("en", "unavailable", "Chat", "Start with a quick prompt to find jobs or check your applications.", "No follow-ups due."),
            ("ar", "language", "المحادثة", "بعض ردود المحادثة غير متاحة بهذه اللغة. الطلبات الجاهزة متاحة.", "لا توجد متابعات مستحقة.")
        ]
        for (language, reason, chat, expectedNotice, expectedReply) in cases {
            let app = launch(languages: "(" + language + ")", appleIntelligenceReason: reason)
            tab(chat, in: app)
            let status = app.staticTexts["chat.appleIntelligenceStatus"]
            reveal(status, in: app)
            XCTAssertEqual(status.label, expectedNotice)
            capture("chat-quick-prompt-status-" + reason + "-" + language, app: app)
            tapChatPrompt("followUps", in: app)
            let reply = app.staticTexts["voice.reply"]
            XCTAssertEqual(waitForObservation(timeout: 12) { reply.exists && reply.label == expectedReply }, .completed)
            XCTAssertFalse(app.staticTexts["voice.engine"].exists, "The built-in action keeps its actual engine status")
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            app.terminate()
        }
    }

    @MainActor
    func testChatUsesPostingEvidenceForTheFirstEmployerType() {
        let jobs = [
            ("Interface designer", "Startup · employer posting", "شركة ناشئة · وفق إعلان جهة العمل"),
            ("Software engineer", "Government employer · employer posting", "جهة عمل حكومية · وفق إعلان جهة العمل"),
            ("No date role", "Employer type unconfirmed in this posting.", "نوع جهة العمل غير مؤكد في هذا الإعلان.")
        ]
        for arabic in [false, true] {
            let app = launch(largeText: arabic, languages: arabic ? "(ar)" : "(en)", discoveryDates: true, employerLabels: true)
            let chat = arabic ? "المحادثة" : "Chat"
            let search = arabic ? "البحث" : "Search"
            let detail = app.navigationBars[arabic ? "فرصة" : "Opportunity"]
            let question = arabic ? "هل جهة العمل لأول نتيجة شركة ناشئة أو جهة حكومية؟"
                : "Is the first employer a startup or government agency?"
            let reply = app.staticTexts["voice.reply"]
            let posting = app.buttons["chat.employerPosting"]
            let detailTypes = app.descendants(matching: .any).matching(identifier: "discovery.detail.employerType")
            tab(chat, in: app)

            for (index, job) in jobs.enumerated() {
                let (title, english, translated) = job
                sendChatCommand(arabic ? "ابحث عن وظائف \(title)" : "Find \(title) jobs", in: app)
                XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 15))
                sendChatCommand(question, in: app)
                let expected = arabic ? translated : english
                let observed = waitForObservation(timeout: 10) {
                    reply.exists && reply.label.contains(title) && reply.label.contains(expected)
                }
                if observed != .completed {
                    let actual = reply.exists ? reply.label : "(no reply)"
                    captureObservation("chat-employer-type-missing", app: app, details: actual)
                    return XCTFail("Expected the posting evidence for \(title). Actual reply: \(actual)")
                }
                XCTAssertFalse(app.staticTexts["voice.engine"].exists, "A posting-based label does not need a model")
                XCTAssertFalse(app.buttons["chat.reviewSearch"].exists, "An employer lookup must stay focused on its posting")
                reveal(posting, in: app)
                capture("chat-employer-\(index)-\(arabic ? "ar" : "en")", app: app)
                posting.tap()
                XCTAssertTrue(detail.waitForExistence(timeout: 8))
                XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "The shortcut must open the same posting")
                if index < 2 {
                    let type = detailTypes.firstMatch
                    for _ in 0..<4 where !type.exists { app.swipeUp() }
                    XCTAssertTrue(type.exists)
                    XCTAssertEqual(detailTypes.count, 1, "Read the label once, without a second focus on its decorative symbol")
                    XCTAssertEqual(type.label, expected)
                } else {
                    XCTAssertEqual(detailTypes.count, 0, "A reference to government clients or startup customers is not employer evidence")
                }
                detail.buttons.firstMatch.tap()
                tab(chat, in: app)
            }

            tab(search, in: app)
            let remote = app.switches["discovery.remote"]
            for _ in 0..<4 where !remote.exists || !remote.isHittable { app.swipeDown(velocity: .fast) }
            revealTowardTop(remote, in: app, swipes: 12)
            XCTAssertEqual(remote.value as? String, "0")
            remote.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertEqual(remote.value as? String, "1", "Use an unsent change to the native Search filter")
            tab(chat, in: app)
            XCTAssertFalse(posting.exists, "Changing Search filters hides the original posting action")
            sendChatCommand(question, in: app)
            let needsSearch = arabic ? "أجرِ بحثًا حاليًا للتحقق من جهة العمل في أول نتيجة."
                 : "Run a current search to check the employer in the first result."
            XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label.contains(needsSearch) }, .completed)
            XCTAssertFalse(posting.exists)
            app.terminate()
        }
    }

    @MainActor
    func testChatComparesTheFirstJobUsingSavedSkillsAndOpensReview() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", savedSaudiCity: arabic ? "الرياض" : "Riyadh",
                             savedCVSearch: true, profileComparison: true)
            let chat = arabic ? "المحادثة" : "Chat"
            tab(chat, in: app)
            sendChatCommand(arabic ? "أبغى وظيفة Software engineer في Toronto" : "Find software engineer jobs in Toronto", in: app)
            XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 15))
            tapChatPrompt("compareFirst", in: app)
            let reply = app.staticTexts["voice.reply"]
            let heading = arabic ? "مهارات مذكورة في ملفك وفي الإعلان" : "Skills in your profile and this posting"
            let expected = [heading, "Build and test iPhone features with Swift.",
                            "يُفضّل وجود خبرة في أتمتة الاختبارات.", "Weekend coverage is required."]
            let gotEvidence = waitForObservation(timeout: 15) { reply.exists && expected.allSatisfy { reply.label.contains($0) } }
            if gotEvidence != .completed { captureObservation("chat-profile-evidence-missing", app: app, details: heading) }
            XCTAssertEqual(gotEvidence, .completed)
            XCTAssertFalse(reply.label.contains("SQL"), "A saved but unmentioned skill cannot count as overlap")
            XCTAssertFalse(reply.label.contains("example@example.invalid"), "Contact details are irrelevant to this comparison")
            XCTAssertFalse(app.staticTexts["voice.engine"].exists, "The built-in comparison cannot claim Apple Intelligence")
            XCTAssertTrue(reply.label.contains("Synthetic employer"), "The comparison identifies the employer for the job")
            capture(arabic ? "chat-profile-comparison-ar" : "chat-profile-comparison-en", app: app)
            let save = app.buttons["chat.saveOpportunity"]
            reveal(save, in: app)
            XCTAssertTrue(hasVisibleHittableFrame(save, in: app), "The comparison offers a reachable save action")
            capture(arabic ? "chat-profile-comparison-save-ar" : "chat-profile-comparison-save-en", app: app)

            let review = app.buttons["chat.reviewSearch"]
            reveal(review, in: app); review.tap()
            let total = app.staticTexts["discovery.currentSearchApply.results"]
            XCTAssertTrue(total.waitForExistence(timeout: 20) && total.label.contains(arabic ? "١" : "1"))
            XCTAssertTrue(app.tabBars.buttons[arabic ? "البحث" : "Search"].isSelected)
            XCTAssertFalse(app.buttons["application.review.submit"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testPostingDetailComparesTheSelectedJobWithSavedSkills() {
        let app = launch(savedSaudiCity: "Riyadh", savedCVSearch: true, profileComparison: true)
        tab("Search", in: app)
        let search = app.buttons["discovery.search"]
        reveal(search, in: app); search.tap()
        let selected = element("discovery.job.fixture-engineer", app: app)
        tapVisibleText(selected, in: app)
        let compare = app.buttons["discovery.compareProfile"]
        reveal(compare, in: app); compare.tap()
        let sharedSkill = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
            "discovery.profileSkillEvidence", "Build and test iPhone features with Swift.")).firstMatch
        XCTAssertTrue(sharedSkill.waitForExistence(timeout: 15) && sharedSkill.label.contains("Swift"))
        XCTAssertTrue(app.staticTexts["Other details to review"].exists)
        capture("selected-job-profile-comparison", app: app)
    }

    @MainActor
    func testChatComparisonGuidesMissingSearchSkillsAndEditedFilters() {
        let app = launch()
        tab("Chat", in: app)
        let command = "Compare the first job with my CV"
        let reply = app.staticTexts["voice.reply"]
        sendChatCommand(command, in: app)
        XCTAssertEqual(waitForObservation(timeout: 12) { reply.exists && reply.label.contains("Run a current search") }, .completed)
        sendChatCommand("Find software engineer jobs in Toronto", in: app)
        XCTAssertTrue(app.buttons["voice.results"].waitForExistence(timeout: 15))
        sendChatCommand(command, in: app)
        XCTAssertEqual(waitForObservation(timeout: 12) { reply.exists && reply.label.contains("Add skills to your profile") }, .completed)
        let profile = app.buttons["voice.profile"]
        reveal(profile, in: app); profile.tap()
        let editor = app.navigationBars["Application profile"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.buttons["Cancel"].tap()
        tab("Search", in: app)
        let remote = app.switches["discovery.remote"]
        revealTowardTop(remote, in: app, swipes: 8)
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(remote.value as? String, "1")
        tab("Chat", in: app)
        sendChatCommand(command, in: app)
        XCTAssertEqual(waitForObservation(timeout: 12) { reply.exists && reply.label.contains("Run a current search") }, .completed)
        XCTAssertFalse(profile.exists, "An edited search cannot reuse the previous posting or profile prompt")
    }

    @MainActor
    func testSavedSearchAtLargestTextKeepsFollowUpsVisibleAndSearchable() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Compact toolbar search requires iOS 26") }
        for arabic in [false, true] {
            let app = launch(largeText: true, availability: "disabled", orphanRecord: true,
                             languages: arabic ? "(ar)" : "(en)", dueFollowUp: true)
            tab(arabic ? "المحفوظات" : "Saved", in: app)
            element("saved.filter", app: app).tap()
            chooseMenu(arabic ? "المتابعات" : "Follow-ups", in: app)
            let role = app.staticTexts["Record without a bookmark"]
            XCTAssertTrue(role.waitForExistence(timeout: 5))
            XCTAssertTrue(contentViewport(in: app).contains(role.frame), "The first follow-up title must fit before searching")
            let search = app.navigationBars.buttons[arabic ? "بحث" : "Search"]
            XCTAssertTrue(search.waitForExistence(timeout: 5) && search.isHittable, "Saved needs a visible search button")
            capture("saved-search-largest-followups-\(arabic ? "ar" : "en")", app: app)
            search.tap()
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5) && field.isHittable)
            field.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed, "Saved search needs a visible keyboard")
            capture("saved-search-largest-focused-\(arabic ? "ar" : "en")", app: app)
            field.typeText("nomatch-query")
            let empty = app.staticTexts[arabic ? "لا توجد متابعات مطابقة." : "No follow-ups match."]
            XCTAssertTrue(empty.waitForExistence(timeout: 5), "Toolbar search must filter the saved follow-ups")
            XCTAssertFalse(role.exists)
            app.terminate()
        }
    }

    @MainActor
    func testChatOpensTheSavedFollowUpsInBothLanguages() {
        for arabic in [false, true] {
            let app = launch(availability: "disabled", orphanRecord: true, connectedBookmark: true,
                             languages: arabic ? "(ar)" : "(en)", dueFollowUp: true)
            let savedTab = arabic ? "المحفوظات" : "Saved"
            let chatTab = arabic ? "المحادثة" : "Chat"
            let filterLabel = arabic ? "المتابعات" : "Follow-ups"
            let ordinaryBookmark = app.staticTexts["Connected bookmark for retained record"]
            let dueRole = app.staticTexts["Record without a bookmark"]
            tab(savedTab, in: app)
            reveal(ordinaryBookmark, in: app)
            tab(chatTab, in: app)
            tapChatPrompt("nextStep", in: app)
            let reply = app.staticTexts["voice.reply"]
            XCTAssertTrue(reply.waitForExistence(timeout: 10))
            let count = arabic ? "١" : "1"
            XCTAssertTrue(reply.label.contains(count), "Only the local record with a saved follow-up is due: \(reply.label)")
            capture("chat-followup-count-\(arabic ? "ar" : "en")", app: app)
            let open = app.buttons["chat.followUps"]
            XCTAssertTrue(open.waitForExistence(timeout: 5), "A due count needs a direct route to the matching saved records")
            reveal(open, in: app)
            open.tap()
            XCTAssertTrue(app.tabBars.buttons[savedTab].isSelected)
            let filter = element("saved.filter", app: app)
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertTrue((filter.label + " " + (filter.value as? String ?? "")).contains(filterLabel))
            XCTAssertTrue(dueRole.waitForExistence(timeout: 5))
            XCTAssertTrue(contentViewport(in: app).contains(dueRole.frame), "The first follow-up title must be readable without a swipe")
            XCTAssertFalse(ordinaryBookmark.exists, "The same posting in a different scope has no follow-up")
            capture("chat-followup-saved-\(arabic ? "ar" : "en")", app: app)

            dueRole.tap()
            let draftAction = app.buttons["saved.followUp.draft"]
            reveal(draftAction, in: app)
            draftAction.tap()
            let draft = app.staticTexts["saved.followUp.text"]
            XCTAssertTrue(draft.waitForExistence(timeout: 5))
            XCTAssertTrue(draft.label.contains(arabic ? "أود متابعة طلب التقديم" : "I’m following up on my application"))
            XCTAssertTrue(draft.label.contains("Record without a bookmark") && draft.label.contains("Synthetic employer"))
            XCTAssertFalse(draft.label.contains("My private retained note"))
            let copy = app.buttons["saved.followUp.copy"]
            reveal(copy, in: app)
            copy.tap()
            XCTAssertEqual(copy.label, arabic ? "تم نسخ رسالة المتابعة." : "Follow-up copied.")
            capture("saved-follow-up-draft-\(arabic ? "ar" : "en")", app: app)
            app.navigationBars.buttons[arabic ? "تم" : "Done"].tap()

            tab(chatTab, in: app)
            sendChatCommand(arabic ? "افتح متابعاتي" : "Open my follow-ups", in: app)
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertTrue(app.tabBars.buttons[savedTab].isSelected)
            XCTAssertTrue(dueRole.waitForExistence(timeout: 5))
            XCTAssertFalse(ordinaryBookmark.exists)
            app.terminate()
        }
    }

    @MainActor
    func testChatResumesAnExistingReviewWithoutApprovingIt() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "prefilled-review")
            tab(arabic ? "التقديم" : "Apply", in: app)
            let prepared = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "متابعة مراجعة" : "Continue review", "Synthetic role 01")).firstMatch
            XCTAssertTrue(prepared.waitForExistence(timeout: 10), "A current review must be available before asking Chat to open it")
            tab(arabic ? "المحادثة" : "Chat", in: app)
            tapChatPrompt("nextStep", in: app)
            let continueReview = app.buttons["chat.continueReview"]
            reveal(continueReview, in: app)
            continueReview.tap()
            XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Synthetic role 01"].waitForExistence(timeout: 5))
            let message = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Shown message")).firstMatch
            XCTAssertTrue(message.waitForExistence(timeout: 5), "Chat should resume the prepared review and keep its choices")
            capture("chat-resumes-review-\(arabic ? "ar" : "en")", app: app)
            let approval = app.switches["application.review.approval"]
            reveal(approval, in: app, swipes: 16)
            XCTAssertEqual(approval.value as? String, "0")
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app)
            XCTAssertFalse(submit.isEnabled, "Opening a review cannot grant approval or enable submission")
            app.terminate()
        }
    }

    @MainActor
    func testChatReportsApplicationReceiptsAndOpensActivity() {
        for arabic in [false, true] {
            let id = UUID().uuidString
            let chat = arabic ? "المحادثة" : "Chat"
            let apply = arabic ? "التقديم" : "Apply"
            let receipts = arabic ? "إيصالات التقديم" : "Application receipts"
            let question = arabic ? "وش صار على طلباتي؟" : "How many applications did I send?"
            let expectedCounts = arabic ? ["١", "٢"] : ["1", "2"]
            let app = launch(id: id, languages: arabic ? "(ar)" : "(en)", applicationHistory: "cv-details")
            tab(chat, in: app)
            tapChatPrompt("nextStep", in: app)
            let next = app.staticTexts["voice.reply"]
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertTrue(next.label.contains(arabic ? "قبل إعادة المحاولة" : "before trying again"))
            reveal(app.buttons["chat.applicationActivity"], in: app)
            tapChatPrompt("applicationStatus", in: app)
            let reply = app.staticTexts["voice.reply"]
            XCTAssertTrue(reply.waitForExistence(timeout: 20))
            guard reply.label.hasPrefix(receipts) else {
                captureObservation("chat-receipts-before", app: app, details: reply.label)
                return XCTFail("Chat must report the receipt states. Actual reply: \(reply.label)")
            }
            XCTAssertEqual(reply.label.split(whereSeparator: { !$0.isNumber }).map(String.init), expectedCounts,
                           "The draft and test confirmations cannot count as provider-confirmed sends")
            XCTAssertTrue(reply.label.contains(arabic ? "بحاجة إلى تحقق" : "To verify"))
            capture("chat-application-receipts-\(arabic ? "ar" : "en")", app: app)
            let activity = app.buttons["chat.applicationActivity"]
            reveal(activity, in: app)
            XCTAssertEqual(activity.label, arabic ? "عرض إيصالات الإرسال" : "View receipts")
            activity.tap()
            XCTAssertTrue(app.tabBars.buttons[apply].isSelected)
            let heading = app.staticTexts["applications.receipts"]
            XCTAssertEqual(waitForObservation(timeout: 12) {
                heading.exists && contentViewport(in: app).contains(heading.frame)
            }, .completed, "The activity shortcut must put the actual receipts on screen")
            XCTAssertTrue(app.staticTexts["Synthetic confirmed example"].exists)
            XCTAssertFalse(app.buttons["application.review.submit"].exists, "Viewing receipts does not open submission review")
            capture("chat-receipts-activity-\(arabic ? "ar" : "en")", app: app)
            app.terminate()

            if !arabic {
                let cached = launch(id: id, applicationHistory: "cv-details-offline")
                tab(chat, in: cached)
                sendChatCommand(question, in: cached)
                let saved = cached.staticTexts["voice.reply"]
                XCTAssertTrue(saved.waitForExistence(timeout: 20))
                XCTAssertTrue(saved.label.hasPrefix("Saved history from "), saved.label)
                let counts = saved.label.split(whereSeparator: { !$0.isNumber }).suffix(2).map(String.init)
                XCTAssertEqual(counts, expectedCounts, "Losing the connection must preserve the saved receipt counts")
                XCTAssertTrue(cached.buttons["chat.applicationActivity"].exists)
                capture("chat-application-receipts-saved", app: cached)
                cached.terminate()
            }
        }
    }

    @MainActor
    func testChatExplainsWhenNothingIsReadyForFollowUpOrReview() {
        let app = launch()
        tab("Chat", in: app)
        let reply = app.staticTexts["voice.reply"]
        sendChatCommand("Which follow-ups are due?", in: app)
        XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == "No follow-ups due." }, .completed)
        XCTAssertFalse(app.buttons["chat.followUps"].exists)
        sendChatCommand("Continue my application review", in: app)
        XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == "No application reviews are ready to resume." }, .completed)
        sendChatCommand("What is my application status?", in: app)
        XCTAssertEqual(waitForObservation(timeout: 10) {
            reply.exists && reply.label == "Application receipts are unavailable. Open Apply to check your workspace."
        }, .completed)
        XCTAssertTrue(app.tabBars.buttons["Chat"].isSelected)
    }

    @MainActor
    func testChatCVImportCommandOpensFilesWithoutChangingSavedCV() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", savedSaudiCity: arabic ? "الرياض" : "Riyadh", savedCVSearch: true)
            let chat = arabic ? "المحادثة" : "Chat"
            let profileTitle = arabic ? "ملف التقديم" : "Application profile"
            let cancelTitle = arabic ? "إلغاء" : "Cancel"
            tab(chat, in: app)
            XCTAssertFalse(app.buttons["chat.chooseCV"].exists, "A saved CV does not need the empty-profile shortcut")
            sendChatCommand(arabic ? "استبدل سيرتي الذاتية" : "Import my CV", in: app)
            let files = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(files.waitForExistence(timeout: 20), "The typed command opens the system PDF picker")
            let recents = app.tabBars["DOC.browsingModeTabBar"].buttons.matching(
                NSPredicate(format: "label IN %@", ["Recents", "الحديثة"])).element
            XCTAssertTrue(recents.waitForExistence(timeout: 10)); recents.tap()
            let cancel = files.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "إلغاء"])).element
            XCTAssertTrue(cancel.waitForExistence(timeout: 10)); cancel.tap()
            let profile = app.navigationBars[profileTitle]
            XCTAssertTrue(profile.waitForExistence(timeout: 5))
            let filename = app.staticTexts["application.resume.currentFilename"]
            reveal(filename, in: app)
            XCTAssertEqual(filename.label, "Example CV.pdf")
            profile.buttons[cancelTitle].tap()
            XCTAssertTrue(app.tabBars.buttons[chat].isSelected)
            XCTAssertFalse(app.buttons["chat.chooseCV"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testChatPrefillsEditableSearchFromSavedCV() {
        for arabic in [false, true] {
            let searchTab = arabic ? "البحث" : "Search"
            let app = launch(languages: arabic ? "(ar)" : "(en)",
                             savedSaudiCity: arabic ? "الرياض" : "Riyadh", savedCVSearch: true)
            let remote = app.switches["discovery.remote"]
            if !arabic {
                tab(searchTab, in: app)
                reveal(remote, in: app)
                let remoteControl = remote.switches.firstMatch
                XCTAssertTrue(remoteControl.exists && remoteControl.isHittable)
                remoteControl.tap()
                XCTAssertEqual(waitForObservation(timeout: 5) { remote.value as? String == "1" }, .completed)
            }
            tab(arabic ? "المحادثة" : "Chat", in: app)
            if arabic {
                sendChatCommand("ابحث عن وظائف في جدة بسيرتي الذاتية", in: app)
            } else {
                tapChatPrompt("findFromCV", in: app)
            }

            let role = element("discovery.keywords", app: app)
            let city = app.textFields["discovery.location"]
            let language = arabic ? "ar" : "en"
            let opened = waitForObservation(timeout: 10) {
                app.tabBars.buttons[searchTab].isSelected && role.exists
            }
            if opened != .completed {
                let reply = app.staticTexts["voice.reply"]
                captureObservation("chat-cv-search-before-\(language)", app: app,
                                   details: reply.exists ? reply.label : "No Chat reply")
                tab(searchTab, in: app)
                revealTowardTop(role, in: app, swipes: 8)
                captureObservation("chat-cv-search-literal-\(language)", app: app,
                                   details: "Actual role: \(role.value ?? "(empty)"); location: \(city.value ?? "(empty)")")
                return XCTFail("A CV search request should open the editable Search fields")
            }
            XCTAssertEqual(role.value as? String, arabic ? "مهندس برمجيات" : "Software Engineer")
            XCTAssertEqual(city.value as? String, arabic ? "جدة" : "Riyadh")
            XCTAssertFalse(app.buttons["discovery.searchOutcome"].exists, "The user checks the prefilled filters before searching")
            capture("chat-cv-search-ready-\(language)", app: app)
            if !arabic {
                reveal(remote, in: app)
                XCTAssertEqual(remote.value as? String, "1", "Keep the existing work arrangement filter")
            }
            let search = app.buttons["discovery.search"]
            reveal(search, in: app)
            XCTAssertTrue(search.isEnabled)
            search.tap()
            XCTAssertTrue(app.buttons["discovery.searchOutcome"].waitForExistence(timeout: 12))
            app.terminate()
        }
    }

    @MainActor
    func testChatCVSearchOffersPDFWhenMissing() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)")
            let chat = arabic ? "المحادثة" : "Chat"
            tab(chat, in: app)
            XCTAssertFalse(app.buttons["chat.prompt.findFromCV"].exists)
            XCTAssertTrue(app.buttons["chat.chooseCV"].exists)
            sendChatCommand(arabic ? "ابحث عن وظائف بسيرتي الذاتية" : "Find jobs from my CV", in: app)

            let reply = app.staticTexts["voice.reply"]
            let explanation = arabic ? "السيرة الذاتية بصيغة PDF مطلوبة" : "PDF CV needed"
            let responded = waitForObservation(timeout: 10) { reply.exists && reply.label.contains(explanation) }
            if responded != .completed {
                captureObservation("chat-cv-search-missing-before-\(arabic ? "ar" : "en")", app: app,
                                   details: reply.exists ? reply.label : "No Chat reply")
                return XCTFail("A CV search needs to offer a way to choose the missing PDF")
            }
            XCTAssertTrue(app.tabBars.buttons[chat].isSelected)
            XCTAssertFalse(app.buttons["voice.results"].exists)
            let choose = app.buttons["chat.chooseCV"]
            reveal(choose, in: app)
            XCTAssertTrue(choose.exists && choose.isHittable)
            capture("chat-cv-search-missing-\(arabic ? "ar" : "en")", app: app)
            choose.tap()
            XCTAssertTrue(app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].waitForExistence(timeout: 20))
            app.terminate()
        }
    }

    @MainActor
    func testChatDoesNotReviewUnsubmittedOrEmptySearch() {
        let app = launch(currentSearchApply: "full")
        let reply = app.staticTexts["voice.reply"]
        func requestReview(expecting message: String) {
            tab("Chat", in: app)
            sendChatCommand("Review this search", in: app)
            let answered = waitForObservation(timeout: 15) { reply.exists && reply.label.contains(message) }
            if answered != .completed { captureObservation("chat-search-review-reply", app: app, details: message) }
            XCTAssertEqual(answered, .completed)
            XCTAssertTrue(app.tabBars.buttons["Chat"].isSelected)
        }

        let needsSearch = "Run a complete current search"
        requestReview(expecting: needsSearch)
        tab("Search", in: app)
        let search = app.buttons["discovery.search"]
        let current = app.buttons["discovery.searchOutcome"]
        reveal(search, in: app)
        search.tap()
        reveal(current, in: app)
        XCTAssertTrue(current.label.contains("20"), "The first page should contain synthetic jobs")
        let remote = app.switches["discovery.remote"]
        revealTowardTop(remote, in: app, swipes: 8)
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(remote.value as? String, "1")
        requestReview(expecting: needsSearch)

        tab("Search", in: app)
        reveal(search, in: app)
        search.tap()
        reveal(current, in: app)
        XCTAssertTrue(current.label.contains("No matches"), "All of the synthetic roles are on-site")
        requestReview(expecting: "No matching jobs in these boards.")
    }

    @MainActor
    func testChatKeepsItsRequestWhenLeavingDuringSearch() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "chat-interrupted")
            let chat = arabic ? "المحادثة" : "Chat"
            let search = arabic ? "البحث" : "Search"
            let draft = arabic ? "ابحث عن وظائف synthetic" : "Find synthetic jobs"
            let input = element("voice.question", app: app)
            tab(chat, in: app)
            sendChatCommand(draft, in: app)
            XCTAssertFalse(input.isEnabled, "The first request must still be in flight")

            tab(search, in: app)
            let role = app.textFields["discovery.keywords"]
            XCTAssertEqual(waitForObservation(timeout: 5) {
                role.exists && role.value as? String == "synthetic"
            }, .completed, "The pending request must have reached Search")

            let searchButton = app.buttons["discovery.search"]
            let stopButton = app.buttons["discovery.cancel"]
            if !searchButton.exists && !stopButton.exists { app.swipeUp() }
            let stopped = waitForObservation(timeout: 8) {
                searchButton.exists && searchButton.isEnabled && !stopButton.exists
            }
            let noResultsWhileStopped = !app.buttons["discovery.searchOutcome"].exists

            tab(chat, in: app)
            let restored = waitForObservation(timeout: 8) {
                guard let composer = chatComposerSnapshot(in: app) else { return false }
                return composer.text == draft && composer.canAsk
            }
            if stopped != .completed || restored != .completed {
                captureObservation("chat-interrupted-request", app: app, details: "Search stopped: \(stopped); draft restored: \(restored)")
            }
            XCTAssertEqual(stopped, .completed, "Leaving Chat must cancel its in-flight employer-board request")
            XCTAssertTrue(noResultsWhileStopped, "The canceled request must not publish results")
            XCTAssertEqual(restored, .completed, "Returning to Chat must restore the draft and enable Ask")
            XCTAssertFalse(app.staticTexts["voice.reply"].exists)
            capture(arabic ? "chat-interrupted-draft-ar" : "chat-interrupted-draft-en", app: app)

            let ask = app.buttons["voice.ask"]
            reveal(ask, in: app)
            ask.tap()
            let reply = app.staticTexts["voice.reply"]
            let count = arabic ? "٢٥" : "25"
            XCTAssertEqual(waitForObservation(timeout: 15) { reply.exists && reply.label.contains(count) }, .completed)
            reveal(app.buttons["voice.results"], in: app)
            XCTAssertFalse(app.tabBars.buttons[search].isSelected, "The retry shows its result in Chat first")
            app.terminate()
        }
    }

    @MainActor
    func testChatOffersOneTapReviewForItsCompletedSearch() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full")
            let chat = arabic ? "المحادثة" : "Chat"
            let search = arabic ? "البحث" : "Search"
            tab(chat, in: app)
            XCTAssertFalse(app.buttons["chat.reviewSearch"].exists)
            sendChatCommand(arabic ? "ابحث عن وظائف Synthetic" : "Find synthetic jobs", in: app)
            let reply = app.staticTexts["voice.reply"]
            let count = arabic ? "٢٥" : "25"
            XCTAssertEqual(waitForObservation(timeout: 15) { reply.exists && reply.label.contains(count) }, .completed)
            let review = app.buttons["chat.reviewSearch"]
            reveal(review, in: app)
            capture(arabic ? "chat-review-action-ar" : "chat-review-action-en", app: app)
            review.tap()
            let total = app.staticTexts["discovery.currentSearchApply.results"]
            let opened = total.waitForExistence(timeout: 15)
            if !opened { captureObservation("chat-result-review-missing", app: app, details: "Expected \(count) results") }
            XCTAssertTrue(opened && total.label.contains(count))
            XCTAssertTrue(app.tabBars.buttons[search].isSelected)
            capture(arabic ? "chat-review-opened-ar" : "chat-review-opened-en", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatSearchesByCityWithoutRoleAndReviewsTheResults() {
        func displayedLabel(_ element: XCUIElement) -> String {
            element.label.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
        }
        for arabic in [false, true] {
            let id = UUID().uuidString
            print("Paged Chat acceptance ID \(arabic ? "ar" : "en"): \(id)")
            let app = launch(id: id, languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full", syntheticSearchAd: true)
            let chat = arabic ? "المحادثة" : "Chat"
            let search = arabic ? "البحث" : "Search"
            let city = arabic ? "الرياض" : "Riyadh"
            let command = arabic ? "ابحث عن وظائف في \(city)" : "Find jobs in \(city)"
            tab(chat, in: app)
            sendChatCommand(command, in: app)

            let reply = app.staticTexts["voice.reply"]
            let count = arabic ? "٢٥" : "25"
            let outcome = waitForObservation(timeout: 12) { reply.exists && reply.label.contains(count) }
            if outcome != .completed {
                let actual = reply.exists ? reply.label : "No reply"
                captureObservation("chat-city-search-before", app: app, details: actual)
                return XCTFail("\(command) should match all 25 fictional jobs in the city. Actual reply: \(actual)")
            }

            let results = app.buttons["voice.results"]
            reveal(results, in: app)
            results.tap()
            let cityField = app.textFields["discovery.location"]
            revealTowardTop(cityField, in: app, swipes: 8)
            XCTAssertEqual(cityField.value as? String, city)
            let roleField = app.textFields["discovery.keywords"]
            revealTowardTop(roleField, in: app)
            XCTAssertEqual(roleField.value as? String, roleField.placeholderValue, "The role field should stay empty")
            capture(arabic ? "chat-city-filters-ar" : "chat-city-filters-en", app: app)

            let searchLink = app.buttons["discovery.searchOutcome"]
            reveal(searchLink, in: app)
            let before = displayedLabel(searchLink)
            capture(arabic ? "chat-city-first-page-ar" : "chat-city-first-page-en", app: app)
            let ad = element("discovery.ad.inline", app: app)
            reveal(ad, in: app, swipes: 20)
            let more = app.buttons["discovery.loadMore"]
            reveal(more, in: app, swipes: 30)
            more.tap()
            let lastJob = element("discovery.job.fixture-bulk-25", app: app)
            reveal(lastJob, in: app)
            XCTAssertTrue(lastJob.exists && lastJob.isHittable, "The second page reaches the last matching job")
            revealTowardTop(ad, in: app, swipes: 30)
            revealTowardTop(searchLink, in: app, swipes: 12)
            let after = displayedLabel(searchLink)
            capture(arabic ? "chat-city-final-page-ar" : "chat-city-final-page-en", app: app)

            tab(chat, in: app)
            let review = app.buttons["chat.reviewSearch"]
            revealTowardTop(reply, in: app, swipes: 8)
            let opensResults = results.exists
            let opensReview = review.exists
            let expectedFirst = arabic ? "عرض النتائج · ٢٠ من ٢٥" : "View results · 20 of 25"
            let expectedLast = arabic ? "عرض النتائج · ٢٥" : "View results · 25"
            let observed = "First page: \(before). Final page: \(after). Chat results: \(opensResults). Chat review: \(opensReview)."
            print(observed)
            if before != expectedFirst || after != expectedLast || !opensResults || !opensReview {
                captureObservation("chat-city-pagination-handoff", app: app, details: observed)
                return XCTFail(observed)
            }
            XCTAssertTrue(reply.label.contains(count))
            reveal(review, in: app)
            review.tap()
            let total = app.staticTexts["discovery.currentSearchApply.results"]
            XCTAssertTrue(total.waitForExistence(timeout: 15) && total.label.contains(count))
            XCTAssertTrue(app.tabBars.buttons[search].isSelected)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            XCTAssertEqual(consent.value as? String, "0")
            XCTAssertFalse(app.buttons["discovery.currentSearchApply.prepare"].isEnabled)
            capture(arabic ? "chat-city-review-ar" : "chat-city-review-en", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatOpensJobAlertSetupForACompletedZeroMatchSearch() {
        for arabic in [false, true] {
            let app = launch(largeText: arabic, languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full")
            let chatTab = arabic ? "المحادثة" : "Chat"
            let searchTab = arabic ? "البحث" : "Search"
            let watchCommand = arabic ? "راقب هذا البحث" : "Watch this search"
            let reply = app.staticTexts["voice.reply"]
            tab(chatTab, in: app)

            sendChatCommand(watchCommand, in: app)
            let guidance = arabic ? "أكمل بحثاً ناجحاً قبل تفعيل تنبيهات الوظائف."
                : "Complete a successful search before turning on job alerts."
            XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == guidance }, .completed)
            XCTAssertTrue(app.tabBars.buttons[chatTab].isSelected)
            XCTAssertFalse(app.buttons["chat.jobAlerts"].exists)

            if arabic {
                sendChatCommand("ابحث عن وظائف nonexistent", in: app)
                let empty = "لا توجد وظائف مطابقة في لوحات التوظيف هذه."
                XCTAssertEqual(waitForObservation(timeout: 15) { reply.exists && reply.label == empty }, .completed)
                let jobAlerts = app.buttons["chat.jobAlerts"]
                reveal(jobAlerts, in: app)
                XCTAssertEqual(jobAlerts.label, "تنبيهات الوظائف الجديدة")
                jobAlerts.tap()
            } else {
                tab(searchTab, in: app)
                replace(element("discovery.keywords", app: app), with: "nonexistent", in: app)
                finishTyping(in: app)
                let search = app.buttons["discovery.search"]
                reveal(search, in: app); search.tap()
                let outcome = app.buttons["discovery.searchOutcome"]
                XCTAssertTrue(outcome.waitForExistence(timeout: 12))
                tab(chatTab, in: app)
                tapChatPrompt("watchSearch", in: app)
            }

            let enable = app.buttons["discovery.alerts.enable"]
            let preview = element("discovery.alerts.searchPreview", app: app)
            let showedSetup = waitForObservation(timeout: 10) {
                guard app.tabBars.buttons[searchTab].isSelected, enable.exists, enable.isHittable, preview.exists else { return false }
                let viewport = contentViewport(in: app, navigationPadding: 0)
                return viewport.contains(preview.frame) && viewport.contains(enable.frame)
            }
            if showedSetup != .completed {
                captureObservation("chat-job-alerts-setup-missing", app: app, details: watchCommand)
            }
            XCTAssertEqual(showedSetup, .completed, "Chat must show the alert preview and confirmation above the glass tabs")
            XCTAssertTrue(preview.label.contains("nonexistent") && preview.label.contains("Synthetic employer"),
                          "The exact query and employer board must be visible before enabling alerts")
            if arabic { XCTAssertTrue(app.navigationBars["البحث"].exists, "The short Search title must fit at the largest text size") }
            XCTAssertFalse(element("discovery.alerts.watchedSummary", app: app).exists)
            capture(arabic ? "chat-job-alerts-ar" : "chat-job-alerts-en", app: app)
            enable.tap()

            let watch = element("discovery.alerts.watchedSummary", app: app)
            let watching = arabic ? "تتم مراقبة هذا البحث" : "Watching this search"
            XCTAssertEqual(waitForObservation(timeout: 12) {
                watch.exists && watch.label.contains(watching) && watch.label.contains("nonexistent")
            }, .completed, "A deliberate tap must watch the exact zero-match query")

            if !arabic {
                tab(chatTab, in: app)
                sendChatCommand("Find unprecedented jobs", in: app)
                let jobAlerts = app.buttons["chat.jobAlerts"]
                reveal(jobAlerts, in: app)
                jobAlerts.tap()
                let replaceWatch = app.buttons["discovery.alerts.replace"]
                reveal(replaceWatch, in: app)
                XCTAssertTrue(preview.exists && preview.label.contains("unprecedented"))
                XCTAssertTrue(watch.exists && watch.label.contains("nonexistent"),
                              "Opening another alert setup preserves the current watch")
                replaceWatch.tap()
                XCTAssertEqual(waitForObservation(timeout: 12) {
                    watch.exists && watch.label.contains("unprecedented")
                }, .completed, "Replacing a watch requires its own deliberate tap")
            }
            app.terminate()
        }
    }

    @MainActor
    func testChatOpensAnExistingJobAlertAfterRelaunch() {
        for arabic in [false, true] {
            let id = UUID().uuidString
            let languages = arabic ? "(ar)" : "(en)"
            let chatTab = arabic ? "المحادثة" : "Chat"
            let searchTab = arabic ? "البحث" : "Search"
            let watchCommand = arabic ? "راقب هذا البحث" : "Watch this search"
            let app = launch(id: id, largeText: arabic, languages: languages, currentSearchApply: "full")
            tab(chatTab, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف nonexistent" : "Find nonexistent jobs", in: app)
            let shortcut = app.buttons["chat.jobAlerts"]
            reveal(shortcut, in: app)
            shortcut.tap()
            let enable = app.buttons["discovery.alerts.enable"]
            reveal(enable, in: app)
            enable.tap()
            let watch = element("discovery.alerts.watchedSummary", app: app)
            XCTAssertEqual(waitForObservation(timeout: 12) {
                watch.exists && watch.label.contains("nonexistent")
            }, .completed)
            app.terminate()

            let reopened = launch(id: id, largeText: arabic, languages: languages, currentSearchApply: "full")
            tab(chatTab, in: reopened)
            sendChatCommand(watchCommand, in: reopened)
            let reply = reopened.staticTexts["voice.reply"]
            let guidance = arabic ? "أكمل بحثاً ناجحاً قبل تفعيل تنبيهات الوظائف."
                : "Complete a successful search before turning on job alerts."
            XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == guidance }, .completed)
            XCTAssertTrue(reopened.tabBars.buttons[chatTab].isSelected)

            tapChatPrompt("manageAlerts", in: reopened)
            let restored = element("discovery.alerts.watchedSummary", app: reopened)
            let prior = arabic ? "تتم مراقبة بحث سابق" : "Watching a previous search"
            let opened = waitForObservation(timeout: 10) {
                guard reopened.tabBars.buttons[searchTab].isSelected, restored.exists else { return false }
                return contentViewport(in: reopened, navigationPadding: 0).contains(restored.frame)
                    && restored.label.contains(prior) && restored.label.contains("nonexistent")
            }
            if opened != .completed {
                captureObservation("chat-existing-job-alert-missing", app: reopened, details: reply.exists ? reply.label : "")
            }
            XCTAssertEqual(opened, .completed, "Chat must reveal the saved alert without requiring another search")
            let viewSearch = reopened.buttons["discovery.alerts.view"]
            let actionVisible = waitForObservation(timeout: 6) {
                viewSearch.exists && viewSearch.isHittable
                    && contentViewport(in: reopened, navigationPadding: 0).contains(viewSearch.frame)
            }
            if actionVisible != .completed {
                captureObservation("chat-existing-job-alert-action-below-fold", app: reopened, details: prior)
            }
            XCTAssertEqual(actionVisible, .completed, "The watched search action must fit above the glass tabs")
            XCTAssertEqual(viewSearch.label, arabic ? "عرض البحث الذي تراقبه" : "View watched search")
            XCTAssertFalse(reopened.buttons["discovery.alerts.replace"].exists)
            capture(arabic ? "chat-existing-job-alert-ar" : "chat-existing-job-alert-en", app: reopened)

            let stop = reopened.buttons["discovery.alerts.disable"]
            reveal(stop, in: reopened)
            stop.tap()
            let status = element("discovery.alerts.status", app: reopened)
            let stopped = arabic ? "تنبيهات البحث متوقفة." : "Search alerts are off."
            XCTAssertEqual(waitForObservation(timeout: 12) { status.exists && status.label == stopped }, .completed)
            XCTAssertFalse(restored.exists)
            reopened.terminate()
        }
    }

    @MainActor
    func testChatSearchActionsBelongToTheSearchThatProducedTheReply() {
        let app = launch(currentSearchApply: "full")
        tab("Chat", in: app)
        sendChatCommand("Find synthetic jobs", in: app)
        let reply = app.staticTexts["voice.reply"]
        XCTAssertEqual(waitForObservation(timeout: 15) { reply.exists && reply.label.contains("25") }, .completed)
        let results = app.buttons["voice.results"]
        reveal(results, in: app)
        results.tap()
        XCTAssertTrue(app.tabBars.buttons["Search"].isSelected)

        let remote = app.switches["discovery.remote"]
        revealTowardTop(remote, in: app, swipes: 8)
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(remote.value as? String, "1")
        tab("Chat", in: app)
        XCTAssertTrue(reply.exists && reply.label.contains("25"), "The previous reply remains in the conversation")
        XCTAssertFalse(app.buttons["chat.reviewSearch"].exists)
        XCTAssertFalse(app.buttons["chat.jobAlerts"].exists)
        if results.exists { captureObservation("chat-results-after-filter-edit", app: app, details: "Remote-only filter is unsent") }
        XCTAssertFalse(results.exists, "The previous reply cannot open results for a changed query")

        tab("Search", in: app)
        revealTowardTop(remote, in: app, swipes: 8)
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(remote.value as? String, "0")
        let search = app.buttons["discovery.search"]
        reveal(search, in: app)
        search.tap()
        let outcome = app.buttons["discovery.searchOutcome"]
        reveal(outcome, in: app)
        XCTAssertTrue(outcome.label.contains("20"))
        tab("Chat", in: app)
        XCTAssertTrue(reply.exists && reply.label.contains("25"))
        XCTAssertFalse(results.exists, "A new search with the same filters cannot take over the previous reply")
    }

    @MainActor
    func testChatReviewsCurrentSearchBeforePreparingApplications() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "full")
            let chat = arabic ? "المحادثة" : "Chat"
            let searchTab = arabic ? "البحث" : "Search"

            tab(searchTab, in: app)
            let search = app.buttons["discovery.search"]
            reveal(search, in: app)
            search.tap()
            let current = app.buttons["discovery.searchOutcome"]
            reveal(current, in: app)
            tab(chat, in: app)
            XCTAssertFalse(app.buttons["voice.ask"].isEnabled, "Ask stays visible and awaits text")
            tapChatPrompt("reviewSearch", in: app)
            let total = app.staticTexts["discovery.currentSearchApply.results"]
            let opened = total.waitForExistence(timeout: 15)
            if !opened { captureObservation("chat-current-search-review-missing", app: app, details: app.debugDescription) }
            XCTAssertTrue(opened, "Chat must open the actual full-search review")
            XCTAssertTrue(app.tabBars.buttons[searchTab].isSelected)
            XCTAssertTrue(total.label.contains(arabic ? "٢٥" : "25"), "Both pages belong to the staged review")
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            XCTAssertEqual(consent.value as? String, "0")
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            XCTAssertFalse(prepare.isEnabled, "Opening review from Chat must not approve preparation")
            assertPreparationCount(20, button: prepare, arabic: arabic)
            XCTAssertFalse(app.buttons["application.review.submit"].exists)
            if !arabic {
                enableSyntheticApproval(consent, in: app)
                reveal(prepare, in: app)
                prepare.tap()
                XCTAssertTrue(app.navigationBars["Review applications"].waitForExistence(timeout: 20))
                let submit = app.buttons["application.review.submit"]
                for _ in 0..<60 where !submit.exists { app.swipeUp(velocity: .fast) }
                reveal(submit, in: app, swipes: 20)
                XCTAssertTrue(submit.label.contains("20"))
                XCTAssertFalse(submit.isEnabled, "Prepared applications still require separate approval")
            }
            app.terminate()
        }
    }

    @MainActor
    func testFullBatchShowsRequiredAnswersFirstAndKeepsUpdateReachable() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("batch-required-answers", arabic: arabic)
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            assertPreparationCount(20, button: prepare, arabic: arabic)
            prepare.tap()

            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            XCTAssertTrue(review.waitForExistence(timeout: 15))
            let suffix = arabic ? "ar" : "en"
            let needed = app.staticTexts["application.review.requiredAnswers"]
            if !needed.waitForExistence(timeout: 6) {
                captureObservation("batch-answers-missing-\(suffix)", app: app,
                                   details: "2 unresolved postings in the 20-job review")
                return XCTFail("Required answers must be discoverable before scrolling through ready jobs")
            }
            XCTAssertEqual(needed.label.filter(\.isNumber), arabic ? "٢" : "2")
            reveal(needed, in: app, swipes: 2)
            let first = app.staticTexts["Synthetic role 18"]
            reveal(first, in: app, swipes: 3)
            capture("batch-answers-first-\(suffix)", app: app)

            let update = app.buttons["application.review.updateChoices"]
            func answer(_ job: String) {
                let choice = app.buttons["application.review.consentMarketing.synthetic-job-" + job]
                reveal(choice, in: app, swipes: 6)
                choice.tap()
                app.buttons[arabic ? "لا" : "No"].tap()
                XCTAssertTrue(update.isHittable, "Editing an answer must show Update without scrolling to the end")
                capture("batch-answers-update-\(job)-\(suffix)", app: app)
                update.tap()
            }
            answer("18")
            XCTAssertEqual(waitForObservation(timeout: 20) {
                !update.exists && needed.exists && needed.label.filter(\.isNumber) == (arabic ? "١" : "1")
            }, .completed, "The service replacement must leave exactly the other required answer")
            XCTAssertTrue(needed.isHittable, "Saving should return to the unanswered jobs")
            reveal(app.staticTexts["Synthetic role 20"], in: app, swipes: 3)
            capture("batch-answers-next-\(suffix)", app: app)
            answer("20")

            XCTAssertEqual(waitForObservation(timeout: 20) {
                !update.exists && !needed.exists && app.staticTexts["Synthetic role 01"].exists
            }, .completed, "The ready jobs return to their original order")
            let approval = app.switches["application.review.approval"]
            for _ in 0..<45 where !approval.exists { app.swipeUp(velocity: .fast) }
            reveal(approval, in: app, swipes: 6)
            XCTAssertEqual(approval.value as? String, "0")
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app, swipes: 6)
            XCTAssertEqual(submit.label.filter(\.isNumber), arabic ? "٢٠" : "20")
            XCTAssertFalse(submit.isEnabled, "Completing answers must leave actual approval off")
            capture("batch-answers-approved-off-\(suffix)", app: app)
            app.terminate()
        }
    }

    @MainActor
    private func interruptSyntheticReviewUpdate(_ mode: String, arabic: Bool, viaChat: Bool = false,
                                                expectsReviewToClose: Bool = true) -> XCUIApplication {
        let app: XCUIApplication
        if viaChat {
            app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: mode)
            tab(arabic ? "المحادثة" : "Chat", in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف Synthetic" : "Find synthetic jobs", in: app)
            let entry = app.buttons["chat.reviewSearch"]
            reveal(entry, in: app); entry.tap()
            let results = app.staticTexts["discovery.currentSearchApply.results"]
            XCTAssertTrue(results.waitForExistence(timeout: 15))
            XCTAssertEqual(results.label.filter(\.isNumber), arabic ? "٢" : "2")
        } else {
            app = openSyntheticCurrentSearchApply(mode, arabic: arabic, expectedCount: 2)
        }
        let consent = app.switches["discovery.currentSearchApply.consent"]
        reveal(consent, in: app)
        consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
        let prepare = app.buttons["discovery.currentSearchApply.prepare"]
        reveal(prepare, in: app)
        assertPreparationCount(2, button: prepare, arabic: arabic)
        prepare.tap()

        let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        let choice = app.buttons["application.review.consentMarketing.synthetic-job-1"]
        reveal(choice, in: app)
        choice.tap()
        app.buttons[arabic ? "لا" : "No"].tap()
        let update = app.buttons["application.review.updateChoices"]
        XCTAssertTrue(update.isHittable)
        update.tap()
        if expectsReviewToClose { XCTAssertEqual(waitForObservation(timeout: 15) { !review.exists }, .completed) }
        return app
    }

    @MainActor
    func testChatAnswerUpdateCanCheckUnconfirmedStop() {
        for arabic in [false, true] {
            let app = interruptSyntheticReviewUpdate("review-stop-unconfirmed", arabic: arabic,
                                                     viaChat: true, expectsReviewToClose: false)
            let language = arabic ? "ar" : "en"
            let check = app.buttons["application.review.checkUpdate"]
            guard check.waitForExistence(timeout: 6) && check.isHittable else {
                captureObservation("review-stop-no-status-\(language)", app: app,
                                   details: "The Stop response was lost and its pending operation was retained.")
                return XCTFail("An unconfirmed Stop needs a visible status check beside the edited answers")
            }
            let notice = app.staticTexts["application.review.updateIssue"]
            XCTAssertTrue(notice.exists && app.frame.contains(notice.frame))
            let choice = app.buttons["application.review.consentMarketing.synthetic-job-1"]
            XCTAssertTrue(choice.staticTexts[arabic ? "لا" : "No"].exists)
            capture("review-stop-status-\(language)", app: app)
            check.tap()

            let update = app.buttons["application.review.updateChoices"]
            XCTAssertTrue(update.waitForExistence(timeout: 15) && update.isHittable)
            let checked = app.staticTexts["application.review.updateChecked"]
            XCTAssertTrue(checked.exists && app.frame.contains(checked.frame))
            let answerWasVisible = choice.exists && choice.isHittable
            captureObservation("review-stop-edited-job-\(language)", app: app,
                               details: "The edited answer was immediately visible after the status check: \(answerWasVisible).")
            if !answerWasVisible { revealTowardTop(choice, in: app, swipes: 10) }
            guard choice.staticTexts[arabic ? "لا" : "No"].exists else {
                captureObservation("review-stop-answer-missing-\(language)", app: app,
                                   details: "The status check returned to the original review.")
                return XCTFail("Checking status must preserve the edited answer")
            }
            update.tap()
            XCTAssertEqual(waitForObservation(timeout: 20) { !update.exists && !check.exists }, .completed)
            assertRetriedAnswerAndApproval(in: app, arabic: arabic)
            capture("review-stop-updated-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testDiscardAfterAnUnconfirmedStopRestoresTheSavedAnswers() {
        for arabic in [false, true] {
            let app = interruptSyntheticReviewUpdate("review-stop-unconfirmed", arabic: arabic,
                                                     viaChat: true, expectsReviewToClose: false)
            let language = arabic ? "ar" : "en"
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            let check = app.buttons["application.review.checkUpdate"]
            XCTAssertTrue(check.waitForExistence(timeout: 8) && check.isHittable)
            let choice = app.buttons["application.review.consentMarketing.synthetic-job-1"]
            let no = arabic ? "لا" : "No"
            XCTAssertTrue(choice.staticTexts[no].exists, "The changed answer is present before dismissing")

            let back = review.buttons[arabic ? "رجوع" : "Back"]
            back.tap()
            let keep = app.buttons[arabic ? "متابعة التحرير" : "Keep editing"]
            XCTAssertTrue(keep.waitForExistence(timeout: 6) && keep.isHittable)
            keep.tap()
            XCTAssertTrue(choice.staticTexts[no].exists, "Keeping the editor open retains its changes")
            back.tap()
            let discard = app.buttons[arabic ? "تجاهل التغييرات والرجوع" : "Discard changes and go back"]
            XCTAssertTrue(discard.waitForExistence(timeout: 6) && discard.isHittable)
            capture("review-discard-confirm-\(language)", app: app)
            discard.tap()
            XCTAssertEqual(waitForObservation(timeout: 15) { !review.exists }, .completed)

            let reopen = app.buttons["discovery.currentSearchApply.review"]
            reveal(reopen, in: app)
            reopen.tap()
            XCTAssertTrue(review.waitForExistence(timeout: 15))
            reveal(choice, in: app)
            let unanswered = arabic ? "لم تُحدَّد إجابة" : "Not answered"
            guard choice.staticTexts[unanswered].exists else {
                captureObservation("review-discard-stale-answer-\(language)", app: app,
                                   details: "The original review was reopened after explicitly discarding the changes.")
                return XCTFail("Discard must restore the saved answer even while Stop is held")
            }
            capture("review-discard-restored-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testSearchAnswerUpdateRecoversAfterStopReplyIsLost() {
        for arabic in [false, true] {
            let app = interruptSyntheticReviewUpdate("review-stop-reply-lost", arabic: arabic, expectsReviewToClose: false)
            let language = arabic ? "ar" : "en"
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            let check = app.buttons["application.review.checkUpdate"]
            XCTAssertTrue(check.waitForExistence(timeout: 8) && check.isHittable)
            check.tap()
            XCTAssertEqual(waitForObservation(timeout: 15) { !review.exists }, .completed)
            let retry = app.buttons["discovery.currentSearchApply.retryUpdate"]
            reveal(retry, in: app)
            capture("review-stop-confirmed-\(language)", app: app)
            retry.tap()
            XCTAssertTrue(review.waitForExistence(timeout: 15))
            assertRetriedAnswerAndApproval(in: app, arabic: arabic)
            capture("review-stop-confirmed-retry-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testSearchBatchRecoversWhenAnswerUpdateLosesConnection() {
        for arabic in [false, true] {
            let app = interruptSyntheticReviewUpdate("review-update-retry", arabic: arabic)
            let language = arabic ? "ar" : "en"
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            let retry = app.buttons["discovery.currentSearchApply.retryUpdate"]
            for _ in 0..<6 where !retry.exists { app.swipeUp(velocity: .slow) }
            guard retry.exists else {
                captureObservation("review-update-retry-missing-\(language)", app: app,
                                   details: "The service stopped the old review before the replacement request lost its connection.")
                return XCTFail("An interrupted update must offer to retry the same review")
            }
            let issue = app.staticTexts["discovery.currentSearchApply.updateIssue"]
            reveal(issue, in: app, swipes: 6)
            reveal(retry, in: app, swipes: 6)
            XCTAssertTrue(retry.isEnabled)
            capture("review-update-interrupted-\(language)", app: app)
            retry.tap()

            XCTAssertTrue(review.waitForExistence(timeout: 15))
            assertRetriedAnswerAndApproval(in: app, arabic: arabic)
            capture("review-update-retried-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testSearchBatchFindsExistingUpdatedReviewAfterLostResponse() {
        for arabic in [false, true] {
            let app = interruptSyntheticReviewUpdate("review-update-committed", arabic: arabic)
            let language = arabic ? "ar" : "en"
            let retry = app.buttons["discovery.currentSearchApply.retryUpdate"]
            reveal(retry, in: app)
            retry.tap()
            let handoff = app.buttons["discovery.currentSearchApply.continueInApply"]
            reveal(handoff, in: app)
            XCTAssertFalse(retry.exists)
            capture("review-update-existing-workspace-\(language)", app: app)
            handoff.tap()
            let apply = app.tabBars.buttons[arabic ? "التقديم" : "Apply"]
            XCTAssertEqual(waitForObservation(timeout: 10) { apply.exists && apply.isSelected }, .completed)

            let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "متابعة مراجعة" : "Continue review", "Synthetic role 01"))
            let saved = rows.firstMatch
            reveal(saved, in: app)
            XCTAssertEqual(rows.count, 1, "A lost reply must not lead to duplicate pending reviews")
            saved.tap()
            XCTAssertTrue(app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"].waitForExistence(timeout: 15))
            assertRetriedAnswerAndApproval(in: app, arabic: arabic)
            capture("review-update-existing-review-\(language)", app: app)
            app.terminate()
        }
    }

    @MainActor
    private func assertRetriedAnswerAndApproval(in app: XCUIApplication, arabic: Bool) {
        XCTAssertTrue(app.staticTexts["Synthetic role 01"].exists)
        let declined = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
            arabic ? "فرص مستقبلية" : "Future opportunities", arabic ? "لا" : "No")).firstMatch
        reveal(declined, in: app, swipes: 12)
        XCTAssertTrue(declined.isHittable, "The review must keep the entered answer")
        let approval = app.switches["application.review.approval"]
        reveal(approval, in: app, swipes: 14)
        XCTAssertEqual(approval.value as? String, "0")
        let submit = app.buttons["application.review.submit"]
        reveal(submit, in: app)
        XCTAssertEqual(submit.label.filter(\.isNumber), arabic ? "٢" : "2")
        XCTAssertFalse(submit.isEnabled)
    }

    @MainActor
    func testCurrentSearchProfileRepairReturnsToSameBatch() {
        for arabic in [false, true] {
            let app = openSyntheticCurrentSearchApply("required-profile", arabic: arabic, expectedCount: 1)
            let reviewTitle = arabic ? "مراجعة الطلبات" : "Review applications"
            let review = app.navigationBars[reviewTitle]
            let suffix = arabic ? "ar" : "en"
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            assertPreparationCount(1, button: prepare, arabic: arabic)
            prepare.tap()

            if !review.waitForExistence(timeout: 12) {
                captureObservation("required-profile-review-missing-\(suffix)", app: app, details: "Employer requires a phone number")
                return XCTFail("A missing employer profile detail should lead to an editable review")
            }
            let edit = app.buttons["application.review.editRequiredProfile"]
            reveal(edit, in: app)
            capture("required-profile-review-\(suffix)", app: app)
            edit.tap()
            let profile = app.navigationBars[arabic ? "ملف التقديم" : "Application profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 8))
            if !arabic {
                profile.buttons["Cancel"].tap()
                XCTAssertTrue(review.waitForExistence(timeout: 8))
                reveal(edit, in: app)
                edit.tap()
                XCTAssertTrue(profile.waitForExistence(timeout: 8))
            }
            let phone = app.textFields["application.phone"]
            reveal(phone, in: app)
            phone.tap()
            phone.typeText("2025550123")
            finishTyping(in: app)
            profile.buttons[arabic ? "حفظ" : "Save"].tap()

            let returnToBatch = app.buttons["discovery.currentSearchApply.rereview"]
            reveal(returnToBatch, in: app, swipes: 12)
            XCTAssertFalse(review.exists, "The old review closes after the profile is saved")
            XCTAssertTrue(returnToBatch.isEnabled)
            returnToBatch.tap()
            let freshConsent = app.switches["discovery.currentSearchApply.rereview.consent"]
            let continueReview = app.buttons["discovery.currentSearchApply.rereview.continue"]
            reveal(freshConsent, in: app)
            XCTAssertEqual(freshConsent.value as? String, "0")
            XCTAssertFalse(continueReview.isEnabled)
            reveal(app.staticTexts["Synthetic role 01"], in: app)
            capture("required-profile-new-consent-\(suffix)", app: app)
            revealTowardTop(freshConsent, in: app, swipes: 4)
            freshConsent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            XCTAssertTrue(continueReview.isEnabled)
            continueReview.tap()

            XCTAssertTrue(review.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Synthetic role 01"].exists)
            let savedPhone = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "2025550123")).firstMatch
            reveal(savedPhone, in: app)
            XCTAssertTrue(savedPhone.isHittable)
            let approval = app.switches["application.review.approval"]
            reveal(approval, in: app)
            XCTAssertEqual(approval.value as? String, "0")
            let submit = app.buttons["application.review.submit"]
            reveal(submit, in: app)
            XCTAssertEqual(submit.label.filter(\.isNumber), arabic ? "١" : "1")
            XCTAssertFalse(submit.isEnabled)
            capture("required-profile-updated-review-\(suffix)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatReviewKeepsRequiredEmployerChoicesEditable() {
        for arabic in [false, true] {
            let app = launch(languages: arabic ? "(ar)" : "(en)", currentSearchApply: "required-choices")
            let chat = arabic ? "المحادثة" : "Chat"
            let review = app.navigationBars[arabic ? "مراجعة الطلبات" : "Review applications"]
            let update = app.buttons["application.review.updateChoices"]
            let permission = app.buttons["application.review.consentStore.synthetic-job-1"]
            let future = app.buttons["application.review.consentMarketing.synthetic-job-1"]
            let submit = app.buttons["application.review.submit"]
            let suffix = arabic ? "ar" : "en"

            tab(chat, in: app)
            sendChatCommand(arabic ? "ابحث عن وظائف Synthetic" : "Find synthetic jobs", in: app)
            let entry = app.buttons["chat.reviewSearch"]
            reveal(entry, in: app)
            entry.tap()
            let results = app.staticTexts["discovery.currentSearchApply.results"]
            let manual = app.staticTexts["discovery.currentSearchApply.manual"]
            XCTAssertTrue(results.waitForExistence(timeout: 10))
            XCTAssertEqual(results.label.filter(\.isNumber), arabic ? "٣" : "3")
            reveal(manual, in: app)
            XCTAssertEqual(manual.label.filter(\.isNumber), arabic ? "١" : "1")
            let consent = app.switches["discovery.currentSearchApply.consent"]
            reveal(consent, in: app)
            XCTAssertEqual(consent.value as? String, "0")
            consent.coordinate(withNormalizedOffset: CGVector(dx: arabic ? 0.1 : 0.9, dy: 0.5)).tap()
            let prepare = app.buttons["discovery.currentSearchApply.prepare"]
            reveal(prepare, in: app)
            assertPreparationCount(2, button: prepare, arabic: arabic)
            XCTAssertTrue(prepare.isEnabled)
            prepare.tap()

            if !review.waitForExistence(timeout: 12) {
                captureObservation("required-choices-review-missing-\(suffix)", app: app,
                                   details: "Two prepared jobs, one with editable answers and one requiring the employer site")
                return XCTFail("Required employer choices must be editable even when zero applications are ready")
            }
            reveal(submit, in: app, swipes: 20)
            XCTAssertEqual(submit.label.filter(\.isNumber), arabic ? "٠" : "0")
            XCTAssertFalse(submit.isEnabled)
            review.buttons[arabic ? "تحديث" : "Refresh"].tap()
            revealTowardTop(permission, in: app, swipes: 18)
            XCTAssertTrue(permission.staticTexts[arabic ? "لم تُحدَّد إجابة" : "Not answered"].exists)
            capture("required-choices-open-\(suffix)", app: app)
            permission.tap()
            app.buttons[arabic ? "أوافق" : "I agree"].tap()
            reveal(future, in: app)
            future.tap()
            app.buttons[arabic ? "لا" : "No"].tap()
            XCTAssertTrue(update.waitForExistence(timeout: 5) && update.isHittable)
            update.tap()

            XCTAssertEqual(waitForObservation(timeout: 15) { !update.exists }, .completed)
            let declined = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                arabic ? "فرص مستقبلية" : "Future opportunities", arabic ? "لا" : "No")).firstMatch
            reveal(declined, in: app, swipes: 18)
            XCTAssertTrue(declined.isHittable, "The new review keeps the explicit decision to decline future contact")
            let employerLink = element("application.review.employerLink.synthetic-job-2", app: app)
            reveal(employerLink, in: app, swipes: 14)
            XCTAssertTrue(employerLink.isHittable)
            let fallbackReason = arabic ? "لم تربط جهة العمل خدمة تقديم معتمدة."
                : "This employer has not connected an authorized application integration."
            let reason = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", fallbackReason)).firstMatch
            revealTowardTop(reason, in: app, swipes: 3)
            XCTAssertTrue(reason.isHittable)
            capture("required-choices-fallback-\(suffix)", app: app)
            let approval = app.switches["application.review.approval"]
            reveal(approval, in: app)
            XCTAssertEqual(approval.value as? String, "0")
            reveal(submit, in: app)
            XCTAssertEqual(submit.label.filter(\.isNumber), arabic ? "١" : "1")
            XCTAssertFalse(submit.isEnabled, "The updated choices cannot authorize submission")
            capture("required-choices-rechecked-\(suffix)", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testChatExplainsItsFeaturesAndTheActualSearchStatusInBothLanguages() {
        for language in ["en", "ar"] {
            let arabic = language == "ar"
            let app = launch(languages: "(\(language))", retainedStaleRows: true)
            let chat = arabic ? "المحادثة" : "Chat"
            let searchTab = arabic ? "البحث" : "Search"
            let input = element("voice.question", app: app)
            let send = app.buttons["voice.ask"]
            let reply = app.staticTexts["voice.reply"]
            func ask(_ words: String, expecting answer: String) {
                revealTowardTop(input, in: app, swipes: 8)
                input.tap()
                input.typeText(words)
                reveal(send, in: app)
                send.tap()
                let received = waitForObservation(timeout: 12) { reply.exists && reply.label.contains(answer) }
                if received != .completed {
                    captureObservation("chat-help-\(language)", app: app,
                                       details: "Question: \(words)\nObserved: \(reply.exists ? reply.label : "(no reply)")")
                }
                XCTAssertEqual(received, .completed)
            }

            let freshness = arabic ? "ليش النتيجة قديمة؟" : "Why is this result stale?"
            tab(chat, in: app)
            ask(arabic ? "ماذا يمكنك أن تفعل؟" : "What can you do?",
                expecting: arabic ? "أستطيع البحث عن وظائف وشرح أول نتيجة" : "I can find jobs and explain the first result")
            ask(freshness, expecting: arabic ? "لا توجد وظيفة معروضة للتحقق منها بعد" : "There’s no visible job to check yet")

            tab(searchTab, in: app)
            let search = app.buttons["discovery.search"]
            reveal(search, in: app)
            search.tap()
            let outcome = app.buttons["discovery.searchOutcome"]
            reveal(outcome, in: app)
            outcome.tap()
            let loadMore = app.buttons["discovery.loadMore"]
            reveal(loadMore, in: app)
            loadMore.tap()
            let first = element("discovery.job.lever:global:synthetic-a:20000000-0000-4000-8000-000000000001", app: app)
            reveal(first, in: app)
            let label = arabic ? "نتيجة سابقة" : "Previous result"
            XCTAssertEqual(waitForObservation(timeout: 8) { first.exists && first.label.contains(label) }, .completed)
            tab(chat, in: app)
            ask(freshness, expecting: arabic ? "تعذّر التحقق من الوظيفة الأولى المعروضة" : "The latest employer check could not confirm the first visible job")
            ask(arabic ? "كيف أصلح ذلك؟" : "How do I fix that?",
                expecting: arabic ? "أعد البحث باستخدام عوامل التصفية الحالية" : "Run Search again with your current filters")
            ask(arabic ? "كيف أطبخ الأرز؟" : "What happens in the movie Dune?",
                expecting: arabic ? "اطلب البحث عن وظائف" : "Try asking me to find jobs")
            XCTAssertFalse(app.buttons["voice.results"].exists)
            XCTAssertFalse(app.staticTexts["voice.engine"].exists, "The offline help path must reflect its actual engine")
            XCTAssertTrue(app.tabBars.buttons[chat].isSelected)
            app.terminate()
        }
    }

    @MainActor
    func testInAppVoiceAssistantContinuesTheVisibleSearch() {
        let app = launch()
        tab("Search", in: app)
        replace(app.textFields["discovery.keywords"], with: "Software engineer", in: app)
        searchFromKeyboard(in: app)
        let job = element("discovery.job.fixture-engineer", app: app)
        reveal(job, in: app)
        XCTAssertTrue(job.exists)

        tab("Chat", in: app)
        let input = app.descendants(matching: .any)["voice.question"]
        let ask = app.buttons["voice.ask"]
        let reply = app.staticTexts["voice.reply"]
        func askFor(_ question: String, expecting expected: String) {
            reveal(input, in: app)
            input.tap()
            input.typeText(question)
            reveal(ask, in: app)
            ask.tap()
            let outcome = waitForObservation(timeout: 12) { reply.exists && reply.label.contains(expected) }
            XCTAssertEqual(outcome, .completed, "\(question) returned \(reply.exists ? reply.label : "(no reply)")")
        }

        let results = app.buttons["voice.results"]
        askFor("Analyze the first result", expecting: "Software engineer")
        XCTAssertTrue(results.exists)
        askFor("And in Toronto", expecting: "1 job matched")
        reveal(results, in: app)
        results.tap()
        XCTAssertTrue(waitForObservation(timeout: 5) { !app.navigationBars["Chat"].exists } == .completed)
        let searchResultIsVisible = job.waitForExistence(timeout: 5) && job.isHittable
        if !searchResultIsVisible { capture("chat-search-result-not-revealed", app: app); print(app.debugDescription) }
        XCTAssertTrue(searchResultIsVisible, "View search results must reveal the matching job without a swipe")

        let location = app.textFields["discovery.location"]
        revealTowardTop(location, in: app, swipes: 8)
        XCTAssertEqual(location.value as? String, "Toronto")
        let role = app.textFields["discovery.keywords"]
        revealTowardTop(role, in: app)
        replace(role, with: "Interface designer", in: app)
        app.buttons["Done typing"].tap()
        tab("Chat", in: app)
        askFor("Analyze the first result", expecting: "Run a search first")
        XCTAssertFalse(results.exists, "An unsent role change must not make the previous result look current")
    }

    @MainActor
    func testInAppVoiceAssistantKeepsAskReachableWithLargestTextAndKeyboard() {
        for (language, chatTab, question, askLabel, expected, profileTitle) in [
            ("(en)", "Chat", "Is my CV ready?", "Ask", "Name, email and PDF CV added", "Application profile"),
            ("(ar)", "المحادثة", "هل سيرتي الذاتية جاهزة؟", "اسأل", "السيرة الذاتية بصيغة PDF مطلوبة", "ملف التقديم")
        ] {
            let hasCV = language == "(en)"
            let app = launch(largeText: true, languages: language, savedSaudiCity: hasCV ? "Riyadh" : nil, savedCVSearch: hasCV)
            tab(chatTab, in: app)
            let input = element("voice.question", app: app)
            reveal(input, in: app)
            XCTAssertNotNil(input.placeholderValue)
            captureObservation("chat-empty-composer-\(hasCV ? "en" : "ar")", app: app, details: "Question field \(input.frame)")
            input.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed)
            input.typeText(question)

            let askButtons = app.buttons.matching(identifier: "voice.ask")
            XCTAssertEqual(askButtons.count, 1, "Chat must show one Ask action while typing")
            let action = askButtons.element
            let typingTop = app.keyboards.firstMatch.keys.allElementsBoundByIndex.map(\.frame)
                .filter { !$0.isEmpty && $0.intersects(app.frame) }.map(\.minY).min()
            let visible = hasVisibleHittableFrame(action, in: app)
            let frame = action.exists ? action.frame : .null
            print("Voice typing layout \(language): Ask \(frame), first typing row \(String(describing: typingTop)), hittable \(visible)")
            capture("voice-keyboard-largest-\(language == "(ar)" ? "ar" : "en")", app: app)
            XCTAssertTrue(visible && frame.maxY <= (typingTop ?? app.keyboards.firstMatch.frame.minY) + 1,
                          "Ask must be available above the typing keys without a swipe")
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44,
                                        "Ask must have a 44-point tap target while typing")
            XCTAssertEqual(action.label, askLabel)
            XCTAssertTrue(action.isEnabled)
            finishTyping(in: app)
            XCTAssertEqual(input.value as? String, question, "Closing the keyboard must keep the Chat draft")
            reveal(input, in: app)
            input.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed)
            XCTAssertTrue(hasVisibleHittableFrame(action, in: app) && action.isEnabled)
            action.tap()
            let reply = app.staticTexts["voice.reply"]
            let answer = waitForObservation(timeout: 10) {
                guard reply.exists, reply.label == expected else { return false }
                let visible = reply.frame.intersection(contentViewport(in: app))
                // The Form accessibility frame includes row padding. Allow only the viewport's 8-point navigation margin.
                return !visible.isNull && visible.height >= reply.frame.height - 8
            }
            capture("voice-reply-largest-\(language == "(ar)" ? "ar" : "en")", app: app)
            let detail = reply.exists ? "\(reply.label) at \(reply.frame)" : "(no visible reply)"
            XCTAssertEqual(answer, .completed, "The reply must be readable without another swipe. Observed \(detail)")
            let profile = app.buttons["voice.profile"]
            XCTAssertTrue(hasVisibleHittableFrame(profile, in: app), "Open profile should follow the CV answer on screen")
            profile.tap()
            XCTAssertTrue(app.navigationBars[profileTitle].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testChatFollowUpReopensTheComposerAfterALongReply() {
        for (language, tabTitle, help, next, actionTitle, expected) in [
            ("(en)", "Chat", "What can you do?", "How many follow-ups are due?", "Ask a follow-up", "No follow-ups due."),
            ("(ar)", "المحادثة", "ماذا يمكنك أن تفعل؟", "كم متابعة مستحقة اليوم؟", "اطرح سؤال متابعة", "لا توجد متابعات مستحقة.")
        ] {
            let app = launch(largeText: true, languages: language)
            tab(tabTitle, in: app)
            sendChatCommand(help, in: app)
            let reply = app.staticTexts["voice.reply"]
            XCTAssertEqual(waitForObservation(timeout: 12) {
                reply.exists && reply.label.count > 80 && !app.keyboards.firstMatch.exists
            }, .completed)
            let followUp = app.buttons["chat.followUpComposer"]
            XCTAssertTrue(followUp.waitForExistence(timeout: 5) && followUp.isHittable)
            XCTAssertEqual(followUp.label, actionTitle)
            capture("chat-long-reply-" + (language == "(ar)" ? "ar" : "en"), app: app)
            followUp.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed, "One tap should reopen the composer and keyboard")
            let input = element("voice.question", app: app)
            XCTAssertTrue(hasVisibleHittableFrame(input, in: app))
            input.typeText(next)
            let ask = app.buttons["voice.ask"]
            XCTAssertTrue(hasVisibleHittableFrame(ask, in: app) && ask.isEnabled)
            ask.tap()
            XCTAssertEqual(waitForObservation(timeout: 10) { reply.exists && reply.label == expected }, .completed)
            app.terminate()
        }
    }

    @MainActor
    func testPrimarySearchShowsServiceCooldownAndRecovers() {
        for (language, searchTab, retryMessage) in [("en", "Search", "Try again after"), ("ar", "البحث", "حاول مجددًا بعد")] {
            let app = launch(languages: "(\(language))", rateLimitDelay: "30")
            tab(searchTab, in: app)
            let keywords = app.textFields["discovery.keywords"]
            replace(keywords, with: "Interface designer", in: app)
            // Complete dismissal before starting the service's retry window.
            finishTyping(in: app)

            let search = app.buttons["discovery.search"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            let deadline = app.staticTexts["discovery.retryDeadline"]
            XCTAssertTrue(deadline.waitForExistence(timeout: 5))
            XCTAssertFalse(search.isEnabled, "The main Search button must reflect the service wait")
            XCTAssertTrue(deadline.label.contains(retryMessage))
            XCTAssertGreaterThanOrEqual(deadline.frame.minY, search.frame.maxY)
            capture("search-cooldown-\(language)", app: app)

            keywords.tap()
            let keyboardSearch = app.buttons["discovery.keyboardSearch"]
            XCTAssertTrue(keyboardSearch.waitForExistence(timeout: 5))
            XCTAssertFalse(keyboardSearch.isEnabled, "Keyboard Search must reflect the same wait")
            finishTyping(in: app)

            XCTAssertEqual(waitForObservation(timeout: 35) { search.isEnabled && !deadline.exists }, .completed)
            reveal(search, in: app)
            search.tap()
            let result = element("discovery.job.fixture-design", app: app)
            reveal(result, in: app)
            XCTAssertTrue(result.exists, "Search must recover the matching job after the wait ends")
            app.terminate()
        }
    }

    @MainActor
    func testFailedRefreshKeepsJobsButRequiresASuccessfulRetryForActions() {
        let app = launch(currentSearchApply: "failed-refresh")
        tab("Search", in: app)
        let search = app.buttons["discovery.search"]
        reveal(search, in: app)
        search.tap()

        let review = app.buttons["discovery.currentSearchApply"]
        reveal(review, in: app)
        XCTAssertTrue(review.isEnabled)
        let alerts = app.buttons["discovery.alerts.shortcut"]
        XCTAssertTrue(alerts.isHittable)
        alerts.tap()
        let watch = app.buttons["discovery.alerts.enable"]
        reveal(watch, in: app)
        XCTAssertTrue(watch.isEnabled)

        revealTowardTop(search, in: app, swipes: 14)
        search.tap()
        let issue = app.staticTexts["discovery.error"]
        reveal(issue, in: app)
        XCTAssertTrue(issue.label.contains("previous results are kept"))
        let retained = element("discovery.job.fixture-bulk-1", app: app)
        reveal(retained, in: app)
        XCTAssertTrue(retained.exists)
        let reviewOffered = review.exists && review.isEnabled

        XCTAssertTrue(retained.label.contains("Previous result · check employer"))
        retained.tap()
        let freshness = element("discovery.detail.freshness", app: app)
        XCTAssertTrue(freshness.waitForExistence(timeout: 5) && freshness.label.contains("Previous result"))
        let posting = element("discovery.externalPosting", app: app)
        reveal(posting, in: app)
        XCTAssertEqual(posting.label, "Open employer posting")
        app.navigationBars["Opportunity"].buttons.firstMatch.tap()

        alerts.tap()
        let needsSearch = app.staticTexts["Complete a successful search before turning on job alerts."]
        XCTAssertEqual(waitForObservation(timeout: 5) { watch.exists || needsSearch.exists }, .completed)
        let watchOffered = watch.exists && watch.isEnabled
        if reviewOffered || watchOffered {
            captureObservation("actions-after-failed-refresh", app: app,
                               details: "Review offered: \(reviewOffered). New alert offered: \(watchOffered).")
        }
        XCTAssertEqual([reviewOffered, watchOffered], [false, false],
                       "A failed refresh must keep the old rows available and wait for a successful search before enabling actions")

        top(app)
        let retry = app.buttons["discovery.retry"]
        reveal(retry, in: app)
        retry.tap()
        reveal(review, in: app)
        XCTAssertTrue(review.isEnabled)
        alerts.tap()
        reveal(watch, in: app)
        XCTAssertTrue(watch.isEnabled)
    }

    @MainActor
    func testSiriSearchShowsFirstResultInEnglishAndArabic() {
        for language in ["(en)", "(ar)"] {
            let app = launch(languages: language, currentSearchApply: "full", siriSearch: "Synthetic role")
            let first = element("discovery.job.fixture-bulk-1", app: app)
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            let visible = first.frame.intersection(contentViewport(in: app))
            XCTAssertGreaterThanOrEqual(visible.height, 44, "The first Siri result must be visible above the floating tabs")
            XCTAssertTrue(first.isHittable)
            top(app)
            XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, "Synthetic role")
            app.terminate()
        }
    }

    @MainActor
    func testSearchEmptyAndFailurePreservesPreviousResults() {
        let app = launch(recoverableRetry: true); tab("Search", in: app)
        replace(app.textFields["discovery.keywords"], with: "nothing matches", in: app)
        searchFromKeyboard(in: app)
        let empty = element("discovery.empty", app: app)
        reveal(empty, in: app)
        XCTAssertTrue(empty.label.contains("No matching jobs in these boards."), "The empty state must describe the completed search")
        XCTAssertTrue(empty.label.contains("Try a broader job title, another location, or a different employer board."),
                      "A completed empty search must explain how to broaden the submitted search")
        capture("08a-completed-search-with-no-matches", app: app)
        let changeBoards = app.buttons["discovery.empty.chooseBoards"]
        reveal(changeBoards, in: app); changeBoards.tap()
        let boardSheet = app.navigationBars["Employer boards"]
        XCTAssertTrue(boardSheet.waitForExistence(timeout: 5), "An empty search must offer the board chooser")
        boardSheet.buttons["Done"].tap()
        XCTAssertEqual(waitForObservation(timeout: 5) { !boardSheet.exists }, .completed)
        reveal(empty, in: app)
        XCTAssertTrue(empty.label.contains("No matching jobs in these boards."))
        top(app)
        replace(app.textFields["discovery.keywords"], with: "", in: app)
        searchFromKeyboard(in: app, usingReturnKey: true)
        let role = element("discovery.job.fixture-design", app: app); reveal(role, in: app)
        top(app)
        replace(app.textFields["discovery.keywords"], with: "offline error", in: app)
        searchFromKeyboard(in: app)
        let issue = element("discovery.error", app: app); reveal(issue, in: app)
        XCTAssertTrue(issue.label.contains("Search could not finish."))
        XCTAssertTrue(issue.label.contains("previous results are kept."))
        reveal(role, in: app); XCTAssertTrue(role.exists)
        capture("08-offline-search-keeps-results", app: app)
        // Keep the permanent-failure checks above. This independent recovery
        // fixture proves the visible Retry action uses the failed submitted
        // search while preserving a newer, deliberately different field draft.
        top(app)
        replace(app.textFields["discovery.keywords"], with: "Interface designer", in: app)
        searchFromKeyboard(in: app)
        reveal(issue, in: app)
        XCTAssertTrue(issue.exists && issue.label.contains("Search could not finish."))
        top(app)
        replace(app.textFields["discovery.keywords"], with: "nothing matches", in: app)
        finishTyping(in: app)
        let retry = app.buttons["discovery.retry"]; reveal(retry, in: app)
        XCTAssertTrue(retry.isEnabled && retry.isHittable)
        captureObservation("08a-retry-before-newer-draft", app: app, details: "submitted=Interface designer\nnewerDraft=nothing matches")
        retry.tap()
        // Retry replaces the error and result rows. Read the current typed
        // collections and wait until the previous nonmatching row is gone.
        // Keep the same five-second window and reject a late observation.
        let retryResult = waitForObservation(timeout: 5) {
            app.staticTexts.matching(identifier: "discovery.error").count == 0 &&
                app.buttons.matching(identifier: "discovery.job.fixture-design").count == 1 &&
                app.buttons.matching(identifier: "discovery.job.fixture-engineer").count == 0
        }
        captureObservation("08b-retry-recovered-submitted-search", app: app, details: "retryWait=\(retryResult)")
        XCTAssertEqual(retryResult, .completed, "Retry must actually replace the failure with the matching submitted search result")
        XCTAssertFalse(app.buttons["discovery.retry"].exists)
        XCTAssertFalse(element("discovery.job.fixture-engineer", app: app).exists, "Retry must use the submitted matching query, not the earlier broad result set")
        top(app)
        XCTAssertEqual(app.textFields["discovery.keywords"].value as? String, "nothing matches", "Successful Retry must not replace the newer input draft")
        app.terminate()

        // Observe the active controls before slow accessibility traversal. The
        // hosted run took 19 seconds from tap to its old 10-second assertion.
        // A 30-second fixture leaves a bounded observation window while still
        // proving real expiry and successful retry in this existing journey.
        for delay in ["0", "30"] {
            let limited = launch(rateLimitDelay: delay); tab("Search", in: limited)
            replace(limited.textFields["discovery.keywords"], with: "Interface designer", in: limited)
            let searchHelperStarted = Date()
            searchFromKeyboard(in: limited)
            let searchHelperReturned = Date()
            let again = limited.buttons["discovery.retrySearch"]
            let exactRetry = limited.buttons["discovery.retry"]
            if !again.exists || !exactRetry.exists { limited.swipeUp() }
            XCTAssertTrue(again.waitForExistence(timeout: 5) && exactRetry.waitForExistence(timeout: 5))
            let againInitiallyEnabled = again.isEnabled
            let exactInitiallyEnabled = exactRetry.isEnabled
            let controlsObserved = Date()
            let timing = "syntheticRetryAfterSeconds=\(delay)\nsearchHelperSeconds=\(searchHelperReturned.timeIntervalSince(searchHelperStarted))\ncontrolLookupSeconds=\(controlsObserved.timeIntervalSince(searchHelperReturned))"
            if delay == "30" {
                XCTAssertFalse(againInitiallyEnabled, "Search again must wait for the active deadline; " + timing)
                XCTAssertFalse(exactInitiallyEnabled, "Exact retry must visibly wait, rather than accept a no-op tap; " + timing)
            }
            let released = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                again.exists && exactRetry.exists && again.isEnabled && exactRetry.isEnabled
            }, object: nil)
            let releaseWait: TimeInterval = delay == "0" ? 15 : 35
            XCTAssertEqual(XCTWaiter.wait(for: [released], timeout: releaseWait), .completed,
                           "Both retry actions must become enabled after a zero or elapsed deadline")
            let rateIssue = element("discovery.error", app: limited)
            XCTAssertTrue(rateIssue.waitForExistence(timeout: 5))
            XCTAssertTrue(rateIssue.label.contains("Search is temporarily busy."),
                          "The original failure must remain visible until a real retry succeeds")
            captureObservation("08c-rate-limit-" + delay, app: limited, details: timing)
            let action = delay == "0" ? again : exactRetry
            reveal(action, in: limited); action.tap()
            let result = element("discovery.job.fixture-design", app: limited)
            let recoveredRateLimit = waitForObservation(timeout: 5) {
                !rateIssue.exists && result.exists
            }
            XCTAssertEqual(recoveredRateLimit, .completed,
                           "The enabled retry must recover matching results, not only change the control state")
            limited.terminate()
        }
    }

    @MainActor
    func testAccessibilityTextKeepsCoreControlsReachable() {
        let app = launch(largeText: true)
        capture("09-start-accessibility-text", app: app)
        let profile = app.buttons["home.applicationProfile"]; reveal(profile, in: app)
        XCTAssertLessThan(profile.frame.maxY, app.tabBars.firstMatch.frame.minY,
                          "The Start action must be above the floating tab bar before it is tapped")
        capture("09a-start-profile-fully-visible", app: app)
        profile.tap()
        let opened = app.navigationBars["Application profile"].waitForExistence(timeout: 5)
        if !opened { capture("large-text-profile-did-not-open", app: app); print(app.debugDescription) }
        XCTAssertTrue(opened, "The fully visible Start profile action must open its sheet with one tap")
        let name = app.textFields["application.firstName"]; reveal(name, in: app); replace(name, with: "Alex", in: app)
        XCTAssertTrue(app.navigationBars.buttons["Cancel"].isHittable)
        capture("10-profile-accessibility-keyboard", app: app)
        assertProfileLabel(app, fieldID: "application.firstName", title: "First or single name",
                           value: "Alex", screenshot: "10a-first-name-label-accessibility-keyboard", keyboardExpected: true)
        assertProfileReadingDirection(app, fieldID: "application.firstName", rightToLeft: false)
        finishTyping(in: app)
        let profileEmail = app.textFields["application.email"]; reveal(profileEmail, in: app)
        replace(profileEmail, with: "alex@example.invalid", in: app)
        assertProfileLabel(app, fieldID: "application.email", title: "Email",
                           value: "alex@example.invalid", screenshot: "10b-email-label-accessibility-keyboard", keyboardExpected: true)
        finishTyping(in: app)
        let profileCity = app.textFields["application.city"]; reveal(profileCity, in: app)
        replace(profileCity, with: "Riyadh", in: app)
        assertProfileLabel(app, fieldID: "application.city", title: "City (optional)",
                           value: "Riyadh", screenshot: "10c-city-label-accessibility-keyboard", keyboardExpected: true)
        assertProfileReadingDirection(app, fieldID: "application.city", rightToLeft: false)
        app.navigationBars.buttons["Cancel"].tap()
        app.buttons["Save draft on this phone"].tap()
        tab("Search", in: app)
        let boards = app.buttons["discovery.chooseBoards"]; reveal(boards, in: app); boards.tap()
        XCTAssertTrue(app.navigationBars.buttons["Done"].waitForExistence(timeout: 5))
        capture("11-employer-boards-accessibility-text", app: app)
        app.navigationBars.buttons["Done"].tap()
        tab("Apply", in: app)
        let manual = app.buttons["applications.manual"]
        XCTAssertTrue(manual.isHittable && manual.isEnabled)
        XCTAssertEqual(manual.label, "Search jobs")
        let review = app.buttons["applications.connect"]
        revealInApplicationContent(review, app: app)
        XCTAssertTrue(review.isHittable)
        XCTAssertEqual(review.label, "Connect application workspace")
        capture("12-application-workspace-accessibility-text", app: app)
        review.tap()
        let connection = app.navigationBars["Application connection"]
        XCTAssertTrue(connection.waitForExistence(timeout: 5), "The application CTA must open connection setup")
        let done = connection.buttons["Done"]
        XCTAssertTrue(done.isHittable, "Connection setup must have a reachable dismiss control at accessibility text sizes")
        capture("13-application-connection-accessibility-text", app: app)
        let code = app.secureTextFields["connection.code"]; reveal(code, in: app)
        replace(code, with: "SYNTHETIC", in: app)
        finishTyping(in: app)
        assertHostedBrowserReturn(app, code: code, connectionTitle: "Application connection",
                                  doneTitle: "Done", screenshot: "13a-hosted-browser-accessibility-text")
        done.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !connection.exists && review.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed,
                       "Dismissing connection setup must return to the application CTA")
    }

    @MainActor
    func testConnectedWorkspaceExplainsUnavailableSubmissionAtLargeText() {
        for (availability, arabic) in [("disabled", false), ("unverified", true)] {
            let app = launch(largeText: true, availability: availability, connectedBookmark: true,
                             languages: arabic ? "(ar)" : "(en)")
            tab(arabic ? "التقديم" : "Apply", in: app)
            let content = app.scrollViews["applications.content"]
            XCTAssertTrue(content.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(contentViewport(in: app).intersection(content.frame).height, app.frame.height * 0.6,
                                 "The largest text must leave most of the phone available for scrolling")
            let explanation = content.staticTexts["applications.availability.heading"]
            revealInApplicationContent(explanation, app: app)
            XCTAssertTrue(explanation.exists && explanation.isHittable, "Availability must be reachable inside the application workspace")
            XCTAssertEqual(explanation.label, arabic ? "لم يُتحقق من إتاحة الإرسال" : "Auto Apply is not activated")
            capture("14-\(availability)-submission-explained", app: app)
            let refresh = content.buttons["applications.availability.refresh"]
            revealInApplicationContent(refresh, app: app)
            XCTAssertTrue(refresh.exists && refresh.isHittable, "Availability refresh must remain reachable at the largest text setting")
            refresh.tap()
            XCTAssertTrue(explanation.exists, "Refreshing an offline service must preserve its explicit availability state")
            capture("15-\(availability)-refresh-reachable", app: app)
            let review = content.buttons["applications.review"]
            XCTAssertTrue(review.exists, "The full-size review button belongs inside the scroll view")
            XCTAssertEqual(review.label, arabic ? "اختر فرصًا للتحقق منها" : "Select opportunities to check")
            XCTAssertFalse(review.isEnabled, "Checking opportunities needs a selection")
            let job = content.buttons["applications.select.connected-retained-record"]
            revealInApplicationContent(job, app: app)
            job.tap()
            revealInApplicationContent(review, app: app)
            XCTAssertTrue(review.isEnabled && review.isHittable)
            XCTAssertEqual(review.label, arabic ? "التحقق من خيارات التقديم" : "Check application options")
            capture("16-\(availability)-inline-review-reachable", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testApplicationCoverageFollowsServiceAvailability() {
        let cases: [(availability: String?, language: String, title: String, status: String?, action: String)] = [
            (nil, "(en)", "Job links and applications", nil, "Search jobs"),
            ("unverified", "(en)", "Job links and applications", "Submission availability is unverified", "Select opportunities to check"),
            ("disabled", "(en)", "Job links and applications", "Auto Apply is not activated", "Select opportunities to check"),
            ("enabled", "(en)", "Job links and applications", nil, "Select opportunities to apply"),
            (nil, "(ar)", "روابط الوظائف وطلبات التوظيف", nil, "البحث عن وظائف"),
            ("unverified", "(ar)", "روابط الوظائف وطلبات التوظيف", "لم يُتحقق من إتاحة الإرسال", "اختر فرصًا للتحقق منها"),
            ("disabled", "(ar)", "روابط الوظائف وطلبات التوظيف", "التقديم التلقائي غير مفعّل", "اختر فرصًا للتحقق منها"),
            ("enabled", "(ar)", "روابط الوظائف وطلبات التوظيف", nil, "اختر فرصًا للتقديم عليها")
        ]
        for state in cases {
            let app = launch(availability: state.availability, languages: state.language)
            tab(state.language == "(ar)" ? "التقديم" : "Apply", in: app)
            let content = app.scrollViews["applications.content"]
            let status = content.staticTexts["applications.availability.heading"]
            if let expected = state.status {
                revealInApplicationContent(status, app: app)
                XCTAssertEqual(status.label, expected)
            } else {
                XCTAssertFalse(status.exists, "No disabled or unverified card belongs in an enabled or disconnected workspace")
            }
            let action = app.buttons[state.availability == nil ? "applications.manual" : "applications.review"]
            XCTAssertEqual(action.label, state.action)
            let coverage = content.staticTexts[state.title]
            revealInApplicationContent(coverage, app: app)
            XCTAssertTrue(coverage.isHittable)
            let staleCopy = state.language == "(ar)" ? "الإرسال التلقائي الفعلي معطّل حاليًا في المعاينة المستضافة" : "Live automatic submissions are currently disabled on the hosted preview"
            XCTAssertFalse(content.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", staleCopy)).firstMatch.exists)
            capture("application-coverage-\(state.availability ?? "offline")-\(state.language == "(ar)" ? "ar" : "en")", app: app)
            app.terminate()
        }
    }

    @MainActor
    func testSettingsAppearanceSurvivesRelaunchAndKeepsProfileReachable() {
        let id = UUID().uuidString
        var app = launch(id: id, largeText: true)
        let gear = app.buttons["navigation.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 5) && gear.isHittable)
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let system = app.buttons["settings.appearance.system"]
        reveal(system, in: app)
        XCTAssertTrue(system.isSelected, "A new isolated workspace follows the system appearance")
        let dark = app.buttons["settings.appearance.dark"]
        reveal(dark, in: app); dark.tap()
        XCTAssertTrue(dark.isSelected)
        capture("24-settings-dark-large-text", app: app)
        app.terminate()

        app = launch(id: id, largeText: true)
        tab("Settings", in: app)
        let restored = app.buttons["settings.appearance.dark"]
        reveal(restored, in: app)
        XCTAssertTrue(restored.isSelected, "Appearance must survive an app relaunch")
        let restoredTabs = ["Start", "Search", "Apply", "Saved", "Settings"].map { app.tabBars.buttons[$0] }
        let settled = waitForObservation(timeout: 5, name: "Settings restored pose") { deadline, traces in
            self.restoredSettingsPoseIsVisible(in: app, deadline: deadline, traces: &traces)
        }
        captureObservation("24a-settings-dark-restored-large-text", app: app,
                           details: "post-relaunch=true\nselectedDark=\(restored.isSelected)\nwindow=\(app.frame)\ntabs=\(restoredTabs.map { "\($0.label):\($0.frame)" })")
        XCTAssertEqual(settled, .completed, "Retain a post-relaunch dark pose with every actual tab visible before changing appearance")
        let light = app.buttons["settings.appearance.light"]
        reveal(light, in: app); light.tap()
        XCTAssertTrue(light.isSelected)
        capture("25-settings-light-large-text", app: app)
        let automatic = app.buttons["settings.appearance.system"]
        reveal(automatic, in: app); automatic.tap()
        XCTAssertTrue(automatic.isSelected)
        let profile = app.buttons["settings.profile"]
        reveal(profile, in: app); profile.tap()
        XCTAssertTrue(app.buttons["profile.applicationProfile"].waitForExistence(timeout: 5), "Settings must retain access to the existing profile editor")
        capture("26-settings-profile-reachable", app: app)
    }

    @MainActor
    func testArabicLanguagePersistsAndKeepsSavedProfileValuesAtLargeText() {
        let id = UUID().uuidString
        var app = launch(id: id, largeText: true, availability: "disabled")
        let profile = app.buttons["home.applicationProfile"]; reveal(profile, in: app); profile.tap()
        let contact = app.buttons["profile.enterContactDetails"]
        reveal(contact, in: app)
        contact.tap()
        let firstName = app.textFields["application.firstName"]
        XCTAssertEqual(waitForObservation(timeout: 5) { firstName.exists && firstName.isHittable }, .completed,
                       "The shortcut reveals the first manual field")
        replace(app.textFields["application.firstName"], with: "Saved", in: app)
        finishTyping(in: app)
        reveal(app.textFields["application.email"], in: app)
        replace(app.textFields["application.email"], with: "saved@example.invalid", in: app)
        finishTyping(in: app)
        let city = app.textFields["application.city"]; reveal(city, in: app)
        replace(city, with: "Riyadh", in: app)
        finishTyping(in: app)
        let roles = app.textFields["application.targetRoles"]; reveal(roles, in: app)
        replace(roles, with: "Research", in: app)
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save draft on this phone"].waitForExistence(timeout: 5))
        app.buttons["Save draft on this phone"].tap()
        tab("Settings", in: app)
        let arabic = app.buttons["settings.language.ar"]; reveal(arabic, in: app); arabic.tap()
        XCTAssertTrue(arabic.isSelected)
        capture("27-settings-arabic-large-text", app: app)
        app.buttons["settings.close"].tap()
        let start = app.tabBars.buttons["البداية"], chat = app.tabBars.buttons["المحادثة"]
        XCTAssertTrue(chat.waitForExistence(timeout: 5) && start.exists)
        XCTAssertGreaterThan(start.frame.midX, chat.frame.midX, "Arabic navigation follows right-to-left order")
        app.terminate()

        app = launch(id: id, largeText: true, availability: "disabled")
        XCTAssertTrue(app.tabBars.buttons["المحادثة"].waitForExistence(timeout: 5), "Explicit Arabic survives a relaunch on an English device")
        let reopen = app.buttons["home.applicationProfile"]; reveal(reopen, in: app); reopen.tap()
        let arabicContact = app.buttons["profile.enterContactDetails"]
        reveal(arabicContact, in: app)
        XCTAssertEqual(arabicContact.label, "أدخل بيانات التواصل")
        arabicContact.tap()
        XCTAssertTrue(app.textFields["application.firstName"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["application.firstName"].value as? String, "Saved", "User text equal to an English label stays verbatim")
        reveal(app.textFields["application.email"], in: app)
        XCTAssertEqual(app.textFields["application.email"].value as? String, "saved@example.invalid")
        capture("28-arabic-profile-original-values", app: app)
        assertProfileLabel(app, fieldID: "application.firstName", title: "الاسم الأول أو الاسم الوحيد",
                           value: "Saved", screenshot: "28a-arabic-first-name-label-accessibility")
        assertProfileReadingDirection(app, fieldID: "application.firstName", rightToLeft: true)
        assertProfileLabel(app, fieldID: "application.email", title: "البريد الإلكتروني",
                           value: "saved@example.invalid", screenshot: "28b-arabic-email-label-accessibility")
        assertProfileReadingDirection(app, fieldID: "application.email", rightToLeft: true)
        let restoredCity = app.textFields["application.city"]; reveal(restoredCity, in: app)
        assertProfileLabel(app, fieldID: "application.city", title: "المدينة (اختياري)",
                           value: "Riyadh", screenshot: "28e-arabic-city-label-accessibility")
        assertProfileReadingDirection(app, fieldID: "application.city", rightToLeft: true)
        let restoredRoles = element("application.targetRoles", app: app); reveal(restoredRoles, in: app)
        assertProfileLabel(app, fieldID: "application.targetRoles", title: "الوظائف المستهدفة، مفصولة بفواصل",
                           value: "Research", screenshot: "28f-arabic-target-roles-label-accessibility", fieldOverride: restoredRoles)
        assertProfileReadingDirection(app, fieldID: "application.targetRoles", rightToLeft: true,
                                      fieldOverride: restoredRoles)
        app.navigationBars.buttons["إلغاء"].tap()
        tab("الإعدادات", in: app)
        let english = app.buttons["settings.language.en"]; reveal(english, in: app); english.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(english.isSelected)
        tab("Apply", in: app)
        let availability = app.scrollViews["applications.content"].staticTexts["applications.availability.heading"]
        revealInApplicationContent(availability, app: app)
        XCTAssertEqual(availability.label, "Auto Apply is not activated")
        capture("29-english-restored-submission-disabled", app: app)

        // Complete the existing Arabic-to-English and Apply availability journey
        // at AX5 before observing the separate normal-size Arabic label poses.
        tab("Settings", in: app)
        let normalArabic = app.buttons["settings.language.ar"]; reveal(normalArabic, in: app); normalArabic.tap()
        app.terminate()
        app = launch(id: id, availability: "disabled")
        let normalArabicProfile = app.buttons["home.applicationProfile"]; reveal(normalArabicProfile, in: app); normalArabicProfile.tap()
        let normalContact = app.buttons["profile.enterContactDetails"]
        reveal(normalContact, in: app)
        normalContact.tap()
        assertProfileLabel(app, fieldID: "application.firstName", title: "الاسم الأول أو الاسم الوحيد",
                           value: "Saved", screenshot: "28c-arabic-first-name-label-normal")
        assertProfileReadingDirection(app, fieldID: "application.firstName", rightToLeft: true)
        assertProfileLabel(app, fieldID: "application.email", title: "البريد الإلكتروني",
                           value: "saved@example.invalid", screenshot: "28d-arabic-email-label-normal")
        assertProfileReadingDirection(app, fieldID: "application.email", rightToLeft: true)
        app.navigationBars.buttons["إلغاء"].tap()
    }

    @MainActor
    func testDeviceLanguageUsesAnOrderedSupportedFallbackAndAllowsEnglishOverride() {
        let id = UUID().uuidString
        var app = launch(id: id, languages: "(fr, ar)")
        XCTAssertTrue(app.tabBars.buttons["المحادثة"].waitForExistence(timeout: 5), "System chooses Arabic after an unsupported preferred language")
        tab("الإعدادات", in: app)
        let system = app.buttons["settings.language.system"]; reveal(system, in: app)
        XCTAssertTrue(system.isSelected)
        let english = app.buttons["settings.language.en"]; reveal(english, in: app); english.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.terminate()
        app = launch(id: id, languages: "(fr, ar)")
        XCTAssertTrue(app.tabBars.buttons["Chat"].waitForExistence(timeout: 5), "Explicit English remains separate from device-language fallback")

        // Use a fresh isolated Arabic-app workspace at the largest text size.
        // This launch override does not change the simulator's system Safari
        // service; verify its actual localized control separately from the form.
        app.terminate()
        app = launch(largeText: true, languages: "(ar)")
        tab("التقديم", in: app)
        let review = app.buttons["applications.connect"]
        revealInApplicationContent(review, app: app)
        XCTAssertTrue(review.waitForExistence(timeout: 5) && review.isEnabled && review.isHittable)
        // At accessibility text sizes, Arabic wraps this button into two lines.
        // Exercise the visible accessibility frame's center, including the line gap.
        review.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let connection = app.navigationBars["اتصال التقديم"]
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        let code = app.secureTextFields["connection.code"]; reveal(code, in: app)
        replace(code, with: "SYNTHETIC", in: app)
        captureObservation("29a-arabic-code-before-blur", app: app,
                           details: "Secure field value: \(String(reflecting: code.value)); connect enabled: \(app.buttons["connection.connect"].isEnabled)")
        let typingDone = app.buttons["انتهيت من الكتابة"]
        XCTAssertTrue(typingDone.waitForExistence(timeout: 5) && typingDone.isHittable)
        typingDone.tap()
        assertHostedBrowserReturn(app, code: code, connectionTitle: "اتصال التقديم",
                                  doneTitle: "تم",
                                  screenshot: "29a-arabic-hosted-browser-accessibility-text")
        XCTAssertTrue(connection.buttons["تم"].isHittable)
        connection.buttons["تم"].tap()
        XCTAssertTrue(review.isHittable, "Arabic browser and connection dismissal must return to the application action")
        tab("الإعدادات", in: app)
        let arabicSystem = app.buttons["settings.language.system"]; reveal(arabicSystem, in: app)
        XCTAssertTrue(arabicSystem.isSelected, "Returning from Safari must preserve the Arabic device-language choice")
        capture("29b-arabic-settings-after-hosted-browser", app: app)
        app.terminate()
        app = launch(id: id, languages: "(fr, ar)")
        tab("Settings", in: app)
        let retainedEnglish = app.buttons["settings.language.en"]; reveal(retainedEnglish, in: app)
        XCTAssertTrue(retainedEnglish.isSelected, "The explicit English preference must survive the separate Arabic Safari journey")
    }

    @MainActor
    func testSavedSearchFindsArabicNotesAndKeepsOriginalText() {
        let id = UUID().uuidString, title = "Synthetic engineering role"
        let originalNote = "تَوَاصُل مع جــهة التوظيف CaseTracker"
        var app = launch(id: id)
        addLocalOpportunity(in: app, title: title, company: "Élan")
        tab("Saved", in: app)
        let row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        let edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
        let note = app.textViews["record.note"]; reveal(note, in: app); replace(note, with: originalNote, in: app)
        app.buttons["Done typing"].tap(); app.buttons["record.save"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id)
        tab("Saved", in: app); top(app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        replace(search, with: "casetracker تواصل جهة", in: app)
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "Existing saved search includes original private notes with comparison-only Arabic normalization")
        replace(search, with: "private-record", in: app)
        XCTAssertTrue(app.staticTexts["No saved roles match this view."].waitForExistence(timeout: 5), "Opaque URL paths are not a search index")
        replace(search, with: "e\u{0301}lan casetracker", in: app)
        let result = app.staticTexts[title]; reveal(result, in: app); result.tap()
        XCTAssertTrue(app.staticTexts[originalNote].waitForExistence(timeout: 5), "Matching must preserve the exact saved note")
        capture("30-saved-search-arabic-notes", app: app)
    }

    @MainActor
    private func followUpLargeTypeJourney(language: String, followUps: String,
                                          empty: String, applicationDate: String) {
        let title = "Synthetic follow-up layout role"
        let app = launch(largeText: true, languages: language)
        addLocalOpportunity(in: app, title: title)
        tab("heart", in: app)
        let filter = element("saved.filter", app: app)
        reveal(filter, in: app); filter.tap(); chooseMenu(followUps, in: app)
        let showAll = element("saved.empty.showAll", app: app)
        reveal(showAll, in: app)
        let emptyCopy = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", empty)).firstMatch
        captureObservation("followup-large-\(language)-empty", app: app,
                           details: "Empty title: \(emptyCopy.exists ? String(describing: emptyCopy.frame) : "not in AX"); recovery: \(showAll.frame)")
        XCTAssertTrue(emptyCopy.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(showAll.frame.height, 44)
        showAll.tap()
        let row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        let edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
        let applied = app.switches["record.hasAppliedDate"]
        reveal(applied, in: app); applied.switches.firstMatch.tap()
        XCTAssertTrue(element("record.appliedDate", app: app).waitForExistence(timeout: 5),
                      "Turning on the application date must reveal its date picker")
        let followUp = app.switches["record.hasFollowUp"]
        reveal(followUp, in: app); followUp.switches.firstMatch.tap()
        XCTAssertTrue(element("record.followUpDate", app: app).waitForExistence(timeout: 5),
                      "Turning on the follow-up must reveal its date picker")
        let save = app.buttons["record.save"]
        XCTAssertTrue(save.isHittable, "The editor Save action stays reachable in its navigation bar")
        save.tap()
        let editRecord = app.buttons["record.edit"]
        XCTAssertEqual(waitForObservation(timeout: 5) { !save.exists && editRecord.exists }, .completed,
                       "Saving the dates returns to the details with the record action still available")
        let date = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", applicationDate)).firstMatch
        reveal(date, in: app, swipes: 16)
        XCTAssertTrue(date.exists && date.isHittable,
                      "The saved application date must remain visible at the largest text size")
        captureObservation("followup-large-\(language)-record", app: app,
                           details: "Application date: \(date.frame); label: \(date.label)")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tab("gearshape", in: app)
        let reminder = element("settings.followUpReminders", app: app)
        reveal(reminder, in: app)
        let before = reminder.value as? String ?? ""
        captureObservation("followup-large-\(language)-reminder-before", app: app,
                           details: "Toggle frame: \(reminder.frame); value: \(before)")
        if before != "1" {
            reminder.coordinate(withNormalizedOffset: CGVector(dx: language == "(ar)" ? 0.1 : 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(reminder.value as? String, "1", "The visible reminder switch must turn on")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "عدم السماح"])).firstMatch
        if deny.waitForExistence(timeout: 3) { deny.tap() }
        let permission = app.buttons["settings.followUpNotificationSettings"]
        if permission.waitForExistence(timeout: 5) {
            reveal(permission, in: app)
            XCTAssertGreaterThanOrEqual(permission.frame.height, 44)
            captureObservation("followup-large-\(language)-permission", app: app,
                               details: "Denied notification action: \(permission.frame); label: \(permission.label)")
        } else {
            captureObservation("followup-large-\(language)-permission-not-denied", app: app,
                               details: "OS authorization did not enter the denied state")
        }
        app.terminate()
    }

    @MainActor
    func testEnglishFollowUpLargeTypeJourney() {
        followUpLargeTypeJourney(language: "(en)", followUps: "Follow-ups",
                                 empty: "No follow-ups to show.", applicationDate: "Application date")
    }

    @MainActor
    func testArabicFollowUpLargeTypeJourney() {
        followUpLargeTypeJourney(language: "(ar)", followUps: "المتابعات",
                                 empty: "لا توجد متابعات لعرضها.", applicationDate: "تاريخ التقديم")
    }

    @MainActor
    private func reminderPermissionLargeType(language: String, actionLabel: String) {
        let app = launch(largeText: true, languages: language)
        tab("gearshape", in: app)
        let reminder = element("settings.followUpReminders", app: app)
        reveal(reminder, in: app)
        let before = reminder.value as? String ?? ""
        captureObservation("followup-large-\(language)-reminder-before", app: app,
                           details: "Toggle frame: \(reminder.frame); value: \(before)")
        if before != "1" {
            reminder.coordinate(withNormalizedOffset: CGVector(dx: language == "(ar)" ? 0.1 : 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(reminder.value as? String, "1", "The visible reminder switch must turn on")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "عدم السماح"])).firstMatch
        if deny.waitForExistence(timeout: 3) { deny.tap() }
        let action = app.buttons.matching(NSPredicate(format: "label == %@", actionLabel)).firstMatch
        reveal(action, in: app)
        captureObservation("followup-large-\(language)-denied", app: app,
                           details: "Denied action: \(action.frame); identifier: \(action.identifier); label: \(action.label)")
        XCTAssertTrue(action.exists && action.isHittable)
        app.terminate()
    }

    @MainActor
    func testEnglishReminderPermissionLargeType() {
        reminderPermissionLargeType(language: "(en)", actionLabel: "Allow notifications in iPhone Settings")
    }

    @MainActor
    func testArabicReminderPermissionLargeType() {
        reminderPermissionLargeType(language: "(ar)", actionLabel: "السماح بالإشعارات في إعدادات iPhone")
    }

    @MainActor
    private func savedRecordDateLargeType(language: String, applicationDate: String) {
        let app = launch(largeText: true, languages: language, savedComparison: true)
        tab("heart", in: app)
        let role = app.staticTexts["Service Designer"].firstMatch
        reveal(role, in: app); role.tap()
        let date = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", applicationDate)).firstMatch
        reveal(date, in: app)
        captureObservation("followup-large-\(language)-record-date", app: app,
                           details: "Application date: \(date.frame); label: \(date.label)")
        XCTAssertTrue(date.exists && date.isHittable)
        app.terminate()
    }

    @MainActor
    func testEnglishSavedRecordDateLargeType() {
        savedRecordDateLargeType(language: "(en)", applicationDate: "Application date")
    }

    @MainActor
    func testArabicSavedRecordDateLargeType() {
        savedRecordDateLargeType(language: "(ar)", applicationDate: "تاريخ التقديم")
    }

    @MainActor
    func testSavedFollowUpSearchDistinguishesNoMatchFromNoFollowUp() {
        let title = "Synthetic follow-up role"
        let note = "Private follow-up note"
        let plain = { (text: String) in
            text.replacingOccurrences(of: "\u{2068}", with: "").replacingOccurrences(of: "\u{2069}", with: "")
        }
        let cases: [(language: String, saved: String, followUps: String, all: String, applied: String, done: String, marked: String, none: String, missed: String)] = [
            ("(en)", "Saved", "Follow-ups", "All", "Applied", "Done typing", "You marked: Applied", "No follow-ups to show.", "No follow-ups match."),
            ("(ar)", "المحفوظات", "المتابعات", "الكل", "تم التقديم", "انتهيت من الكتابة", "وضعت علامة: تم التقديم", "لا توجد متابعات لعرضها.", "لا توجد متابعات مطابقة.")
        ]
        for item in cases {
            let app = launch(languages: item.language)
            addLocalOpportunity(in: app, title: title)
            tab(item.saved, in: app)
            let row = app.staticTexts[title]; reveal(row, in: app); row.tap()
            let edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
            element("record.stage", app: app).tap(); chooseMenu(item.applied, in: app)
            let noteField = app.textViews["record.note"]; reveal(noteField, in: app); replace(noteField, with: note, in: app)
            app.buttons[item.done].tap(); app.buttons["record.save"].tap()
            XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.element(boundBy: 0).tap()
            element("saved.filter", app: app).tap(); chooseMenu(item.followUps, in: app)
            XCTAssertTrue(app.staticTexts[item.none].waitForExistence(timeout: 5), "A saved role with no follow-up date is not a search miss")
            XCTAssertFalse(app.staticTexts[item.missed].exists)
            let showAll = element("saved.empty.showAll", app: app); reveal(showAll, in: app); showAll.tap()
            let restoredFilter = element("saved.filter", app: app)
            XCTAssertTrue((restoredFilter.label + " " + ((restoredFilter.value as? String) ?? "")).contains(item.all), "Showing every saved row leaves the private record in place")
            let restored = app.staticTexts[title]; reveal(restored, in: app); restored.tap()
            XCTAssertEqual(plain(element("record.stageSummary", app: app).label), item.marked)
            XCTAssertTrue(app.staticTexts[note].exists, "Showing all saved rows keeps the private note")
            let followUpEdit = app.buttons["record.edit"]; reveal(followUpEdit, in: app); followUpEdit.tap()
            let followUp = app.switches["record.hasFollowUp"]; reveal(followUp, in: app)
            followUp.switches.firstMatch.tap()
            XCTAssertTrue(element("record.followUpDate", app: app).waitForExistence(timeout: 5))
            app.buttons["record.save"].tap()
            XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.element(boundBy: 0).tap()
            element("saved.filter", app: app).tap(); chooseMenu(item.followUps, in: app)
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
            top(app)
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            replace(search, with: "nomatch-query", in: app)
            search.typeText("\n")
            XCTAssertTrue(app.staticTexts[item.missed].waitForExistence(timeout: 5), "A query that hides a dated follow-up is a search miss")
            XCTAssertFalse(app.staticTexts[item.none].exists)
            let clearQuery = element("saved.empty.clearQuery", app: app)
            reveal(clearQuery, in: app)
            XCTAssertEqual(clearQuery.label, item.language == "(ar)" ? "مسح البحث" : "Clear search")
            clearQuery.tap()
            let keptFilter = element("saved.filter", app: app)
            XCTAssertTrue((keptFilter.label + " " + ((keptFilter.value as? String) ?? "")).contains(item.followUps), "Clearing only the query keeps Follow-ups selected")
            let returned = app.staticTexts[title]; reveal(returned, in: app); returned.tap()
            XCTAssertEqual(plain(element("record.stageSummary", app: app).label), item.marked)
            XCTAssertTrue(app.staticTexts[note].exists, "Clearing the query keeps the private note and stage")
            app.terminate()
        }
    }

    @MainActor
    private func selectFollowUpDay(_ target: Date, from displayed: Date, arabic: Bool, in app: XCUIApplication) {
        let picker = element("record.followUpDate", app: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let calendar = Calendar(identifier: .gregorian)
        let selected = calendar.dateComponents([.year, .month], from: displayed)
        let wanted = calendar.dateComponents([.year, .month], from: target)
        let difference = ((wanted.year ?? 0) - (selected.year ?? 0)) * 12 + (wanted.month ?? 0) - (selected.month ?? 0)
        XCTAssertLessThanOrEqual(abs(difference), 1, "This journey moves only between adjacent months")
        if difference < 0 { app.buttons["DatePicker.PreviousMonth"].tap() }
        if difference > 0 { app.buttons["DatePicker.NextMonth"].tap() }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: arabic ? "ar" : "en_US")
        formatter.dateFormat = arabic ? "EEEE، d MMMM" : "EEEE, MMMM d"
        let day = app.buttons[formatter.string(from: target)]
        XCTAssertTrue(day.waitForExistence(timeout: 5), "The requested Gregorian day must be in the calendar")
        day.tap()
        let dismiss = app.buttons["PopoverDismissRegion"]
        if dismiss.exists { dismiss.tap() }
    }

    @MainActor
    private func verifyFollowUpReminderTiming(arabic: Bool) {
        let id = UUID().uuidString
        let title = "Synthetic reminder timing role"
        let note = "Private synthetic follow-up note"
        let saved = arabic ? "المحفوظات" : "Saved"
        let followUps = arabic ? "المتابعات" : "Follow-ups"
        let settings = arabic ? "الإعدادات" : "Settings"
        let done = arabic ? "انتهيت من الكتابة" : "Done typing"
        let noteCopy = arabic
            ? "المتابعات المتأخرة أولًا. فعّل التذكيرات من الإعدادات لتصلك التنبيهات القادمة الساعة ٩ صباحًا."
            : "Overdue first. Turn on reminders in Settings for upcoming 9 AM alerts."
        let settingsCopy = arabic
            ? "عند تفعيل الإشعارات، يصلك تذكير واحد في كل يوم متابعة الساعة ٩ صباحًا بالتوقيت المحلي، حتى ٥٠ يومًا. إذا فات موعد التذكير، فلن يُرسل."
            : "With notifications on, you get one alert per follow-up date at 9 AM local time, for up to 50 dates. Past alert times are skipped."
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.locale = Locale(identifier: arabic ? "ar" : "en")
        dateFormatter.dateStyle = .medium

        func verifySavedDate(_ expected: Date, in app: XCUIApplication) {
            let prefix = arabic ? "تاريخ المتابعة" : "Follow-up date"
            let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 5))
            XCTAssertTrue(summary.label.contains(dateFormatter.string(from: expected)), "The chosen civil day must survive save and relaunch")
            XCTAssertTrue(app.staticTexts[note].exists, "The private note must survive a reminder-date edit")
            XCTAssertTrue(element("record.stageSummary", app: app).exists, "The stage must survive a reminder-date edit")
        }

        var app = launch(id: id, languages: arabic ? "(ar)" : "(en)")
        addLocalOpportunity(in: app, title: title)
        tab(saved, in: app)
        var row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        var edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
        let followUp = app.switches["record.hasFollowUp"]
        reveal(followUp, in: app); followUp.switches.firstMatch.tap()
        selectFollowUpDay(yesterday, from: today, arabic: arabic, in: app)
        let field = app.textViews["record.note"]; reveal(field, in: app); replace(field, with: note, in: app)
        app.buttons[done].tap(); app.buttons["record.save"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id, languages: arabic ? "(ar)" : "(en)")
        tab(saved, in: app)
        row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        verifySavedDate(yesterday, in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        top(app)
        element("saved.filter", app: app).tap(); chooseMenu(followUps, in: app)
        let footnote = element("saved.followUpReminderNote", app: app)
        reveal(footnote, in: app)
        XCTAssertEqual(footnote.label, noteCopy, "Saved must not promise a notification for a passed 9 AM")
        capture(arabic ? "followup-past-ar" : "followup-past-en", app: app)

        row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        edit = app.buttons["record.edit"]; reveal(edit, in: app); edit.tap()
        selectFollowUpDay(tomorrow, from: yesterday, arabic: arabic, in: app)
        app.buttons["record.save"].tap()
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 5))
        app.terminate(); app = launch(id: id, languages: arabic ? "(ar)" : "(en)")
        tab(saved, in: app)
        row = app.staticTexts[title]; reveal(row, in: app); row.tap()
        verifySavedDate(tomorrow, in: app)
        capture(arabic ? "followup-future-ar" : "followup-future-en", app: app)
        tab(settings, in: app)
        let explanation = element("settings.followUpScheduleNote", app: app)
        reveal(explanation, in: app)
        XCTAssertEqual(explanation.label, settingsCopy)
        capture(arabic ? "followup-settings-ar" : "followup-settings-en", app: app)
        app.terminate()
    }

    @MainActor
    func testFollowUpPassedAndFutureReminderEnglish() { verifyFollowUpReminderTiming(arabic: false) }

    @MainActor
    func testFollowUpPassedAndFutureReminderArabic() { verifyFollowUpReminderTiming(arabic: true) }

    @MainActor
    func testRetainedRecordAssociationNeedsConfirmationWithoutRestoringBookmark() {
        let app = launch(availability: "disabled", orphanRecord: true)
        tab("Saved", in: app)
        let role = app.staticTexts["Record without a bookmark"]; reveal(role, in: app); role.tap()
        let associate = app.buttons["record.keepWithWorkspace"]; reveal(associate, in: app); associate.tap()
        let cancel = app.buttons["Keep separate on this phone"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5)); cancel.tap()
        XCTAssertTrue(associate.exists, "Cancel leaves the retained record separate from the connected workspace")
        capture("22-retained-record-cancel", app: app)
        reveal(associate, in: app); associate.tap()
        let confirm = app.buttons["Keep with this workspace"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        top(app)
        let note = app.staticTexts["My private retained note"]; reveal(note, in: app)
        XCTAssertTrue(note.exists, "Confirmed association keeps the note on this phone")
        XCTAssertFalse(app.buttons["record.keepWithWorkspace"].exists, "The record is now associated with this workspace")
        XCTAssertFalse(app.buttons["saved.removeLink"].exists, "Association must not recreate a removed bookmark")
        let addLink = app.buttons["record.addSavedLink"]; reveal(addLink, in: app); addLink.tap()
        XCTAssertEqual(app.textFields["opportunity.url"].value as? String, "https://jobs.example.com/retained-record")
        XCTAssertEqual(app.textFields["opportunity.title"].value as? String, "Record without a bookmark")
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["saved.removeLink"].exists, "Opening the prefilled add form must not restore the bookmark")
        capture("23-retained-record-associated", app: app)
    }

    @MainActor
    func testRetainedRecordWithConnectedBookmarkKeepsAdoptionWithoutDuplicateAdd() {
        let app = launch(availability: "disabled", orphanRecord: true, connectedBookmark: true)
        tab("Saved", in: app)
        XCTAssertTrue(app.staticTexts["Connected bookmark for retained record"].waitForExistence(timeout: 5))
        let role = app.staticTexts["Record without a bookmark"]; reveal(role, in: app); role.tap()
        let associate = app.buttons["record.keepWithWorkspace"]; reveal(associate, in: app)
        XCTAssertTrue(associate.exists, "The separate record can still be associated with the connected workspace")
        XCTAssertFalse(app.buttons["record.addSavedLink"].exists, "The active bookmark already holds this canonical job URL")
        associate.tap()
        let confirm = app.buttons["Keep with this workspace"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        let note = app.staticTexts["My private retained note"]; reveal(note, in: app)
        XCTAssertTrue(note.exists, "Adoption preserves the retained private record")
        XCTAssertFalse(app.buttons["record.keepWithWorkspace"].exists)
        XCTAssertFalse(app.buttons["record.addSavedLink"].exists)
    }
    @MainActor
    func testKeyboardAddsCustomEmployerBoard() {
        let app = launch()
        tab("Search", in: app)
        app.buttons["discovery.chooseBoards"].tap()
        let field = app.textFields["discovery.boardURL"]
        reveal(field, in: app)
        field.tap()
        let url = "https://job-boards.greenhouse.io/example"
        field.typeText(url + "\n")
        XCTAssertTrue(app.buttons["Remove board"].waitForExistence(timeout: 5))
        XCTAssertEqual(waitForObservation(timeout: 5) { !app.keyboards.firstMatch.exists }, .completed)
        app.navigationBars["Employer boards"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["discovery.chooseBoards"].label.contains("1 selected"))
    }

    @MainActor
    func testSaudiEmployerChoicePreservesCustomBoardWithoutSearchingInEnglishAndArabic() {
        for (language, searchTab, boardTitle, suggested, selectTitle, addTitle, selected) in [
            ("(en)", "Search", "Employer boards", "Use suggested boards", "Select Saudi employers only", "Add Saudi employers", "Selected"),
            ("(ar)", "البحث", "صفحات وظائف جهات العمل", "استخدام الصفحات المقترحة", "اختيار جهات العمل السعودية فقط", "إضافة جهات عمل سعودية", "محدد")
        ] {
            let app = launch(languages: language, saudiEmployerChoice: true)
            tab(searchTab, in: app)
            let chooser = app.buttons["discovery.chooseBoards"]
            reveal(chooser, in: app); chooser.tap()
            let action = app.buttons["discovery.saudiEmployers"]
            reveal(action, in: app)
            XCTAssertTrue(action.label.contains(selectTitle) && action.label.contains("North Studio")
                && action.label.contains("East Studio")
                && action.label.contains("South Studio for Product Engineering and Digital Careers in Riyadh"),
                "The one localized action names only the three marked directory employers")
            capture("saudi-employers-choice-" + (language == "(ar)" ? "ar" : "en"), app: app)
            action.tap()
            for name in ["North Studio", "East Studio", "South Studio for Product Engineering and Digital Careers in Riyadh"] {
                let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).element
                reveal(row, in: app)
                XCTAssertEqual(row.value as? String, selected, "The actual directory row must be selected: \(name)")
            }
            let suggestedButton = app.buttons[suggested]
            revealTowardTop(suggestedButton, in: app); suggestedButton.tap()
            let custom = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Synthetic employer")).element
            reveal(custom, in: app); custom.tap()
            reveal(action, in: app)
            XCTAssertTrue(action.label.contains(addTitle), "A stored custom board changes the action to add")
            action.tap()
            reveal(custom, in: app)
            XCTAssertEqual(custom.value as? String, selected, "The user's explicit custom board remains selected")
            app.navigationBars[boardTitle].buttons[language == "(ar)" ? "تم" : "Done"].tap()
            XCTAssertFalse(app.buttons["discovery.cancel"].exists, "Choosing employers does not start Search")
            XCTAssertFalse(app.buttons["discovery.job.fixture-design"].exists, "Choosing employers does not fetch results")
            XCTAssertTrue(chooser.label.contains("4"), "The custom board and three Saudi boards remain selected")
            capture("saudi-employers-" + (language == "(ar)" ? "ar" : "en"), app: app)
            app.terminate()
        }
    }

    @MainActor
    func testEnglishSettingsPixelsRemainReadableAfterArabicDirectionChange() throws {
        let app = launch(languages: "(ar)")
        tab("الإعدادات", in: app)
        let english = app.buttons["settings.language.en"]
        reveal(english, in: app)
        english.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(english.isSelected)

        capture("settings-english-after-arabic-direction-change", app: app)
        guard let pixels = app.screenshot().image.cgImage else {
            return XCTFail("Settings screenshot is unavailable")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: pixels).perform([request])
        let recognized = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        XCTAssertTrue(recognized.contains("Language") && recognized.contains("Profile"),
                      "Settings List pixels must be readable after switching from Arabic; OCR saw: \(recognized)")
    }

    @MainActor
    private func revealProfileXXXL(_ target: XCUIElement, pairedWith companion: XCUIElement? = nil,
                                   in app: XCUIApplication) {
        var sawTarget = false
        for _ in 0..<16 {
            let viewport = profileViewport(in: app)
            if target.exists {
                sawTarget = true
                let companionExists = companion?.exists ?? true
                let pair = companion.flatMap { $0.exists ? target.frame.union($0.frame) : nil } ?? target.frame
                if companionExists && target.isHittable && (companion?.isHittable ?? true)
                    && viewport.contains(pair) { return }
            }
            if !sawTarget {
                app.swipeUp()
            } else {
                let surface = viewport.insetBy(dx: 8, dy: 8)
                guard surface.height > 80 else { break }
                let pair = companion.flatMap { $0.exists ? target.frame.union($0.frame) : nil } ?? target.frame
                let down = pair.minY < viewport.minY
                let distance = min(160, max(44, surface.height * 0.28))
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let from = origin.withOffset(CGVector(dx: surface.minX + 8,
                                                      dy: surface.midY + (down ? -distance / 2 : distance / 2)))
                let to = origin.withOffset(CGVector(dx: surface.minX + 8,
                                                    dy: surface.midY + (down ? distance / 2 : -distance / 2)))
                from.press(forDuration: 0.05, thenDragTo: to)
            }
        }
        captureObservation("profile-xxxl-unreachable", app: app,
                           details: "target=\(target.identifier)\nviewport=\(profileViewport(in: app))")
        XCTFail("Profile field did not fit the accessible viewport: \(target.identifier)")
    }

    @MainActor
    func testProfileContactCorrectionCanDismissItsKeyboardAtLargestText() {
        for arabic in [false, true] {
            let id = UUID().uuidString
            let languages = arabic ? "(ar)" : "(en)"
            let city = arabic ? "الرياض" : "Riyadh"
            let title = arabic ? "ملف التقديم" : "Application profile"
            let correctedEmail = "cv@example.test"
            var app = launch(id: id, largeText: true, languages: languages, savedSaudiCity: city, savedCVSearch: true)
            let entry = app.buttons["home.applicationProfile"]
            reveal(entry, in: app)
            entry.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))

            let email = app.textFields["application.email"]
            revealProfileXXXL(email, in: app)
            XCTAssertEqual(email.value as? String, "example@example.invalid")
            email.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed)
            let done = app.buttons[arabic ? "انتهيت من الكتابة" : "Done typing"]
            let frame = done.exists ? done.frame : .null
            let typingTop = app.keyboards.firstMatch.keys.allElementsBoundByIndex.map(\.frame)
                .filter { !$0.isEmpty && $0.intersects(app.frame) }.map(\.minY).min()
            print("Profile email keyboard \(languages): Done \(frame), first typing row \(String(describing: typingTop))")
            capture(arabic ? "profile-editing-keyboard-ar" : "profile-editing-keyboard-en", app: app)
            XCTAssertTrue(hasVisibleHittableFrame(done, in: app) && frame.maxY <= (typingTop ?? app.keyboards.firstMatch.frame.minY) + 1,
                          "Done typing must remain reachable above the keyboard")
            XCTAssertLessThanOrEqual(email.frame.maxY, frame.minY + 1, "The profile keyboard action must not overlap the email field")
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44,
                                        "Done typing must have a 44-point tap target in the profile editor")
            let clear = app.buttons["profile.email.clear"]
            XCTAssertTrue(hasVisibleHittableFrame(clear, in: app) && clear.isEnabled)
            XCTAssertGreaterThanOrEqual(min(clear.frame.width, clear.frame.height), 44)
            XCTAssertEqual(clear.label, arabic ? "مسح البريد الإلكتروني" : "Clear email")
            clear.tap()
            XCTAssertEqual(waitForTypingKey(in: app), .completed, "Clearing email must keep the keyboard open")
            XCTAssertTrue(email.value as? String == "" || email.value as? String == email.placeholderValue)
            XCTAssertFalse(clear.isEnabled)
            email.typeText(correctedEmail)
            finishTyping(in: app)
            XCTAssertEqual(email.value as? String, correctedEmail)
            app.navigationBars[title].buttons[arabic ? "حفظ" : "Save"].tap()
            XCTAssertEqual(waitForObservation(timeout: 8) { !app.navigationBars[title].exists }, .completed)
            app.terminate()

            app = launch(id: id, largeText: true, languages: languages, savedSaudiCity: city, savedCVSearch: true)
            let reopen = app.buttons["home.applicationProfile"]
            reveal(reopen, in: app)
            reopen.tap()
            let savedEmail = app.textFields["application.email"]
            revealProfileXXXL(savedEmail, in: app)
            XCTAssertEqual(savedEmail.value as? String, correctedEmail)
            let pdf = element("application.resume.currentFilename", app: app)
            revealProfileXXXL(pdf, in: app)
            XCTAssertEqual(pdf.label, "Example CV.pdf", "Correcting contact details keeps the attached CV")
            app.terminate()
        }
    }

    @MainActor
    private func profileEditorXXXLFieldLayout(language: String) {
        let arabic = language == "(ar)"
        let id = UUID().uuidString
        var app = launch(id: id, largeText: true, languages: language)
        let open = app.buttons["home.applicationProfile"]
        for _ in 0..<12 where !open.isHittable { app.swipeUp() }
        XCTAssertTrue(open.isHittable, "The synthetic profile editor must be reachable")
        open.tap()
        XCTAssertTrue(app.navigationBars[arabic ? "ملف التقديم" : "Application profile"].waitForExistence(timeout: 5))
        let skillsLabel = app.staticTexts["application.skills.label"]
        let skills = app.textFields["application.skills"]
        revealProfileXXXL(skillsLabel, pairedWith: skills, in: app)
        let viewport = profileViewport(in: app)
        XCTAssertEqual(skillsLabel.label, arabic ? "المهارات، مفصولة بفواصل" : "Skills, separated by commas")
        XCTAssertEqual(skills.label, skillsLabel.label)
        XCTAssertEqual(skills.value as? String, arabic ? "أضف مهارات" : "Add skills")
        XCTAssertTrue(skills.isHittable && viewport.contains(skillsLabel.frame) && viewport.contains(skills.frame))
        capture("profile-xxxl-skills-\(arabic ? "ar" : "en")", app: app)
        skills.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The concise Skills prompt remains editable")
        finishTyping(in: app)

        let portfolio = app.staticTexts["application.website.label"]
        let website = app.textFields["application.website"]
        revealProfileXXXL(portfolio, pairedWith: website, in: app)
        let portfolioViewport = profileViewport(in: app)
        XCTAssertEqual(portfolio.label, arabic ? "رابط أعمالك بصيغة HTTPS (اختياري)" : "Portfolio HTTPS link (optional)")
        XCTAssertEqual(website.label, portfolio.label)
        XCTAssertEqual(website.value as? String, "https://")
        XCTAssertTrue(website.isHittable && portfolioViewport.contains(portfolio.frame) && portfolioViewport.contains(website.frame))
        capture("profile-xxxl-portfolio-\(arabic ? "ar" : "en")", app: app)
        website.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The concise Portfolio prompt remains editable")
        finishTyping(in: app)

        let stageLabel = app.staticTexts["application.experienceLevel.label"]
        let stage = app.buttons["application.experienceLevel"]
        revealProfileXXXL(stageLabel, pairedWith: stage, in: app)
        let any = arabic ? "أي مرحلة / غير محددة" : "Any / not specified"
        XCTAssertEqual(stageLabel.label, arabic ? "المرحلة المهنية" : "Career stage")
        XCTAssertEqual(stage.label, stageLabel.label)
        XCTAssertEqual(stage.value as? String, any)
        XCTAssertTrue(stage.isHittable && profileViewport(in: app).contains(stageLabel.frame)
                      && profileViewport(in: app).contains(stage.frame), "The full selected value and its tap target fit together")
        captureObservation("profile-xxxl-stage-\(arabic ? "ar" : "en")", app: app,
                           details: "label=\(stageLabel.frame)\ncontrol=\(stage.frame)\nvalue=\(stage.value as? String ?? "")")
        stage.tap()
        let senior = app.buttons[arabic ? "خبرة متقدمة" : "Senior"]
        XCTAssertTrue(senior.waitForExistence(timeout: 5), "The existing career stages remain selectable")
        senior.tap()
        XCTAssertEqual(stage.value as? String, arabic ? "خبرة متقدمة" : "Senior")
        app.navigationBars.buttons[arabic ? "إلغاء" : "Cancel"].tap()
        let keepDraft = app.buttons[arabic ? "حفظ المسودة على هذا الهاتف" : "Save draft on this phone"]
        XCTAssertTrue(keepDraft.waitForExistence(timeout: 5))
        keepDraft.tap()
        app.terminate()
        app = launch(id: id, largeText: true, languages: language)
        let reopen = app.buttons["home.applicationProfile"]
        for _ in 0..<12 where !reopen.isHittable { app.swipeUp() }
        XCTAssertTrue(reopen.isHittable)
        reopen.tap()
        let restoredStage = app.buttons["application.experienceLevel"]
        revealProfileXXXL(restoredStage, in: app)
        XCTAssertEqual(restoredStage.value as? String, arabic ? "خبرة متقدمة" : "Senior",
                       "The selected stage survives a local draft save and relaunch")
    }

    @MainActor func testEnglishProfileEditorXXXLFieldLayout() { profileEditorXXXLFieldLayout(language: "(en)") }
    @MainActor func testArabicProfileEditorXXXLFieldLayout() { profileEditorXXXLFieldLayout(language: "(ar)") }
}
