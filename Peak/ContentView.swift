import SwiftUI
import SwiftData
import AppIntents
import Combine

struct ContentView: View {
    @Bindable private var quickLog = QuickLogCoordinator.shared
    @Bindable private var navigation = PeakNavigationCoordinator.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Prefetch spots only: the widget snapshot and Spotlight entities read
    /// `session.spot`. Media blobs are unused here and must not be pulled in
    /// (Apple: prefetch relationships you will read, not every relationship).
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot]))
    private var sessions: [SurfSession]
    @Query(sort: \Spot.name) private var spots: [Spot]
    @Query(sort: \Gear.name) private var gear: [Gear]
    @AppStorage(HealthKitService.healthSyncEnabledKey) private var healthSyncEnabled = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            tabsWithTimer
                .tint(Theme.accent)
                .tabBarMinimizeOnScroll()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if quickLog.showRetryNotice {
                HStack {
                    Text("Another log was open. Try opening your surf again.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button {
                        quickLog.showRetryNotice = false
                    } label: {
                        Label("Dismiss", systemImage: "xmark.circle.fill")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal)
                .background(.regularMaterial)
            }
        }
        // Clearing on dismiss means a prefill is used exactly once: the next
        // manual "Log Session" starts fresh whether the surfer saved or cancelled.
        .sheet(isPresented: $quickLog.showNewSession, onDismiss: {
            quickLog.editorDidDismiss()
        }) {
            SessionEditorView(mode: .new, prefill: prefillDraft)
                .onAppear { quickLog.editorDidAppear() }
        }
        .task {
            if let url = TestingDefaults.launchDeepLinkURL {
                handleDeepLink(url)
            }
            quickLog.drainPendingLogFromStore()
            WidgetSnapshotWriter.update(from: sessions)
            SpotlightIndexer.donate(sessions: sessions, spots: spots, gear: gear)
            if healthSyncEnabled {
                HealthKitService.shared.startObservingUnloggedWorkouts()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SessionActivityController.didChange)
            .receive(on: RunLoop.main)) { _ in
            quickLog.drainPendingLogFromStore()
        }
        .task(id: spots.map { [$0.key, $0.name, $0.locationName ?? ""] }) {
            guard !TestingDefaults.isRunningTests else { return }
            PeakAppShortcuts.updateAppShortcutParameters()
        }
        .onChange(of: sessionsStamp) {
            WidgetSnapshotWriter.update(from: sessions)
            SpotlightIndexer.donate(sessions: sessions, spots: spots, gear: gear)
        }
        .onChange(of: healthSyncEnabled) { _, isOn in
            if isOn {
                HealthKitService.shared.startObservingUnloggedWorkouts()
            } else {
                HealthKitService.shared.stopObservingUnloggedWorkouts()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                quickLog.drainPendingLogFromStore()
                WidgetSnapshotWriter.update(from: sessions)
                if healthSyncEnabled {
                    HealthKitService.shared.startObservingUnloggedWorkouts()
                }
            } else if newPhase == .background {
                Task {
                    await UnloggedSurfNotification.considerPosting(
                        sessions: sessions,
                        spots: spots
                    )
                }
            }
        }
        .onContinueUserActivity(PeakViewingActivity.session.rawValue, perform: resumeViewing)
        .onContinueUserActivity(PeakViewingActivity.spot.rawValue, perform: resumeViewing)
        .onContinueUserActivity(PeakViewingActivity.gear.rawValue, perform: resumeViewing)
        .onOpenURL { url in
            handleDeepLink(url)
        }
    }

    @ViewBuilder
    private var tabsWithTimer: some View {
        if #available(iOS 26.1, *) {
            tabShell.tabViewBottomAccessory(isEnabled: quickLog.activeSession != nil && navigation.selectedTab != .log) {
                if let active = quickLog.activeSession {
                    SurfTimerAccessory(active: active)
                }
            }
        } else {
            tabShell
        }
    }

    @ViewBuilder
    private var tabShell: some View {
        if #available(iOS 18.0, *) {
            modernTabView
        } else {
            legacyTabView
        }
    }

    private var legacyTabView: some View {
        TabView(selection: $navigation.selectedTab) {
            LogView()
                .tabItem { Label(PeakTab.log.title, systemImage: PeakTab.log.systemImage) }
                .tag(PeakTab.log)

            HistoryView()
                .tabItem { Label(PeakTab.history.title, systemImage: PeakTab.history.systemImage) }
                .tag(PeakTab.history)

            StatsView()
                .tabItem { Label(PeakTab.stats.title, systemImage: PeakTab.stats.systemImage) }
                .tag(PeakTab.stats)

            QuiverView()
                .tabItem { Label(PeakTab.quiver.title, systemImage: PeakTab.quiver.systemImage) }
                .tag(PeakTab.quiver)

            MoreView()
                .tabItem { Label(PeakTab.more.title, systemImage: PeakTab.more.systemImage) }
                .tag(PeakTab.more)
        }
    }

    @available(iOS 18.0, *)
    private var modernTabView: some View {
        TabView(selection: $navigation.selectedTab) {
            Tab(PeakTab.log.title, systemImage: PeakTab.log.systemImage, value: PeakTab.log) {
                LogView()
            }
            .customizationID("peak.log")

            Tab(PeakTab.history.title, systemImage: PeakTab.history.systemImage, value: PeakTab.history) {
                HistoryView()
            }
            .customizationID("peak.history")

            Tab(PeakTab.stats.title, systemImage: PeakTab.stats.systemImage, value: PeakTab.stats) {
                StatsView()
            }
            .customizationID("peak.stats")

            Tab(PeakTab.quiver.title, systemImage: PeakTab.quiver.systemImage, value: PeakTab.quiver) {
                QuiverView()
            }
            .customizationID("peak.quiver")

            Tab(PeakTab.more.title, systemImage: PeakTab.more.systemImage, value: PeakTab.more) {
                MoreView()
            }
            .customizationID("peak.more")

            if showsSidebarTabs {
                Tab(value: PeakTab.search, role: .search) {
                    SearchHistoryTab(isSelected: navigation.selectedTab == .search)
                }
                .customizationID("peak.search")

                TabSection("Library") {
                    Tab(PeakTab.spots.title, systemImage: PeakTab.spots.systemImage, value: PeakTab.spots) {
                        SpotLibraryView(isLibraryTab: true)
                    }
                    .defaultVisibility(.hidden, for: .tabBar)
                    .customizationID("peak.spots")

                    Tab(PeakTab.buddies.title, systemImage: PeakTab.buddies.systemImage, value: PeakTab.buddies) {
                        NavigationStack {
                            BuddyLibraryView()
                        }
                    }
                    .defaultVisibility(.hidden, for: .tabBar)
                    .customizationID("peak.buddies")
                }
            }
        }
        .modifier(SidebarAdaptableTabStyle(
            enabled: showsSidebarTabs
        ))
    }

    /// Extra library/search tabs belong to the iPad sidebar. Keeping them out
    /// of compact tab bars prevents iOS from replacing Peak's fifth tab with
    /// the system overflow screen.
    private var showsSidebarTabs: Bool {
        horizontalSizeClass == .regular && !TestingDefaults.usesClassicNavigation
    }

    private func resumeViewing(_ activity: NSUserActivity) {
        if let destination = PeakViewingActivity.destination(for: activity) {
            navigation.handle(destination)
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard let destination = PeakDeepLink.parse(url) else { return }
        navigation.handle(destination)
    }

    /// A session ended outside the editor, or a Watch surf, opens it prefilled;
    /// everything else gets a blank draft (which the editor fills from history).
    private var prefillDraft: SessionDraft? {
        if let draft = quickLog.pendingDraft { return draft }
        guard let record = quickLog.pendingLog else { return nil }
        return ActiveSessionCalculator.makeDraft(from: record, spots: spots, gear: gear, savedPlan: SurfPlanStore.load())
    }

    /// Cheap change signature covering inserts, deletes, and edits (via
    /// `updatedAt`), plus the indexed library fields so renames and replacements
    /// refresh Spotlight even when library counts are unchanged.
    private var sessionsStamp: Int {
        var hasher = Hasher()
        hasher.combine(SessionQueryStamp.make(sessions))
        for session in sessions {
            hasher.combine(SessionIntentQueries.identifier(for: session))
            hasher.combine(session.spot?.name)
            hasher.combine(session.date)
            hasher.combine(session.rating)
            hasher.combine(session.durationMinutes)
        }
        for spot in spots {
            hasher.combine(spot.key)
            hasher.combine(spot.name)
            hasher.combine(spot.locationName)
        }
        for item in gear {
            hasher.combine(item.key)
            hasher.combine(item.name)
            hasher.combine(item.kind.rawValue)
        }
        return hasher.finalize()
    }
}

