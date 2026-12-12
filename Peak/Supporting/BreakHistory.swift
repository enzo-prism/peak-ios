import Foundation
import SwiftData

/// A visit and a takeaway can be months apart. Keep the original records
/// separate so a note never inherits another day's board, size or date.
struct BreakHistory: Identifiable {
    let spot: Spot
    let latest: SurfSession
    private(set) var takeaway: SurfSession?
    private(set) var count = 1
    var id: PersistentIdentifier { spot.persistentModelID }

    var earlierTakeaway: SurfSession? {
        takeaway?.persistentModelID == latest.persistentModelID ? nil : takeaway
    }

    private init(spot: Spot, latest: SurfSession) {
        self.spot = spot
        self.latest = latest
        takeaway = latest.nextTimeNote?.trimmedNonEmpty == nil ? nil : latest
    }

    /// Input is the newest-first query. Keep the first occurrence of each
    /// break in order and avoid touching media or gear on older sessions.
    static func entries(in sessions: [SurfSession]) -> [BreakHistory] {
        var indices: [PersistentIdentifier: Int] = [:]
        var result: [BreakHistory] = []
        for session in sessions {
            guard let spot = session.spot else { continue }
            if let index = indices[spot.persistentModelID] {
                result[index].count += 1
                if result[index].takeaway == nil, session.nextTimeNote?.trimmedNonEmpty != nil {
                    result[index].takeaway = session
                }
            } else {
                indices[spot.persistentModelID] = result.count
                result.append(BreakHistory(spot: spot, latest: session))
            }
        }
        return result
    }

    /// Search the text shown on the cards. History handles older records.
    func matches(_ query: String) -> Bool {
        guard let term = query.trimmedNonEmpty else { return true }
        return spot.name.localizedStandardContains(term)
            || latest.recallNote?.localizedStandardContains(term) == true
            || earlierTakeaway?.nextTimeNote?.localizedStandardContains(term) == true
    }

    static func draft(at spot: Spot) -> SessionDraft {
        var draft = SessionDraft()
        draft.selectSpot(spot)
        draft.isAnchoredToNow = true
        return draft
    }
}
