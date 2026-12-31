import XCTest
import SwiftData
import AppIntents

@testable import Peak

/// The logic behind Peak's App Intents entities: identifier stability (a Siri
/// or Spotlight result must keep resolving to the same session), lookup and
/// ordering, and the sentences Siri actually speaks.
final class SessionIntentQueriesTests: XCTestCase {
    private let now = TestCalendar.makeDate(year: 2026, month: 2, day: 18, hour: 12)
    private var calendar: Calendar { TestCalendar.gmt }

    func testUUIDDistinguishesDuplicateDatesAndLegacyLookupRefusesAmbiguity() {
        let date = Date(timeIntervalSince1970: 1_725_000_000)
        let a = TestFixture.session(createdAt: date)
        let b = TestFixture.session(createdAt: date)
        let id = SessionIntentQueries.identifier(for: a)
        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertNotEqual(id, SessionIntentQueries.identifier(for: b))
        XCTAssertEqual(SessionIntentQueries.sessions(withIdentifiers: [id], in: [a, b]).count, 1)
        let legacy = String(SurfSession.millisecondsKey(for: date))
        XCTAssertTrue(SessionIntentQueries.sessions(withIdentifiers: [legacy], in: [a, b]).isEmpty)
        XCTAssertEqual(SessionIntentQueries.sessions(withIdentifiers: [legacy], in: [a]).count, 1)
    }

    // MARK: - Identifiers

    /// Editing a session changes `updatedAt`, never `createdAt` — so the
    /// identifier a shortcut captured last month still points at it.
    func testSessionIdentifierIsStableAcrossEdits() {
        let created = TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 7)
        let session = TestFixture.session(date: created, createdAt: created, updatedAt: created)
        let identifier = SessionIntentQueries.identifier(for: session)

        session.rating = 5
        session.notes = "Better than I remembered"
        session.updatedAt = now

