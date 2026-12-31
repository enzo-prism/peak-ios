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
    @Environment(\.dynamicTypeSize) private var typeSize
    /// New-session presentation goes through the shared coordinator so the app
    /// has exactly one presenter (`ContentView`); a second local sheet here
    /// could race a system-initiated request (Live Activity / Control Center)
    /// and silently drop its prefilled draft.
    private var quickLog: QuickLogCoordinator { .shared }
    private var activeSession: ActiveSessionState? { quickLog.activeSession }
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
                        // Recovery and plan observers stay mounted when empty.
                        // Only visible cards add space before the log action.
                        VStack(alignment: .leading, spacing: 0) {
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
                                .padding(.bottom, Theme.Spacing.m)
                            }
                            DraftRecoveryCard()
                            if activeSession != nil { heroCard.padding(.bottom, Theme.Spacing.l) }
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
                                .padding()
                                .glassCard(cornerRadius: Theme.Radius.card, tint: Theme.glassDimTint)
                                .padding(.horizontal)
                                .padding(.bottom, Theme.Spacing.l)
                            }

                            // Right under the hero: a surf the Watch already recorded
                            // is the fastest log Peak can offer, and it goes stale.
                            UnloggedWorkoutCard(sessions: allSessions)

                            if activeSession == nil { heroCard }
                        }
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
                }
                .accessibilityIdentifier("log.scroll")
            }
            .navigationDestination(isPresented: $showsNotebook) { BreakNotebookView() }
            .navigationTitle("Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SiriShortcutsView()
                    } label: {
                        Label("Siri & Shortcuts", systemImage: "waveform")
                    }
                    .accessibilityIdentifier("log.shortcuts")
                }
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
            refreshMemories()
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
        VStack(alignment: .leading, spacing: 12) {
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
            if activeSession == nil {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                let recent = BreakHistory.entries(in: sessions)
                GlassContainer(spacing: 10) {
                    layout {
                        sessionTimerControl
                        if !recent.isEmpty {
                            Menu {
                                Section("Recent breaks") {
                                    ForEach(recent) { entry in
                                        Button(entry.spot.name) {
                                            quickLog.requestLog(prefill: BreakHistory.draft(at: entry.spot))
                                        }
                                    }
                                }
                                Button {
                                    showsNotebook = true
                                } label: {
                                    Label("All visited breaks", systemImage: "book")
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Label("Log at", systemImage: "mappin.and.ellipse")
                                    Image(systemName: "chevron.down").font(.caption.bold())
                                }
                                .frame(maxWidth: .infinity, minHeight: 32)
                            }
                            .glassButtonStyle()
                            .accessibilityLabel("Log at a recent break")
                            .accessibilityIdentifier("log.recentBreaks")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .controlSize(.large)
                }
            }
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
                    Image(systemName: "water.waves")
                        .font(.title2)
                        .foregroundStyle(Theme.kelp)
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
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .glassButtonStyle(prominent: true)
            .accessibilityIdentifier("log.hero.start")
        }
    }

    /// A live counter in the app, a stable string under UI test — a ticking
    /// label would make every layout assertion on this screen a race.
    @ViewBuilder
    private func elapsedLabel(since startDate: Date) -> some View {
        if TestingDefaults.isUITest {
            Text("In progress")
                .font(.title2.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
        } else {
            Text(timerInterval: min(startDate, .now)...Date.distantFuture, countsDown: false)
                .font(.title.monospacedDigit().weight(.medium))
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
        quickLog.drainPendingLogFromStore()
    }

    private func endSession() {
        SessionActivityController.end()
        quickLog.drainPendingLogFromStore()
    }
}

#Preview {
    LogView()
        .modelContainer(PreviewData.container)
}