#Preview {
    ContentView()
        .modelContainer(PreviewData.container)
}

/// iOS 18 Search tab reuses History. `@Query` on an unused Tab sibling still
/// fetches the whole logbook (History reads its visible media lazily), so this host only
/// instantiates History while Search is selected. Idle Search is a prompt, not
/// a second timeline. Search *intents* still land on the History tab.
private struct SearchHistoryTab: View {
    var isSelected: Bool

    var body: some View {
        if isSelected {
            HistoryView(isDedicatedSearchTab: true)
        }
    }
}

/// iPad regular width uses the sidebar-adaptable tab style. Compact (iPhone)
/// keeps the classic tab bar. Legacy flow tests opt into that shell explicitly.
private struct SidebarAdaptableTabStyle: ViewModifier {
    var enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled {
            content.tabViewStyle(.sidebarAdaptable)
        } else {
            content
        }
    }
}

@available(iOS 26.1, *)
private struct SurfTimerAccessory: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let active: ActiveSessionState

    var body: some View {
        Button {
            SessionActivityController.end()
        } label: {
            HStack(spacing: 10) {
                if placement != .inline {
                    Image(systemName: "water.waves").foregroundStyle(Theme.kelp)
                    Text(active.spotName ?? "Surf in progress")
                        .lineLimit(1)
                        .privacySensitive()
                    Spacer(minLength: 0)
                }
                Text(timerInterval: min(active.startDate, .now)...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 94)
                    .layoutPriority(1)
                Image(systemName: "stop.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End timer and review")
        .accessibilityValue(active.spotName ?? "Surf in progress")
        .accessibilityIdentifier("surfTimer.end")
    }
}
