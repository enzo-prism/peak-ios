import SwiftData
import SwiftUI

struct BreakNotebookView: View {
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot]))
    private var sessions: [SurfSession]

    var body: some View {
        NotebookResults(entries: BreakHistory.entries(in: sessions))
            .navigationTitle("By break")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct NotebookResults: View {
    let entries: [BreakHistory]
    @State private var search = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    private var titleLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let matches = entries.filter { entry in
            guard let query = search.trimmedNonEmpty else { return true }
            return entry.spot.name.localizedStandardContains(query)
                || entry.takeaway?.nextTimeNote?.localizedStandardContains(query) == true
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                ForEach(matches) { history in
                    VStack(alignment: .leading, spacing: 10) {
                        NavigationLink {
                            SpotDetailView(spot: history.spot)
                        } label: {
                            titleLayout {
                                Text(history.spot.name)
                                    .font(.system(.title2, design: .serif, weight: .semibold))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                                HStack(spacing: 4) {
                                    Text(history.count == 1 ? "1 visit" : "\(history.count) visits")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Theme.textSecondary)
                                    Image(systemName: "chevron.right").font(.footnote.bold())
                                        .foregroundStyle(Theme.kelp)
                                }
                                .layoutPriority(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens all visits to this break")
                        VisitLinks(history: history)
                        Divider()
                        LogHereButton(spot: history.spot)
                    }
                    .padding(Theme.Spacing.l)
                    .glassCard(cornerRadius: Theme.Radius.card)
                }
            }
            .padding()
            .readableContentWidth()
        }
        .accessibilityIdentifier("break.scroll")
        .searchable(text: $search, prompt: "Break or latest note")
        .background(Theme.background)
        .overlay {
            if matches.isEmpty {
                if search.trimmedNonEmpty != nil {
                    ContentUnavailableView.search(text: search)
                } else {
                    ContentUnavailableView("No visits yet", systemImage: "water.waves")
                }
            }
        }
    }
}

struct VisitLinks: View {
    let history: BreakHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let earlier = history.earlierTakeaway {
                link("Next time", session: earlier)
                Divider()
            }
            link(history.latest.nextTimeNote?.trimmedNonEmpty == nil ? "Last visit" : "Last visit · Next time",
                 session: history.latest)
        }
    }

    private func link(_ title: String, session: SurfSession) -> some View {
        NavigationLink {
            SessionDetailView(session: session)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.kelp)
                SurfRecallView(session: session)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the original surf")
    }
}

struct LogHereButton: View {
    let spot: Spot

    var body: some View {
        Button {
            QuickLogCoordinator.shared.requestLog(prefill: BreakHistory.draft(at: spot))
        } label: {
            Label("Log here", systemImage: "plus.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Log at \(spot.name)")
        .accessibilityHint("Opens a new session for review")
        .accessibilityIdentifier("break.log.\(spot.key)")
    }
}
