import XCTest
import UIKit
#if PEAK_SYSTEM_INTENT_TESTS && canImport(AppIntentsTesting)
import AppIntentsTesting
#endif

final class PeakPolishAcceptanceTests: XCTestCase {
    #if PEAK_SYSTEM_INTENT_TESTS && canImport(AppIntentsTesting)
    func testSystemIntentExecutesAcrossProcessesAndResolvesSpotEntities() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("AppIntentsTesting requires iOS 27") }
        let app = launch()
        XCTAssertTrue(app.buttons["Log a finished surf"].waitForExistence(timeout: 8))
        let definitions = IntentDefinitions(bundleIdentifier: "com.designprism.peak")
        let result = try await definitions.intents["SessionsThisMonthIntent"].makeIntent().run()
        let count: Int = try result.value
        XCTAssertGreaterThanOrEqual(count, 0)
        XCTAssertLessThanOrEqual(count, 4)
        let spots = try await definitions.entities["SpotEntity"].entities(matching: "Trestles")
        XCTAssertEqual(spots.count, 1)
        let spot = try XCTUnwrap(spots.first)
        _ = try await definitions.intents["ShowBreakHistoryIntent"].makeIntent(spot: spot).run()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Trestles"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Ocean Beach"].exists)
        _ = try await definitions.intents["LogAtSpotIntent"].makeIntent(spot: spot).run()
        let field = app.textFields["session.editor.spot"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Trestles")
    }
    #endif

    private func launch(empty: Bool = false, largeText: Bool = false, productionNavigation: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = productionNavigation ? "0" : "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_DRAFT_RECOVERY"] = UUID().uuidString
        if empty { app.launchEnvironment["UITESTS_EMPTY_LIBRARY"] = "1" }
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", largeText ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    private func recordScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testRepeatFromSessionOpensFreshDraftWithOriginalGear() {
        let app = launch()
        tapTab("History", in: app)
        let trestles = app.staticTexts["Trestles"].firstMatch
        XCTAssertTrue(trestles.waitForExistence(timeout: 8))
        trestles.tap()
        let repeatButton = app.buttons["session.detail.repeatSetup"]
        XCTAssertTrue(repeatButton.waitForExistence(timeout: 8))
        scrollToVisible(repeatButton, in: app.scrollViews.firstMatch, app: app)
        recordScreen("Session setup")
        repeatButton.tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        XCTAssertEqual(spot.value as? String, "Trestles")
        XCTAssertTrue(app.buttons["session.editor.gearSummary"].label.contains("Fish"))
        XCTAssertTrue(app.staticTexts["session.editor.repeatedSetup"].waitForExistence(timeout: 5))
        recordScreen("Repeat review")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Session"].waitForExistence(timeout: 8))
    }

    func testTakeawayFilterEmptyResultsCanBeCleared() {
        let app = launch()
        tapTab("History", in: app)
        let filters = app.buttons["Filters"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        filters.tap()
        let takeaway = app.switches["history.filters.takeaway"].firstMatch
        XCTAssertTrue(takeaway.waitForExistence(timeout: 8))
        recordScreen("Surf filters")
        // SwiftUI exposes the entire row as a switch, but a tap on the
        // label or empty space doesn't change the native control.
        takeaway.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -24, dy: 0)).tap()
        XCTAssertEqual(takeaway.value as? String, "1")
        XCTAssertTrue(app.staticTexts["0 sessions"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        let clear = app.buttons["history.empty.clearFilters"]
        XCTAssertTrue(clear.waitForExistence(timeout: 8))
        clear.tap()
        XCTAssertTrue(app.staticTexts["Trestles"].firstMatch.waitForExistence(timeout: 8))
    }

    func testBreakSearchFindsVisitByNoteAndExcludesOtherBreaks() {
        let app = launch()
        let browse = app.buttons["log.byBreak"]
        XCTAssertTrue(browse.waitForExistence(timeout: 8))
        browse.tap()
        let otherBreak = app.buttons["break.log.san onofre state beach - old man's"]
        XCTAssertTrue(otherBreak.waitForExistence(timeout: 8))
        let field = app.searchFields.firstMatch
        if !field.exists || !field.isHittable {
            let searchButton = app.navigationBars.buttons["Search"].firstMatch
            if searchButton.exists && searchButton.isHittable { searchButton.tap() }
        }
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Trestles fish glassy")
        let trestles = app.buttons["break.log.trestles"]
        XCTAssertTrue(trestles.waitForExistence(timeout: 8))
        XCTAssertTrue(otherBreak.waitForNonExistence(timeout: 5))
        XCTAssertTrue(trestles.isHittable)
        recordScreen("Visit search")
    }

    func testLogFromBreakUsesItsSetupAndReturnsToTakeaway() throws {
        let app = launch()
        let browse = app.buttons["log.byBreak"]
        XCTAssertTrue(browse.waitForExistence(timeout: 8))
        browse.tap()
        let notebook = app.scrollViews["break.scroll"]
        XCTAssertTrue(notebook.waitForExistence(timeout: 8))
        recordScreen("By break")
        let log = app.buttons["break.log.trestles"]
        scrollToVisible(log, in: notebook, app: app)
        XCTAssertTrue(log.isHittable)
        log.tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        XCTAssertEqual(spot.value as? String, "Trestles")
        let summary = app.buttons["session.editor.gearSummary"]
        XCTAssertTrue(summary.label.contains("Fish"))
        XCTAssertFalse(summary.label.contains("Midlength"))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Anything to remember here next time?"].waitForExistence(timeout: 8))
    }

    func testFirstSurfTakeawayReturnsInHistoryAndAtSameBreak() {
        let app = launch(empty: true)
        app.buttons["Log a finished surf"].tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        spot.tap()
        spot.typeText("Pilot reef")
        app.buttons["Save"].tap()
        let offer = app.buttons["Anything to remember here next time?"]
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        offer.tap()
        let note = app.descendants(matching: .any).matching(identifier: "reflection.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("Bring the fish earlier")
        app.buttons["Save"].tap()
        tapTab("History", in: app)
        XCTAssertTrue(app.staticTexts["Bring the fish earlier"].firstMatch.waitForExistence(timeout: 8))
        tapTab("Log", in: app)
        app.buttons["Log a finished surf"].tap()
        let recall = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", "Last time at Pilot reef")).firstMatch
        XCTAssertTrue(recall.waitForExistence(timeout: 8))
        recall.tap()
        XCTAssertTrue(app.staticTexts["Bring the fish earlier"].firstMatch.waitForExistence(timeout: 8))
    }

    func testExpiredPlanLogsOnceWithoutRefreshingForecast() {
        let app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_EXPIRED_PLAN"] = "1"
        app.launch()
        let review = app.buttons["plan.log"]
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        XCTAssertEqual(review.label, "Log surf")
        review.tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        XCTAssertEqual(spot.value as? String, "Trestles")
        app.buttons["Save"].tap()
        XCTAssertTrue(spot.waitForNonExistence(timeout: 8))
        XCTAssertTrue(review.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Anything to remember here next time?"].waitForExistence(timeout: 8))
    }

    func testFirstSurfNeedsNoHistoryGearOrPermission() {
        let app = launch(empty: true)
        app.buttons["Log a finished surf"].tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        spot.tap()
        spot.typeText("First reef")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Save"].tap()
        XCTAssertTrue(spot.waitForNonExistence(timeout: 8))
        tapTab("History", in: app)
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["First reef"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testQuiverArchiveFilterCanBeAppliedAndClearedFromTheList() {
        let app = launch()
        tapTab("Quiver", in: app)
        app.buttons["quiver.options"].tap()
        let archived = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Show archived")).firstMatch
        XCTAssertTrue(archived.waitForExistence(timeout: 5))
        archived.tap()
        let clear = app.buttons["Hide archived gear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["quiver.compare"].exists)
    }

    func testComparisonStartsAtRecentSpotAndShowsPerBoardProgress() {
        let app = launch()
        tapTab("Quiver", in: app)
        app.buttons["quiver.compare"].tap()
        XCTAssertTrue(app.staticTexts["San Onofre State Beach - Old Man's"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Mixed conditions")).firstMatch.exists)
        let progress = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "qualifying surfs")).firstMatch
        scrollToVisible(progress, in: app.collectionViews["quiver.advisor"].firstMatch, app: app)
        XCTAssertTrue(progress.exists && progress.isHittable)
    }

    func testGrowingLibraryOffersProtectionAndOpensFullBackupSettings() {
        let app = launch()
        app.buttons["Log a finished surf"].tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        app.buttons["Save"].tap()
        XCTAssertTrue(spot.waitForNonExistence(timeout: 8))
        let protection = app.buttons["log.backupProtection"]
        scrollLogCardToVisible(protection, in: app)
        XCTAssertTrue(protection.waitForExistence(timeout: 8), "A fifth session must surface logbook protection")
        XCTAssertTrue(protection.isHittable)
        protection.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        let backup = app.buttons["Back Up Everything"]
        scrollToVisible(backup, in: app.collectionViews.firstMatch, app: app)
        XCTAssertTrue(backup.exists)
    }

    func testHealthEntryExplainsPreferenceWithoutClaimingConnection() {
        let app = launch()
        let entry = app.buttons["log.healthImport"]
        // Off-screen SwiftUI buttons are often absent from the AX tree until
        // the Log root actually pans. Scroll first, then require the card.
        scrollLogCardToVisible(entry, in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(app.switches["health.integration.toggle"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Apple Health connected"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "elapsed time only")).firstMatch.exists)
    }

    func testLoggingAtAccessibilityTextSizeKeepsSaveAndRatingReachable() throws {
        let app = launch(largeText: true)
        app.buttons["Log a finished surf"].tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Save"].isHittable)
        let rating = app.buttons["Rate 4 stars"]
        let scroll = app.scrollViews["session.editor.scroll"]
        scrollToVisible(rating, in: scroll, app: app)
        XCTAssertTrue(rating.isHittable)
        rating.tap()
        XCTAssertTrue(app.buttons["Save"].isHittable)
        try app.performAccessibilityAudit(for: [.dynamicType, .textClipped])
    }

    func testCoreScreensAtAccessibilityTextSizeKeepContentReadable() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(largeText: true, productionNavigation: true)
        if isPad {
            // Exercise the shipping, scalable sidebar rather than the compact
            // compatibility lane's UIKit top-tab labels.
            func sidebarIsVisible() -> Bool {
                // The native sidebar is a left-edge collection of destination
                // cells. Scope to it instead of matching duplicate content
                // headings or using Application.frame as the display bounds.
                // One snapshot keeps the column and every row in the same
                // layout pass, including during a slow orientation transition.
                guard let window = try? app.windows.firstMatch.snapshot() else { return false }
                let bounds = window.frame
                guard !bounds.isEmpty else { return false }
                func descendants(_ node: any XCUIElementSnapshot, of type: XCUIElement.ElementType) -> [any XCUIElementSnapshot] {
                    node.children.flatMap { child -> [any XCUIElementSnapshot] in
                        child.elementType == type ? [child] : descendants(child, of: type)
                    }
                }
                return descendants(window, of: .collectionView).contains { column in
                    let frame = column.frame
                    guard !frame.isEmpty, abs(frame.minX - bounds.minX) < 32,
                          frame.maxX < bounds.midX else { return false }
                    let cells = descendants(column, of: .cell)
                    let rows = ["Log", "History", "Stats", "Quiver"].compactMap { title -> CGRect? in
                        cells.first(where: {
                            let row = $0.frame
                            return $0.label == title && !row.isEmpty && bounds.contains(CGPoint(x: row.midX, y: row.midY))
                        })?.frame
                    }.sorted { $0.minY < $1.minY }
                    guard rows.count >= 2 else { return false }
                    return zip(rows, rows.dropFirst()).allSatisfy { previous, next in
                        next.minY - previous.minY > 20
                    }
                }
            }
            let visible = NSPredicate { _, _ in sidebarIsVisible() }
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 3) != .completed {
                let showSidebar = app.buttons.matching(NSPredicate(format:
                    "(label CONTAINS[c] 'sidebar' OR identifier CONTAINS[c] 'sidebar') AND NOT label CONTAINS[c] 'hide'"
                )).firstMatch
                if showSidebar.waitForExistence(timeout: 3), isInsideViewport(showSidebar, in: app) {
                    showSidebar.tap()
                }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 15), .completed,
                           "The shipping sidebar must show its destination column")
        }
        for title in ["History", "Stats", "Quiver"] {
            tapTab(title, in: app)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
            if title == "Stats" {
                // At AX5 a metric can straddle the floating tab bar. Audit
                // every metric fully in view, with strict clipping and font
                // audits after each scroll.
                for prefix in ["Surf days in ", "Sessions in ", "Current streak, ", "Longest streak, "] {
                    // SwiftUI propagates StatCardView's identifier to its
                    // child Texts. Select the unique spoken card instead.
                    let card = app.descendants(matching: .any)
                        .matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
                    XCTAssertTrue(card.waitForExistence(timeout: 3))
                    let scroll = app.scrollViews["stats.scroll"]
                    scrollToVisible(card, in: scroll, app: app, fullyVisible: true)
                    XCTAssertTrue(isVisible(card, in: scroll, app: app, fullyVisible: true), "Metric must fit fully in the usable viewport: \(prefix)")
                    try app.performAccessibilityAudit(for: [.dynamicType, .textClipped])
                }
                // Scrolling metrics minimizes the iPhone tab strip. A reverse
                // scroll restores the labeled destinations before navigation.
                app.scrollViews["stats.scroll"].swipeDown()
            } else {
                try app.performAccessibilityAudit(for: [.dynamicType, .textClipped])
            }
        }
    }

    private func tapTab(_ name: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Native tab/sidebar controls can have a visible frame while XCTest's
        // activation-point lookup throws instead of returning isHittable=false.
        // Tap their measured on-screen centre and verify actual navigation.
        let predicate = NSPredicate(format: "label == %@", name)
        var destination: XCUIElement?
        let reachable = NSPredicate { _, _ in
            for query in [app.tabBars.buttons.matching(predicate), app.buttons.matching(predicate), app.staticTexts.matching(predicate), app.cells.matching(predicate)] {
                if let element = query.allElementsBoundByIndex.first(where: { self.isInsideViewport($0, in: app) }) {
                    destination = element
                    return true
                }
            }
            return false
        }
        for attempt in 0..<2 {
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reachable, object: nil)], timeout: 5) == .completed,
               let destination {
                let frame = destination.frame
                let window = app.windows.firstMatch
                window.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.midX - window.frame.minX, dy: frame.midY - window.frame.minY)).tap()
                if app.navigationBars[name].waitForExistence(timeout: 8) { return }
            }
            if attempt == 0, UIDevice.current.userInterfaceIdiom == .phone {
                // The native minimized tab strip can finish collapsing after
                // the preceding audit. Restore it before finding its frame.
                app.scrollViews.firstMatch.swipeDown()
            }
        }
        XCTFail("Navigation did not reach destination: \(name)", file: file, line: line)
    }

    private func isInsideViewport(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        // XCTest can raise a failure, rather than return false for isHittable,
        // when an adaptive sidebar cell has no usable activation point.
        return !frame.isEmpty && !frame.isInfinite && !frame.isNull
            && frame.midX.isFinite && frame.midY.isFinite
            && app.windows.firstMatch.frame.insetBy(dx: 2, dy: 2).contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// The Log root is the tall vertical scroller that contains the hero CTA.
    /// `log.scroll` can also match a nested Best Window chip scroller.
    private func logScroll(in app: XCUIApplication) -> XCUIElement {
        let byHero = app.scrollViews.containing(NSPredicate(
            format: "identifier == %@ OR label == %@", "log.hero.cta", "Log a finished surf"
        )).firstMatch
        if byHero.exists, byHero.frame.height > 200 { return byHero }
        if let tall = app.scrollViews.matching(identifier: "log.scroll").allElementsBoundByIndex.first(where: {
            $0.exists && $0.frame.height > 200
        }) {
            return tall
        }
        return app.scrollViews.firstMatch
    }

    /// Pan the Log XCUIElement with measured slow drags. Full swipes overshoot a
    /// phone viewport; a slow drag through card mid can land on Health/backup
    /// or Best Window chips and never move the root. Always pan a bounded
    /// slice of the viewport from the leading padding, and reverse if the
    /// card is above the fold.
    private func scrollLogCardToVisible(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 15) {
        let scrollView = logScroll(in: app)
        XCTAssertTrue(scrollView.waitForExistence(timeout: 8))
        var attempts = 0
        while (!element.exists || !isVisible(element, in: scrollView, app: app)) && attempts < maxSwipes {
            let visible = visibleContentFrame(in: scrollView, app: app)
            guard visible.height > 80 else { break }
            let limit = visible.height * 0.4
            let delta: CGFloat
            if element.exists, !element.frame.isEmpty {
                let gap = visible.midY - element.frame.midY
                delta = (gap > 1 ? 1 : -1) * limit
            } else {
                delta = -limit
            }
            let origin = scrollView.coordinate(withNormalizedOffset: .zero)
            // Cards and the chip scroller are inset by `.padding(.horizontal)`;
            // the leading ~12pt is empty Log padding, not a control.
            let x = max(10, visible.minX - scrollView.frame.minX + 4)
            let startY = visible.midY - delta / 2 - scrollView.frame.minY
            let start = origin.withOffset(CGVector(dx: x, dy: startY))
            let end = origin.withOffset(CGVector(dx: x, dy: startY + delta))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            attempts += 1
        }
    }

    private func scrollToVisible(_ element: XCUIElement, in scrollView: XCUIElement, app: XCUIApplication, maxSwipes: Int = 15, fullyVisible: Bool = false) {
        guard scrollView.exists else { return }
        var attempts = 0
        while !isVisible(element, in: scrollView, app: app, fullyVisible: fullyVisible) && attempts < maxSwipes {
            let visible = visibleContentFrame(in: scrollView, app: app)
            if visible.height <= 80 {
                scrollView.swipeUp()
            } else if element.exists, element.frame.height > 0 {
                // Full swipes can alternate above/below a short iPad sheet
                // forever. Once AX has a frame, move toward the visible centre
                // by a measured distance and release without flick momentum.
                let limit = visible.height * 0.45
                let delta = min(limit, max(-limit, visible.midY - element.frame.midY))
                if abs(delta) > 1 {
                    let window = app.windows.firstMatch
                    let origin = window.coordinate(withNormalizedOffset: .zero)
                    // Drag the gutter so a nested chip scroller cannot eat the pan.
                    let x = visible.maxX - 6 - window.frame.minX
                    let startY = visible.midY - delta / 2 - window.frame.minY
                    let start = origin.withOffset(CGVector(dx: x, dy: startY))
                    let end = origin.withOffset(CGVector(dx: x, dy: startY + delta))
                    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
                } else {
                    // Stale AX frames can look centred while the control is still
                    // under the tab bar. Keep walking toward later content.
                    scrollView.swipeUp()
                }
            } else {
                scrollView.swipeUp()
            }
            attempts += 1
        }
    }

    private func isVisible(_ element: XCUIElement, in scrollView: XCUIElement, app: XCUIApplication, fullyVisible: Bool = false) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let frame = element.frame
        guard frame.height > 0 else { return false }
        let visible = visibleContentFrame(in: scrollView, app: app)
        return fullyVisible ? visible.contains(frame) : visible.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func visibleContentFrame(in scrollView: XCUIElement, app: XCUIApplication) -> CGRect {
        var visible = scrollView.frame.intersection(app.windows.firstMatch.frame)
        // A sheet's ScrollView extends behind its navigation bar on iPad.
        // AX can call a partly covered button hittable even when its centre is
        // under Cancel/Save. Exclude that chrome for BOTH visibility and scroll
        // direction; otherwise a target above the usable viewport scrolls away.
        for bar in app.navigationBars.allElementsBoundByIndex where bar.exists {
            let frame = bar.frame
            if frame.intersects(visible), frame.maxY < visible.maxY {
                let bottom = visible.maxY
                visible.origin.y = frame.maxY
                visible.size.height = bottom - frame.maxY
            }
        }
        if let chrome = bottomChromeFrame(in: app), chrome.intersects(visible), chrome.minY > visible.minY {
            visible.size.height = chrome.minY - visible.minY
        }
        let save = app.buttons["Save"]
        if save.exists && save.frame.minY > visible.midY && save.frame.minY < visible.maxY {
            visible.size.height = save.frame.minY - visible.minY
        }
        // A centre resting exactly on an edge is not reliably tappable.
        return visible.insetBy(dx: 8, dy: 8)
    }

    /// iOS 18+ tab destinations may be ordinary buttons rather than a tabBars
    /// container. Reserve the bottom chrome so Log cards are not treated as
    /// visible while sitting under it.
    private func bottomChromeFrame(in app: XCUIApplication) -> CGRect? {
        if let bar = app.tabBars.allElementsBoundByIndex.first(where: { $0.exists && $0.frame.height > 20 }) {
            return bar.frame
        }
        let window = app.windows.firstMatch.frame
        guard !window.isEmpty else { return nil }
        let frames = ["Log", "History", "Stats", "Quiver", "More"].compactMap { title -> CGRect? in
            let predicate = NSPredicate(format: "label == %@", title)
            return app.buttons.matching(predicate).allElementsBoundByIndex.first(where: {
                $0.exists && !$0.frame.isEmpty && $0.frame.midY > window.midY
            })?.frame
        }
        guard frames.count >= 3 else { return nil }
        return frames.reduce(CGRect.null) { $0.union($1) }
    }

    func testUnsupportedQuestionHandsKnownDateToHistoryFilters() {
        for entry in ["History", "More"] {
            let app = launch(productionNavigation: true)
            tapTab(entry, in: app)
            app.buttons[entry == "History" ? "history.askPeak" : "more.askPeak"].tap()
            let question = app.textFields["ask.question"]
            XCTAssertTrue(question.waitForExistence(timeout: 8))
            question.tap()
            question.typeText("Find fastest surf last week")
            app.buttons["ask.submit"].tap()
            let review = app.buttons["Review History filters"]
            XCTAssertTrue(review.waitForExistence(timeout: 8))
            review.tap()
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 8))
            app.buttons["Done"].tap()
            XCTAssertTrue(app.navigationBars["Ask Peak"].waitForNonExistence(timeout: 8))
            XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Last week")).firstMatch.exists)
        }
    }

    func testUnconfirmedFilterReviewKeepsAskPeakAndDoesNotChangeHistory() {
        for entry in ["History", "More"] {
            let app = launch(productionNavigation: true)
            tapTab(entry, in: app)
            app.buttons[entry == "History" ? "history.askPeak" : "more.askPeak"].tap()
            let question = app.textFields["ask.question"]
            XCTAssertTrue(question.waitForExistence(timeout: 8))
            question.tap()
            question.typeText("Find fastest surf last week")
            app.buttons["ask.submit"].tap()
            let review = app.buttons["Review History filters"]
            XCTAssertTrue(review.waitForExistence(timeout: 8))
            review.tap()
            let filters = app.navigationBars["Filters"]
            XCTAssertTrue(filters.waitForExistence(timeout: 8))
            filters.buttons["Cancel"].tap()
            XCTAssertTrue(filters.waitForNonExistence(timeout: 8))
            XCTAssertTrue(app.navigationBars["Ask Peak"].exists)

            review.tap()
            XCTAssertTrue(filters.waitForExistence(timeout: 8))
            filters.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            XCTAssertTrue(filters.waitForNonExistence(timeout: 8), "Swipe dismissal must close only the review sheet")
            let ask = app.navigationBars["Ask Peak"]
            XCTAssertTrue(ask.exists)
            let close = app.buttons["ask.close"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            if entry == "More" { tapTab("History", in: app) }
            XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Last week")).firstMatch.exists,
                           "Unconfirmed review filters must not be applied to History")
        }
    }
}

