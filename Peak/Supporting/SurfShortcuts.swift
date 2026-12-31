import AppIntents
import Foundation
import SwiftUI
import SwiftData

/// Resolve saved parameters again at execution. Never use a cached name to
/// silently create a new break, or substitute a different surf after deletion.
enum SurfShortcutError: LocalizedError {
    case unavailable, missingSpot, missingSession, missingBoard, busy

    var errorDescription: String? {
        switch self {
        case .unavailable: "Open Peak to check that your logbook is available."
        case .missingSpot: "That break is no longer available. Choose a saved break in Peak."
        case .missingSession: "Choose a saved session with a break and active gear."
        case .missingBoard: "Choose an active surfboard from your quiver."
        case .busy: "Finish your open log in Peak before starting another."
        }
    }
}

enum SurfShortcut {
    static func spot(id: String, in spots: [Spot]) throws -> Spot {
        guard let spot = spots.first(where: { $0.key == id }) else { throw SurfShortcutError.missingSpot }
        return spot
    }

    /// The most recent *visit*, even when no board was recorded. Never borrow
    /// a board from an earlier day. Archived gear is part of the historical record.
    struct BoardAnswer {
        let boards: [Gear]
        let date: Date?
        let dialog: String
    }

    static func lastBoard(at spot: Spot, in sessions: [SurfSession], now: Date = .now) -> BoardAnswer {
        guard let visit = sessions.lazy.filter({
            $0.date <= now && $0.spot?.persistentModelID == spot.persistentModelID
        }).max(by: { $0.date < $1.date }) else {
            return BoardAnswer(boards: [], date: nil, dialog: "You haven’t logged a surf at \(spot.name) yet.")
        }
        let boards = visit.gear.filter { $0.kind == .board }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let day = visit.date.formatted(date: .abbreviated, time: .omitted)
        let names = boards.map(\.name).formatted(.list(type: .and))
        let dialog = boards.isEmpty
            ? "You didn’t log a board at \(spot.name) on \(day)."
            : "You rode \(names) at \(spot.name) on \(day)."
        return BoardAnswer(boards: boards, date: visit.date, dialog: dialog)
    }

    static func showHistory(at spot: Spot) {
        var filters = HistoryFilters()
        filters.spots = [spot]
        PeakNavigationCoordinator.shared.showHistory(filters: filters)
    }

    static func review(_ draft: SessionDraft, with coordinator: QuickLogCoordinator) throws {
        guard !coordinator.showNewSession else { throw SurfShortcutError.busy }
        coordinator.requestLog(prefill: draft)
    }
}

struct LogAtSpotIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Surf at a Break"
    static let description = IntentDescription("Open a fresh log at a saved break with your usual gear ready to review.")
    static let openAppWhenRun = true
    @Parameter(title: "Break", requestValueDialog: "Where did you surf?") var spot: SpotEntity
    static var parameterSummary: some ParameterSummary { Summary("Log a surf at \(\.$spot)") }

    @MainActor func perform() async throws -> some IntentResult {
        let selected = try PeakIntentStore.resolve(spot)
        try SurfShortcut.review(BreakHistory.draft(at: selected), with: .shared)
        return .result()
    }
}

struct ShowBreakHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Surfs at a Break"
    static let description = IntentDescription("Show every visit to one saved break in History.")
    static let openAppWhenRun = true
    @Parameter(title: "Break", requestValueDialog: "Which break?") var spot: SpotEntity
    static var parameterSummary: some ParameterSummary { Summary("Show my surfs at \(\.$spot)") }

    @MainActor func perform() async throws -> some IntentResult {
        try SurfShortcut.showHistory(at: PeakIntentStore.resolve(spot))
        return .result()
    }
}

struct LastBoardAtSpotIntent: AppIntent {
    static let title: LocalizedStringResource = "Last Board at a Break"
    static let description = IntentDescription("Find the boards you recorded on your last visit. Returns gear for the next action in a shortcut.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Break", requestValueDialog: "Which break?") var spot: SpotEntity
    static var parameterSummary: some ParameterSummary { Summary("Find my last board at \(\.$spot)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[GearEntity]> & ShowsSnippetView {
        let selected = try PeakIntentStore.resolve(spot)
        let answer = try SurfShortcut.lastBoard(at: selected, in: PeakIntentStore.visits(at: selected))
        let boards = answer.boards.map(GearEntity.init(gear:))
        return .result(value: boards, dialog: IntentDialog(stringLiteral: answer.dialog),
                       view: BoardAnswerView(spot: selected.name, date: answer.date, names: boards.map(\.name)))
    }
}

private struct BoardAnswerView: View {
    let spot: String
    let date: Date?
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(spot, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(.secondary)
            if let date {
                Text(names.isEmpty ? "No board logged" : names.formatted(.list(type: .and)))
                    .font(.title2.weight(.semibold))
                Text(date, style: .date).font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("No visits yet").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .privacySensitive()
    }
}

/// Accepts the output of Last Surf Session, or a session picked in Shortcuts.
struct RepeatSurfSetupIntent: AppIntent {
    static let title: LocalizedStringResource = "Log with a Previous Setup"
    static let description = IntentDescription("Review a new surf with the break and eligible gear from a previous session.")
    static let openAppWhenRun = true
    @Parameter(title: "Session") var session: SurfSessionEntity
    static var parameterSummary: some ParameterSummary { Summary("Use the setup from \(\.$session)") }

    @MainActor func perform() async throws -> some IntentResult {
        guard let visit = SessionIntentQueries.sessions(withIdentifiers: [session.id], in: try PeakIntentStore.readSessions()).first,
              visit.gear.contains(where: { !$0.isArchived }),
              let draft = QuickLogDefaults.repeatDraft(from: visit) else { throw SurfShortcutError.missingSession }
        try SurfShortcut.review(draft, with: .shared)
        return .result()
    }
}