        XCTAssertEqual(SessionIntentQueries.identifier(for: session), identifier)
    }

    func testDistinctSessionsGetDistinctIdentifiers() {
        let a = TestFixture.session(createdAt: TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 7))
        let b = TestFixture.session(createdAt: TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 8))

        XCTAssertNotEqual(SessionIntentQueries.identifier(for: a), SessionIntentQueries.identifier(for: b))
    }

    func testSpotIdentifierIsTheNormalizedKey() {
        let spot = TestFixture.spot(name: "Ocean Beach")
        XCTAssertEqual(SessionIntentQueries.identifier(for: spot), spot.key)
    }

    /// Gear is `kind|normalized-name` — the same key the quiver already uses —
    /// so an Open Gear intent keeps resolving after a rename-free edit.
    func testGearIdentifierIsTheKindPipeNormalizedName() {
        let gear = TestFixture.gear(name: "6'2\" Fish", kind: .board)

        XCTAssertEqual(SessionIntentQueries.identifier(for: gear), gear.key)
        XCTAssertEqual(
            SessionIntentQueries.identifier(for: gear),
            Gear.makeKey(name: "6'2\" Fish", kind: .board)
        )
    }

    // MARK: - Lookup

    func testSessionsLookupReturnsOnlyRequestedIdentifiers() {
        let a = TestFixture.session(createdAt: TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 7))
        let b = TestFixture.session(createdAt: TestCalendar.makeDate(year: 2026, month: 2, day: 11, hour: 7))
        let c = TestFixture.session(createdAt: TestCalendar.makeDate(year: 2026, month: 2, day: 12, hour: 7))

        let found = SessionIntentQueries.sessions(
            withIdentifiers: [SessionIntentQueries.identifier(for: a), SessionIntentQueries.identifier(for: c)],
            in: [a, b, c]
        )

        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(
            Set(found.map(SessionIntentQueries.identifier(for:))),
            Set([a, c].map(SessionIntentQueries.identifier(for:)))
        )
    }

    func testSessionsLookupWithEmptyOrUnknownIdentifiersReturnsNothing() {
        let session = TestFixture.session()

        XCTAssertTrue(SessionIntentQueries.sessions(withIdentifiers: [], in: [session]).isEmpty)
        XCTAssertTrue(SessionIntentQueries.sessions(withIdentifiers: ["nope"], in: [session]).isEmpty)
    }

    func testSpotsLookupByIdentifier() {
        let trestles = TestFixture.spot(name: "Trestles")
        let oceanBeach = TestFixture.spot(name: "Ocean Beach")

        let found = SessionIntentQueries.spots(withIdentifiers: [oceanBeach.key], in: [trestles, oceanBeach])

        XCTAssertEqual(found.map(\.name), ["Ocean Beach"])
    }

    func testGearLookupByIdentifier() {
        let fish = TestFixture.gear(name: "6'2\" Fish", kind: .board)
        let steamer = TestFixture.gear(name: "3/2 Full", kind: .wetsuit)

        let found = SessionIntentQueries.gearItems(
            withIdentifiers: [SessionIntentQueries.identifier(for: fish)],
            in: [fish, steamer]
        )

        XCTAssertEqual(found.map(\.name), ["6'2\" Fish"])
        XCTAssertTrue(SessionIntentQueries.gearItems(withIdentifiers: ["nope"], in: [fish]).isEmpty)
    }

    /// "…at ocean beach" has to resolve regardless of casing or diacritics, and
    /// a partial name should still find the spot.
    func testSpotStringMatchIsCaseAndDiacriticInsensitive() {
        let trestles = TestFixture.spot(name: "Trestles")
        let oceanBeach = TestFixture.spot(name: "Ocean Beach")
        let saoVicente = TestFixture.spot(name: "São Vicente")
        let spots = [trestles, oceanBeach, saoVicente]

        XCTAssertEqual(SessionIntentQueries.spots(matching: "ocean beach", in: spots).map(\.name), ["Ocean Beach"])
        XCTAssertEqual(SessionIntentQueries.spots(matching: "OCEAN", in: spots).map(\.name), ["Ocean Beach"])
        XCTAssertEqual(SessionIntentQueries.spots(matching: "Trestles", in: spots).map(\.name), ["Trestles"])
        XCTAssertEqual(SessionIntentQueries.spots(matching: "sao vicente", in: spots).map(\.name), ["São Vicente"])
        XCTAssertTrue(SessionIntentQueries.spots(matching: "Pipeline", in: spots).isEmpty)
    }

    /// "…on my fish" has to resolve regardless of casing, and a brand should
    /// still find the board.
    func testGearStringMatchIsCaseInsensitive() {
        let fish = TestFixture.gear(name: "6'2\" Fish", kind: .board)
        let steamer = TestFixture.gear(name: "3/2 Full", kind: .wetsuit, brand: "O'Neill")
        let gear = [fish, steamer]

        XCTAssertEqual(SessionIntentQueries.gearItems(matching: "fish", in: gear).map(\.name), ["6'2\" Fish"])
        XCTAssertEqual(SessionIntentQueries.gearItems(matching: "FISH", in: gear).map(\.name), ["6'2\" Fish"])
        XCTAssertEqual(SessionIntentQueries.gearItems(matching: "o'neill", in: gear).map(\.name), ["3/2 Full"])
        XCTAssertTrue(SessionIntentQueries.gearItems(matching: "thruster", in: gear).isEmpty)
    }

    func testEmptySpotSearchTermReturnsEverythingAlphabetically() {
        let spots = [TestFixture.spot(name: "Trestles"), TestFixture.spot(name: "Ocean Beach")]

        XCTAssertEqual(SessionIntentQueries.spots(matching: "  ", in: spots).map(\.name), ["Ocean Beach", "Trestles"])
    }

    // MARK: - Suggestions

    func testRecentSessionsAreNewestFirstAndLimited() {
        let sessions = (1...5).map { day in
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: day))
        }

        let recent = SessionIntentQueries.recentSessions(from: sessions, limit: 3)

        XCTAssertEqual(recent.map(\.date), [
            TestCalendar.makeDate(year: 2026, month: 2, day: 5),
            TestCalendar.makeDate(year: 2026, month: 2, day: 4),
            TestCalendar.makeDate(year: 2026, month: 2, day: 3)
        ])
    }

    /// Suggested spots lead with the ones the surfer actually uses; ties fall
    /// back to alphabetical so the list doesn't reshuffle between invocations.
    func testFrequentSpotsRankByUsageThenName() {
        let trestles = TestFixture.spot(name: "Trestles")
        let oceanBeach = TestFixture.spot(name: "Ocean Beach")
        let pipeline = TestFixture.spot(name: "Pipeline")
        let sessions = [
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 1), spot: oceanBeach),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 2), spot: oceanBeach),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 3), spot: oceanBeach),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 4), spot: trestles),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 5), spot: pipeline)
        ]

        let ranked = SessionIntentQueries.frequentSpots(
            from: [trestles, oceanBeach, pipeline],
            sessions: sessions
        )

        XCTAssertEqual(ranked.map(\.name), ["Ocean Beach", "Pipeline", "Trestles"])
    }

    func testFrequentSpotsIncludeNeverSurfedSpotsLast() {
        let trestles = TestFixture.spot(name: "Trestles")
        let unused = TestFixture.spot(name: "Aliso")
        let sessions = [TestFixture.session(spot: trestles)]

        let ranked = SessionIntentQueries.frequentSpots(from: [unused, trestles], sessions: sessions)

        XCTAssertEqual(ranked.map(\.name), ["Trestles", "Aliso"])
    }

    /// Suggested gear leads with the pieces the surfer actually paddles; ties
    /// fall back to alphabetical, and unused items still appear, last.
    func testFrequentGearRanksByUsageThenName() {
        let fish = TestFixture.gear(name: "Fish", kind: .board)
        let egg = TestFixture.gear(name: "Egg", kind: .board)
        let steamer = TestFixture.gear(name: "Steamer", kind: .wetsuit)
        let unused = TestFixture.gear(name: "Alley", kind: .fins)
        let sessions = [
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 1), gear: [fish, steamer]),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 2), gear: [fish]),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 3), gear: [fish]),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 4), gear: [egg]),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 5), gear: [steamer])
        ]

        let ranked = SessionIntentQueries.frequentGear(
            from: [unused, egg, fish, steamer],
            sessions: sessions
        )

        XCTAssertEqual(ranked.map(\.name), ["Fish", "Steamer", "Egg", "Alley"])
    }

    // MARK: - Intent answers

    func testLastSessionPicksTheMostRecentRegardlessOfOrder() {
        let latest = TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 17))
        let sessions = [
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 3)),
            latest,
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 9))
        ]

        XCTAssertEqual(SessionIntentQueries.lastSession(in: sessions)?.date, latest.date)
        XCTAssertNil(SessionIntentQueries.lastSession(in: []))
    }

    func testSessionsThisMonthFiltersToTheCalendarMonthAndExcludesFutureSessions() {
        let sessions = [
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 1, day: 31)),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 1)),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 12)),
            // After `now` (Feb 18): logged ahead of time, not yet surfed — the
            // same rule the widget snapshot applies, so Siri and the Home
            // Screen can never disagree on the count.
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 28)),
            TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 3, day: 1))
        ]

        let thisMonth = SessionIntentQueries.sessionsThisMonth(in: sessions, now: now, calendar: calendar)

        XCTAssertEqual(thisMonth.count, 2)
        // Newest first.
        XCTAssertEqual(thisMonth.first?.date, TestCalendar.makeDate(year: 2026, month: 2, day: 12))
    }

    func testLastSessionDialogSpeaksDaysAndSpot() {
        let spot = TestFixture.spot(name: "Trestles")

        let today = TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 18, hour: 6), spot: spot)
        XCTAssertEqual(
            SessionIntentQueries.lastSessionDialog(for: today, now: now, calendar: calendar),
            "You surfed today at Trestles."
        )

        let yesterday = TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 17, hour: 6), spot: spot)
        XCTAssertEqual(
            SessionIntentQueries.lastSessionDialog(for: yesterday, now: now, calendar: calendar),
            "You surfed yesterday at Trestles."
        )

        let lastWeek = TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 12, hour: 6), spot: spot)
        XCTAssertEqual(
            SessionIntentQueries.lastSessionDialog(for: lastWeek, now: now, calendar: calendar),
            "You last surfed 6 days ago at Trestles."
        )
    }

    func testLastSessionDialogOmitsSpotWhenThereIsNone() {
        let session = TestFixture.session(date: TestCalendar.makeDate(year: 2026, month: 2, day: 17, hour: 6), spot: nil)

        XCTAssertEqual(
            SessionIntentQueries.lastSessionDialog(for: session, now: now, calendar: calendar),
            "You surfed yesterday."
        )
    }

    func testLastSessionDialogHandlesAnEmptyLogbook() {
        XCTAssertEqual(
            SessionIntentQueries.lastSessionDialog(for: nil, now: now, calendar: calendar),
            "You haven't logged a surf session yet."
        )
    }

    func testSessionsThisMonthDialogUsesSingularAndPluralAndZero() {
        XCTAssertTrue(
            SessionIntentQueries.sessionsThisMonthDialog(count: 0, now: now, calendar: calendar)
                .hasPrefix("You haven't logged any sessions in")
        )
        XCTAssertTrue(
            SessionIntentQueries.sessionsThisMonthDialog(count: 1, now: now, calendar: calendar)
                .hasPrefix("You've logged 1 session in")
        )
        XCTAssertTrue(
            SessionIntentQueries.sessionsThisMonthDialog(count: 4, now: now, calendar: calendar)
                .hasPrefix("You've logged 4 sessions in")
        )
    }

    // MARK: - Entity projections

    func testSessionEntityCarriesDisplayValuesFromTheModel() {
        let spot = TestFixture.spot(name: "Ocean Beach")
        let created = TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 7)
        let session = TestFixture.session(
            date: TestCalendar.makeDate(year: 2026, month: 2, day: 10, hour: 7),
            spot: spot,
            rating: 4,
            durationMinutes: 90,
            createdAt: created
        )

        let entity = SurfSessionEntity(session: session)

        XCTAssertEqual(entity.id, SessionIntentQueries.identifier(for: session))
        XCTAssertEqual(entity.spotName, "Ocean Beach")
        XCTAssertEqual(entity.rating, 4)
        XCTAssertEqual(entity.durationMinutes, 90)
    }

    func testSessionEntitySubtitleCombinesDateDurationAndRating() {
        let date = TestCalendar.makeDate(year: 2026, month: 2, day: 10)

        let full = SurfSessionEntity.subtitle(date: date, rating: 4, durationMinutes: 90)
        XCTAssertTrue(full.contains("1h 30m"), full)
        XCTAssertTrue(full.contains("★★★★"), full)

        // Unrated, undurated sessions degrade to just the date — no stray separators.
        let sparse = SurfSessionEntity.subtitle(date: date, rating: 0, durationMinutes: nil)
        XCTAssertFalse(sparse.contains("·"), sparse)
        XCTAssertFalse(sparse.contains("★"), sparse)
    }

    func testSpotEntityUsesKeyAsIdentifier() {
        let spot = TestFixture.spot(name: "Ocean Beach", locationName: "San Francisco")

        let entity = SpotEntity(spot: spot)

        XCTAssertEqual(entity.id, spot.key)
        XCTAssertEqual(entity.name, "Ocean Beach")
        XCTAssertEqual(entity.locationName, "San Francisco")
    }

    // MARK: - Start/end intent dialog

    func testStartSessionDialogNamesTheSpotWhenKnown() {
        XCTAssertEqual(StartSessionIntent.startedDialog(spotName: "Trestles"), "Session started at Trestles.")
        XCTAssertEqual(StartSessionIntent.startedDialog(spotName: nil), "Session started.")
        XCTAssertEqual(StartSessionIntent.startedDialog(spotName: ""), "Session started.")
    }

    func testStartSessionDialogReportsAnAlreadyRunningSession() {
        XCTAssertEqual(
            StartSessionIntent.alreadyRunningDialog(spotName: "Trestles"),
            "A session at Trestles is already running."
        )
        XCTAssertEqual(StartSessionIntent.alreadyRunningDialog(spotName: nil), "A session is already running.")
    }

    // MARK: - Deep links

    func testDeepLinkParsesSessionSpotGearAndSearch() {
        XCTAssertEqual(PeakDeepLink.parse(PeakDeepLink.session("1700000000000")), .session(id: "1700000000000"))
        XCTAssertEqual(PeakDeepLink.parse(PeakDeepLink.spot("trestles")), .spot(id: "trestles"))
        XCTAssertEqual(PeakDeepLink.parse(PeakDeepLink.gear("board|fish")), .gear(id: "board|fish"))
        XCTAssertEqual(PeakDeepLink.parse(PeakDeepLink.search("ocean beach")), .search(query: "ocean beach"))
        XCTAssertEqual(
            PeakDeepLink.parse(URL(string: "peak://session/1700000000000")!),
            .session(id: "1700000000000")
        )
        XCTAssertEqual(PeakDeepLink.parse(URL(string: "peak://spot/trestles")!), .spot(id: "trestles"))
    }

    func testDeepLinkNewSessionStillRecognised() {
        XCTAssertEqual(PeakDeepLink.parse(PeakDeepLink.newSession), .newSession)
        XCTAssertTrue(PeakDeepLink.isNewSession(PeakDeepLink.newSession))
        XCTAssertTrue(PeakDeepLink.isNewSession(URL(string: "peak://new-session")!))
        XCTAssertTrue(PeakDeepLink.isNewSession(URL(string: "peak:///new-session")!))
        XCTAssertNil(PeakDeepLink.parse(URL(string: "peak://not-a-real-destination")!))
    }
}

