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
    // SwiftUI writes false before onDismiss. The outgoing sheet still owns
    // its prefill throughout that interval, even when it was a blank log.
    private enum Phase { case idle, presented, dismissing }
    private var phase: Phase = .idle
    private var retryAfterReview = false
    var isEditorBusy: Bool { phase != .idle }
    var showNewSession: Bool {
        get { phase == .presented }
        set {
            if !newValue, phase == .presented { phase = .dismissing }
        }
    }

    var showRetryNotice: Bool {
        get { !isEditorBusy && retryAfterReview }
        set { if !newValue { retryAfterReview = false } }
    }

    /// Set when a just-ended session should open the editor prefilled. Consumed
    /// by `ContentView` when it builds the sheet.
    private(set) var pendingLog: EndedSessionRecord?
    /// A ready-made draft — today, an Apple Watch surf with its times, nearest
    /// spot and route-derived wave stats. Consumed like `pendingLog`.
    private(set) var pendingDraft: SessionDraft?

    func requestNewSession() {
        guard !isEditorBusy else { return }
        retryAfterReview = false
        phase = .presented
    }

    /// A competing lookup must leave its source available for another try.
    /// Report the conflict once the open editor and any timer review finish.
    func canPresentLookup() -> Bool {
        guard !isEditorBusy else {
            retryAfterReview = true
            return false
        }
        return true
    }

    @discardableResult
    func requestLog(prefill draft: SessionDraft) -> Bool {
        guard canPresentLookup() else { return false }
        retryAfterReview = false
        pendingDraft = draft
        phase = .presented
        return true
    }

    private func clearEditor() {
        pendingLog = nil
        pendingDraft = nil
        phase = .idle
    }

    func editorDidDismiss(defaults: UserDefaults = ActiveSessionStore.sharedDefaults) {
        guard phase == .dismissing else { return }
        clearEditor()
        drainPendingLogFromStore(defaults: defaults)
    }

    /// Replacing the root view can bypass SwiftUI's dismissal callback.
    /// The replacement root will reconcile the shared store on appearance.
    func resetForLibraryChange() {
        clearEditor()
        retryAfterReview = false
    }

    /// Picks up a session ended outside the app — via the Live Activity's End
    /// button or an End Session shortcut — the next time Peak is frontmost.
    func drainPendingLogFromStore(defaults: UserDefaults = ActiveSessionStore.sharedDefaults) {
        activeSession = ActiveSessionStore.loadActive(from: defaults)
        guard !isEditorBusy, let record = ActiveSessionStore.loadPendingLog(from: defaults) else { return }
        pendingLog = record
        phase = .presented
    }

    /// Requesting presentation does not guarantee the sheet appeared. Keep
    /// the record available for recovery until the editor takes ownership.
    func editorDidAppear(defaults: UserDefaults = ActiveSessionStore.sharedDefaults) {
        guard phase == .presented, let pendingLog,
              ActiveSessionStore.loadPendingLog(from: defaults) == pendingLog else { return }
        ActiveSessionStore.clearPendingLog(in: defaults)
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
        guard !QuickLogCoordinator.shared.isEditorBusy else { throw SurfShortcutError.busy }
        QuickLogCoordinator.shared.requestNewSession()
        return .result()
    }
}
