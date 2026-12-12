import SwiftData
import SwiftUI

struct SurfRecallView: View {
    let session: SurfSession
    var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(session.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(Theme.textMuted)
            if !session.boardNames.isEmpty {
                Label(session.boardNames, systemImage: "surfboard")
            }
            if let size = session.observedWaveHeight {
                Text("Size you saw · \(size.label)").font(.subheadline)
            }
            if let note = session.recallNote {
                Text(note)
                    .lineLimit(expanded || typeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let again = session.wouldRideBoardAgain {
                Text(again ? "Would ride this board again" : "Would try a different board")
                    .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The first useful takeaway per break in newest-first log order.
struct BreakNotebookCard: View {
    let sessions: [SurfSession]
    @State private var chosenSpot: String?

    private var entries: [SurfSession] {
        var seen = Set<String>()
        return sessions.filter { session in
            guard session.nextTimeNote?.trimmedNonEmpty != nil, let key = session.spot?.key else { return false }
            return seen.insert(key).inserted
        }
    }

    var body: some View {
        let notes = entries
        if let source = notes.first(where: { $0.spot?.key == chosenSpot }) ?? notes.first {
            VStack(alignment: .leading, spacing: 8) {
                if notes.count > 1 {
                    Picker("Next time at", selection: Binding(get: { source.spot?.key ?? "" }, set: { chosenSpot = $0 })) {
                        ForEach(notes) { session in
                            Text(session.spot?.name ?? "Break").tag(session.spot?.key ?? "")
                        }
                    }
                    .pickerStyle(.menu)
                } else {
                    Text("Next time at \(source.spot?.name ?? "your break")").font(.headline)
                }
                NavigationLink {
                    SessionDetailView(session: source)
                } label: {
                    SurfRecallView(session: source)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the original surf")
                if let spot = source.spot {
                    Divider()
                    LogHereButton(spot: spot)
                }
            }
            .padding().glassCard().padding(.horizontal)
        }
    }
}

struct SurfReflectionView: View {
    let session: SurfSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    @State private var repeatBoard: Bool?
    @State private var failed = false
    @State private var showVoice = false

    init(session: SurfSession) {
        self.session = session
        _note = State(initialValue: session.nextTimeNote ?? "")
        _repeatBoard = State(initialValue: session.wouldRideBoardAgain)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Anything to remember here next time?") {
                    TextField("Your next-time note", text: $note, axis: .vertical)
                        .lineLimit(2...8)
                        .accessibilityIdentifier("reflection.note")
                    if #available(iOS 26.0, *) {
                        Button("Speak your note", systemImage: "mic") { showVoice = true }
                    }
                }
                if session.gear.filter({ $0.kind == .board }).count == 1 {
                    Section(session.boardNames) {
                        Picker("Would you bring this board again?", selection: $repeatBoard) {
                            Text("Unanswered").tag(Bool?.none)
                            Text("Yes").tag(Optional(true))
                            Text("No").tag(Optional(false))
                        }
                    }
                }
            }
            .navigationTitle(session.spot?.name ?? "Next time")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .sheet(isPresented: $showVoice) {
                if #available(iOS 26.0, *) {
                    VoiceLogSheet(spots: [], gear: [], takeawayOnly: true) { fields in
                        note = [note.trimmedNonEmpty, fields.transcript.trimmedNonEmpty]
                            .compactMap { $0 }.joined(separator: "\n")
                    }
                }
            }
            .alert("Could not save your note", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Your text is still here. Please try again.") }
        }
    }

    private func save() {
        let original = (session.nextTimeNote, session.wouldRideBoardAgain, session.updatedAt)
        session.nextTimeNote = note.trimmedNonEmpty
        session.wouldRideBoardAgain = repeatBoard
        session.updatedAt = .now
        do {
            try context.save()
            dismiss()
        } catch {
            (session.nextTimeNote, session.wouldRideBoardAgain, session.updatedAt) = original
            failed = true
        }
    }
}