/// Exercises ordering independently of the system Spotlight service. A delayed
/// write models an API operation that keeps running after a new snapshot arrives.
@MainActor
final class SpotlightReconciliationTests: XCTestCase {
    func testQueuedSnapshotsCoalesceToTheLatestIncludingEmptyReset() async {
        let queue = SpotlightReconciliationQueue()
        var indexed = ["old-session", "old-spot", "old-gear"]
        var writes = 0
        queue.submit {
            writes += 1
            indexed = ["renamed-spot"]
        }
        let reset = queue.submit {
            writes += 1
            indexed = []
        }
        await reset.value
        XCTAssertEqual(writes, 1)
        XCTAssertTrue(indexed.isEmpty)
    }

    func testResetWaitsForInFlightDonationAndCannotBeResurrected() async {
        let queue = SpotlightReconciliationQueue()
        var indexed: [String] = []
        var finishDonation: CheckedContinuation<Void, Never>?
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            queue.submit {
                await withCheckedContinuation { finish in
                    finishDonation = finish
                    started.resume()
                }
                indexed = ["deleted-session"]
            }
        }
        let reset = queue.submit { indexed = [] }
        finishDonation?.resume()
        await reset.value
        XCTAssertTrue(indexed.isEmpty, "An older write must finish before the reset removes it")
    }

    func testRenameSkipsIntermediateSnapshotAfterInFlightWrite() async {
        let queue = SpotlightReconciliationQueue()
        var indexed: [String] = []
        var history: [[String]] = []
        var finishDonation: CheckedContinuation<Void, Never>?
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            queue.submit {
                await withCheckedContinuation { finish in
                    finishDonation = finish
                    started.resume()
                }
                indexed = ["old-spot", "old-gear"]
                history.append(indexed)
            }
        }
        queue.submit {
            indexed = ["intermediate-spot"]
            history.append(indexed)
        }
        let latest = queue.submit {
            indexed = ["renamed-spot", "renamed-gear"]
            history.append(indexed)
        }
        finishDonation?.resume()
        await latest.value
        XCTAssertEqual(indexed, ["renamed-spot", "renamed-gear"])
        XCTAssertEqual(history, [["old-spot", "old-gear"], ["renamed-spot", "renamed-gear"]])
    }
}

