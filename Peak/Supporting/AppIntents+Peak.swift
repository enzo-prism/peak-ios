import AppIntents
import Foundation
import SwiftUI

/// Read-only intents that answer questions about the logbook, plus the app's
/// shortcut phrases. These run in the app process (they need SwiftData), so
/// unlike the start/end intents they aren't shared with the widget extension.
///
/// Every answer is produced by `SessionIntentQueries` so the sentence Siri
/// speaks is covered by unit tests.

/// "When did I last surf?"
struct LastSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Last Surf Session"
    static let description = IntentDescription(
        "Tells you when and where you last surfed."
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<SurfSessionEntity?> & ShowsSnippetView {
        let session = try SessionIntentQueries.lastSession(in: PeakIntentStore.readSessions())
        let dialog = SessionIntentQueries.lastSessionDialog(for: session)
        let entity = session.map(SurfSessionEntity.init(session:))
        return .result(
            value: entity,
            dialog: IntentDialog(stringLiteral: dialog),
            view: LastSessionSnippetView(entity: entity)
        )
    }
}

/// Compact result shown with "When did I last surf?" so the surfer can tap
/// through to the session instead of only hearing a sentence.
private struct LastSessionSnippetView: View {
    let entity: SurfSessionEntity?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entity?.spotName ?? (entity == nil ? "No sessions yet" : "Surf session"))
                .font(.headline)
            if let entity {
                Text(SurfSessionEntity.subtitle(
                    date: entity.date,
                    rating: entity.rating,
                    durationMinutes: entity.durationMinutes
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                Link(destination: PeakDeepLink.session(entity.id)) {
                    Label("Open session", systemImage: "arrow.up.forward.app")
                }
                .padding(.top, 6)
            } else {
                Text("Log a surf to see it here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

/// "How many surf sessions this month?"
struct SessionsThisMonthIntent: AppIntent {
    static let title: LocalizedStringResource = "Sessions This Month"
    static let description = IntentDescription(
        "Counts the surf sessions you've logged this month."
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        let sessions = try SessionIntentQueries.sessionsThisMonth(in: PeakIntentStore.readSessions())
        let dialog = SessionIntentQueries.sessionsThisMonthDialog(count: sessions.count)
        return .result(value: sessions.count, dialog: IntentDialog(stringLiteral: dialog))
    }
}

/// The intents Peak offers to Siri, Spotlight and the Action button.
/// Phrases stay natural and always name the app, which is what the App Intents
/// matcher requires.
struct PeakAppShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .teal }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogAtSpotIntent(),
            phrases: ["Log a surf at \(\.$spot) in \(.applicationName)", "Log at a break in \(.applicationName)"],
            shortTitle: "Log at a Break",
            systemImageName: "mappin.and.ellipse"
        )
        AppShortcut(
            intent: LastBoardAtSpotIntent(),
            phrases: ["What board did I ride at \(\.$spot) in \(.applicationName)", "Last board at a break in \(.applicationName)"],
            shortTitle: "Last Board",
            systemImageName: "surfboard"
        )
        AppShortcut(
            intent: ShowBreakHistoryIntent(),
            phrases: ["Show my surfs at \(\.$spot) in \(.applicationName)", "Show a break in \(.applicationName)"],
            shortTitle: "Break History",
            systemImageName: "water.waves"
        )
        AppShortcut(
            intent: StartPlannedSurfIntent(),
            phrases: ["Start my planned surf in \(.applicationName)"],
            shortTitle: "Start Planned Surf",
            systemImageName: "sun.horizon"
        )
        AppShortcut(
            intent: StartSurfWithSetupIntent(),
            phrases: ["Start a surf with my setup in \(.applicationName)"],
            shortTitle: "Start with Setup",
            systemImageName: "surfboard"
        )
        AppShortcut(
            intent: LogSessionIntent(),
            phrases: [
                "Log a session in \(.applicationName)",
                "Log a surf session in \(.applicationName)",
                "Log my surf in \(.applicationName)"
            ],
            shortTitle: "Log Session",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: [
                "Start a session in \(.applicationName)",
                "Start a surf session in \(.applicationName)",
                "I'm paddling out with \(.applicationName)"
            ],
            shortTitle: "Start Session",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: EndSessionIntent(),
            phrases: [
                "End my session in \(.applicationName)",
                "End my surf session in \(.applicationName)",
                "I'm out of the water in \(.applicationName)"
            ],
            shortTitle: "End Session",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: LastSessionIntent(),
            phrases: [
                "When did I last surf in \(.applicationName)",
                "My last session in \(.applicationName)",
                "Last surf in \(.applicationName)"
            ],
            shortTitle: "Last Session",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: SessionsThisMonthIntent(),
            phrases: [
                "How many sessions this month in \(.applicationName)",
                "My sessions this month in \(.applicationName)",
                "Surf count in \(.applicationName)"
            ],
            shortTitle: "Sessions This Month",
            systemImageName: "chart.bar.xaxis"
        )
    }
}

/// Parameterized counterpart to the store-free default timer intent. It runs
/// in the app process so entity IDs can be checked against the live library.
struct StartSurfWithSetupIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Surf with Setup"
    static let description = IntentDescription("Start at a saved spot with an optional board. Review and rate the session after you finish.")
    static let openAppWhenRun = true
    @Parameter(title: "Spot") var spot: SpotEntity
    @Parameter(title: "Board", optionsProvider: ActiveBoardOptions()) var board: GearEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Start a surf at \(\.$spot)") { \.$board }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        if ActiveSessionStore.loadActive() != nil { return .result(dialog: "A session is already running. Your timer was kept.") }
        let selected = try PeakIntentStore.resolve(spot)
        let selectedBoard = board.flatMap { entity in PeakIntentStore.gear().first { SessionIntentQueries.identifier(for: $0) == entity.id && $0.kind == .board && !$0.isArchived } }
        if board != nil && selectedBoard == nil { throw SurfShortcutError.missingBoard }
        let state = ActiveSessionState(spotKey: selected.key, spotName: selected.name, gearKeys: selectedBoard.map { [$0.key] })
        guard SessionActivityController.start(state) else {
            return .result(dialog: "Check your current surf in Peak before starting another.")
        }
        return .result(dialog: "Surf timer started. End it when you are out of the water, then review your session in Peak.")
    }
}


private struct ActiveBoardOptions: DynamicOptionsProvider {
    @MainActor func results() async throws -> [GearEntity] {
        PeakIntentStore.gear()
            .filter { $0.kind == .board && !$0.isArchived }
            .map(GearEntity.init(gear:))
    }
}