final class PeakUISmokeTests: XCTestCase {
    private var app: XCUIApplication!
    private let e2eSessionMarker = "E2E conditions marker"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        launchAppWithUITestEnvironment(surfConditionsScenario: "success")
    }

    private func launchAppWithUITestEnvironment(surfConditionsScenario: String) {
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_SURF_CONDITIONS_SCENARIO"] = surfConditionsScenario
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_FIXED_DATE"] = "2026-02-01T12:00:00Z"
        app.launchEnvironment["UITESTS_SESSION_MARKER"] = e2eSessionMarker
        app.launch()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func testKeptDraftSurvivesColdLaunchAndExplicitDiscard() {
        app.terminate()
        app.launchEnvironment["UITESTS_DRAFT_RECOVERY"] = UUID().uuidString
        app.launch()
        tapTab(named: "Log")
        app.buttons["Log a finished surf"].tap()
        selectSpot(key: "trestles", fallbackText: "Trestles")
        app.buttons["Cancel"].tap()
        let keep = app.buttons["Keep Draft for Later"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        let resume = app.buttons["draft.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))

        // No in-process notification exists after a cold launch. The card's
        // initial task must load the durable copy on its own.
        app.terminate()
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 5), "Kept draft must be discoverable immediately after relaunch")
        scrollToVisible(resume, in: app.scrollViews.firstMatch)
        resume.tap()
        let spot = app.textFields["session.editor.spot"]
        XCTAssertTrue(spot.waitForExistence(timeout: 5))
        XCTAssertEqual(spot.value as? String, "Trestles")
        app.buttons["Cancel"].tap() // Unchanged resumed baseline is still a draft.
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        scrollToVisible(resume, in: app.scrollViews.firstMatch)
        resume.tap()
        XCTAssertTrue(spot.waitForExistence(timeout: 5))
        app.buttons["Rate 4 stars"].tap()
        app.buttons["Cancel"].tap()
        let discard = app.buttons["Discard Session"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(app.buttons["Log a finished surf"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertFalse(resume.waitForExistence(timeout: 3), "Explicit discard must remove the durable copy, not just hide its card")
    }

    func testSavedSurfPlanAppearsAfterColdLaunch() {
        app.terminate()
        app.launchEnvironment["UITESTS_WINDOW_SCENARIO"] = "confident"
        app.launch()
        tapTab(named: "Log")
        let scroll = app.scrollViews.firstMatch
        let check = app.buttons["Check conditions"]
        scrollToVisible(check, in: scroll)
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        check.tap()
        let save = app.buttons["window.savePlan"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        scrollToVisible(save, in: scroll)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let remove = app.buttons["Remove plan"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Saving must publish the plan in the current app")
        app.terminate()
        app.launchEnvironment["UITESTS_KEEP_PLAN"] = "1"
        app.launch()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "A saved plan must load without an in-process notification after cold launch")
        scrollToVisible(remove, in: app.scrollViews.firstMatch)
        remove.tap()
        app.terminate()
        app.launch()
        XCTAssertFalse(remove.waitForExistence(timeout: 3), "Removed plans must not reappear after relaunch")
    }

    func testVerifiedBackupSavesToFilesAndVerifiesDestination() {
        // Exercise the system document provider with its normal presentation
        // animations, including a freshly initialized iPad Files service.
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "UITESTS_DISABLE_ANIMATIONS")
        app.launch()
        tapTab(named: "More")
        app.buttons["more.settings"].tap()
        let backup = app.buttons["Back Up Everything"]
        scrollToVisible(backup, in: app.scrollViews.firstMatch)
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        backup.tap()
        let save = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 45), "Verified backup must offer the system Files destination picker, including first-use Files startup")
        var lastFrame = CGRect.null
        var unchangedSince = Date()
        let settled = NSPredicate { _, _ in
            guard save.exists, save.isEnabled, save.isHittable else {
                lastFrame = .null
                unchangedSince = Date()
                return false
            }
            let current = save.frame
            if current != lastFrame {
                lastFrame = current
                unchangedSince = Date()
                return false
            }
            return Date().timeIntervalSince(unchangedSince) >= 0.5
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 15), .completed,
                       "Files Save must finish its remote-sheet layout before tapping")
        // Use the settled screen rectangle relative to the app window for
        // the remote document provider in an offset iPad sheet.
        let frame = save.frame
        let appFrame = app.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: frame.midX - appFrame.minX, dy: frame.midY - appFrame.minY
        )).tap()
        XCTAssertTrue(app.alerts["Backup Saved"].waitForExistence(timeout: 15), "The destination bytes must verify before reporting success")
        app.alerts["Backup Saved"].buttons["OK"].tap()
        XCTAssertTrue(backup.waitForExistence(timeout: 5))
    }

    func testAskPeakShowsCalculatedAnswerAndSources() {
        tapTab(named: "More")
        app.buttons["more.askPeak"].tap()
        XCTAssertTrue(app.navigationBars["Ask Peak"].waitForExistence(timeout: 3))
        app.buttons["Which board did I use most?"].tap()
        XCTAssertTrue(app.staticTexts["ask.answer"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Source sessions"].exists)
    }

    func testQuiverComparisonExplainsSparseEvidence() {
        tapTab(named: "Quiver")
        app.buttons["quiver.compare"].tap()
        XCTAssertTrue(app.navigationBars["Compare Boards"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "three")).firstMatch.exists)
    }

    func testMemoriesOpenSavedSession() {
        tapTab(named: "More")
        app.buttons["more.memories"].tap()
        XCTAssertTrue(app.navigationBars["Surf Memories"].waitForExistence(timeout: 3))
        let memory = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memories.session.")).firstMatch
        XCTAssertTrue(memory.waitForExistence(timeout: 3))
        memory.tap()
        XCTAssertTrue(app.buttons["session.detail.share"].waitForExistence(timeout: 3))
    }

    func testTypedVoiceReviewAppliesOnlyAfterConfirmation() {
        tapTab(named: "Log")
        app.buttons["Log a finished surf"].tap()
        app.buttons["session.editor.voice"].tap()
        let transcript = app.textViews["voice.transcript"]
        XCTAssertTrue(transcript.waitForExistence(timeout: 3))
        transcript.tap()
        transcript.typeText("Trestles, ninety minutes, four stars, voice review marker")
        let doneEditing = app.buttons["Done Editing"]
        XCTAssertTrue(doneEditing.waitForExistence(timeout: 3))
        doneEditing.tap()
        app.buttons["Use Transcript"].tap()
        saveSession()
        tapTab(named: "History")
        let row = latestHistoryRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "voice review marker")).firstMatch.waitForExistence(timeout: 5))
    }

    func testCreateSessionAppearsInHistory() {
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        saveSession()

        tapTab(named: "History")
        XCTAssertTrue(app.staticTexts["Trestles"].waitForExistence(timeout: 3))
    }

    func testHistoryFilterNarrowsResults() {
        tapTab(named: "History")

        let oceanBeach = app.staticTexts["Ocean Beach"]
        XCTAssertTrue(oceanBeach.waitForExistence(timeout: 3))

        let filtersButton = app.buttons["Filters"]
        assertExists(filtersButton)
        filtersButton.tap()

        tapRow(label: "Trestles")

        let doneButton = app.buttons["Done"]
        assertExists(doneButton)
        doneButton.tap()

        XCTAssertTrue(app.staticTexts["Trestles"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Ocean Beach"].exists)
    }

    func testAutoFillConditionsEndToEnd() {
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)

        let duration = app.sliders["session.editor.duration"]
        assertExists(duration)
        scrollToVisible(duration, in: scrollView)
        duration.adjust(toNormalizedSliderPosition: 0.5)

        let autoFillButton = app.buttons["session.editor.autoFillConditions"]
        scrollToVisible(autoFillButton, in: scrollView)
        assertExists(autoFillButton)
        XCTAssertTrue(isCentreVisible(autoFillButton, in: scrollView), "Auto-fill must be below the editor navigation bar before tapping")
        autoFillButton.tap()

        assertConditionsNotice(beginsWith: "Filled from Open-Meteo")

        let notes = app.textViews["session.editor.notes"]
        scrollToVisible(notes, in: scrollView)
        assertExists(notes)
        notes.tap()
        notes.typeText(e2eSessionMarker)

        saveSession()

        tapTab(named: "History")
        let latestSession = latestHistoryRow(markerSessionNote: e2eSessionMarker)
        XCTAssertTrue(latestSession.waitForExistence(timeout: 5), "Expected the newly saved session to appear in history.")
        latestSession.tap()

        let sourceTitle = app.staticTexts["Source"]
        assertExists(sourceTitle)
        let sourceValue = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "Open-Meteo")
        ).firstMatch
        XCTAssertTrue(sourceValue.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["E2E conditions marker"].waitForExistence(timeout: 2))
    }

    func testAutoFillConditionsShowsErrorNotice() {
        app.terminate()
        launchAppWithUITestEnvironment(surfConditionsScenario: "remote_error")
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)

        let duration = app.sliders["session.editor.duration"]
        assertExists(duration)
        scrollToVisible(duration, in: scrollView)
        duration.adjust(toNormalizedSliderPosition: 0.5)

        let autoFillButton = app.buttons["session.editor.autoFillConditions"]
        scrollToVisible(autoFillButton, in: scrollView)
        assertExists(autoFillButton)
        XCTAssertTrue(isCentreVisible(autoFillButton, in: scrollView), "Auto-fill must be below the editor navigation bar before tapping")
        autoFillButton.tap()

        assertConditionsNotice(contains: "Mock surf report service error")
    }

    func testAutoFillConditionsShowsNoDataNotice() {
        app.terminate()
        launchAppWithUITestEnvironment(surfConditionsScenario: "no_data")
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)

        let duration = app.sliders["session.editor.duration"]
        assertExists(duration)
        scrollToVisible(duration, in: scrollView)
        duration.adjust(toNormalizedSliderPosition: 0.5)

        let autoFillButton = app.buttons["session.editor.autoFillConditions"]
        scrollToVisible(autoFillButton, in: scrollView)
        assertExists(autoFillButton)
        XCTAssertTrue(isCentreVisible(autoFillButton, in: scrollView), "Auto-fill must be below the editor navigation bar before tapping")
        autoFillButton.tap()

        assertConditionsNotice(contains: "Surf report data is unavailable")
    }

    // MARK: - Wave stats (3.0)

    /// Two things are worth protecting here, and they are the two the feature
    /// lives or dies on: every derived number must be correctable by hand, and
    /// the screen must never present those numbers as fact. The second is a
    /// product requirement rather than a nicety — a confidently wrong wave count
    /// is the single biggest source of one-star reviews in this category — so the
    /// microcopy is asserted, not merely the control.
    ///
    /// This path involves no Apple Watch workout at all, which is the point:
    /// manual entry has to work for the majority of users who never wear one.
    func testWaveCountIsEditableAndReachesSessionDetail() {
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)

        // Three increments from an unset field: 0 -> 1 -> 2 -> 3.
        incrementWaveCount(times: 3, in: scrollView)

        let value = app.staticTexts["session.editor.waveCount.value"]
        assertExists(value)
        XCTAssertEqual(value.label, "3", "the stepper did not write the wave count back to the draft")

        let notes = app.textViews["session.editor.notes"]
        scrollToVisible(notes, in: scrollView)
        assertExists(notes)
        notes.tap()
        notes.typeText(e2eSessionMarker)

        saveSession()

        tapTab(named: "History")
        let row = latestHistoryRow(markerSessionNote: e2eSessionMarker)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Expected the saved session in history.")
        row.tap()

        let waveTag = heroElement("session.detail.heroTag.waveCount")
        XCTAssertTrue(waveTag.exists, "Wave count tag missing from the session hero.")
        XCTAssertEqual(waveTag.label, "3 waves")

        // The hero must say where the number came from, in the same glance.
        let caption = heroElement("session.detail.waveStats.caption")
        XCTAssertTrue(caption.exists, "no provenance line beside the wave stats")
        XCTAssertTrue(
            caption.label.localizedCaseInsensitiveContains("you"),
            "a hand-entered count must be credited to the user, got: \(caption.label)"
        )
    }

    /// The editor always states where the numbers come from, and the copy changes
    /// the moment a human touches one — which is exactly the promise that a later
    /// workout import will not overwrite them.
    func testEditorExplainsWhereWaveStatsComeFrom() {
        tapTab(named: "Log")

        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()

        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)

        dismissKeyboard()

        let caption = app.staticTexts["session.editor.waveStats.caption"]
        assertExists(caption)
        scrollToVisible(caption, in: scrollView)
        let initialCopy = caption.label
        XCTAssertFalse(initialCopy.isEmpty, "wave stats must always carry a provenance line")
        XCTAssertTrue(
            initialCopy.localizedCaseInsensitiveContains("estimat")
                || initialCopy.localizedCaseInsensitiveContains("enter"),
            "the copy must frame these as estimates or as your own entry, got: \(initialCopy)"
        )

        incrementWaveCount(times: 1, in: scrollView)

        let updated = app.staticTexts["session.editor.waveStats.caption"]
        assertExists(updated)
        XCTAssertTrue(
            updated.label.localizedCaseInsensitiveContains("you"),
            "after an edit the copy must credit the user, got: \(updated.label)"
        )
    }

    /// Logging a new session leaves the rest of the app where it was. Before
    /// 3.5 every save rebuilt the whole view tree, so a session page open on
    /// the History tab was gone when you came back to it.
    func testEditingSessionKeepsDetailOpenWithFreshValues() {
        tapTab(named: "History")
        app.buttons["Filters"].tap()
        tapRow(label: "Trestles")
        app.buttons["Done"].tap()
        let row = latestHistoryRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["Edit"].tap()
        let scrollView = app.scrollViews["session.editor.scroll"]
        showOptionalFields(in: scrollView)
        let notes = app.textViews["session.editor.notes"]
        scrollToVisible(notes, in: scrollView)
        notes.tap()
        notes.typeText(" preserved detail marker")
        saveSession()
        XCTAssertTrue(app.navigationBars["Session"].waitForExistence(timeout: 5))
        let updated = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "preserved detail marker")).firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5), "Detail must resolve the edited record from the new context")
        app.navigationBars["Session"].buttons["History"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", "Trestles")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ocean Beach"].exists, "The pre-edit History filter must survive context replacement")
    }

    func testLoggingANewSessionKeepsOtherTabsWhereTheyWere() {
        tapTab(named: "History")
        let row = latestHistoryRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let deleteButton = app.buttons["Delete Session"]
        assertExists(deleteButton)

        tapTab(named: "Log")
        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()
        selectSpot(key: "trestles", fallbackText: "Trestles")
        saveSession()
        XCTAssertTrue(app.textFields["session.editor.spot"].waitForNonExistence(timeout: 5))

        tapTab(named: "History")
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5),
                      "the History tab's open session page was popped by saving a new session")
    }

    /// A delete swaps in a fresh library context; a save made after it must
    /// still reach every list without another rebuild.
    func testSessionSavedAfterADeleteStillAppearsInHistory() {
        tapTab(named: "History")
        let row = latestHistoryRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let deleteButton = app.buttons["Delete Session"]
        assertExists(deleteButton)
        scrollToVisible(deleteButton, in: app.scrollViews.firstMatch)
        deleteButton.tap()
        let confirm = app.buttons["Delete"]
        assertExists(confirm)
        confirm.tap()
        XCTAssertTrue(deleteButton.waitForNonExistence(timeout: 5), "deleting did not leave the session page")

        tapTab(named: "Log")
        let cta = app.buttons["Log a finished surf"]
        assertExists(cta)
        cta.tap()
        selectSpot(key: "trestles", fallbackText: "Trestles")

        let scrollView = app.scrollViews["session.editor.scroll"]
        let notes = app.textViews["session.editor.notes"]
        scrollToVisible(notes, in: scrollView)
        assertExists(notes)
        notes.tap()
        notes.typeText(e2eSessionMarker)
        saveSession()

        tapTab(named: "History")
        let saved = latestHistoryRow(markerSessionNote: e2eSessionMarker)
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "a session saved after a delete did not reach History")
    }

    /// Sessions with no wave stats are completely unaffected: no tag, no caption,
    /// no empty row. Most Peak users will never record a wave stat, and their
    /// session detail must look exactly as it did before 3.0.
    func testSessionsWithoutWaveStatsShowNoWaveChrome() {
        tapTab(named: "History")

        let row = latestHistoryRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()

        XCTAssertTrue(
            heroElement("session.detail.heroTag.time").exists,
            "the hero should still render normally"
        )
        XCTAssertFalse(heroElement("session.detail.heroTag.waveCount", timeout: 0).exists)
        XCTAssertFalse(heroElement("session.detail.waveStats.caption", timeout: 0).exists)
    }

    /// Drives the wave-count stepper.
    ///
    /// Two hazards are handled here. The spot field leaves the keyboard up, which
    /// can park the stepper underneath it — so the keyboard is waited out, not
    /// merely dismissed. And `isHittable` is a snapshot: checking it and then
    /// tapping loses the race against the keyboard's dismissal animation, which
    /// is exactly how this test failed first time round. A coordinate tap does
    /// not re-check hittability, so it cannot lose that race.
    /// Each increment is confirmed against the displayed value before moving on.
    /// A blind burst of taps is not safe here: the first keyboard of a session on
    /// a freshly erased simulator — which is what CI always gets — raises
    /// springboard's "Enable Dictation?" alert, and a system alert swallows the
    /// tap underneath it. Retrying until the value actually moves absorbs that
    /// without hiding a broken control: if the stepper genuinely does not write
    /// back, every retry fails too and the assertion below still catches it.
    private func incrementWaveCount(times: Int, in scrollView: XCUIElement) {
        dismissKeyboard()
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)

        let increment = app.buttons["session.editor.waveCount.increment"]
        assertExists(increment)
        scrollToVisible(increment, in: scrollView)

        let value = app.staticTexts["session.editor.waveCount.value"]
        assertExists(value)

        for step in 1...times {
            let expected = String(step)
            var attempts = 0
            while value.label != expected && attempts < 4 {
                increment.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                attempts += 1
                if value.label != expected {
                    _ = value.waitForExistence(timeout: 1)
                }
            }
            XCTAssertEqual(value.label, expected, "wave count did not reach \(expected) after \(attempts) taps")
        }
    }

    /// Hero tags collapse their children for VoiceOver, so SwiftUI is free to
    /// expose them as a static text or as a generic element depending on the
    /// build. Resolve across both rather than pinning a type. `timeout` of 0
    /// makes this a pure negative check with no waiting.
    private func heroElement(_ identifier: String, timeout: TimeInterval = 5) -> XCUIElement {
        let queries: [XCUIElementQuery] = [app.staticTexts, app.otherElements, app.buttons]
        for query in queries where query[identifier].exists {
            return query[identifier]
        }
        guard timeout > 0 else { return app.staticTexts[identifier] }

        // Poll each type in turn so a slow first paint does not spend the whole
        // budget waiting on the wrong query.
        let slice = max(0.5, timeout / Double(queries.count))
        for query in queries where query[identifier].waitForExistence(timeout: slice) {
            return query[identifier]
        }
        return app.staticTexts[identifier]
    }
}