@MainActor
final class SurfShortcutTests: XCTestCase {
    func testBoardAnswerUsesLastVisitEvenWhenNoBoardWasLogged() {
        let spot = TestFixture.spot()
        let earlier = TestFixture.session(date: .distantPast, spot: spot, gear: [TestFixture.gear()])
        let latest = TestFixture.session(spot: spot, gear: [TestFixture.gear(kind: .wetsuit)])
        let answer = SurfShortcut.lastBoard(at: spot, in: [earlier, latest])
        XCTAssertTrue(answer.boards.isEmpty)
        XCTAssertEqual(answer.date, latest.date)
        XCTAssertTrue(answer.dialog.contains("didn’t log a board"))
    }

    func testBoardAnswerIncludesArchivedHistoryAndExcludesOtherSpotsAndFutureDates() {
        let spot = TestFixture.spot()
        let archived = TestFixture.gear(name: "Egg", isArchived: true)
        let board = TestFixture.gear(name: "Fish")
        let surf = TestFixture.session(spot: spot, gear: [board, archived], notes: "Private note")
        let other = TestFixture.session(date: .now, spot: TestFixture.spot(name: "Another"))
        let future = TestFixture.session(date: .distantFuture, spot: spot)
        let answer = SurfShortcut.lastBoard(at: spot, in: [other, surf, future])
        XCTAssertEqual(answer.boards.map(\.name), ["Egg", "Fish"])
        XCTAssertEqual(answer.date, surf.date)
        XCTAssertFalse(answer.dialog.contains(surf.notes))
    }

