import Foundation
import SwiftData

/// The guesses a new session starts with, so a repeat log is "check, rate,
/// save" rather than rebuilding the same setup every time.
///
/// Only the *setup* is ever guessed — where you surfed and what you rode.
/// Conditions, rating and notes describe one particular session, so they are
/// never carried from another one: a copied swell reading would be a stale
/// number presented as today's (AGENTS.md → Honesty about derived numbers).
///
/// Every function takes `sessions` newest-first, as the editor's query sorts them.
enum QuickLogDefaults {
    /// Presets for the "time in water" chips. Minutes, all on the editor's
    /// 5-minute step and inside `SurfSession.maxDurationMinutes`.
    static let durationPresets = [60, 90, 120, 180]

    /// The spot of the most recent session that has one. Imported Watch surfs
    /// can land without a spot; those are skipped rather than suggesting nothing.
    static func suggestedSpot(sessions: [SurfSession]) -> Spot? {
        sessions.lazy.compactMap(\.spot).first
    }

    /// Only suggest a setup from this break. A board the surfer explicitly
    /// declined stays out until they answer Yes for that board here. Never
    /// substitute a different board or infer feedback from a multi-board surf.
    struct Setup {
        var gear: [Gear] = []
        var omittedBoards: [String] = []
    }

    static func setup(from source: SurfSession, sessions: [SurfSession]) -> Setup {
        guard let spot = source.spot else { return Setup() }
        let candidates = activeGear(source)
        var undecided = Set(candidates.filter { $0.kind == .board }.map(\.persistentModelID))
        var declined = Set<PersistentIdentifier>()
        for visit in sessions {
            if undecided.isEmpty { break }
            guard let again = visit.wouldRideBoardAgain,
                  visit.spot?.persistentModelID == spot.persistentModelID else { continue }
            let boards = visit.gear.filter { $0.kind == .board }
            guard boards.count == 1, let board = boards.first,
                  undecided.remove(board.persistentModelID) != nil else { continue }
            if !again { declined.insert(board.persistentModelID) }
        }
        return Setup(
            gear: candidates.filter { !declined.contains($0.persistentModelID) },
            omittedBoards: candidates.filter { declined.contains($0.persistentModelID) }.map(\.name).sorted()
        )
    }

    static func suggestion(for spot: Spot?, sessions: [SurfSession]) -> Setup {
        guard let spot, let source = sessions.first(where: {
            $0.spot?.persistentModelID == spot.persistentModelID && !activeGear($0).isEmpty
        }) else { return Setup() }
        return setup(from: source, sessions: sessions)
    }

    static func suggestedGear(for spot: Spot?, sessions: [SurfSession]) -> [Gear] {
        suggestion(for: spot, sessions: sessions).gear
    }

    /// Explicitly repeat one visit. Resolve gear against the editor’s fresh
    /// history so a later No still wins over an older, highly rated session.
    static func repeatDraft(from source: SurfSession) -> SessionDraft? {
        guard let spot = source.spot else { return nil }
        var draft = BreakHistory.draft(at: spot)
        draft.setupSourceID = source.persistentModelID
        return draft
    }

    /// Fills whatever a new draft is missing from history. A spot the draft
    /// already carries (timer, nearest spot to a Watch route) wins, and so does
    /// a typed spot name with no library match. Returns true if anything changed.
    @discardableResult
    static func apply(to draft: inout SessionDraft, sessions: [SurfSession]) -> Bool {
        // Even an empty selection can be deliberate in a saved draft or plan.
        guard !draft.isRecoveredDraft, draft.surfPlan == nil else { return false }
        if let id = draft.setupSourceID {
            guard let source = sessions.first(where: { $0.persistentModelID == id }),
                  source.spot?.persistentModelID == draft.selectedSpot?.persistentModelID else { return false }
            let setup = setup(from: source, sessions: sessions)
            draft.selectedGear = setup.gear
            draft.omittedBoardNames = setup.omittedBoards
            draft.gearIsSuggested = true
            return !setup.gear.isEmpty
        }
        var changed = false
        if draft.selectedSpot == nil,
           draft.spotName.trimmedNonEmpty == nil,
           let spot = suggestedSpot(sessions: sessions) {
            draft.selectSpot(spot)
            changed = true
        }
        if draft.selectedGear.isEmpty {
            // A blank suggestion can acquire gear on the next spot change.
            draft.gearIsSuggested = true
            if spotDidChange(in: &draft, sessions: sessions) { changed = true }
        }
        return changed
    }

    /// Keeps a suggested setup in step with the spot: switching from Trestles
    /// to Ocean Beach swaps in what was ridden at Ocean Beach last time. Gear
    /// the surfer picked by hand is left alone. Returns true if anything changed.
    @discardableResult
    static func spotDidChange(in draft: inout SessionDraft, sessions: [SurfSession]) -> Bool {
        guard draft.gearIsSuggested else { return false }
        draft.setupSourceID = nil
        let setup = suggestion(for: draft.selectedSpot, sessions: sessions)
        draft.omittedBoardNames = setup.omittedBoards
        let gear = setup.gear
        // Relationship arrays carry no order, so compare as sets.
        guard Set(gear.map(\.persistentModelID)) != Set(draft.selectedGear.map(\.persistentModelID)) else { return false }
        draft.selectedGear = gear
        return true
    }

    /// "Same setup as last session": spot, gear and buddies — never the
    /// conditions, rating, notes or media, which belonged to that day.
    static func applySameSetup(from session: SurfSession, to draft: inout SessionDraft) {
        if let spot = session.spot {
            draft.selectSpot(spot)
        }
        draft.selectedGear = activeGear(session)
        draft.gearIsSuggested = false
        draft.selectedBuddies = session.buddies
    }

    private static func activeGear(_ session: SurfSession) -> [Gear] {
        session.gear.filter { !$0.isArchived }
    }
}