/// Best Window Today.
///
/// The states worth protecting are the two honesty-critical ones: a real
/// recommendation only appears when the surfer's own history can support it, and
/// a thin logbook says so plainly instead of inventing a window. Both run against
/// a mocked forecast, so no test here touches the network.
final class PeakWindowCardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    /// `windowScenario` also decides how much rated history gets seeded — "confident"
    /// seeds a full logbook at Trestles, anything else leaves the default four
    /// sessions. `TodayWindowServiceTests` proves each fixture reaches the state
    /// asserted here.
    private func launch(windowScenario: String?) {
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_FIXED_DATE"] = "2026-02-01T12:00:00Z"
        if let windowScenario {
            app.launchEnvironment["UITESTS_WINDOW_SCENARIO"] = windowScenario
        }
        app.launch()
        tapLogTab()
    }

    private func tapLogTab() {
        let tab = app.tabBars.buttons["Log"]
        if tab.waitForExistence(timeout: 5) {
            if tab.isHittable {
                tab.tap()
            } else {
                tab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }
    }

    private func tapTab(named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabButton = app.tabBars.buttons[name]
        if tabButton.waitForExistence(timeout: 5) {
            if tabButton.isHittable {
                tabButton.tap()
            } else {
                tabButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            return
        }

        let predicate = NSPredicate(format: "label == %@", name)

        if let element = firstHittableTab(in: app.buttons.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittableTab(in: app.cells.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittableTab(in: app.otherElements.matching(predicate)) {
            element.tap()
            return
        }

        XCTFail("Missing tab: \(name)", file: file, line: line)
    }

    private func firstHittableTab(in query: XCUIElementQuery) -> XCUIElement? {
        let elements = query.allElementsBoundByIndex
        if let hittable = elements.first(where: { $0.exists && $0.isHittable }) {
            return hittable
        }
        if let first = elements.first, first.exists {
            return first
        }
        return nil
    }

    /// Addressed by label, not by an identifier on a wrapper: identifiers that sit
    /// on containers are not queryable as buttons.
    private var checkButton: XCUIElement {
        app.buttons["Check conditions"]
    }

    /// The cited-session row, found by its copy so it does not matter whether the
    /// NavigationLink surfaces as a button or as text.
    private var matchElement: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Similar to your"))
            .firstMatch
    }

    func testCardStartsIdleAndDoesNotFetchOnItsOwn() {
        launch(windowScenario: "confident")

        // Auto-refresh ships OFF, so the card must be sitting idle with nothing
        // fetched until the surfer asks for it.
        let idle = app.staticTexts["window.card.idle"]
        XCTAssertTrue(idle.waitForExistence(timeout: 5), "card did not start in its idle state")
        XCTAssertTrue(checkButton.waitForExistence(timeout: 3), "no Check conditions button")
        XCTAssertFalse(app.staticTexts["window.card.time"].exists, "a window appeared without being asked for")
    }

    func testCheckingConditionsProducesAWindowJustifiedByAPastSession() {
        launch(windowScenario: "confident")

        XCTAssertTrue(checkButton.waitForExistence(timeout: 5))
        checkButton.tap()

        let time = app.staticTexts["window.card.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 10), "no window appeared for a full logbook")
        XCTAssertFalse((time.label).isEmpty, "window time range was empty")

        // Every recommendation must carry its justification: what today looks like,
        // and which of the surfer's own sessions it resembles.
        XCTAssertTrue(app.staticTexts["window.card.factors"].waitForExistence(timeout: 3),
                      "window shown without the conditions that justify it")

        // Addressed by label rather than by the identifier on the NavigationLink:
        // an identifier applied over a styled wrapper is not reliably queryable as
        // a button (see `log.hero.cta`).
        let match = matchElement
        XCTAssertTrue(match.waitForExistence(timeout: 3), "window shown without citing a past session")

        // The claim has to be checkable: tapping through reaches the real session.
        // Asserted on a detail-only element — "Trestles" alone would also match the
        // recents list we started from and would prove nothing.
        match.tap()
        XCTAssertTrue(app.buttons["session.detail.share"].firstMatch.waitForExistence(timeout: 5),
                      "the cited session did not open its detail")
    }

    /// The honesty case. With almost no rated history at this spot the card must
    /// say it cannot help yet — never a fabricated recommendation.
    func testThinLogbookShowsTheHonestLowConfidenceState() {
        launch(windowScenario: "thin")

        XCTAssertTrue(checkButton.waitForExistence(timeout: 5))
        checkButton.tap()

        let lowConfidence = app.staticTexts["window.card.lowConfidence"]
        XCTAssertTrue(lowConfidence.waitForExistence(timeout: 10),
                      "a thin logbook did not produce the low-confidence state")
        // The copy has to describe what is actually missing. It used to say "log a
        // few more rated sessions", which was false: plain sessions were discarded
        // outright, so following it changed nothing.
        let copy = lowConfidence.label.lowercased()
        XCTAssertTrue(copy.contains("conditions"),
                      "low-confidence copy does not mention the thing that is missing: \(lowConfidence.label)")
        XCTAssertFalse(copy.contains("log a few more"),
                       "still telling the surfer to do the thing that does not help")

        XCTAssertFalse(app.staticTexts["window.card.time"].exists,
                       "invented a window from a logbook too thin to support one")
        XCTAssertFalse(matchElement.exists,
                       "cited a past session while claiming there was not enough history")
    }

    /// A card that cannot recommend anything is still allowed to be useful. The
    /// forecast is true even when the surfer's history cannot interpret it, so the
    /// day's real conditions are shown — clearly labelled as conditions, never as
    /// a recommendation.
    func testLowConfidenceStateStillShowsTheRealConditions() {
        launch(windowScenario: "thin")

        XCTAssertTrue(checkButton.waitForExistence(timeout: 5))
        checkButton.tap()

        let conditions = app.staticTexts["window.card.conditions"]
        XCTAssertTrue(conditions.waitForExistence(timeout: 10),
                      "the low-confidence card showed no conditions at all")
        XCTAssertFalse(conditions.label.isEmpty, "conditions row was empty")
        // Labelled honestly: this is a report, not advice.
        XCTAssertTrue(app.staticTexts["Forecast conditions, not a recommendation."].exists,
                      "conditions were shown without saying they are not a recommendation")
        XCTAssertFalse(app.staticTexts["window.card.time"].exists,
                       "a window appeared alongside the low-confidence state")
    }

    /// A spot with no coordinates cannot be forecast, but that is a fixable
    /// problem. The card used to render literally nothing for these — no card, no
    /// explanation — which is how the whole feature stayed invisible for anyone
    /// whose home break came from an import.
    func testUnlocatedSpotExplainsItselfAndOffersToFixIt() {
        launch(windowScenario: "unlocated")

        let explanation = app.staticTexts["window.card.needsLocation"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 5),
                      "the card rendered nothing for a spot with no coordinates")
        XCTAssertTrue(explanation.label.contains("Ocean Beach"),
                      "the explanation did not name the spot: \(explanation.label)")

        // And the fix is one tap away, not buried in another tab.
        let addLocation = app.buttons["Add location"]
        XCTAssertTrue(addLocation.waitForExistence(timeout: 3), "no way to add the missing location")
        addLocation.tap()
        XCTAssertTrue(app.textFields["spot.editor.name"].waitForExistence(timeout: 5),
                      "Add location did not open the spot editor")
    }

    /// The action that actually bootstraps personalisation. Explicit tap only, and
    /// the summary has to be honest about how many sessions it managed.
    func testFillingInPastConditionsReportsWhatItManaged() {
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        // Deliberately no fixed seed date: eligibility is measured against the
        // provider's ~92-day archive horizon and the real clock, so the seeded
        // sessions have to be genuinely recent to be fillable.
        app.launchEnvironment["UITESTS_SURF_CONDITIONS_SCENARIO"] = "success"
        app.launch()
        tapLogTab()

        let fill = app.buttons["Fill in past conditions"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5),
                      "no way to fill in conditions for sessions logged without them")
        fill.tap()

        let summary = app.staticTexts["window.card.backfillSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 30), "the backfill never reported a result")
        XCTAssertTrue(summary.label.contains("Filled in"),
                      "backfill did not fill anything in: \(summary.label)")
        // Having filled everything it could, the offer goes away rather than
        // inviting a pointless second run.
        XCTAssertFalse(fill.exists, "still offering to fill in conditions with nothing left to fill")
    }

    func testForecastFailureIsReportedWithoutClaimingAWindow() {
        launch(windowScenario: "error")

        XCTAssertTrue(checkButton.waitForExistence(timeout: 5))
        checkButton.tap()

        XCTAssertTrue(app.staticTexts["window.card.error"].waitForExistence(timeout: 10),
                      "a failed fetch did not surface an error")
        XCTAssertFalse(app.staticTexts["window.card.time"].exists,
                       "showed a window despite the forecast failing")
    }

    func testSettingsExposesTheAutoRefreshOptIn() {
        launch(windowScenario: nil)

        tapTab(named: "More")

        let settings = app.buttons["more.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let toggle = app.switches["settings.window.autoRefresh"]
        var swipes = 0
        while !toggle.exists && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "auto-refresh toggle missing from Settings")
        // Ships off: Peak does not fetch until asked.
        XCTAssertEqual(toggle.value as? String, "0", "auto-refresh was on by default")
    }
}

private extension PeakUISmokeTests {
    func tapTab(named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabButton = app.tabBars.buttons[name]
        if tabButton.waitForExistence(timeout: 3) {
            if tabButton.isHittable {
                tabButton.tap()
            } else {
                tabButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            return
        }

        let predicate = NSPredicate(format: "label == %@", name)

        if let element = firstHittable(in: app.buttons.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittable(in: app.cells.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittable(in: app.otherElements.matching(predicate)) {
            element.tap()
            return
        }

        XCTFail("Missing tab: \(name)", file: file, line: line)
    }

    func tapRow(label: String, file: StaticString = #filePath, line: UInt = #line) {
        if app.buttons[label].exists {
            app.buttons[label].tap()
            return
        }
        if app.staticTexts[label].exists {
            app.staticTexts[label].tap()
            return
        }
        XCTFail("Missing row: \(label)", file: file, line: line)
    }

    func selectSpotSuggestion(key: String, file: StaticString = #filePath, line: UInt = #line) {
        dismissKeyboard()

        let exactChips = app.buttons.matching(identifier: "session.editor.spotSuggestion.\(key)")
        if exactChips.firstMatch.waitForExistence(timeout: 2),
           let exactChip = firstHittable(in: exactChips) {
            tapElement(exactChip)
            return
        }

        let quickStartChips = app.buttons.matching(identifier: "session.editor.quickStartSpot.\(key)")
        if quickStartChips.firstMatch.waitForExistence(timeout: 2),
           let quickStartChip = firstHittable(in: quickStartChips) {
            tapElement(quickStartChip)
            return
        }

        XCTFail("Missing spot suggestion for key: \(key)", file: file, line: line)
    }

    func selectSpot(key: String, fallbackText: String, file: StaticString = #filePath, line: UInt = #line) {
        let quickStartChips = app.buttons.matching(identifier: "session.editor.quickStartSpot.\(key)")
        if quickStartChips.firstMatch.waitForExistence(timeout: 1),
           let quickStartChip = firstHittable(in: quickStartChips) {
            tapElement(quickStartChip)
            return
        }

        let spotField = app.textFields["session.editor.spot"]
        assertExists(spotField, file: file, line: line)
        // New drafts arrive with the last spot filled in; clear it so the typed
        // search starts from an empty field. Re-focus the updated field after
        // clearing: its SwiftUI replacement can resign focus during that update.
        let clear = app.buttons["session.editor.spot.clear"]
        if clear.exists, clear.isHittable {
            clear.tap()
        }
        tapElement(spotField)
        // Submit the single-line field to dismiss its keyboard. A tap
        // outside an unchanged iPad sheet would dismiss the entire editor.
        spotField.typeText(fallbackText + "\n")
        selectSpotSuggestion(key: key, file: file, line: line)
    }

    /// Dismisses the keyboard and confirms it actually went away.
    ///
    /// A single tap on empty chrome is not reliable: whether it lands on
    /// something that resigns first responder depends on the sheet's layout. A
    /// keyboard that silently stays up hides the bottom of the editor, and every
    /// later `scrollToVisible` then spins against content it can never reach —
    /// which reads as a broken control rather than a stuck keyboard.
    func dismissKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        if app.keyboards.firstMatch.waitForNonExistence(timeout: 2) { return }

        // Fall back to the keyboard's own dismiss affordances before giving up.
        for label in ["Done", "return", "Return"] where app.keyboards.buttons[label].exists {
            app.keyboards.buttons[label].tap()
            if app.keyboards.firstMatch.waitForNonExistence(timeout: 2) { return }
        }
        app.swipeDown()
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 2)
    }

    func tapElement(_ element: XCUIElement) {
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    func assertExists(_ element: XCUIElement, timeout: TimeInterval = 3, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing element: \(element)", file: file, line: line)
    }

    /// Scrolls until `element`'s centre sits inside the scroll view, in whichever
    /// direction is needed.
    ///
    /// Two traps this avoids. First, `isHittable` is true for an element whose
    /// frame merely *overlaps* the viewport, so a field hanging off the bottom
    /// edge passes the check while a tap at its centre lands off-screen and
    /// silently fails to take focus. Centre containment is the property taps
    /// actually depend on. Second, a swipe carries momentum — one can move this
    /// app's editor by ~670pt, more than a phone viewport — so a target can pass
    /// from below the fold to above it between two checks; a loop that only ever
    /// swipes up then pins itself at the end of the content with the element
    /// unreachable above.
    func scrollToVisible(_ element: XCUIElement, in scrollView: XCUIElement, maxSwipes: Int = 8) {
        guard scrollView.exists else { return }
        var attempts = 0
        while !isCentreVisible(element, in: scrollView) && attempts < maxSwipes {
            if element.exists, element.frame.height > 0 {
                let visible = visibleContentFrame(in: scrollView)
                // Full swipes can alternate above/below a short iPad sheet
                // forever. Once AX has a frame, move toward the visible centre
                // by a measured distance and release without flick momentum.
                let limit = visible.height * 0.45
                let delta = min(limit, max(-limit, visible.midY - element.frame.midY))
                guard abs(delta) > 1 else { break }
                let origin = scrollView.coordinate(withNormalizedOffset: .zero)
                // Trailing scroll padding avoids dragging an editable slider.
                let x = visible.maxX - scrollView.frame.minX - 4
                let startY = visible.midY - delta / 2 - scrollView.frame.minY
                let start = origin.withOffset(CGVector(dx: x, dy: startY))
                let end = origin.withOffset(CGVector(dx: x, dy: startY + delta))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            } else {
                scrollView.swipeUp()
            }
            attempts += 1
        }
    }

    private func isCentreVisible(_ element: XCUIElement, in scrollView: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let frame = element.frame
        guard frame.height > 0 else { return false }
        return visibleContentFrame(in: scrollView).contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func visibleContentFrame(in scrollView: XCUIElement) -> CGRect {
        var visible = scrollView.frame
        // A sheet's ScrollView extends behind its navigation bar on iPad.
        // AX can call a partly covered button hittable even when its centre is
        // under Cancel/Save. Exclude that chrome for BOTH visibility and scroll
        // direction; otherwise a target above the usable viewport scrolls away.
        for bar in app.navigationBars.allElementsBoundByIndex where bar.exists {
            let frame = bar.frame
            if frame.intersects(visible), frame.maxY < visible.maxY {
                let bottom = visible.maxY
                visible.origin.y = frame.maxY
                visible.size.height = bottom - frame.maxY
            }
        }
        // A centre resting exactly on an edge is not reliably tappable.
        return visible.insetBy(dx: 8, dy: 8)
    }

    func showOptionalFields(in scrollView: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        if app.buttons["Hide optional fields"].exists {
            return
        }

        // The streamlined editor force-expands optional sections under UI tests, so the toggle may
        // not exist; only tap it when present (older editor layout).
        let showButton = app.buttons["Show optional fields"]
        if showButton.waitForExistence(timeout: 1) {
            scrollToVisible(showButton, in: scrollView)
            showButton.tap()
        }
    }

    func saveSession(file: StaticString = #filePath, line: UInt = #line) {
        let primarySave = app.buttons["Save Session"]
        if primarySave.waitForExistence(timeout: 2) {
            primarySave.tap()
            return
        }

        let toolbarSave = app.buttons["Save"]
        assertExists(toolbarSave, file: file, line: line)
        toolbarSave.tap()
    }

    func assertConditionsNotice(
        beginsWith prefix: String? = nil,
        contains substring: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let notice = app.descendants(matching: .any)["session.editor.conditionsNotice"]
        // iPad's larger accessibility hierarchy can delay publication of the
        // async result during a busy full-suite run even though the mock throws
        // immediately. Ten seconds keeps the assertion deterministic without
        // weakening the expected message check below.
        assertExists(notice, timeout: 10, file: file, line: line)

        if let prefix {
            XCTAssertTrue(
                notice.label.lowercased().hasPrefix(prefix.lowercased()),
                "Expected conditions notice to begin with \(prefix), got: \(notice.label)",
                file: file,
                line: line
            )
        }

        if let substring {
            XCTAssertTrue(
                notice.label.localizedCaseInsensitiveContains(substring),
                "Expected conditions notice to contain \(substring), got: \(notice.label)",
                file: file,
                line: line
            )
        }
    }

    func latestHistoryRow(
        markerSessionNote: String? = nil,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        if markerSessionNote != nil,
           let row = firstHit(of: app.buttons.matching(identifier: "history.row.test-marker"), timeout: timeout) {
            return row
        }

        if let row = firstHit(of: app.buttons.matching(identifier: "history.row"), timeout: timeout) {
            return row
        }

        if let row = firstHit(of: app.otherElements.matching(identifier: "history.row"), timeout: timeout) {
            return row
        }

        if let row = firstHit(of: app.cells.matching(identifier: "history.row"), timeout: timeout) {
            return row
        }

        if let row = firstHit(of: app.cells.containing(.staticText, identifier: "Trestles"), timeout: timeout) {
            return row
        }

        let firstCell = app.cells.firstMatch
        if firstCell.waitForExistence(timeout: timeout) {
            return firstCell
        }

        XCTFail("Missing history row in list", file: file, line: line)
        return firstCell
    }

    func firstHittable(in query: XCUIElementQuery) -> XCUIElement? {
        let elements = query.allElementsBoundByIndex
        if let hittable = elements.first(where: { $0.exists && $0.isHittable }) {
            return hittable
        }
        if let first = elements.first, first.exists {
            return first
        }
        return nil
    }

    func firstHit(of query: XCUIElementQuery, timeout: TimeInterval) -> XCUIElement? {
        guard query.firstMatch.waitForExistence(timeout: timeout) else {
            return nil
        }
        return firstHittable(in: query)
    }

}

/// Not part of the regression suite: captures App Store marketing screenshots
/// with seeded data. Run explicitly via
/// `UI_TEST_TARGET="PeakUITests/MarketingScreenshotCapture" ./scripts/test-ui.sh`.
final class MarketingScreenshotCapture: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_FIXED_DATE"] = "2026-06-10T12:00:00Z"
        app.launchEnvironment["PEAK_SCREENSHOTS"] = "1"
        app.launch()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func testCaptureMarketingScreenshots() {
        tapTab("Log")
        capture("01-log")

        tapTab("History")
        capture("02-history")

        // Open the media-rich session (the seeded "Trestles" session carries a photo
        // and a video) so the session-detail shot showcases the media-forward hero
        // strip. Fall back to the first row if the labeled row can't be found.
        let historyRows = app.buttons.matching(identifier: "history.row")
        let mediaRow = historyRows
            .containing(NSPredicate(format: "label CONTAINS[c] %@", "Trestles"))
            .firstMatch
        let sessionRow = mediaRow.waitForExistence(timeout: 3) ? mediaRow : historyRows.firstMatch
        if sessionRow.waitForExistence(timeout: 3) {
            sessionRow.tap()
            _ = app.staticTexts.firstMatch.waitForExistence(timeout: 3)
            sleep(1)
            capture("03-session-detail")
        }

        tapTab("Stats")
        sleep(1)
        capture("04-stats")

        tapTab("Quiver")
        sleep(1)
        capture("05-quiver")
    }

    private func tapTab(_ name: String) {
        // iPhone presents a bottom tab bar; iPadOS renders the tab strip at
        // the top, where tabs may not live inside an XCUI tabBars container.
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
        } else {
            let anyTab = app.buttons[name].firstMatch
            XCTAssertTrue(anyTab.waitForExistence(timeout: 5), "Tab \(name) not found")
            anyTab.tap()
        }
        sleep(1)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// First-run welcome. Every other UI test launches with the welcome suppressed
/// (that is what keeps the pre-2.9 baselines valid), so this suite forces it on
/// with `UITESTS_SHOW_WELCOME` and also proves the suppression still holds.
final class PeakWelcomeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_FIXED_DATE"] = "2026-02-01T12:00:00Z"
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func testWelcomeWalkthroughEndsInTheEditor() {
        app.launchEnvironment["UITESTS_SHOW_WELCOME"] = "1"
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Your surf logbook"].waitForExistence(timeout: 10),
            "Expected the first welcome screen"
        )

        XCTAssertFalse(app.buttons["welcome.next"].exists, "First log should not require a slideshow")
        XCTAssertFalse(app.buttons["welcome.health.connect"].exists, "Optional Health access belongs to import")

        let cta = app.buttons["welcome.cta"]
        XCTAssertTrue(cta.waitForExistence(timeout: 3))
        cta.tap()

        // The CTA dismisses the welcome and opens the new-session editor.
        XCTAssertTrue(
            app.textFields["session.editor.spot"].waitForExistence(timeout: 10),
            "Expected the session editor to open from the welcome CTA"
        )
    }

    func testWelcomeSkipReturnsToTheLogTab() {
        app.launchEnvironment["UITESTS_SHOW_WELCOME"] = "1"
        app.launch()

        let skip = app.buttons["welcome.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        skip.tap()

        XCTAssertTrue(app.buttons["Log a finished surf"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["welcome.cta"].exists)
    }

    func testWelcomeIsSuppressedOnAPlainUITestLaunch() {
        app.launch()

        XCTAssertTrue(
            app.buttons["Log a finished surf"].waitForExistence(timeout: 10),
            "A plain UI-test launch must land on the Log tab, not the welcome"
        )
        XCTAssertFalse(app.buttons["welcome.next"].exists)
        XCTAssertFalse(app.buttons["welcome.cta"].exists)
    }
}

// MARK: - On-device insights (3.2)

/// The 3.2 surfaces, tested on a simulator that has no Apple Intelligence and
/// never will.
///
/// Two things have to hold and both are checked here:
///  * with no model, the recap and the year paragraph still render, in full,
///    from the aggregates — the feature's absence must be invisible;
///  * with the model boundary stubbed, the AI layout renders and carries its
///    privacy line — so the half of the UI a simulator cannot reach still cannot
///    rot unnoticed.
///
/// The stub is a fixed string injected at the `InsightsGenerating` seam. No test
/// in this class touches, or depends on, a real model response.
final class PeakInsightsUITests: XCTestCase {
    private var app: XCUIApplication!

    /// The canned draft `StubInsightsGenerator` returns.
    private let stubbedHeadline = "A solid stretch in the water"
    private let privacyLine = "Written on this iPhone. Your logbook never leaves it."

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    /// Anchors the seeded logbook to the 20th of the *current* real month.
    ///
    /// The recap card is about "this month", and the app reads that from the real
    /// clock. Pinning the seed to a fixed calendar date would leave the current
    /// month empty and the card correctly hidden; pinning it to `Date()` would
    /// break on the first of the month, when the -7 and -14 day sessions fall
    /// into the previous one. The 20th is inside every month and leaves every
    /// seeded session in it.
    private func launch(insightsScenario: String? = nil) {
        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        app.launchEnvironment["UITESTS_FIXED_DATE"] = Self.currentMonthAnchor()
        if let insightsScenario {
            app.launchEnvironment["UITESTS_INSIGHTS_SCENARIO"] = insightsScenario
        }
        app.launch()
    }

    private static func currentMonthAnchor() -> String {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month], from: Date())
        components.day = 20
        components.hour = 12
        let anchor = calendar.date(from: components) ?? Date()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: anchor)
    }

    private var expectedTitle: String {
        "\(Date().formatted(.dateTime.month(.wide))) recap"
    }

    /// XCTest resolves the merged card by its month-specific accessibility label.
    private var recapCard: XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: expectedTitle)
            .firstMatch
    }

    private func openStats() {
        tapTab(named: "Stats")
    }

    private func tapTab(named name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tabButton = app.tabBars.buttons[name]
        if tabButton.waitForExistence(timeout: 10) {
            if tabButton.isHittable {
                tabButton.tap()
            } else {
                tabButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            return
        }

        let predicate = NSPredicate(format: "label == %@", name)

        if let element = firstHittable(in: app.buttons.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittable(in: app.cells.matching(predicate)) {
            element.tap()
            return
        }

        if let element = firstHittable(in: app.otherElements.matching(predicate)) {
            element.tap()
            return
        }

        XCTFail("Missing tab: \(name)", file: file, line: line)
    }

    private func firstHittable(in query: XCUIElementQuery) -> XCUIElement? {
        let elements = query.allElementsBoundByIndex
        if let hittable = elements.first(where: { $0.exists && $0.isHittable }) {
            return hittable
        }
        if let first = elements.first, first.exists {
            return first
        }
        return nil
    }

    func testMonthlyRecapRendersFromAggregatesWithoutAnyModel() {
        launch()
        openStats()

        XCTAssertTrue(recapCard.waitForExistence(timeout: 10), "No monthly recap card on Stats")

        let value = recapCard.value as? String ?? ""
        XCTAssertTrue(
            value.contains("session"),
            "The recap did not lead with its figures: \(value)"
        )
        XCTAssertTrue(
            value.contains("Most days at"),
            "The recap dropped its plain-stats highlights: \(value)"
        )
    }

    /// The graceful-absence requirement, stated as an assertion: with no model on
    /// the device, nothing on screen refers to one.
    func testNothingHintsAtAModelWhenThereIsNoneOnTheDevice() {
        launch()
        openStats()

        XCTAssertTrue(recapCard.waitForExistence(timeout: 10))
        let value = recapCard.value as? String ?? ""

        XCTAssertFalse(value.contains(privacyLine), "Privacy note shown with no model behind it")
        XCTAssertFalse(value.contains(stubbedHeadline))
        XCTAssertFalse(
            app.staticTexts[privacyLine].exists,
            "A device with no Apple Intelligence must show no trace of the feature"
        )
    }

    func testStubbedInsightRendersAlongsideTheFiguresAndItsPrivacyNote() {
        launch(insightsScenario: "stub")
        openStats()

        XCTAssertTrue(recapCard.waitForExistence(timeout: 10))

        // The prose is additive: the figures are still there next to it.
        let value = NSPredicate(format: "value CONTAINS %@", stubbedHeadline)
        let rendered = XCTNSPredicateExpectation(predicate: value, object: recapCard)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 10), .completed, "Generated prose never reached the card")

        let full = recapCard.value as? String ?? ""
        XCTAssertTrue(full.contains("session"), "Prose replaced the figures instead of joining them")
        XCTAssertTrue(full.contains(privacyLine), "Generated text shown without saying where it came from")
    }

    func testYearInReviewAlwaysCarriesANarrativeParagraph() {
        launch()

        tapTab(named: "More")

        let entry = app.buttons["more.yearInReview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "Year in Review entry was not accessible")
        entry.tap()

        let summary = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Year summary"))
            .firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "Year in Review had no narrative paragraph")

        let text = summary.value as? String ?? ""
        XCTAssertTrue(text.contains("You logged"), "The plain narrative did not render: \(text)")
        XCTAssertFalse(text.contains(privacyLine), "Claimed on-device authorship with no model present")
    }
}

