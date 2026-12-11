import SwiftUI
import SwiftData

enum QuiverSortOption: String, CaseIterable, Identifiable {
    case mostUsed = "Most Used"
    case recentlyUsed = "Recently Used"
    case az = "A-Z"

    var id: String { rawValue }
}

struct QuiverView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable private var navigation = PeakNavigationCoordinator.shared
    @Query(sort: \Gear.name) private var gear: [Gear]
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.gear]))
    private var sessions: [SurfSession]

    @State private var searchText = ""
    @State private var sortOption: QuiverSortOption = .mostUsed
    @State private var showArchived = false
    @State private var showEditor = false
    @State private var cachedSnapshots: [String: GearUsageSnapshot] = [:]
    private var openedGear: PeakEntityRef? {
        get { navigation.gearSelection }
        nonmutating set { navigation.gearSelection = newValue }
    }

    private var snapshots: [String: GearUsageSnapshot] {
        cachedSnapshots
    }

    private var usesSplitNavigation: Bool {
        horizontalSizeClass == .regular && !typeSize.isAccessibilitySize
            && !TestingDefaults.usesClassicNavigation
    }

    var body: some View {
        Group {
            if usesSplitNavigation {
                NavigationSplitView {
                    quiverRoot
                        .navigationTitle("Quiver")
                        .toolbar { quiverToolbar }
                        .searchable(text: $searchText, prompt: "Search gear")
                        .searchMinimizeBehavior()
                } detail: {
                    if let ref = openedGear, let item = gearMatching(ref) {
                        GearDetailView(gear: item)
                    } else {
                        ContentUnavailableView("Select gear", systemImage: "surfboard")
                    }
                }
            } else {
                NavigationStack {
                    quiverRoot
                        .navigationTitle("Quiver")
                        .toolbar { quiverToolbar }
                        .searchable(text: $searchText, prompt: "Search gear")
                        .searchMinimizeBehavior()
                        .navigationDestination(item: $navigation.gearSelection) { ref in
                            gearDetail(for: ref)
                        }
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            GearEditorView(mode: .new)
        }
        .onAppear {
            if let openedGear, gearMatching(openedGear) == nil { self.openedGear = nil }
            consumePendingGearIfNeeded()
        }
        .onChange(of: sessionsStamp, initial: true) { _, _ in
            refreshSnapshots()
        }
        .onChange(of: navigation.pendingGearID) { _, _ in
            consumePendingGearIfNeeded()
        }
        .onChange(of: navigation.selectedTab) { _, _ in
            consumePendingGearIfNeeded()
        }
    }

    private var quiverRoot: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    NavigationLink {
                        QuiverAdvisorView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.xaxis")
                            Text("Compare Boards").font(.headline)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .padding(.horizontal)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(Theme.kelp)
                        .background(Theme.kelp.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.Radius.input))
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("quiver.compare")
                    if showArchived {
                        Button("Hide archived gear", systemImage: "archivebox") { showArchived = false }
                            .font(.subheadline)
                    }

                    if visibleGear.isEmpty {
                    EmptyStateView(
                        title: emptyStateTitle,
                        message: emptyStateMessage,
                        systemImage: "surfboard"
                    )
                    } else {
                        ForEach(gearSections, id: \.kind) { section in
                            gearSection(kind: section.kind, items: section.items)
                        }
                    }
                }
                .padding()
                .readableContentWidth()
            }
        }
    }

    @ToolbarContentBuilder
    private var quiverToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Sort gear", selection: $sortOption) {
                    ForEach(QuiverSortOption.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Show archived", isOn: $showArchived)
            } label: {
                Label("Quiver options", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityValue(sortOption.rawValue)
            .accessibilityIdentifier("quiver.options")
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                showEditor = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Add gear")
            .accessibilityIdentifier("quiver.add")
        }
    }

    private func gearSection(kind: GearKind, items: [Gear]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind.pluralLabel.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textMuted)

            ForEach(items) { item in
                gearRow(item)
                    .buttonStyle(PressFeedbackButtonStyle())
                    .accessibilityIdentifier("quiver.row")
            }
        }
    }

    private func gearRow(_ item: Gear) -> some View {
        Button {
            openedGear = PeakEntityRef(id: SessionIntentQueries.identifier(for: item))
        } label: { QuiverGearRow(gear: item, snapshot: snapshots[item.key]) }
    }

    @ViewBuilder
    private func gearDetail(for ref: PeakEntityRef) -> some View {
        if let item = gearMatching(ref) {
            GearDetailView(gear: item)
        }
    }

    private func gearMatching(_ ref: PeakEntityRef) -> Gear? {
        gear.first { SessionIntentQueries.identifier(for: $0) == ref.id }
    }

    private func consumePendingGearIfNeeded() {
        guard let id = navigation.pendingGearID else { return }
        _ = navigation.consumePendingGear()
        openedGear = PeakEntityRef(id: id)
    }

    private var visibleGear: [Gear] {
        let filtered = gear.filter { showArchived || !$0.isArchived }
        guard let query = searchText.trimmedNonEmpty else { return filtered }
        return filtered.filter { item in
            item.name.localizedCaseInsensitiveContains(query)
                || (item.brand?.localizedCaseInsensitiveContains(query) ?? false)
                || (item.model?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    /// Pre-filtered so the lazy stack's ForEach is a stable 1:1 of sections
    /// (WWDC26: don't hide ForEach children with `if`).
    private var gearSections: [(kind: GearKind, items: [Gear])] {
        GearKind.allCases.compactMap { kind in
            let items = sortedGear(for: kind)
            return items.isEmpty ? nil : (kind, items)
        }
    }

    private func sortedGear(for kind: GearKind) -> [Gear] {
        let items = visibleGear.filter { $0.kind == kind }
        switch sortOption {
        case .mostUsed:
            return items.sorted { lhs, rhs in
                let lhsCount = snapshots[lhs.key]?.count ?? 0
                let rhsCount = snapshots[rhs.key]?.count ?? 0
                if lhsCount == rhsCount {
                    return lhs.name < rhs.name
                }
                return lhsCount > rhsCount
            }
        case .recentlyUsed:
            return items.sorted { lhs, rhs in
                let lhsDate = snapshots[lhs.key]?.lastUsed ?? .distantPast
                let rhsDate = snapshots[rhs.key]?.lastUsed ?? .distantPast
                if lhsDate == rhsDate {
                    return lhs.name < rhs.name
                }
                return lhsDate > rhsDate
            }
        case .az:
            return items.sorted { $0.name < $1.name }
        }
    }

    private var emptyStateTitle: String {
        if searchText.trimmedNonEmpty != nil {
            return "No matching gear"
        }
        return "No gear yet"
    }

    private var emptyStateMessage: String {
        if searchText.trimmedNonEmpty != nil {
            return "Try a different search or clear your filters."
        }
        return "Add boards, wetsuits, fins, and more to build your quiver."
    }

    private func refreshSnapshots() {
        cachedSnapshots = GearUsageCalculator.snapshots(sessions: sessions)
    }

    private var sessionsStamp: Int {
        SessionQueryStamp.make(sessions)
    }
}

private struct QuiverGearRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let gear: Gear
    let snapshot: GearUsageSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: gear.kind.systemImage)
                    .font(.title3)
                    .frame(width: 42, height: 42)
                    .foregroundStyle(Theme.kelp)
                    .background(Theme.kelp.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(gear.name)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(gear.profileSummary ?? gear.kind.label)
                        .font(.caption)
                        .foregroundStyle(Theme.textMuted)
                }

                Spacer()

                if gear.isArchived {
                    Text("Archived")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .glassCapsule(tint: Theme.glassDimTint, isInteractive: false)
                }
            }

            usageLayout {
                Text("Times used: \(snapshot?.count ?? 0)")
                Spacer()
                Text(lastUsedLabel)
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
        .glassCard(cornerRadius: Theme.Radius.card, tint: Theme.glassDimTint, isInteractive: false)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityIdentifier("quiver.row")
    }

    private var usageLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    }

    private var lastUsedLabel: String {
        guard let lastUsed = snapshot?.lastUsed else { return "Last used: -" }
        return "Last used: \(lastUsed.formatted(.dateTime.month(.abbreviated).day().year()))"
    }
}

#Preview {
    NavigationStack {
        QuiverView()
            .modelContainer(PreviewData.container)
    }
}
