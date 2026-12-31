import AppIntents
import Foundation

/// Intents that drive the in-progress session. Both are compiled into the app
/// *and* the widget extension: the Control Center button starts a session
/// without launching Peak, and the Live Activity's End action needs the same
/// vocabulary. Everything here reads the App Group only — no SwiftData — so the
/// extension stays small.
nonisolated struct StartSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Surf Session"
    static let description = IntentDescription(
        "Starts a surf session timer at your most recent spot. End it when you get out and Peak opens the log prefilled."
    )
    /// Runs in place: the point of the Action button and Control Center is to
    /// start the timer without waiting for the app to launch.
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Already paddling — don't reset the clock out from under the surfer.
        if let existing = ActiveSessionStore.loadActive() {
            return .result(dialog: IntentDialog(stringLiteral: Self.alreadyRunningDialog(spotName: existing.spotName)))
        }

        let snapshot = PeakWidgetStore.read()
        let state = ActiveSessionState(
            spotKey: snapshot.lastSessionSpotKey,
            spotName: snapshot.lastSessionSpot,
            startDate: Date()
        )
        guard SessionActivityController.start(state) else {
            return .result(dialog: "Open Peak to review your last surf before starting a new timer.")
        }
        return .result(dialog: IntentDialog(stringLiteral: Self.startedDialog(spotName: state.spotName)))
    }

    static func startedDialog(spotName: String?) -> String {
        guard let spotName, !spotName.isEmpty else { return "Session started." }
        return "Session started at \(spotName)."
    }

    static func alreadyRunningDialog(spotName: String?) -> String {
        guard let spotName, !spotName.isEmpty else { return "A session is already running." }
        return "A session at \(spotName) is already running."
    }
}

/// Ends the running session and brings Peak forward so the surfer can finish
/// the log while it's fresh. Opening the app is the whole point, so this one
/// deliberately doesn't run in place.
nonisolated struct EndSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "End Surf Session"
    static let description = IntentDescription(
        "Ends the running surf session and opens Peak with the log prefilled."
    )
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard SessionActivityController.end() != nil else {
            return .result(dialog: "There’s no surf timer running.")
        }
        return .result(dialog: "Timer ended. Review your surf in Peak.")
    }
}


nonisolated struct StartPlannedSurfIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Planned Surf"
    static let openAppWhenRun = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if ActiveSessionStore.loadActive() != nil { return .result(dialog: "Your surf timer is already running.") }
        guard let plan = PeakWidgetStore.read().planGlance, plan.isUsable(at: Date()) else {
            return .result(dialog: "Open Peak and check conditions to refresh your plan.")
        }
        let state = ActiveSessionState(spotKey: plan.spotKey, spotName: plan.spotName, gearKeys: plan.gearKeys, plannedSetup: plan)
        guard SessionActivityController.start(state) else {
            return .result(dialog: "Open Peak to review your last surf before starting a new timer.")
        }
        return .result(dialog: "Surf timer started with your planned setup. End it when you are out of the water.")
    }
}

/// Internal widget action. The pinned key is resolved against the current
/// shared snapshot, never the overall last session or a stale display name.
struct StartPinnedSurfIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start at Pinned Break"
    static let isDiscoverable = false
    static let openAppWhenRun = false
    @Parameter(title: "Pinned break") var spotKey: String

    init() {}
    init(spotKey: String) { self.spotKey = spotKey }

    static func state(for key: String, in snapshot: PeakWidgetSnapshot) -> ActiveSessionState? {
        guard let pin = snapshot.spotGlances?.first(where: { $0.key == key }) else { return nil }
        return ActiveSessionState(spotKey: key, spotName: pin.name)
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = Self.state(for: spotKey, in: PeakWidgetStore.read()) else {
            return .result(dialog: "Edit the control or widget to choose a frequent break.")
        }
        guard SessionActivityController.start(state) else {
            return .result(dialog: "Check your current surf in Peak before starting another.")
        }
        return .result(dialog: IntentDialog(stringLiteral: StartSessionIntent.startedDialog(spotName: state.spotName)))
    }
}