// MARK: - Marketing screenshot capture

/// Regenerates the App Store screenshot set. Skipped unless `PEAK_SHOT_DIR` is
/// exported for the run, so the normal UI gate is unaffected (it reports one
/// skipped test, not one more executed test).
///
/// Replaces the `PeakAdCaptureFlowTests` harness that was dropped from the
/// project; folded in here because `PeakUITests` is not a synchronized group and
/// a standalone file would be invisible to the build (AGENTS.md rule 3).
///
///     PEAK_SHOT_DIR=/tmp/shots/iphone xcodebuild test \
///       -only-testing:PeakUITests/PeakMarketingCaptureTests ...
///
/// Seeded, fictional data only — Apple requires screenshots show the app in use
/// with fictional content. Insights are deliberately NOT stubbed: the captured
/// Stats screen is the plain one every device renders, never the Apple
/// Intelligence layout that only some hardware can show.
final class PeakMarketingCaptureTests: XCTestCase {
    private var app: XCUIApplication!
    private var shotDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false

        guard let path = ProcessInfo.processInfo.environment["PEAK_SHOT_DIR"] else {
            throw XCTSkip("Set PEAK_SHOT_DIR to capture App Store screenshots")
        }
        shotDirectory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: shotDirectory, withIntermediateDirectories: true)

        XCUIDevice.shared.orientation = .portrait

        app = XCUIApplication()
        app.launchEnvironment["UITESTS"] = "1"
        app.launchEnvironment["UITESTS_CLASSIC_NAVIGATION"] = "1"
        app.launchEnvironment["PEAK_SCREENSHOTS"] = "1"
        app.launchEnvironment["UITESTS_DISABLE_ANIMATIONS"] = "1"
        // Deliberately no UITESTS_FIXED_DATE: the seed dates every session
        // relative to its base date, so pinning the past leaves the
        // recent-weeks surfaces (streak, consistency heatmap, monthly goal)
        // empty. Seeding from "now" is what makes Stats look alive.
        app.launchEnvironment["UITESTS_WINDOW_SCENARIO"] = "confident"
        app.launchEnvironment["UITESTS_SURF_CONDITIONS_SCENARIO"] = "success"
        app.launch()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func testCaptureAppStoreScreenshots() throws {
        tapTab("Log")
        _ = app.buttons["Log a finished surf"].waitForExistence(timeout: 8)
        // Left on the Best Window card's call to action deliberately. Tapping
        // it here would render the canned UI-test forecast, whose hours ignore
        // the daylight filter the real service applies — a late-night "best
        // window" is a fixture artefact, not the product, and has no place in
        // a store screenshot.
        settle()
        try capture("01-log")
        app.buttons["Log a finished surf"].tap()
        XCTAssertTrue(app.textFields["session.editor.spot"].waitForExistence(timeout: 8))
        settle()
        try capture("01b-editor")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.textFields["session.editor.spot"].waitForNonExistence(timeout: 8))

        tapTab("History")
        _ = app.staticTexts.matching(NSPredicate(format: "label == %@", "Trestles")).firstMatch.waitForExistence(timeout: 8)
        settle()
        try capture("02-history")

        let session = app.staticTexts["Trestles"].firstMatch
        if session.exists {
            tap(session)
            settle()
            try capture("03-session-detail")
            back()
        }

        tapTab("Stats")
        settle()
        // Scroll to the charts. Two swipes clears the counters, the
        // monthly-goal ring (an empty opt-in state until a target is set) and
        // the monthly recap card. The recap is deliberately out of frame: on a
        // machine with Apple Intelligence it renders its on-device authorship
        // line, and a screenshot must not advertise a surface that a reviewer
        // on ineligible hardware would never see.
        app.swipeUp()
        settle(0.5)
        app.swipeUp()
        settle()
        try capture("04-stats")

        tapTab("Quiver")
        settle()
        try capture("05-quiver")
        app.buttons["quiver.compare"].tap()
        settle()
        try capture("05b-comparison")
        back()

        tapTab("More")
        let recap = app.buttons["Year in Review"].firstMatch
        if recap.waitForExistence(timeout: 4) {
            tap(recap)
            settle()
            try capture("06-year-in-review")
        }
    }

    // MARK: Helpers

    private func tapTab(_ name: String) {
        // The tab bar minimizes on scroll (iOS 26), so a tab we just scrolled
        // past is genuinely absent until the content is scrolled back to the
        // top — which can take several swipes on a long tab like Stats.
        for attempt in 0..<6 {
            let tab = app.tabBars.buttons[name]
            if tab.waitForExistence(timeout: attempt == 0 ? 5 : 1), tab.isHittable {
                tap(tab)
                return
            }
            let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
            if button.exists, button.isHittable {
                tap(button)
                return
            }
            app.swipeDown()
            settle(0.5)
        }
        XCTFail("Missing tab: \(name)")
    }

    private func back() {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        if backButton.exists && backButton.isHittable {
            backButton.tap()
            settle()
        }
    }

    private func tap(_ element: XCUIElement) {
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func settle(_ seconds: TimeInterval = 1.2) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// Writes an opaque PNG: App Store screenshots may not carry an alpha
    /// channel, and `XCUIScreen.pngRepresentation` includes one.
    private func capture(_ name: String) throws {
        let shot = XCUIScreen.main.screenshot()
        let url = shotDirectory.appendingPathComponent("\(name).png")
        try shot.pngRepresentation.write(to: url, options: .atomic)

        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
