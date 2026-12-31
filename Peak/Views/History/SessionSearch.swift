import Foundation

/// An intersection of words within ONE visit. Never pair a board on one day
/// with a note from another, even if both sessions are at the same break.
struct SessionSearch: Equatable {
    private let words: [String]
    var isEmpty: Bool { words.isEmpty }

    init(_ query: String) {
        words = query.searchFolded.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    func matches(_ session: SurfSession) -> Bool {
        guard !isEmpty else { return true }
        var remaining = words
        func consume(_ text: String?) -> Bool {
            guard let text, !text.isEmpty else { return false }
            let folded = text.searchFolded
            remaining.removeAll { folded.contains($0) }
            return remaining.isEmpty
        }
        if consume(session.spot?.name) || consume(session.spot?.locationName)
            || consume(session.nextTimeNote) || consume(session.notes) { return true }
        for gear in session.gear where consume(gear.name) { return true }
        for buddy in session.buddies where consume(buddy.name) { return true }
        return false
    }

    /// Visible rows only. Show matching fields that a compact card normally
    /// hides. Range indices belong to the original text, even for folded names.
    struct Evidence: Equatable {
        let label: String
        let text: String
    }

    func evidence(for session: SurfSession) -> [Evidence] {
        guard !isEmpty else { return [] }
        var result: [Evidence] = []
        func add(_ label: String, _ text: String?) {
            guard let text = text?.trimmedNonEmpty else { return }
            let ranges = words.compactMap {
                text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                           locale: .current)
            }.sorted { $0.lowerBound < $1.lowerBound }
            guard let first = ranges.first else { return }
            let start = text.index(first.lowerBound, offsetBy: -32, limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(first.upperBound, offsetBy: 72, limitedBy: text.endIndex) ?? text.endIndex
            let excerpt = (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
            result.append(Evidence(label: label, text: String(excerpt)))
        }
        add("Next time", session.nextTimeNote)
        add("Notes", session.notes)
        let name = session.spot?.name.searchFolded ?? ""
        if words.contains(where: { !name.contains($0) && session.spot?.locationName?.searchFolded.contains($0) == true }) {
            add("Location", session.spot?.locationName)
        }
        for item in session.gear.filter({ $0.kind != .board }).sorted(by: { $0.name < $1.name }) {
            add(item.kind.label, item.name)
        }
        for buddy in session.buddies.sorted(by: { $0.name < $1.name }) {
            add("With", buddy.name)
        }
        return result
    }
}
