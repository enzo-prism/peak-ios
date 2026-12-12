import SwiftUI
import SwiftData

struct LogView: View {
    @Query(SurfSession.sortedByDateDescending(limit: 3, prefetch: [\.spot, \.gear, \.buddies, \.media]))
    private var sessions: [SurfSession]
    /// The memory layer needs the whole history — an anniversary lives years
    /// back, well outside the three-session recents window above. Spots are
    /// prefetched for Best Window / On This Day; media stays lazy so this
    /// second query does not fault every photo in the logbook.
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot]))
    private var allSessions: [SurfSession]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// New-session presentation goes through the shared coordinator so the app
    /// has exactly one presenter (`ContentView`); a second local sheet here
    /// could race a system-initiated request (Live Activity / Control Center)
    /// and silently drop its prefilled draft.
    private var quickLog: QuickLogCoordinator { .shared }
    @State private var showContent = false
    /// Mirrors the App-Group record so the hero can swap between "start" and a
    /// live timer. Re-read on appear and whenever the surfer starts/ends.
    @State private var activeSession: ActiveSessionState?
    @State private var cachedMemory: OnThisDayMemory?
    @State private var cachedRecapYear: Int?
    @State private var showsNotebook = false
    @State private var savedID: UUID?
    @State private var reflection: SurfSession?
    @AccessibilityFocusState private var takeawayFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        DraftRecoveryCard()
                        if activeSession != nil { heroCard }
                        SurfPlanCard()
                        if let savedID, let saved = allSessions.first(where: { $0.sessionID == savedID }) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Surf saved", systemImage: "checkmark.circle.fill")
                                    .font(.headline).foregroundStyle(Theme.kelp)
                                Button("Anything to remember here next time?") { reflection = saved }
                                    .frame(minHeight: 44)
                                    .accessibilityFocused($takeawayFocused)
                                    .onAppear { takeawayFocused = true }
                                Button("Done") { self.savedID = nil }
                                    .frame(minHeight: 44)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding().glassCard(cornerRadius: Theme.Radius.card, tint: Theme.glassDimTint).padding(.horizontal)
                        }


                        // Right under the hero: a surf the Watch already recorded
                        // is the fastest log Peak can offer, and it goes stale.
                        UnloggedWorkoutCard(sessions: allSessions)

                        if activeSession == nil { heroCard }
                        if savedID == nil { BreakNotebookCard(sessions: allSessions) }
                        if !sessions.isEmpty {
                            GlassContainer(spacing: 12) {
                                VStack(alignment: .leading, spacing: 12) {
                                    recentHeader
                                    ForEach(sessions) { session in
                                        NavigationLink {
                                            SessionDetailView(session: session)
                                        } label: {
                                            SessionRowView(session: session, showsMediaPreviews: true)
                                                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                        }
                                        .buttonStyle(PressFeedbackButtonStyle())
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                        if let cachedMemory {
                            NavigationLink {
                                SessionDetailView(session: cachedMemory.session)
                            } label: {
                                OnThisDayCard(memory: cachedMemory)
                            }
                            .buttonStyle(PressFeedbackButtonStyle())
                            .padding(.horizontal)
                        }

                        if let cachedRecapYear {
                            NavigationLink {
                                YearInReviewView(initialYear: cachedRecapYear)
                            } label: {
                                YearInReviewPromptCard(year: cachedRecapYear)
                            }
                            .buttonStyle(PressFeedbackButtonStyle())
                            .padding(.horizontal)
                        }

                        // Health and backup sit with recents so compact iPhone
                        // can reach them without panning through Best Window's
                        // full-width chip scroller. Planning stays below.
                        HealthEntryCard()
                        BackupProtectionCard(sessions: allSessions)
                        BestWindowTodayCard(sessions: allSessions)
                    }
                    .padding(.vertical)
                    .readableContentWidth()
                    .opacity(showContent || reduceMotion ? 1 : 0)
                    .offset(y: showContent || reduceMotion ? 0 : 12)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: showContent)
                }
                .accessibilityIdentifier("log.scroll")
            }
            .navigationDestination(isPresented: $showsNotebook) { BreakNotebookView() }
            .navigationTitle("Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        quickLog.requestNewSession()
                    } label: {
                        Label("New Session", systemImage: "plus")
                    }
                }
            }
        }
        // Light impact when the primary "Log Session" action opens the editor,
        // matching the save/delete haptics elsewhere in the app.
        .sensoryFeedback(trigger: quickLog.showNewSession) { _, isPresented in
            isPresented ? .impact : nil
        }
        .sheet(item: $reflection, onDismiss: { savedID = nil }) { SurfReflectionView(session: $0) }
        .onReceive(NotificationCenter.default.publisher(for: .peakSessionDidSave)) { event in
            if let id = event.userInfo?["savedSessionID"] as? UUID {
                showsNotebook = false
                savedID = id
            }
        }
        .onAppear {
            showContent = true
            activeSession = ActiveSessionStore.loadActive()
            refreshMemories()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { activeSession = ActiveSessionStore.loadActive() }
        }
        .onChange(of: allSessions) { _, _ in
            refreshMemories()
        }
    }

    /// December only: the recap is a year-end ritual, and a "your 2026 in
    /// review" card in March would be reviewing a year that isn't over.
    private func refreshMemories() {
        cachedMemory = OnThisDayProvider.memories(sessions: allSessions, limit: 1).first

        let now = Date()
        let calendar = Calendar.current
        if calendar.component(.month, from: now) == 12 {
            let year = calendar.component(.year, from: now)
            cachedRecapYear = Set(allSessions.filter { calendar.component(.year, from: $0.date) == year }.map { calendar.startOfDay(for: $0.date) }).count >= 2
                ? year
                : nil
        } else {
            cachedRecapYear = nil
        }
    }

    private var recentHeader: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("Recent sessions")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("log.recent.title")
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if allSessions.contains(where: { $0.spot != nil }) {
                Button {
                    showsNotebook = true
                } label: {
                    HStack(spacing: 4) {
                        Text("By break")
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .layoutPriority(1)
                .accessibilityIdentifier("log.byBreak")
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            if activeSession != nil { sessionTimerControl }
            Button {
                quickLog.requestNewSession()
            } label: {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                            .font(.subheadline.weight(.semibold))
                        Text("Log a finished surf")
                            .font(.system(.title, design: .serif, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus")
                        .font(.headline.bold())
                        .frame(width: 40, height: 40)
                        .background(.white, in: Circle())
                        .foregroundStyle(Theme.ink)
                }
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: activeSession == nil ? 144 : 92, alignment: .bottomLeading)
                .foregroundStyle(.white)
                .background {
                    JournalCover()
                        .overlay(LinearGradient(colors: [.black.opacity(0.06), .black.opacity(0.81)],
                                                startPoint: .top, endPoint: .bottom))
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.section, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .accessibilityLabel("Log a finished surf")
            .accessibilityIdentifier("log.hero.cta")
            if activeSession == nil { sessionTimerControl }
        }
        .padding(.horizontal)
    }

    /// Start/end control for a session logged as it happens. Starting parks the
    /// state in the App Group (and raises the Live Activity); ending hands the
    /// record to `QuickLogCoordinator`, which opens the editor prefilled.
    @ViewBuilder
    private var sessionTimerControl: some View {
        if let activeSession {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "record.circle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(activeSession.spotName ?? "Session in progress")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        elapsedLabel(since: activeSession.startDate)
                    }
                    Spacer(minLength: 0)
                }

                Button {
                    endSession()
                } label: {
                    Label("End timer and review", systemImage: "stop.fill")
                        .font(.headline)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle()
                .accessibilityIdentifier("log.hero.end")
            }
        } else {
            Button {
                startSession()
            } label: {
                Label("Start a timer", systemImage: "timer")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.kelp)
            .accessibilityIdentifier("log.hero.start")
        }
    }

    /// A live counter in the app, a stable string under UI test — a ticking
    /// label would make every layout assertion on this screen a race.
    @ViewBuilder
    private func elapsedLabel(since startDate: Date) -> some View {
        if TestingDefaults.isUITest {
            Text("In progress")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
        } else {
            Text(timerInterval: startDate...Date.distantFuture, countsDown: false)
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .accessibilityLabel("Session running")
        }
    }

    /// Starts at the most recent session's spot — the recents-first default the
    /// rest of the app uses. The spot is still editable when the log opens.
    private func startSession() {
        let lastSpot = sessions.first?.spot
        let state = ActiveSessionState(
            spotKey: lastSpot?.key,
            spotName: lastSpot?.name,
            startDate: Date()
        )
        SessionActivityController.start(state)
        activeSession = state
    }

    private func endSession() {
        let record = SessionActivityController.end()
        activeSession = nil
        if let record {
            QuickLogCoordinator.shared.requestLog(for: record)
        }
    }

    // The mark ships in two forms — a foam mark for dark tiles and an ink mark
    // (LogoMarkLight) for light tiles — so the badge stays legible and on-brand
    // in both color schemes instead of a fixed near-black tile on white paper.

}

#Preview {
    LogView()
        .modelContainer(PreviewData.container)
}
