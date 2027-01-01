import SwiftUI
import SwiftData

struct HistoryView: View {
    /// iOS 18's dedicated Search tab reuses this list with a Search title.
    /// Existing `HistoryView()` call sites stay valid.
    var isDedicatedSearchTab: Bool = false

    init(isDedicatedSearchTab: Bool = false) {
        self.isDedicatedSearchTab = isDedicatedSearchTab
        let navigation = PeakNavigationCoordinator.shared
        let query = isDedicatedSearchTab ? navigation.dedicatedSearchText : navigation.historySearchText
        _searchText = State(initialValue: query)
        _debouncedSearchText = State(initialValue: query)
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable private var navigation = PeakNavigationCoordinator.shared
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot, \.gear, \.buddies]))
    private var sessions: [SurfSession]
    @State private var filters = HistoryFilters()
    @State private var didRestoreFilters = false
    @State private var showFilterRestoreError = false
    @State private var searchText = ""
    /// Search text applied to the list, trailing `searchText` by ~275ms so we
    /// don't re-filter on every keystroke.
    @State private var debouncedSearchText = ""
    /// Memoized filter + group result; recomputed only in `refreshResults()`
    /// (sessions/filters/debounced-search changes), not on every body pass.
    @State private var groupedSessions: [(key: Date, value: [SurfSession])] = []
    @State private var showFilters = false
    @State private var editingSession: SurfSession?
    @State private var sessionPendingDelete: SurfSession?
    @State private var deletionCount = 0
    @State private var showDeleteError = false
    @State private var isAskPeakPresented = false
    /// Store-free selection survives a context replacement after an edit.
    /// Media relationships fault only for rows entering the lazy list.
    private var openedSession: PeakEntityRef? {
        get { isDedicatedSearchTab ? navigation.searchSelection : navigation.historySelection }
        nonmutating set {
            if isDedicatedSearchTab { navigation.searchSelection = newValue }
            else { navigation.historySelection = newValue }
        }
    }
    private var sessionSelection: Binding<PeakEntityRef?> {
        Binding(get: { openedSession }, set: { openedSession = $0 })
    }

    /// Regular-width History gets a sidebar + detail. The dedicated Search tab
    /// always stays a stack so it can host `.searchable` as its primary chrome.
    /// Accessibility sizes also need the full pane rather than a narrow list
    /// between the app sidebar and a second detail column.
    private var usesSplitNavigation: Bool {
        horizontalSizeClass == .regular && !typeSize.isAccessibilitySize
            && !isDedicatedSearchTab && !TestingDefaults.usesClassicNavigation
    }

    var body: some View {
        Group {
            if usesSplitNavigation {
                splitView
            } else {
                stackView
            }
        }
        .sheet(isPresented: $showFilters) {
            HistoryFilterSheetView(filters: $filters, resultCount: matchCount)
        }
        .sheet(item: $editingSession) { session in
            SessionEditorView(mode: .edit(session))
        }
        .confirmationDialog(
            "Delete this session?",
            isPresented: Binding(
                get: { sessionPendingDelete != nil },
                set: { isPresented in
                    if !isPresented {
                        sessionPendingDelete = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deletePendingSession()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the session and its media.")
        }
        .alert("Session could not be deleted", isPresented: $showDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your session and its media were kept. Please try again.")
        }
        .sensoryFeedback(.success, trigger: deletionCount)
        .task(id: searchText) {
            if searchText.isEmpty {
                debouncedSearchText = ""
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(275))
            } catch {
                return
            }
            debouncedSearchText = searchText
        }
        .alert("Filters Could Not Be Restored", isPresented: $showFilterRestoreError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your library is unchanged. Please reapply your History filters.")
        }
        .onAppear {
            if !didRestoreFilters {
                let snapshot = isDedicatedSearchTab ? navigation.searchFilters : navigation.historyFilters
                do { filters = try snapshot.restore(in: modelContext) }
                catch { showFilterRestoreError = true }
                didRestoreFilters = true
            }
            refreshResults()
            if let openedSession, sessionMatching(openedSession) == nil { self.openedSession = nil }
            consumePendingNavigation()
            applyRequestedFilters()
        }
        .onChange(of: sessionsStamp) { _, _ in
            refreshResults()
        }
        .onChange(of: filters) { _, _ in
            if isDedicatedSearchTab { navigation.searchFilters = HistoryFilterSnapshot(filters) }
            else { navigation.historyFilters = HistoryFilterSnapshot(filters) }
            refreshResults()
        }
        .onChange(of: searchText) { _, query in
            if isDedicatedSearchTab { navigation.dedicatedSearchText = query }
            else { navigation.historySearchText = query }
        }
        .onChange(of: debouncedSearchText) { _, _ in
            refreshResults()
        }
        .onChange(of: navigation.historyFilterRequest) { _, _ in
            applyRequestedFilters()
        }
        .onChange(of: navigation.pendingSessionID) { _, _ in
            consumePendingSessionIfNeeded()
        }
        .onChange(of: navigation.pendingSearchQuery) { _, _ in
            consumePendingSearchIfNeeded()
        }
        .onChange(of: navigation.selectedTab) { _, _ in
            consumePendingNavigation()
        }
        .onChange(of: navigation.dismissAskPeakRequest) { _, request in
            guard request != nil else { return }
            isAskPeakPresented = false
        }
    }

    // MARK: - Layout

    private var stackView: some View {
        NavigationStack {
            historyRoot
                .navigationTitle(navigationTitleText)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { historyToolbar }
                .searchable(
                    text: $searchText,
                    placement: searchPlacement,
                    prompt: "Spots, notes, gear, buddies"
                )
                .searchMinimizeBehavior(!isDedicatedSearchTab)
                .navigationDestination(item: sessionSelection) { ref in
                    sessionDetail(for: ref)
                }
                .navigationDestination(isPresented: $isAskPeakPresented) {
                    AskPeakView(onClose: { isAskPeakPresented = false })
                }
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            historyRoot
                .navigationTitle(navigationTitleText)
                .toolbar { historyToolbar }
                .searchable(
                    text: $searchText,
                    placement: searchPlacement,
                    prompt: "Spots, notes, gear, buddies"
                )
                .searchMinimizeBehavior(!isDedicatedSearchTab)
                .navigationDestination(isPresented: $isAskPeakPresented) {
                    AskPeakView(onClose: { isAskPeakPresented = false })
                }
        } detail: {
            if let ref = openedSession, let session = sessionMatching(ref) {
                SessionDetailView(session: session)
            } else {
                ContentUnavailableView("Select a session", systemImage: "clock.arrow.circlepath")
            }
        }
    }

    private var historyRoot: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            switch listMode {
            case .emptyLogbook:
                EmptyStateView(
                    title: "No sessions yet",
                    message: "Log your first surf and your timeline will show up here.",
                    systemImage: "wave.3.right"
                )
            case .searchPrompt:
                searchPromptState
            case .noMatches:
                VStack(spacing: 0) {
                    if hasActiveCriteria {
                        activeFiltersRow
                    }
                    ScrollView {
                        noMatchesState
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.center)
                }
            case .results:
                VStack(spacing: 0) {
                    if hasActiveCriteria {
                        activeFiltersRow
                    }
                    sessionList
                }
            }
        }
    }

    private var searchPlacement: SearchFieldPlacement {
        isDedicatedSearchTab ? .navigationBarDrawer(displayMode: .always) : .automatic
    }

    private var matchCount: Int {
        groupedSessions.reduce(0) { $0 + $1.value.count }
    }

    private var listMode: HistoryListMode {
        HistoryListMode.resolve(
            sessionCount: sessions.count,
            isDedicatedSearchTab: isDedicatedSearchTab,
            hasActiveCriteria: hasActiveCriteria,
            matchCount: matchCount
        )
    }

    private var navigationTitleText: String {
        isDedicatedSearchTab ? "Search" : "History"
    }

    @ToolbarContentBuilder
    private var historyToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                isAskPeakPresented = true
            } label: {
                Label("Ask Peak", systemImage: "text.bubble")
            }
            .accessibilityIdentifier("history.askPeak")
        }
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                showFilters = true
            } label: {
                Label("Filters", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        if !isDedicatedSearchTab {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    // Single presenter: ContentView owns the new-session
                    // sheet so this can't race a system-initiated request.
                    QuickLogCoordinator.shared.requestNewSession()
                } label: {
                    Label("New Session", systemImage: "plus")
                }
            }
        }
    }

    // MARK: - List

    private var sessionList: some View {
        List {
            ForEach(groupedSessions, id: \.key) { group in
                Section {
                    ForEach(group.value) { session in
                        sessionRow(session)
                            .accessibilityIdentifier(sessionRowIdentifier(for: session))
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .listRowBackground(Theme.paper)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    sessionPendingDelete = session
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    editingSession = session
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(Color(uiColor: .systemGray))
                            }
                            .contextMenu {
                                Button {
                                    editingSession = session
                                } label: {
                                    Label("Edit Session", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    sessionPendingDelete = session
                                } label: {
                                    Label("Delete Session", systemImage: "trash")
                                }
                            }
                    }
                } header: {
                    monthHeader(group.key.monthTitle, count: group.value.count)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("history.list")
    }

    private func monthHeader(_ title: String, count: Int) -> some View {
        let month = Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
        let total = Text("^[\(count) session](inflect: true)")
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    month
                    total.font(.subheadline)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    month
                    Spacer()
                    Text(count, format: .number)
                        .monospacedDigit()
                        .fixedSize()
                        .accessibilityLabel(total)
                }
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func sessionRow(_ session: SurfSession) -> some View {
        Button {
            openedSession = PeakEntityRef(id: SessionIntentQueries.identifier(for: session))
        } label: {
            SessionRowView(session: session, search: SessionSearch(debouncedSearchText), criteria: filters.surf, inList: true)
        }
    }

    @ViewBuilder
    private func sessionDetail(for ref: PeakEntityRef) -> some View {
        if let session = sessionMatching(ref) {
            SessionDetailView(session: session)
        }
    }

    private func sessionMatching(_ ref: PeakEntityRef) -> SurfSession? {
        SessionIntentQueries.sessions(withIdentifiers: [ref.id], in: sessions).first
    }

    // MARK: - Pending navigation

    private func consumePendingNavigation() {
        consumePendingSessionIfNeeded()
        consumePendingSearchIfNeeded()
    }

    private func consumePendingSessionIfNeeded() {
        guard !isDedicatedSearchTab else { return }
        guard navigation.selectedTab == .history else { return }
        guard let id = navigation.pendingSessionID else { return }
        _ = navigation.consumePendingSession()
        openedSession = PeakEntityRef(id: id)
    }

    private func consumePendingSearchIfNeeded() {
        // Intents land on History. The dedicated Search tab is user-initiated
        // and must not steal (or drop) the pending query.
        guard !isDedicatedSearchTab else { return }
        guard navigation.selectedTab == .history else { return }
        applyPendingSearch()
    }

    private func applyPendingSearch() {
        guard let query = navigation.pendingSearchQuery else { return }
        _ = navigation.consumePendingSearch()
        showFilters = false
        filters = HistoryFilters()
        searchText = query
        debouncedSearchText = query
    }

    // MARK: - Active filter chips

    private var hasActiveCriteria: Bool {
        filters.isActive || debouncedSearchText.trimmedNonEmpty != nil
    }

    private var activeFiltersRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.s) {
                Text(matchCount == 1 ? "1 session" : "\(matchCount) sessions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.kelp)
                    .accessibilityIdentifier("history.matchCount")
                Button {
                    clearAllCriteria()
                } label: {
                    Text("Clear")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textInverse)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .glassCapsule(tint: Theme.glassStrongTint, isInteractive: true)
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .accessibilityLabel("Clear all filters and search")
                .accessibilityIdentifier("history.filters.clearAll")

                if debouncedSearchText.trimmedNonEmpty != nil {
                    removableChip(label: "\u{201C}\(debouncedSearchText)\u{201D}", systemImage: "magnifyingglass") {
                        searchText = ""
                    }
                }
                ForEach(filters.spots.sorted { $0.name < $1.name }, id: \.persistentModelID) { spot in
                    removableChip(label: spot.name, systemImage: "mappin.and.ellipse") {
                        filters.spots.remove(spot)
                    }
                }
                ForEach(filters.gear.sorted { $0.name < $1.name }, id: \.persistentModelID) { item in
                    removableChip(label: item.name, systemImage: item.kind.systemImage) {
                        filters.gear.remove(item)
                    }
                }
                ForEach(filters.buddies.sorted { $0.name < $1.name }, id: \.persistentModelID) { buddy in
                    removableChip(label: buddy.name, systemImage: "person.2") {
                        filters.buddies.remove(buddy)
                    }
                }
                if let size = filters.surf.size {
                    removableChip(label: "Observed · \(size.label)", systemImage: "water.waves") {
                        filters.surf.size = nil
                    }
                }
                if let wind = filters.surf.wind {
                    removableChip(label: wind.label, systemImage: "wind") { filters.surf.wind = nil }
                }
                if let tide = filters.surf.tide {
                    removableChip(label: tide.label, systemImage: "water.waves") { filters.surf.tide = nil }
                }
                if let again = filters.surf.rideAgain {
                    removableChip(label: again ? "Would ride again" : "Would switch boards", systemImage: "surfboard") {
                        filters.surf.rideAgain = nil
                    }
                }
                if filters.surf.hasTakeaway {
                    removableChip(label: "Next-time note", systemImage: "note.text") { filters.surf.hasTakeaway = false }
                }
                if filters.minimumRating > 0 {
                    removableChip(label: "\(filters.minimumRating)+ stars", systemImage: "star.fill") {
                        filters.minimumRating = 0
                    }
                }
                if filters.dateRange != .allTime {
                    removableChip(label: filters.dateRange.label, systemImage: "calendar") {
                        filters.dateRange = .allTime
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, Theme.Spacing.s)
        }
        .accessibilityIdentifier("history.activeFilters")
    }

    private func removableChip(label: String, systemImage: String, onRemove: @escaping () -> Void) -> some View {
        Button(action: onRemove) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption2)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .glassCapsule(tint: Theme.glassDimTint, isInteractive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .accessibilityLabel("Remove filter: \(label)")
    }

    // MARK: - Empty state

    private var searchPromptState: some View {
        EmptyStateView(
            title: "Search your sessions",
            message: "Combine a break, gear, buddy or words from a note. Use Filters for size, wind, tide and board feedback.",
            systemImage: "magnifyingglass"
        )
        .accessibilityIdentifier("history.search.prompt")
    }

    private var noMatchesState: some View {
        VStack(spacing: Theme.Spacing.l) {
            EmptyStateView(
                title: "No sessions match",
                message: "Try adjusting your search or filters.",
                systemImage: "line.3.horizontal.decrease.circle"
            )
            Button {
                clearAllCriteria()
            } label: {
                Text("Clear Filters")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textInverse)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, 10)
                    .glassCapsule(tint: Theme.glassStrongTint, isInteractive: true)
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .accessibilityIdentifier("history.empty.clearFilters")
        }
    }

    // MARK: - Actions & memoization

    private func clearAllCriteria() {
        filters.clear()
        searchText = ""
        debouncedSearchText = ""
    }

    private func deletePendingSession() {
        guard let session = sessionPendingDelete else { return }
        sessionPendingDelete = nil
        do {
            let transaction = try SessionPersistence.stagingContext(from: modelContext)
            let deleting = try SessionPersistence.resolve(session, in: transaction)
            let videoNames = deleting.media.compactMap(\.videoFileName)
            let healthDeletion = HealthKitService.shared.workoutDeletion(for: deleting)
            transaction.delete(deleting)
            try transaction.save()
            videoNames.forEach { SessionMediaStore.deleteVideoFile(named: $0) }
            HealthKitService.shared.deleteWorkout(healthDeletion)
        } catch {
            showDeleteError = true
            return
        }
        deletionCount += 1
        NotificationCenter.default.post(name: .peakLibraryDidChange, object: modelContext.container)
    }

    /// Cheap change signature for the session list: covers inserts, deletes,
    /// reorders, and edits (via `updatedAt`) without re-filtering per body pass.
    private var sessionsStamp: Int {
        SessionQueryStamp.make(sessions)
    }

    private func refreshResults() {
        let filtered = filters.apply(to: sessions, searchText: debouncedSearchText)
        let grouped = Dictionary(grouping: filtered) { $0.date.startOfMonth }
        groupedSessions = grouped.keys.sorted(by: >).map { key in
            let values = grouped[key, default: []].sorted { $0.date > $1.date }
            return (key: key, value: values)
        }
    }

    private func applyRequestedFilters() {
        guard !isDedicatedSearchTab, navigation.historyFilterRequest != nil else { return }
        do {
            showFilters = false
            filters = try navigation.historyFilters.restore(in: modelContext)
            searchText = ""
            debouncedSearchText = ""
            navigation.historyFilterRequest = nil
            refreshResults()
        } catch { showFilterRestoreError = true }
    }

    private func sessionRowIdentifier(for session: SurfSession) -> String {
        guard let marker = TestingDefaults.sessionMarker,
              session.notes.contains(marker) else {
            return "history.row"
        }
        return "history.row.test-marker"
    }
}

#Preview {
    HistoryView()
        .modelContainer(PreviewData.container)
}