    func testBoardIntentReturnsGearFromTheSavedVisitAndDetectsDeletion() async throws {
        let previous = try XCTUnwrap(PeakIntentStore.container)
        defer { PeakIntentStore.register(previous) }
        let container = try TestModelContainer.make()
        let context = container.mainContext
        PeakIntentStore.register(container)
        let spot = TestFixture.spot()
        let board = TestFixture.gear()
        let surf = TestFixture.session(spot: spot, gear: [board])
        context.insert(surf)
        try context.save()

        let intent = LastBoardAtSpotIntent()
        intent.spot = SpotEntity(spot: spot)
        let result = try await intent.perform()
        XCTAssertEqual(result.value?.map(\.id), [board.key])

        context.delete(spot)
        try context.save()
        do {
            _ = try await intent.perform()
            XCTFail("A stale Shortcuts parameter must be resolved again")
        } catch SurfShortcutError.missingSpot {}
    }

    func testUnvisitedBreakHasNoFabricatedDate() {
        let answer = SurfShortcut.lastBoard(at: TestFixture.spot(), in: [])
        XCTAssertNil(answer.date)
        XCTAssertTrue(answer.boards.isEmpty)
    }

    func testDeletedSpotDoesNotFallBackToAnotherBreak() throws {
        let spot = TestFixture.spot()
        XCTAssertThrowsError(try SurfShortcut.spot(id: "gone", in: [spot]))
        XCTAssertTrue(try SurfShortcut.spot(id: spot.key, in: [spot]) === spot)
    }

