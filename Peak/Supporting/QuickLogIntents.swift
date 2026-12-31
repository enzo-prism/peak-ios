import AppIntents
import Observation
import SwiftUI

/// Bridges App Intents into the SwiftUI shell: the intent flips an observable
/// flag and `ContentView` presents the new-session editor above whatever tab
/// is active.
@MainActor
@Observable
final class QuickLogCoordinator {
    static let shared = QuickLogCoordinator()

    private(set) var activeSession: ActiveSessionState?
    var showNewSession = false
    /// Set when a just-ended session should open the editor prefilled. Consumed
    /// by `ContentView` when it builds the sheet.
    var pendingLog: EndedSessionRecord?
    /// A ready-made draft — today, an Apple Watch surf with its times, nearest
    /// spot and route-derived wave stats. Consumed like `pendingLog`.
    var pendingDraft: SessionDraft?

    func requestNewSession() {
        guard !showNewSession else { return }
        pendingLog = nil
        pendingDraft = nil
        showNewSession = true
    }

    /// Opens the editor prefilled from a session the surfer just ended.
    func requestLog(for record: EndedSessionRecord) {
        pendingLog = record
        pendingDraft = nil
        showNewSession = true
    }

    /// Opens the editor on a draft built elsewhere, for the surfer to review,
    /// rate and save. Nothing is written until they do.
    func requestLog(prefill draft: SessionDraft) {
        guard !showNewSession else { return }
        pendingLog = nil
        pendingDraft = draft
        showNewSession = true
    }

    /// Picks up a session ended outside the app — via the Live Activity's End
    /// button or an End Session shortcut — the next time Peak is frontmost.
    func drainPendingLogFromStore(defaults: UserDefaults = ActiveSessionStore.sharedDefaults) {
        activeSession = ActiveSessionStore.loadActive(from: defaults)
        guard !showNewSession, let record = ActiveSessionStore.takePendingLog(from: defaults) else { return }
        requestLog(for: record)
    }
}

struct LogSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Surf Session"
    static let description = IntentDescription(
        "Opens Peak ready to log a new surf session with your quick-start defaults."
    )
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !QuickLogCoordinator.shared.showNewSession else { throw SurfShortcutError.busy }
        QuickLogCoordinator.shared.requestNewSession()
        return .result()
    }
}
