import SwiftData
import SwiftUI

struct BreakNotebookView: View {
    @State private var search = ""
    @State private var appliedSearch = ""

    var body: some View {
        NotebookResults(appliedSearch: appliedSearch)
            .navigationTitle("By break")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Break, notes, gear or buddy")
            .scrollDismissesKeyboard(.interactively)
            .task(id: search) {
                if search.trimmedNonEmpty != nil {
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                }
                appliedSearch = search
            }
    }
}

// Keep typing outside the query view so only a settled search scans the log.
private struct NotebookResults: View {
    let appliedSearch: String
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot, \.gear, \.buddies]))
    private var sessions: [SurfSession]
    @Environment(\.dynamicTypeSize) private var typeSize

    private var titleLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let query = SessionSearch(appliedSearch)
        let entries = query.isEmpty ? BreakHistory.entries(in: sessions) : []
        let matches = query.isEmpty ? [] : BreakHistory.visits(in: sessions, matching: query)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if !matches.isEmpty {
                    Text(matches.count == 1 ? "1 matching visit" : "\(matches.count) matching visits")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.kelp)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(matches) { session in
                    if let spot = session.spot {
                        VStack(spacing: Theme.Spacing.s) {
                            NavigationLink {
                                SessionDetailView(session: session)
                            } label: {
                                SessionRowView(session: session, search: query)
                            }
                            .buttonStyle(PressFeedbackButtonStyle())
                            .accessibilityHint("Opens this visit")
                            if session.gear.contains(where: { !$0.isArchived }) {
                                RepeatSetupButton(session: session)
                                    .accessibilityIdentifier("break.log.\(spot.key)")
                            } else {
                                LogHereButton(spot: spot)
                            }
                        }
                    }
                }
                ForEach(entries) { history in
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
        .background(Theme.background)
        .overlay {
            if entries.isEmpty && matches.isEmpty {
                if !query.isEmpty {
                    ContentUnavailableView.search(text: appliedSearch)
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

/// A search hit refers to a specific day. The grouped notebook card instead
/// uses LogHereButton, which suggests the latest setup for the whole break.
struct RepeatSetupButton: View {
    let session: SurfSession

    var body: some View {
        Button {
            if let draft = QuickLogDefaults.repeatDraft(from: session) {
                QuickLogCoordinator.shared.requestLog(prefill: draft)
            }
        } label: {
            Label("Log with this setup", systemImage: "arrow.clockwise")
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityValue("\(session.spot?.name ?? "Surf"), \(session.date.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityHint("Starts a new surf with eligible gear from this visit. Review before saving.")
    }
}