    func testShortcutCannotOverwriteAnOpenLog() throws {
        let presenter = QuickLogCoordinator()
        let draft = BreakHistory.draft(at: TestFixture.spot())
        try SurfShortcut.review(draft, with: presenter)
        XCTAssertThrowsError(try SurfShortcut.review(SessionDraft(), with: presenter))
        XCTAssertEqual(presenter.pendingDraft?.spotName, "Trestles")
    }

    func testEndedTimerWaitsForDraftAndOpensOnlyOnce() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let presenter = QuickLogCoordinator()
        let state = ActiveSessionState(spotName: "Ocean Beach")
        ActiveSessionStore.saveActive(state, to: defaults)
        presenter.drainPendingLogFromStore(defaults: defaults)
        XCTAssertEqual(presenter.activeSession, state)
        presenter.requestLog(prefill: BreakHistory.draft(at: TestFixture.spot()))
        let ended = try XCTUnwrap(ActiveSessionStore.endActive(at: Date(), in: defaults))
        presenter.drainPendingLogFromStore(defaults: defaults)
        XCTAssertNil(presenter.activeSession)
        XCTAssertEqual(presenter.pendingDraft?.spotName, "Trestles")
        XCTAssertEqual(ActiveSessionStore.loadPendingLog(from: defaults), ended)
        XCTAssertFalse(SessionActivityController.start(state, defaults: defaults))
        presenter.showNewSession = false
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertTrue(presenter.showNewSession)
        XCTAssertEqual(presenter.pendingLog, ended)
        XCTAssertEqual(ActiveSessionStore.loadPendingLog(from: defaults), ended)
        presenter.editorDidAppear(defaults: defaults)
        XCTAssertNil(ActiveSessionStore.loadPendingLog(from: defaults))
        XCTAssertNil(presenter.pendingDraft)
        presenter.showNewSession = false
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertFalse(presenter.showNewSession)
    }

    func testTimerEndingDuringDismissalWaitsEvenForBlankEditor() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let presenter = QuickLogCoordinator()
        presenter.requestNewSession()
        presenter.showNewSession = false
        let record = EndedSessionRecord(state: ActiveSessionState(spotName: "Ocean Beach"), endedAt: Date())
        ActiveSessionStore.savePendingLog(record, to: defaults)
        presenter.drainPendingLogFromStore(defaults: defaults)
        XCTAssertEqual(ActiveSessionStore.loadPendingLog(from: defaults), record)
        XCTAssertFalse(presenter.showNewSession)
        XCTAssertThrowsError(try SurfShortcut.review(SessionDraft(), with: presenter))
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertTrue(presenter.showNewSession)
        XCTAssertEqual(ActiveSessionStore.loadPendingLog(from: defaults), record)
        presenter.editorDidAppear(defaults: defaults)
        XCTAssertNil(ActiveSessionStore.loadPendingLog(from: defaults))
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertEqual(presenter.pendingLog, record)
    }

    func testLateDraftLookupRetainsOwnershipAndReportsConflictAfterDismissal() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let presenter = QuickLogCoordinator()
        let draft = BreakHistory.draft(at: TestFixture.spot())
        XCTAssertTrue(presenter.requestLog(prefill: draft))
        XCTAssertFalse(presenter.requestLog(prefill: SessionDraft()))
        XCTAssertEqual(presenter.pendingDraft?.spotName, "Trestles")
        XCTAssertFalse(presenter.showRetryNotice)
        presenter.showNewSession = false
        XCTAssertFalse(presenter.canPresentLookup())
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertTrue(presenter.showRetryNotice)
        let timer = EndedSessionRecord(state: ActiveSessionState(), endedAt: Date())
        ActiveSessionStore.savePendingLog(timer, to: defaults)
        presenter.drainPendingLogFromStore(defaults: defaults)
        XCTAssertFalse(presenter.showRetryNotice)
        XCTAssertEqual(ActiveSessionStore.loadPendingLog(from: defaults), timer)
        presenter.resetForLibraryChange()
        presenter.drainPendingLogFromStore(defaults: defaults)
        XCTAssertEqual(presenter.pendingLog, timer)
        presenter.editorDidAppear(defaults: defaults)
        presenter.showNewSession = false
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertNil(ActiveSessionStore.loadPendingLog(from: defaults))
        XCTAssertTrue(presenter.requestLog(prefill: draft))
        XCTAssertFalse(presenter.canPresentLookup())
        presenter.showNewSession = false
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertTrue(presenter.showRetryNotice)
        XCTAssertTrue(presenter.requestLog(prefill: draft))
        presenter.showNewSession = false
        presenter.editorDidDismiss(defaults: defaults)
        XCTAssertFalse(presenter.showRetryNotice)
        presenter.resetForLibraryChange()
        XCTAssertNil(presenter.pendingDraft)
        XCTAssertFalse(presenter.isEditorBusy)
    }

    func testPinnedWidgetStartsAtItsBreakOrDeclinesAStalePin() {
        var snapshot = PeakWidgetSnapshot.empty
        snapshot.lastSessionSpotKey = "elsewhere"
        snapshot.spotGlances = [PeakSpotGlance(key: "pin", name: "Ocean Beach", sessionCount: 2)]
        let state = StartPinnedSurfIntent.state(for: "pin", in: snapshot)
        XCTAssertEqual(state?.spotKey, "pin")
        XCTAssertEqual(state?.spotName, "Ocean Beach")
        XCTAssertNil(StartPinnedSurfIntent.state(for: "removed", in: snapshot))
    }

    func testSpotlightContinuationRestoresOnlyTheAssociatedDetail() {
        let activity = NSUserActivity(activityType: PeakViewingActivity.gear.rawValue)
        XCTAssertNil(PeakViewingActivity.destination(for: activity))
        PeakViewingActivity.attach("board|6’2 fish", to: activity)
        XCTAssertEqual(PeakViewingActivity.destination(for: activity), .gear(id: "board|6’2 fish"))
        let unknown = NSUserActivity(activityType: "another-app")
        PeakViewingActivity.attach("peak://new-session", to: unknown)
        XCTAssertNil(PeakViewingActivity.destination(for: unknown))
    }

    func testSystemSearchAndSpotHistorySupersedePendingNavigation() {
        let router = PeakNavigationCoordinator.shared
        let tab = router.selectedTab
        defer { router.clearLibraryNavigation(); router.selectedTab = tab }
        var filters = HistoryFilters()
        filters.spots = [TestFixture.spot()]
        router.showHistory(filters: filters)
        router.handle(.session(id: "pending"))
        router.handle(.search(query: "Fish"))
        XCTAssertNil(router.pendingSessionID)
        XCTAssertNil(router.historyFilterRequest)
        XCTAssertTrue(router.historyFilters.spots.isEmpty)
        XCTAssertEqual(router.historySearchText, "Fish")
        router.showHistory(filters: filters)
        XCTAssertNil(router.pendingSearchQuery)
        XCTAssertEqual(router.historyFilters.spots.count, 1)
        XCTAssertEqual(router.historySearchText, "")
    }
}
