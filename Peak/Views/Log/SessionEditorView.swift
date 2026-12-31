import PhotosUI
#if canImport(JournalingSuggestions)
import JournalingSuggestions
#endif
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum SessionEditorMode {
    case new
    case edit(SurfSession)

    var title: String {
        switch self {
        case .new:
            return "Log Session"
        case .edit:
            return "Edit Session"
        }
    }
}

struct SessionEditorView: View {
    private enum FocusField: Hashable {
        case spot
        case notes
    }

    /// Scroll targets for the quick-log card's shortcuts into the sections below.
    private enum EditorAnchor: Hashable {
        case details
        case gear
    }

    /// Identifies + carries the data needed to present the crop sheet for one media item.
    private struct CropTarget: Identifiable {
        let id: UUID
        let imageData: Data?
        let isVideo: Bool
        let initialCrop: CGRect
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \Spot.name) private var spots: [Spot]
    @Query(sort: \Gear.name) private var gear: [Gear]
    @Query(sort: \Buddy.name) private var buddies: [Buddy]
    // Unbounded on purpose: refreshUsageSnapshots() aggregates usage across ALL
    // sessions, so a fetch limit would skew the recents-first ordering. Prefetching
    // the relationships the aggregation walks avoids one SwiftData fault (SQLite
    // round trip) per relationship per row while the sheet is presenting.
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot, \.gear, \.buddies]))
    private var sessions: [SurfSession]

    let mode: SessionEditorMode
    @State private var draft: SessionDraft
    @State private var newGearName = ""
    @State private var newGearKind: GearKind = .board
    @State private var newBuddyName = ""
    @State private var showSpotEditor = false
    @State private var showSpotAlert = false
    @State private var spotAlertMessage = ""
    @State private var selectedMediaItems: [PhotosPickerItem] = []
    @State private var mediaTransferTask: Task<Void, Never>?
    @State private var mediaTransferGeneration = UUID()
    @State private var isTransferringMedia = false
    @State private var draftAutosave = SessionDraftAutosave()
    @State private var didDiscard = false
    @State private var didKeepDraft = false
    @State private var recoveryActionLabel: String?
    @State private var draftSaveWarning: String?
    @State private var showMediaAlert = false
    @State private var mediaAlertMessage = ""
    @State private var isFetchingConditions = false
    @State private var surfConditionsNotice: SurfConditionsNotice?
    @State private var showSurfConditionsOverwriteAlert = false
    @State private var conditionsSourceDetails: SurfConditionsSourceDetails?
    @State private var didSave = false
    @State private var showVoiceLog = false
    @State private var dismissAfterMediaAlert = false
    // Progressive disclosure: each optional section is collapsed for a focused first paint and
    // revealed on demand. See init for how the initial state is seeded.
    @State private var showDetails: Bool
    @State private var showGear: Bool
    @State private var showBuddies: Bool
    @State private var showMedia: Bool
    @State private var showNotes: Bool
    // The quick-log card (time, spot, gear, rating) needs the full height to be one glance, so the
    // sheet opens large; medium stays available as a peek, and focusing a field grows it back.
    @State private var sheetDetent: PresentationDetent
    /// What the draft looked like once it was ready for the surfer — after history
    /// defaults landed. Cancel only asks before discarding when the draft moved off it.
    @State private var baselineSignature: SessionDraft.ChangeSignature?
    @State private var showDiscardConfirmation = false
    @State private var scrollTarget: EditorAnchor?
    @State private var croppingItem: CropTarget?
    @State private var showArrange = false
    @State private var breakHistory: [PersistentIdentifier: BreakHistory] = [:]
    @State private var spotSnapshots: [String: UsageSnapshot] = [:]
    @State private var gearSnapshots: [String: UsageSnapshot] = [:]
    @State private var buddySnapshots: [String: UsageSnapshot] = [:]
    @FocusState private var focusedField: FocusField?
    @StateObject private var keyboardObserver = KeyboardObserver()

    /// `prefill` seeds a `.new` editor with values Peak already knows — a session
    /// ended from the Live Activity or the in-app timer, or an Apple Watch surf,
    /// both of which arrive with real start/end times. A blank new draft is being
    /// logged just after the surf, so its end is anchored to now. Either way the
    /// setup (spot, gear) is then filled from history on appear. Defaulted so
    /// every existing call site is unchanged.
    init(mode: SessionEditorMode, prefill: SessionDraft? = nil) {
        self.mode = mode

        let initialDraft: SessionDraft
        switch mode {
        case .new:
            if let prefill {
                initialDraft = prefill
            } else {
                var blank = SessionDraft()
                blank.isAnchoredToNow = true
                initialDraft = blank
            }
        case .edit(let session):
            initialDraft = SessionDraft(session: session)
        }
        _draft = State(initialValue: initialDraft)

        // Optional sections start collapsed so a new session asks for essentially one thing (a spot).
        // Under UI tests every section is force-expanded so the test identifiers stay scroll-reachable
        // without tapping disclosure headers. When editing, only the sections that already have data
        // open, so nothing the user previously entered is hidden behind a collapsed header.
        let forceOpen = TestingDefaults.isUITest && !TestingDefaults.isAdCapture
        _showDetails = State(initialValue: forceOpen || initialDraft.hasSurfConditions || initialDraft.durationMinutes > 0)
        _showGear = State(initialValue: forceOpen || !initialDraft.selectedGear.isEmpty)
        _showBuddies = State(initialValue: forceOpen || !initialDraft.selectedBuddies.isEmpty)
        _showMedia = State(initialValue: forceOpen || !initialDraft.mediaItems.isEmpty)
        _showNotes = State(initialValue: forceOpen || initialDraft.notes.trimmedNonEmpty != nil)

        _sheetDetent = State(initialValue: .large)
    }

    private var isNewSession: Bool {
        if case .new = mode { return true }
        return false
    }

    private var hasUnsavedChanges: Bool {
        guard let baselineSignature else { return false }
        return draft.changeSignature != baselineSignature
    }

    /// Runs once, when the sheet first appears: a new draft takes its setup from
    /// history, then the baseline is captured so those guesses don't count as
    /// "changes" the surfer would lose.
    private func prepareDraftIfNeeded() {
        guard baselineSignature == nil else { return }
        if isNewSession {
            QuickLogDefaults.apply(to: &draft, sessions: sessions)
        }
        baselineSignature = draft.changeSignature
    }

    private func cancelTapped() {
        if hasUnsavedChanges {
            showDiscardConfirmation = true
        } else if isNewSession && (draft.isRecoveredDraft || draftAutosave.ownsRecovery) {
            finishRecoveryDecision(keeping: true)
        } else {
            dismiss()
        }
    }

    private var sheetDetents: Set<PresentationDetent> {
        [.large]
    }

    /// Usage aggregations are O(sessions × relationships); compute them once when the editor
    /// appears (or sessions change) instead of on every keystroke/slider tick in `body`.
    private func refreshUsageSnapshots() {
        if isNewSession {
            breakHistory = Dictionary(uniqueKeysWithValues: BreakHistory.entries(in: sessions).map { ($0.id, $0) })
        }
        spotSnapshots = UsageMetricsCalculator.spotSnapshots(sessions: sessions)
        gearSnapshots = UsageMetricsCalculator.gearSnapshots(sessions: sessions)
        buddySnapshots = UsageMetricsCalculator.buddySnapshots(sessions: sessions)
    }

    var body: some View {
        NavigationStack {
            editorScrollContainer
                .navigationTitle(typeSize.isAccessibilitySize ? (isNewSession ? "Log" : "Edit") : mode.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if !typeSize.isAccessibilitySize { cancelButton }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if #available(iOS 26.0, *) {
                            Button("Speak your surf", systemImage: "mic") { showVoiceLog = true }
                                .accessibilityIdentifier("session.editor.voice")
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if !typeSize.isAccessibilitySize {
                            saveButton
                                .glassButtonStyle(prominent: true)
                                .tint(Theme.accent)
                        }
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    saveButton.frame(maxWidth: .infinity, minHeight: 44).glassButtonStyle(prominent: true)
                    cancelButton.frame(maxWidth: .infinity, minHeight: 44).glassButtonStyle()
                }
                .padding(12)
                .background(.regularMaterial)
            }
        }
        .disabled(recoveryActionLabel != nil)
        .overlay {
            if let recoveryActionLabel {
                ProgressView(recoveryActionLabel).padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .tint(Theme.textPrimary)
        // A swipe-down would drop typed notes and picked photos without a word;
        // once there is something to lose, only Cancel (which asks) closes the sheet.
        .interactiveDismissDisabled(hasUnsavedChanges || recoveryActionLabel != nil)
        .presentationDetents(sheetDetents, selection: $sheetDetent)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
        .sheet(isPresented: $showSpotEditor) {
            SpotEditorView(
                mode: .new,
                suggestedName: draft.spotName
            ) { spot in
                draft.selectSpot(spot)
            }
        }
        .sheet(item: $conditionsSourceDetails) { details in
            SurfConditionsSourceView(details: details)
        }
        .sheet(item: $croppingItem) { target in
            MediaCropView(
                imageData: target.imageData,
                isVideo: target.isVideo,
                initialCrop: target.initialCrop
            ) { rect in
                draft.setCrop(rect, for: target.id)
            }
        }
        .sheet(isPresented: $showArrange) {
            MediaArrangeView(items: $draft.mediaItems)
        }
        .sheet(isPresented: $showVoiceLog) {
            if #available(iOS 26.0, *) {
                VoiceLogSheet(spots: spots, gear: gear) { fields in
                    if let spot = fields.spot { draft.selectSpot(spot) }
                    if !fields.gear.isEmpty { draft.selectedGear = fields.gear; draft.gearIsSuggested = false }
                    if let duration = fields.durationMinutes { draft.setDuration(duration) }
                    if let rating = fields.rating { draft.rating = rating }
                    draft.notes = [draft.notes.trimmedNonEmpty, fields.transcript.trimmedNonEmpty].compactMap { $0 }.joined(separator: "\n")
                }
            }
        }
        .alert("Spot Required", isPresented: $showSpotAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(spotAlertMessage)
        }
        .alert("Session and Media", isPresented: $showMediaAlert) {
            Button("OK", role: .cancel) {
                if dismissAfterMediaAlert {
                    dismissAfterMediaAlert = false
                    dismiss()
                }
            }
        } message: {
            Text(mediaAlertMessage)
        }
        .confirmationDialog("Replace conditions?", isPresented: $showSurfConditionsOverwriteAlert, titleVisibility: .visible) {
            Button("Replace", role: .destructive) {
                fetchSurfConditions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This updates wind and modeled conditions. The wave size you observed stays as you entered it.")
        }
        .onChange(of: selectedMediaItems) { _, newValue in
            handleMediaSelection(newValue)
        }
        .onDisappear {
            mediaTransferTask?.cancel()
            mediaTransferGeneration = UUID()
            if isNewSession && !didSave && !didDiscard && !didKeepDraft && TestingDefaults.canPersistSessionDrafts {
                // Recovery owns its own video copies before temporary picker
                // files are retired. Never race cleanup against the copy.
                persistDraft(immediately: true, retiringMedia: true)
            } else if !didSave {
                cleanupPendingMedia()
            }
        }
        .sensoryFeedback(.success, trigger: didSave)
        .onAppear {
            refreshUsageSnapshots()
            prepareDraftIfNeeded()
        }
        .onChange(of: sessions) { _, _ in
            refreshUsageSnapshots()
        }
        .onChange(of: draft.selectedSpot?.persistentModelID) { _, _ in
            QuickLogDefaults.spotDidChange(in: &draft, sessions: sessions)
        }
        .onChange(of: draft.changeSignature) { _, _ in persistDraft() }
        .onChange(of: isTransferringMedia) { _, active in
            if !active { persistDraft(immediately: true) }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { persistDraft(immediately: true) } }
    }

    private var cancelButton: some View {
        Button("Cancel") {
            cancelTapped()
        }
        // Anchored here so iPad shows the choice as a popover from Cancel.
        .confirmationDialog(
            isNewSession ? "Discard this session?" : "Discard your changes?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button(isNewSession ? "Discard Session" : "Discard Changes", role: .destructive) {
                finishRecoveryDecision(keeping: false)
            }
            if isNewSession {
                Button("Keep Draft for Later") { finishRecoveryDecision(keeping: true) }
            }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var saveButton: some View {
        Button("Save") { saveSession() }
            .font(.body.weight(.semibold))
            .disabled(!canSaveSession || isTransferringMedia)
            .accessibilityHint(canSaveSession ? "" : "Enter or pick a spot to enable saving")
    }

    private var editorScrollContainer: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollViewReader { proxy in
                editorScrollContent(proxy: proxy)
            }
        }
    }

    @ViewBuilder
    private func editorScrollContent(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                primarySpotCard
                if isTransferringMedia { ProgressView("Adding media…").accessibilityIdentifier("session.editor.mediaProgress") }
                if let draftSaveWarning {
                    Text(draftSaveWarning).font(.caption).foregroundStyle(Theme.textSecondary)
                }

                optionalDivider

                editorDisclosureSection("Details", isExpanded: $showDetails) {
                    detailsBody
                }
                .id(EditorAnchor.details)

                editorDisclosureSection("Gear", isExpanded: $showGear) {
                    gearBody
                }
                .id(EditorAnchor.gear)

                editorDisclosureSection("Buddies", isExpanded: $showBuddies) {
                    buddiesBody
                }

                editorDisclosureSection("Media", isExpanded: $showMedia) {
                    mediaBody
                }

                editorDisclosureSection("Notes", isExpanded: $showNotes) {
                    notesBody
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 16)
        }
        // Identify the ScrollView itself (NOT its content) so the id is not inherited by — and does
        // not clobber — the child field/slider identifiers.
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("session.editor.scroll")
        // SwiftUI already reserves the keyboard's safe area. Adding its full
        // height again leaves a tiny viewport and scrolls Notes under the bar.
        .onChange(of: focusedField) { _, newValue in
            // Grow the sheet to full height as soon as the user starts entering text so the
            // keyboard never covers the field being edited or the spot chips above it.
            if newValue != nil, sheetDetent != .large {
                sheetDetent = .large
            }
            guard newValue == .notes else { return }
            DispatchQueue.main.async {
                proxy.scrollTo(FocusField.notes, anchor: .bottom)
            }
        }
        .onChange(of: keyboardObserver.height) { _, height in
            guard height > 0, focusedField == .notes else { return }
            DispatchQueue.main.async {
                proxy.scrollTo(FocusField.notes, anchor: .bottom)
            }
        }
        .onChange(of: scrollTarget) { _, target in
            guard let target else { return }
            // Next run loop: the section has just been told to expand, so let it
            // lay out before scrolling to its top.
            DispatchQueue.main.async {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    proxy.scrollTo(target, anchor: .top)
                }
                scrollTarget = nil
            }
        }
    }

    /// Expands a collapsed section and brings it into view.
    private func reveal(_ anchor: EditorAnchor) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            switch anchor {
            case .details: showDetails = true
            case .gear: showGear = true
            }
        }
        scrollTarget = anchor
    }

    // MARK: - Primary (always-visible) quick-log card

    /// Everything a typical repeat log needs, in one glance: when and how long,
    /// where, what you rode, and how it was. Spot and gear arrive filled from
    /// history (`QuickLogDefaults`) and a blank draft ends "now", so the usual
    /// log is a duration chip, a star, and Save. Only the spot is required;
    /// everything below the card stays in collapsed disclosures.
    private var primarySpotCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            spotField
            whenField

            gearSummary
            if let spot = draft.selectedSpot, let history = breakHistory[spot.persistentModelID] {
                DisclosureGroup("Last time at \(spot.name)") {
                    SurfRecallView(session: history.latest, expanded: true)
                    if let note = history.earlierTakeaway {
                        Divider()
                        Text("Earlier next-time note").font(.subheadline.weight(.semibold))
                        SurfRecallView(session: note, expanded: true)
                    }
                }
                .id(history.id)
            }

            VStack(alignment: .leading, spacing: 4) {
                fieldLabel("RATING")
                ratingBody
            }

            if isNewSession, draft.selectedGear.isEmpty, let lastSession = sessions.first, hasSetupToCopy(lastSession) {
                Button {
                    applySameSetup(from: lastSession)
                } label: {
                    Label("Same setup as last session", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: false)
                .accessibilityHint("Uses the spot, gear and buddies from your last session")
                .accessibilityIdentifier("session.editor.useLastSession")
            }
        }
        .padding(16)
        .glassCard(cornerRadius: Theme.Radius.section)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textMuted)
    }

    /// Start time plus "time in water" chips. On a blank draft the end is pinned
    /// to now, so a chip walks the start back; the range caption says exactly
    /// what will be saved.
    private var whenField: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("WHEN")
            DatePicker(
                "When",
                selection: startDateBinding,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .tint(Theme.textPrimary)
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .glassInput()
            .accessibilityIdentifier("session.editor.date")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(QuickLogDefaults.durationPresets, id: \.self) { minutes in
                        SelectableChip(
                            label: SessionDurationFormatter.string(from: minutes),
                            systemImage: nil,
                            isSelected: draft.durationMinutes == minutes
                        ) {
                            draft.setDuration(draft.durationMinutes == minutes ? 0 : minutes)
                        }
                        .accessibilityLabel(durationAccessibilityLabel(minutes))
                        .accessibilityIdentifier("session.editor.duration.preset.\(minutes)")
                    }
                    SelectableChip(
                        label: hasCustomDuration ? durationLabel : "Other",
                        systemImage: hasCustomDuration ? nil : "slider.horizontal.3",
                        isSelected: hasCustomDuration
                    ) {
                        reveal(.details)
                    }
                    .accessibilityLabel(hasCustomDuration ? durationAccessibilityLabel(draft.durationMinutes) : "Other duration")
                    .accessibilityHint("Opens the duration slider")
                    .accessibilityIdentifier("session.editor.duration.other")
                }
                .padding(.vertical, 4)
            }
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Time in water")

            Text(timeInWaterCaption)
                .font(.caption)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("session.editor.timeCaption")
        }
    }

    private var spotField: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                fieldLabel("SPOT")
                HStack(spacing: 8) {
                    TextField(
                        "Spot",
                        text: $draft.spotName,
                        prompt: Text("Search or add a break").foregroundStyle(Theme.textMuted)
                    )
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.words)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("session.editor.spot")
                        .focused($focusedField, equals: .spot)
                        .submitLabel(.done)
                        .onSubmit {
                            focusedField = nil
                        }
                        .onChange(of: draft.spotName) { _, newValue in
                            let exactKey = newValue.trimmedNonEmpty.map(Spot.makeKey(from:))
                            if let selected = draft.selectedSpot, selected.key != exactKey {
                                draft.selectedSpot = nil
                            }
                            if draft.selectedSpot == nil,
                               let exactKey,
                               let exactSpot = spots.first(where: { $0.key == exactKey }) {
                                draft.selectedSpot = exactSpot
                            }
                        }
                    // The spot now usually arrives filled in; searching for a
                    // different one shouldn't start with deleting it by hand.
                    if !draft.spotName.isEmpty {
                        Button {
                            draft.spotName = ""
                            focusedField = .spot
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.textMuted)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear spot")
                        .accessibilityIdentifier("session.editor.spot.clear")
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, draft.spotName.isEmpty ? 12 : 0)
                .frame(minHeight: 44)
                .glassInput()
            }

            if !filteredSpots.isEmpty {
                // Plain horizontal scroll of glass chips. A GlassEffectContainer here defeated the
                // ScrollView's clipping, letting the chips' glass spill past the card to the screen
                // edge; the chips already carry their own `glassCapsule`, so no container is needed.
                // `.clipped()` guarantees the row never escapes the section card's content bounds.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filteredSpots) { spot in
                            SelectableChip(
                                label: spotChipLabel(spot),
                                systemImage: "mappin",
                                isSelected: draft.selectedSpot?.persistentModelID == spot.persistentModelID
                            ) {
                                draft.selectSpot(spot)
                                // Picking a suggestion finishes the field, so the
                                // keyboard should go with it. Leaving it up hides
                                // the lower half of the form — including the wave
                                // stats — behind a keyboard the surfer no longer
                                // has any reason to use.
                                focusedField = nil
                            }
                            .frame(maxWidth: 220, alignment: .leading)
                            // VoiceOver reads the visual "Trestles • 12x" as
                            // "Trestles bullet twelve x"; give it real words.
                            .accessibilityLabel(spotChipAccessibilityLabel(spot))
                            .accessibilityIdentifier("session.editor.spotSuggestion.\(spot.key)")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .clipped()
            } else if !spots.isEmpty {
                Text("No matching spots. Add a surf break.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 18, tint: Theme.glassDimTint, isInteractive: false)
            } else {
                Text("No spots saved yet. Add your first surf break.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 18, tint: Theme.glassDimTint, isInteractive: false)
            }

            if draft.selectedSpot == nil {
                Text(canSaveSession ? "Save will add “\(draft.spotName.trimmingCharacters(in: .whitespacesAndNewlines))” to your spots. A location pin is optional." : "Enter or pick a spot to save this session.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("session.editor.readinessHint")
            }

            Button {
                addSpotTapped()
            } label: {
                Label("Add Surf Break", systemImage: "mappin.and.ellipse")
                    .frame(maxWidth: .infinity)
            }
            .glassButtonStyle(prominent: false)
            .disabled(isSpotLimitReached)

            if isSpotLimitReached {
                Text("You can save up to \(Spot.maxCount) surf breaks.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
            }
        }
    }

    /// The selected gear, visible without opening the Gear section — a guessed
    /// setup must never ride along unseen. Tapping jumps to the full picker.
    private var gearSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("GEAR")
            Button {
                reveal(.gear)
            } label: {
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(gearSummaryText)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(draft.selectedGear.isEmpty ? "Add gear" : "Change gear")
                                .font(.subheadline.weight(.semibold))
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: GearKind.board.systemImage)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .accessibilityHidden(true)
                            Text(gearSummaryText)
                                .font(.subheadline)
                                .foregroundStyle(draft.selectedGear.isEmpty ? Theme.textMuted : Theme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(draft.selectedGear.isEmpty ? "Add" : "Change")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .glassInput()
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draft.selectedGear.isEmpty ? "Gear, none selected" : "Gear, \(gearSummaryText)")
            .accessibilityHint(draft.selectedGear.isEmpty ? "Opens the gear picker" : "Opens the gear picker to change it")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("session.editor.gearSummary")

            if draft.gearIsSuggested, !draft.omittedBoardNames.isEmpty {
                Text("You wanted to try a different board here. Left out \(draft.omittedBoardNames.joined(separator: ", ")).")
                    .font(.subheadline)
                    .foregroundStyle(Theme.kelp)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("session.editor.boardFeedback")
            }
            if draft.gearIsSuggested, let id = draft.setupSourceID,
               let source = sessions.first(where: { $0.persistentModelID == id }) {
                Text("From your \(source.date.formatted(date: .abbreviated, time: .omitted)) surf. Archived gear stays out.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .accessibilityIdentifier("session.editor.repeatedSetup")
            } else if draft.gearIsSuggested, !draft.selectedGear.isEmpty {
                Text("Suggested from your last setup here.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .accessibilityIdentifier("session.editor.gearSuggestionHint")
            }
        }
    }

    private var gearSummaryText: String {
        guard !draft.selectedGear.isEmpty else { return "No gear" }
        // Boards first, then wetsuits, fins… — the order the Gear section uses.
        let order = Dictionary(uniqueKeysWithValues: GearKind.allCases.enumerated().map { ($1, $0) })
        return draft.selectedGear
            .sorted { (order[$0.kind] ?? 0, $0.name) < (order[$1.kind] ?? 0, $1.name) }
            .map(\.name)
            .joined(separator: ", ")
    }

    private var startDateBinding: Binding<Date> {
        Binding(
            get: { draft.date },
            set: { draft.setStartDate($0) }
        )
    }

    private var hasCustomDuration: Bool {
        draft.durationMinutes > 0 && !QuickLogDefaults.durationPresets.contains(draft.durationMinutes)
    }

    private var timeInWaterCaption: String {
        guard let end = draft.endDate else {
            return draft.isAnchoredToNow
                ? "How long were you out? Peak counts back from now."
                : "Add how long you were out."
        }
        let range = (draft.date..<end).formatted(.interval.hour().minute())
        return draft.isAnchoredToNow ? "In the water \(range), ending now." : "In the water \(range)."
    }

    private func durationAccessibilityLabel(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if remainder > 0 { parts.append("\(remainder) minutes") }
        return parts.joined(separator: " ")
    }

    private func hasSetupToCopy(_ session: SurfSession) -> Bool {
        session.spot != nil || !session.gear.isEmpty || !session.buddies.isEmpty
    }

    private func applySameSetup(from session: SurfSession) {
        QuickLogDefaults.applySameSetup(from: session, to: &draft)
        focusedField = nil
        // Buddies live in a collapsed section; show what was just filled in.
        if !draft.selectedBuddies.isEmpty {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                showBuddies = true
            }
        }
    }

    private var optionalDivider: some View {
        HStack(spacing: 12) {
            Text("OPTIONAL — ADD DETAILS")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textMuted)
            Rectangle()
                .fill(Theme.textMuted.opacity(0.25))
                .frame(height: 1)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Optional details")
    }

    /// Collapsible section mirroring `SessionDetailView.detailDisclosureSection` so the editor and
    /// the detail view share one disclosure look. The binding animates unless Reduce Motion is on.
    @ViewBuilder
    private func editorDisclosureSection<Content: View>(
        _ title: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder _ content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup(isExpanded: isExpanded.animation(reduceMotion ? nil : .easeInOut(duration: 0.25))) {
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(.top, 8)
        } label: {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textMuted)
        }
        .tint(Theme.textPrimary)
        .padding(16)
        .glassCard(cornerRadius: 24, tint: Theme.glassDimTint)
    }

    // MARK: - Disclosure section bodies

    /// Fine-grained duration + surf conditions. The common durations are chips in the quick-log card;
    /// this slider is the "Other" path and sits first so it stays scroll-reachable.
    private var detailsBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Duration")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(durationLabel)
                        .font(.caption)
                        .foregroundStyle(Theme.textMuted)
                }
                // Range/step come from the model so the control and
                // SurfSession.normalizedDuration can never disagree. It stays a
                // Slider (UI tests address it via app.sliders) and the label
                // above always shows the exact snapped value.
                Slider(
                    value: durationBinding,
                    in: 0...Double(SurfSession.maxDurationMinutes),
                    step: Double(SurfSession.durationStepMinutes)
                )
                    .tint(Theme.textPrimary)
                    .accessibilityIdentifier("session.editor.duration")
                    .accessibilityLabel("Duration")
                    .accessibilityValue(durationLabel)
            }
            .padding(12)
            .glassInput()

            VStack(alignment: .leading, spacing: 8) {
                if let notice = surfConditionsNotice {
                    surfConditionsNoticeView(notice)
                }

                Button {
                    autoFillConditionsTapped()
                } label: {
                    HStack(spacing: 8) {
                        if isFetchingConditions {
                            ProgressView()
                                .tint(Theme.textPrimary)
                        }
                        Text(isFetchingConditions ? "Fetching Conditions..." : "Auto-fill Conditions")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("session.editor.autoFillConditions")
                .glassButtonStyle(prominent: false)
                .disabled(isFetchingConditions)
                .peakTip(AutoFillConditionsTip())

                Text(conditionsHintText)
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
            }

            // Wind and wave height are small named sets, not continuous ranges,
            // so a menu picker (HIG: pickers for a fixed set of options) reads the
            // labels directly and avoids a slider's "drag to the right value" fuzz.
            HStack {
                Text("Wind")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 12)
                Picker("Wind", selection: $draft.windCondition) {
                    Text("Not set").tag(WindCondition?.none)
                    ForEach(WindCondition.allCases) { condition in
                        Text(condition.label).tag(WindCondition?.some(condition))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(Theme.textPrimary)
                .accessibilityIdentifier("session.editor.wind")
                .accessibilityValue(windLabel)
            }
            .padding(12)
            .glassInput()

            HStack {
                Text("Size you saw")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 12)
                Picker("Size you saw", selection: Binding(get: {
                    draft.observedSizeConfirmed == true || (draft.waveHeightMeters == nil && draft.conditionsSource == nil && draft.conditionsFetchedAt == nil) ? draft.waveHeight : nil
                }, set: { draft.waveHeight = $0; draft.observedSizeConfirmed = $0 != nil })) {
                    Text("Not set").tag(WaveHeight?.none)
                    ForEach(WaveHeight.allCases) { height in
                        Text(height.label).tag(WaveHeight?.some(height))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(Theme.textPrimary)
                .accessibilityIdentifier("session.editor.waveHeight")
                .accessibilityValue(waveHeightLabel)
            }
            .padding(12)
            .glassInput()

            // Wave stats last in Details: they are the most optional thing on the
            // screen (most sessions have none) and the block is tall.
            VStack(alignment: .leading, spacing: 10) {
                Text("Wave stats")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                WaveStatsEditor(draft: $draft)
            }
        }
    }

    /// Gear: the chip grid leads (tap to select what you already own); creating new gear is demoted
    /// below it so the common case (reusing gear) is the prominent one.
    private var gearBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !availableGear.isEmpty {
                GlassContainer(spacing: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(GearKind.allCases) { kind in
                            let items = sortedGear(for: kind)
                            if !items.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(kind.label.uppercased())
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.textMuted)

                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                                        ForEach(items) { item in
                                            SelectableChip(
                                                label: gearChipLabel(item),
                                                systemImage: item.kind.systemImage,
                                                isSelected: draft.selectedGear.contains(where: { $0.persistentModelID == item.persistentModelID })
                                            ) {
                                                draft.toggleGear(item)
                                            }
                                            // Spell out the "• 12x • Jun 5" shorthand for VoiceOver.
                                            .accessibilityLabel(gearChipAccessibilityLabel(item))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                Text("Tap a board, wetsuit, or fin you used. Add new gear below.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                TextField(
                    "Add gear",
                    text: $newGearName,
                    prompt: Text("Add gear").foregroundStyle(Theme.textMuted)
                )
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("session.editor.gear")
                Picker("Type", selection: $newGearKind) {
                    ForEach(GearKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.textPrimary)
                .foregroundStyle(Theme.textPrimary)
            }
            .padding(12)
            .glassInput()

            Button("Add Gear") {
                addGear()
            }
            .frame(maxWidth: .infinity)
            .glassButtonStyle(prominent: false)
            .disabled(newGearName.trimmedNonEmpty == nil)

        }
    }

    /// Buddies: existing buddies lead; adding a new one is demoted below the grid.
    private var buddiesBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !buddies.isEmpty {
                GlassContainer(spacing: 10) {
                    let columns = [GridItem(.adaptive(minimum: 120), spacing: 8)]
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(sortedBuddies) { buddy in
                            SelectableChip(
                                label: buddy.name,
                                systemImage: "person",
                                isSelected: draft.selectedBuddies.contains(where: { $0.persistentModelID == buddy.persistentModelID })
                            ) {
                                draft.toggleBuddy(buddy)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            HStack(spacing: 12) {
                TextField(
                    "Add buddy",
                    text: $newBuddyName,
                    prompt: Text("Add buddy").foregroundStyle(Theme.textMuted)
                )
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("session.editor.buddy")
                Button("Add") {
                    addBuddy()
                }
                .glassButtonStyle(prominent: false)
                .disabled(newBuddyName.trimmedNonEmpty == nil)
                .accessibilityIdentifier("session.editor.buddy.add")
            }
            .padding(12)
            .glassInput()
        }
    }

    private var ratingBody: some View {
        RatingPickerView(rating: $draft.rating)
            .accessibilityIdentifier("session.editor.rating")
    }

    private var mediaBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if draft.mediaItems.isEmpty {
                Text("Add photos or videos from your library.")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 18, tint: Theme.glassDimTint, isInteractive: false)
            } else {
                let columns = [GridItem(.adaptive(minimum: 110), spacing: 12)]
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(draft.mediaItems) { item in
                        ZStack(alignment: .topTrailing) {
                            Button {
                                openCropper(for: item)
                            } label: {
                                SessionMediaThumbnailView(
                                    imageData: item.thumbnailData ?? item.photoData,
                                    isVideo: item.kind == .video,
                                    crop: item.cropRect
                                )
                                .frame(height: 110)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .glassCard(cornerRadius: 16, tint: Theme.glassDimTint, isInteractive: false)
                                .overlay(alignment: .bottomLeading) {
                                    Image(systemName: "crop")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.foam)
                                        .padding(6)
                                        .background(Color.black.opacity(0.5), in: Circle())
                                        .padding(6)
                                }
                            }
                            .buttonStyle(PressFeedbackButtonStyle())
                            .accessibilityLabel(item.kind == .video ? "Crop video preview" : "Crop photo preview")
                            .accessibilityIdentifier("session.editor.media.crop")

                            Button {
                                removeMediaItem(item)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Theme.foam)
                                    .padding(6)
                                    .background(Color.black.opacity(0.5), in: Circle())
                                    // 44pt minimum hit target (HIG: controls) around
                                    // the small visible badge.
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(PressFeedbackButtonStyle())
                            .accessibilityLabel("Remove media")
                            .accessibilityIdentifier("session.editor.media.remove")
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                PhotosPicker(
                    selection: $selectedMediaItems,
                    matching: .any(of: [.images, .videos])
                ) {
                    Label("Add Photos or Videos", systemImage: "photo.on.rectangle.angled")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: false)

                if draft.mediaItems.count > 1 {
                    Button {
                        showArrange = true
                    } label: {
                        Label("Arrange", systemImage: "arrow.up.arrow.down")
                    }
                    .glassButtonStyle(prominent: false)
                    .accessibilityIdentifier("session.media.arrange")
                }
            }
            #if canImport(JournalingSuggestions)
            if #available(iOS 17.2, *), UIDevice.current.userInterfaceIdiom == .phone {
                JournalingSuggestionsPicker("Choose a Surf Memory") { suggestion in
                    await importMemoryPhotos(suggestion)
                }
                .glassButtonStyle(prominent: false)
                .disabled(isTransferringMedia)
                Text("Apple shares only the suggestion you choose. Its photos are added to this draft for review; nothing is logged automatically.")
                    .font(.caption).foregroundStyle(Theme.textMuted)
            }
            #endif
        }
    }

    private func openCropper(for item: SessionMediaDraftItem) {
        // Photos frame against the full image; videos frame the poster thumbnail (the only still).
        let source = item.kind == .video ? item.thumbnailData : (item.photoData ?? item.thumbnailData)
        croppingItem = CropTarget(
            id: item.id,
            imageData: source,
            isVideo: item.kind == .video,
            initialCrop: item.cropRect
        )
    }

    private var notesBody: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $draft.notes)
                .frame(minHeight: 120)
                .scrollContentBackground(.hidden)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("session.editor.notes")
                .accessibilityLabel("Notes")
                .focused($focusedField, equals: .notes)
                .id(FocusField.notes)
            if draft.notes.isEmpty {
                Text("Add any conditions, swell, or quick thoughts.")
                    .foregroundStyle(Theme.textMuted)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .glassInput()
    }

    private var sortedBuddies: [Buddy] {
        return buddies.sorted { lhs, rhs in
            let lhsDate = buddySnapshots[lhs.key]?.lastUsed ?? .distantPast
            let rhsDate = buddySnapshots[rhs.key]?.lastUsed ?? .distantPast
            if lhsDate == rhsDate {
                return lhs.name < rhs.name
            }
            return lhsDate > rhsDate
        }
    }

    private var durationBinding: Binding<Double> {
        Binding(
            get: { Double(draft.durationMinutes) },
            set: { newValue in
                draft.setDuration(Int(newValue.rounded()))
            }
        )
    }

    private var durationLabel: String {
        SessionDurationFormatter.string(from: draft.durationMinutes > 0 ? draft.durationMinutes : nil)
    }

    private var windLabel: String {
        draft.windCondition?.label ?? "Not set"
    }

    private var waveHeightLabel: String {
        if draft.observedSizeConfirmed == true || (draft.waveHeightMeters == nil && draft.conditionsSource == nil && draft.conditionsFetchedAt == nil) { return draft.waveHeight?.label ?? "Not set" }
        return "Not set"
    }

    private func sortedGear(for kind: GearKind) -> [Gear] {
        // Recents-first within each gear kind.
        availableGear
            .filter { $0.kind == kind }
            .sorted { lhs, rhs in
                let lhsDate = gearSnapshots[lhs.key]?.lastUsed ?? .distantPast
                let rhsDate = gearSnapshots[rhs.key]?.lastUsed ?? .distantPast
                if lhsDate == rhsDate {
                    return lhs.name < rhs.name
                }
                return lhsDate > rhsDate
            }
    }

    private var availableGear: [Gear] {
        let selectedKeys = Set(draft.selectedGear.map(\.key))
        return gear.filter { !$0.isArchived || selectedKeys.contains($0.key) }
    }


    private func addGear() {
        guard let name = newGearName.trimmedNonEmpty else { return }
        let stored = modelContext.upsertGear(named: name, kind: newGearKind)
        if !draft.selectedGear.contains(where: { $0.persistentModelID == stored.persistentModelID }) {
            draft.selectedGear.append(stored)
        }
        draft.gearIsSuggested = false
        newGearName = ""
    }

    private func addBuddy() {
        guard let name = newBuddyName.trimmedNonEmpty else { return }
        let stored = modelContext.upsertBuddy(named: name)
        if !draft.selectedBuddies.contains(where: { $0.persistentModelID == stored.persistentModelID }) {
            draft.selectedBuddies.append(stored)
        }
        newBuddyName = ""
    }

    private func saveSession() {
        guard !didSave else { return }
        guard canSaveSession else {
            spotAlertMessage = "Enter or select a surf break to save this session."
            showSpotAlert = true
            return
        }
        let transaction: ModelContext
        let transactionSpot: Spot
        let transactionGear: [Gear]
        let transactionBuddies: [Buddy]
        let existingMedia: [PersistentIdentifier: SessionMedia]
        let editingSession: SurfSession?
        do {
            transaction = try SessionPersistence.stagingContext(from: modelContext)
            if isNewSession, let workoutID = draft.linkedWorkoutID {
                let existing = try transaction.fetch(FetchDescriptor<SurfSession>(predicate: #Predicate { $0.linkedWorkoutID == workoutID }))
                if !existing.isEmpty {
                    mediaAlertMessage = "This Watch surf is already in History. Your draft is still open. Review the saved surf before adding any changes."
                    dismissAfterMediaAlert = false
                    showMediaAlert = true
                    return
                }
            }
            if isNewSession, let plan = draft.surfPlan {
                let id = plan.id
                let linked = try transaction.fetch(FetchDescriptor<SurfSession>(
                    predicate: #Predicate { $0.sessionID == id || $0.surfPlanSnapshot != nil }
                ))
                if linked.contains(where: { $0.sessionID == id || $0.recordedPlan?.id == id }) {
                    SurfPlanStore.clear(ifMatching: id)
                    mediaAlertMessage = "This plan already has a saved surf in History. Your draft is still open."
                    dismissAfterMediaAlert = false
                    showMediaAlert = true
                    return
                }
            }
            transactionSpot = try SessionPersistence.spot(selection: draft.selectedSpot, name: draft.spotName, in: transaction)
            transactionGear = try draft.selectedGear.map { try SessionPersistence.resolve($0, in: transaction) }
            transactionBuddies = try draft.selectedBuddies.map { try SessionPersistence.resolve($0, in: transaction) }
            existingMedia = try Dictionary(uniqueKeysWithValues: draft.mediaItems.compactMap(\.existingMedia).map {
                ($0.persistentModelID, try SessionPersistence.resolve($0, in: transaction))
            })
            if case .edit(let original) = mode {
                editingSession = try SessionPersistence.resolve(original, in: transaction)
            } else {
                editingSession = nil
            }
        } catch {
            mediaAlertMessage = "Your session could not be saved. Please try again."
            dismissAfterMediaAlert = false
            showMediaAlert = true
            return
        }
        let durationMinutes = SurfSession.normalizedDuration(draft.durationMinutes > 0 ? draft.durationMinutes : nil)

        var mediaFailures = 0
        var mediaChanges = SessionMediaSaveTransaction()
        // Media removed by this save is deleted, and a view may still hold it.
        var retiredMedia = false
        let savedSession: SurfSession
        var previousLegacy: HealthKitLogic.LegacyWorkoutMatch?

        switch mode {
        case .new:
            let session = SurfSession(
                date: draft.date,
                spot: transactionSpot,
                gear: transactionGear,
                buddies: transactionBuddies,
                rating: draft.rating,
                durationMinutes: durationMinutes,
                windCondition: draft.windCondition,
                waveHeight: draft.waveHeight,
                windSpeedKph: draft.windSpeedKph,
                windDirectionDegrees: draft.windDirectionDegrees,
                waveHeightMeters: draft.waveHeightMeters,
                swellWaveHeightMeters: draft.swellWaveHeightMeters,
                swellWavePeriodSeconds: draft.swellWavePeriodSeconds,
                swellWaveDirectionDegrees: draft.swellWaveDirectionDegrees,
                windWaveHeightMeters: draft.windWaveHeightMeters,
                windWavePeriodSeconds: draft.windWavePeriodSeconds,
                windWaveDirectionDegrees: draft.windWaveDirectionDegrees,
                seaSurfaceTemperatureC: draft.seaSurfaceTemperatureC,
                seaLevelHeightM: draft.seaLevelHeightM,
                tideTrend: draft.tideTrend?.rawValue,
                conditionsSource: draft.conditionsSource,
                conditionsFetchedAt: draft.conditionsFetchedAt,
                conditionsLatitude: draft.conditionsLatitude,
                conditionsLongitude: draft.conditionsLongitude,
                waveCount: draft.waveCount,
                topSpeedKph: draft.topSpeedKph,
                longestRideSeconds: draft.longestRideSeconds,
                longestRideMeters: draft.longestRideMeters,
                paddleDistanceMeters: draft.paddleDistanceMeters,
                waveStatsSource: draft.waveStatsSource?.rawValue,
                linkedWorkoutID: draft.linkedWorkoutID,
                notes: draft.notes,
                createdAt: Date(),
                updatedAt: Date()
            )
            session.observedSizeConfirmed = draft.observedSizeConfirmed
            if let plan = draft.surfPlan {
                session.sessionID = plan.id
                session.surfPlanSnapshot = try? JSONEncoder().encode(plan)
            }
            transaction.insert(session)
            mediaFailures = applyMedia(to: session, context: transaction, existingMedia: existingMedia,
                                       changes: &mediaChanges, retiredMedia: &retiredMedia)
            savedSession = session
        case .edit:
            guard let session = editingSession else { return }
            previousLegacy = HealthKitService.shared.legacyWorkoutMatch(for: session)
            session.date = draft.date
            session.spot = transactionSpot
            let oldBoards = Set(session.gear.filter { $0.kind == .board }.map(\.key))
            let newBoards = Set(transactionGear.filter { $0.kind == .board }.map(\.key))
            if oldBoards != newBoards { session.wouldRideBoardAgain = nil }
            session.gear = transactionGear
            session.buddies = transactionBuddies
            session.rating = draft.rating
            session.durationMinutes = durationMinutes
            session.windCondition = draft.windCondition
            session.observedSizeConfirmed = draft.observedSizeConfirmed
            session.waveHeight = draft.waveHeight
            session.windSpeedKph = draft.windSpeedKph
            session.windDirectionDegrees = draft.windDirectionDegrees
            session.waveHeightMeters = draft.waveHeightMeters
            session.swellWaveHeightMeters = draft.swellWaveHeightMeters
            session.swellWavePeriodSeconds = draft.swellWavePeriodSeconds
            session.swellWaveDirectionDegrees = draft.swellWaveDirectionDegrees
            session.windWaveHeightMeters = draft.windWaveHeightMeters
            session.windWavePeriodSeconds = draft.windWavePeriodSeconds
            session.windWaveDirectionDegrees = draft.windWaveDirectionDegrees
            session.seaSurfaceTemperatureC = draft.seaSurfaceTemperatureC
            session.seaLevelHeightM = draft.seaLevelHeightM
            session.tide = draft.tideTrend
            session.conditionsSource = draft.conditionsSource
            session.conditionsFetchedAt = draft.conditionsFetchedAt
            session.conditionsLatitude = draft.conditionsLatitude
            session.conditionsLongitude = draft.conditionsLongitude
            session.waveCount = draft.waveCount
            session.topSpeedKph = draft.topSpeedKph
            session.longestRideSeconds = draft.longestRideSeconds
            session.longestRideMeters = draft.longestRideMeters
            session.paddleDistanceMeters = draft.paddleDistanceMeters
            session.waveStats = draft.waveStatsSource
            session.linkedWorkoutID = draft.linkedWorkoutID
            session.notes = draft.notes
            session.updatedAt = Date()
            mediaFailures = applyMedia(to: session, context: transaction, existingMedia: existingMedia,
                                       changes: &mediaChanges, retiredMedia: &retiredMedia)
            savedSession = session
        }

        guard mediaFailures == 0 else {
            mediaChanges.rollbackFiles()
            transaction.rollback()
            mediaAlertMessage = "A media item could not be saved. Your session is still open with all its details. Free up storage or remove that item, then retry."
            dismissAfterMediaAlert = false
            showMediaAlert = true
            return
        }
        do {
            try mediaChanges.persist(save: { try transaction.save() },
                                     rollbackModel: {})
        } catch {
            // Keep the draft open for retry; never write Health data for a failed save.
            mediaAlertMessage = "Your session could not be saved. Please try again."
            dismissAfterMediaAlert = false
            showMediaAlert = true
            return
        }
        if let plan = draft.surfPlan { SurfPlanStore.clear(ifMatching: plan.id) }
        HealthKitService.shared.saveOrUpdateWorkout(for: savedSession, previousLegacy: previousLegacy)
        didSave = true
        clearSavedDraft()
        PeakTips.markSessionSaved()

        cleanupPendingMedia()
        dismissAfterMediaAlert = false
        dismiss()
        // Only a brand-new session can skip the full refresh. The library
        // context fetches a staged insert, but a model it already holds keeps
        // its old values after a commit from another context (pinned by
        // `testStagedSaveDoesNotRefreshModelsTheLibraryAlreadyHolds`), so an
        // edit still rebuilds — as do deletes and saves that remove media.
        let insertsOnly: Bool = {
            if case .new = mode { return !retiredMedia }
            return false
        }()
        NotificationCenter.default.post(name: insertsOnly ? .peakSessionDidSave : .peakLibraryDidChange,
                                        object: modelContext.container,
                                        userInfo: savedSession.sessionID.map { ["savedSessionID": $0] } ?? [:])
    }

    /// The field doubles as a search box, but a name that is simply the selected
    /// spot (a history default, or a chip just tapped) is not a search: keep every
    /// chip on screen so switching spots is one tap, not clear-and-retype.
    private var filteredSpots: [Spot] {
        let isShowingSelection = draft.selectedSpot.map { $0.name == draft.spotName } ?? false
        let query = isShowingSelection ? nil : draft.spotName.trimmedNonEmpty
        let filteredSpots = query.map { query in
            spots.filter { $0.name.localizedCaseInsensitiveContains(query) }
        } ?? spots
        return sortedSpots(filteredSpots)
    }

    private func sortedSpots(_ spots: [Spot]) -> [Spot] {
        // Recents-first: most-logged, then most-recent, then alphabetical.
        spots.sorted { lhs, rhs in
            let lhsCount = spotSnapshots[lhs.key]?.count ?? 0
            let rhsCount = spotSnapshots[rhs.key]?.count ?? 0

            if lhsCount == rhsCount {
                let lhsDate = spotSnapshots[lhs.key]?.lastUsed ?? .distantPast
                let rhsDate = spotSnapshots[rhs.key]?.lastUsed ?? .distantPast

                if lhsDate == rhsDate {
                    return lhs.name < rhs.name
                }
                return lhsDate > rhsDate
            }

            return lhsCount > rhsCount
        }
    }

    private func spotChipLabel(_ spot: Spot) -> String {
        // Keep it short (name + count); recency is already conveyed by the recents-first sort order.
        let count = spotSnapshots[spot.key]?.count ?? 0
        return "\(spot.name) • \(count)x"
    }

    private func gearChipLabel(_ gear: Gear) -> String {
        let count = gearSnapshots[gear.key]?.count ?? 0
        let lastUsed = gearSnapshots[gear.key]?.lastUsed
        if let lastUsed {
            return "\(gear.name) • \(count)x • \(lastUsed.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return "\(gear.name) • \(count)x"
    }

    // MARK: Chip accessibility labels
    // The visual chip labels use "•" and "12x" shorthand, which VoiceOver reads
    // literally ("bullet", "twelve x"). These spell the same facts out in words.

    private func spotChipAccessibilityLabel(_ spot: Spot) -> String {
        usageAccessibilityLabel(name: spot.name, count: spotSnapshots[spot.key]?.count ?? 0)
    }

    private func gearChipAccessibilityLabel(_ gear: Gear) -> String {
        usageAccessibilityLabel(
            name: gear.name,
            count: gearSnapshots[gear.key]?.count ?? 0,
            lastUsed: gearSnapshots[gear.key]?.lastUsed
        )
    }

    private func usageAccessibilityLabel(name: String, count: Int, lastUsed: Date? = nil) -> String {
        var parts = [name]
        switch count {
        case ..<1:
            parts.append("not used yet")
        case 1:
            parts.append("used once")
        default:
            parts.append("used \(count) times")
        }
        if let lastUsed {
            parts.append("last used \(lastUsed.formatted(.dateTime.month(.wide).day()))")
        }
        return parts.joined(separator: ", ")
    }

    private var canSaveSession: Bool {
        draft.isReadyToSave || (draft.spotName.trimmedNonEmpty != nil && !isSpotLimitReached)
    }

    private var isSpotLimitReached: Bool {
        spots.count >= Spot.maxCount
    }

    private var conditionsHintText: String {
        if missingConditionsMessage() == nil {
            return "Pulls surf conditions for this session time window."
        }
        return "Add a duration and pin a surf break to enable auto-fill."
    }

    private func autoFillConditionsTapped() {
        if let message = missingConditionsMessage() {
            surfConditionsNotice = SurfConditionsNotice(style: .info, message: message)
            return
        }

        if draft.hasSurfConditions {
            showSurfConditionsOverwriteAlert = true
            return
        }

        fetchSurfConditions()
    }

    private func fetchSurfConditions() {
        guard !isFetchingConditions else { return }
        guard let spot = draft.selectedSpot,
              let latitude = spot.latitude,
              let longitude = spot.longitude else {
            surfConditionsNotice = SurfConditionsNotice(
                style: .info,
                message: "Select a surf break with a pinned location to pull surf data."
            )
            return
        }
        guard draft.durationMinutes > 0 else {
            surfConditionsNotice = SurfConditionsNotice(
                style: .info,
                message: "Add a duration to pull surf data."
            )
            return
        }

        isFetchingConditions = true
        surfConditionsNotice = SurfConditionsNotice(style: .info, message: "Fetching surf conditions...")

        let request = draft.conditionsRequest

        Task { @MainActor in
            defer { isFetchingConditions = false }
            let result: Result<SurfConditionsSnapshot, Error>
            do {
                result = .success(try await SurfConditionsService.fetch(
                    start: request.date,
                    durationMinutes: request.durationMinutes,
                    latitude: latitude,
                    longitude: longitude
                ))
            } catch {
                result = .failure(error)
            }

            guard !didSave else { return }
            let notice: SurfConditionsNotice
            if request != draft.conditionsRequest {
                notice = SurfConditionsNotice(
                    style: .info,
                    message: "Your session changed. Tap Auto-fill Conditions again for the updated surf."
                )
            } else {
                switch result {
                case .success(let snapshot):
                    draft.applySurfConditions(snapshot)
                    notice = SurfConditionsNotice(style: .success, message: successMessage(for: snapshot))
                case .failure(let error):
                    notice = SurfConditionsNotice(style: .error, message: errorMessage(for: error))
                }
            }
            surfConditionsNotice = notice
            AccessibilityNotification.Announcement(notice.message).post()
        }
    }

    private func missingConditionsMessage() -> String? {
        let hasDuration = draft.durationMinutes > 0
        let hasSpot = draft.selectedSpot != nil
        let hasCoordinates = draft.selectedSpot?.latitude != nil && draft.selectedSpot?.longitude != nil

        if hasDuration && hasSpot && hasCoordinates {
            return nil
        }

        if !hasDuration && (!hasSpot || !hasCoordinates) {
            return "Add a duration and pin a surf break to pull surf data."
        }

        if !hasDuration {
            return "Add a duration to pull surf data."
        }

        return "Select a surf break with a pinned location to pull surf data."
    }

    private func successMessage(for snapshot: SurfConditionsSnapshot) -> String {
        let summary = SurfConditionsFormatter.compactSummary(
            waveHeightMeters: snapshot.waveHeightMeters,
            windSpeedKph: snapshot.windSpeedKph,
            tideTrend: snapshot.tideTrend
        )
        switch (snapshot.hasWaveReadings, snapshot.hasWindReadings) {
        case (true, true):
            if let summary {
                return "Filled from Open-Meteo: \(summary)."
            }
            return "Filled from Open-Meteo."
        case (true, false):
            if let summary {
                return "Filled wave data from Open-Meteo (wind unavailable): \(summary)."
            }
            return "Filled wave data from Open-Meteo (wind unavailable)."
        case (false, true):
            if let summary {
                return "Filled wind data from Open-Meteo (waves unavailable): \(summary)."
            }
            return "Filled wind data from Open-Meteo (waves unavailable)."
        case (false, false):
            return "Filled from Open-Meteo."
        }
    }

    private func makeConditionsSourceDetails() -> SurfConditionsSourceDetails? {
        guard let source = draft.conditionsSource else { return nil }
        let durationMinutes = draft.durationMinutes
        guard durationMinutes > 0 else { return nil }

        let spotName: String?
        if let selectedName = draft.selectedSpot?.name {
            spotName = selectedName
        } else {
            spotName = draft.spotName.trimmedNonEmpty
        }

        return SurfConditionsSourceDetails(
            source: source,
            fetchedAt: draft.conditionsFetchedAt,
            spotName: spotName,
            latitude: draft.conditionsLatitude,
            longitude: draft.conditionsLongitude,
            sessionStart: draft.date,
            durationMinutes: durationMinutes
        )
    }

    private func errorMessage(for error: Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Could not fetch surf conditions."
    }

    @ViewBuilder
    private func surfConditionsNoticeView(_ notice: SurfConditionsNotice) -> some View {
        let iconName = notice.style.iconName
        let accent = notice.style.accentColor
        let details = makeConditionsSourceDetails()
        let canShowSource = notice.style == .success && details != nil
        let canRetry = notice.style == .error && !isFetchingConditions

        let trailingIcon: String? = {
            if canShowSource { return "chevron.right" }
            if canRetry { return "arrow.clockwise" }
            return nil
        }()

        let content = HStack(spacing: 8) {
            Image(systemName: iconName)
                .foregroundStyle(accent)
            Text(notice.message)
                .font(.caption)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            if let trailingIcon {
                Image(systemName: trailingIcon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16, tint: Theme.glassDimTint, isInteractive: canShowSource || canRetry)

        if canShowSource, let details {
            Button {
                conditionsSourceDetails = details
            } label: {
                content
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(notice.message)
            .accessibilityIdentifier("session.editor.conditionsNotice")
        } else if canRetry {
            Button {
                autoFillConditionsTapped()
            } label: {
                content
            }
            .buttonStyle(PressFeedbackButtonStyle())
            .accessibilityHint("Retry fetching conditions")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(notice.message)
            .accessibilityIdentifier("session.editor.conditionsNotice")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(notice.message)
                .accessibilityIdentifier("session.editor.conditionsNotice")
        }
    }

    private func addSpotTapped() {
        if isSpotLimitReached {
            spotAlertMessage = "You can save up to \(Spot.maxCount) surf breaks."
            showSpotAlert = true
        } else {
            showSpotEditor = true
        }
    }

    #if canImport(JournalingSuggestions)
    @available(iOS 17.2, *)
    private func importMemoryPhotos(_ suggestion: JournalingSuggestion) async {
        mediaTransferTask?.cancel()
        let generation = UUID()
        mediaTransferGeneration = generation
        isTransferringMedia = true
        let task = Task {
            defer { if mediaTransferGeneration == generation { isTransferringMedia = false } }
            let photos = await suggestion.content(forType: JournalingSuggestion.Photo.self)
            var failures = 0
            for photo in photos {
                guard !Task.isCancelled, mediaTransferGeneration == generation else { return }
                do {
                    let processed = try await SessionMediaStore.processedPhoto(from: photo.photo)
                    guard !Task.isCancelled, mediaTransferGeneration == generation else { return }
                    draft.mediaItems.append(SessionMediaDraftItem(id: UUID(), kind: .photo,
                        createdAt: photo.date ?? Date(), source: .newPhoto(photoData: processed.photoData,
                        thumbnailData: processed.thumbnailData), cropRect: CGRect(x: 0, y: 0, width: 1, height: 1)))
                } catch { failures += 1 }
            }
            guard !Task.isCancelled, mediaTransferGeneration == generation else { return }
            if photos.isEmpty || failures > 0 {
                mediaAlertMessage = photos.isEmpty ? "This suggestion contains no photos. You can add your own photos or notes."
                    : "Some chosen memory photos could not be added. Review the draft and try those photos again."
                dismissAfterMediaAlert = false
                showMediaAlert = true
            }
        }
        mediaTransferTask = task
        await task.value
    }
    #endif

    private func handleMediaSelection(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        mediaTransferTask?.cancel()
        let generation = UUID()
        mediaTransferGeneration = generation
        isTransferringMedia = true
        mediaTransferTask = Task {
            defer { if mediaTransferGeneration == generation { isTransferringMedia = false } }
            var failures = 0
            for item in items {
                guard !Task.isCancelled, mediaTransferGeneration == generation else { return }
                let success = await addMediaItem(item)
                if !success {
                    failures += 1
                }
            }
            guard !Task.isCancelled, mediaTransferGeneration == generation else { return }
                selectedMediaItems = []
                if failures > 0 {
                    mediaAlertMessage = failures == 1
                        ? "One media item could not be added."
                        : "\(failures) media items could not be added."
                    showMediaAlert = true
                    dismissAfterMediaAlert = false
                }
        }
    }

    /// This method is MainActor-isolated (project default isolation), so the draft
    /// mutations below always land on the main actor; the heavy media work happens
    /// inside the awaited `@concurrent` SessionMediaStore calls, off-main. Callers
    /// await items one at a time, which preserves the picker's selection order.
    private func addMediaItem(_ item: PhotosPickerItem) async -> Bool {
        if let video = try? await item.loadTransferable(type: SessionVideoTransferable.self) {
            let thumbnailData = await SessionMediaStore.videoThumbnailData(from: video.url)
            guard !Task.isCancelled else {
                SessionMediaStore.deleteTemporaryFiles([video.url])
                return false
            }
            draft.mediaItems.append(.newVideo(temporaryURL: video.url, thumbnailData: thumbnailData))
            return true
        }

        if let data = try? await item.loadTransferable(type: Data.self) {
            let processed = await SessionMediaStore.processedPhoto(from: data)
            guard !Task.isCancelled else { return false }
            draft.mediaItems.append(.newPhoto(photoData: processed.photoData, thumbnailData: processed.thumbnailData))
            return true
        }

        return false
    }

    private func cleanupPendingMedia() {
        let pendingURLs = draft.mediaItems.compactMap { $0.temporaryVideoURL }
        SessionMediaStore.deleteTemporaryFiles(pendingURLs)
    }

    private var draftVideos: [UUID: URL] {
        Dictionary(uniqueKeysWithValues: draft.mediaItems.compactMap { item in
            item.temporaryVideoURL.map { (item.id, $0) }
        })
    }

    private func persistDraft(immediately: Bool = false, retiringMedia: Bool = false) {
        guard isNewSession, !didSave, !didDiscard, !didKeepDraft, recoveryActionLabel == nil, TestingDefaults.canPersistSessionDrafts else { return }
        draftAutosave.cancelPending()
        guard !isTransferringMedia || retiringMedia else { return }
        let snapshot = hasUnsavedChanges || draft.isRecoveredDraft ? SavedSessionDraft(draft) : nil
        let videos = draftVideos
        let task = draftAutosave.update(snapshot, videos: videos, immediately: immediately,
                                       retiringFiles: retiringMedia ? Array(videos.values) : []) { error in
            draftSaveWarning = error == nil ? nil : "This draft could not be kept for later. Keep Peak open and save the session, or free up storage and retry."
        }
        if retiringMedia && task == nil { cleanupPendingMedia() }
    }

    /// Keep the editor and its temporary attachments alive until the durable
    /// choice succeeds. A storage failure must remain visible and retryable.
    private func finishRecoveryDecision(keeping: Bool) {
        guard recoveryActionLabel == nil else { return }
        guard isNewSession, TestingDefaults.canPersistSessionDrafts else {
            didDiscard = true
            dismiss()
            return
        }
        guard !isTransferringMedia else {
            draftSaveWarning = "Wait for media to finish adding, then try again."
            return
        }
        recoveryActionLabel = keeping ? "Keeping Draft…" : "Discarding Draft…"
        let completion: @MainActor (Error?) -> Void = { error in
            recoveryActionLabel = nil
            guard error == nil else {
                draftSaveWarning = keeping
                    ? "This draft could not be kept. Your details are still open. Free up storage and retry, or save the session."
                    : "The draft could not be removed. Your details are still open. Try again."
                return
            }
            didKeepDraft = keeping
            didDiscard = !keeping
            cleanupPendingMedia()
            dismiss()
        }
        if keeping {
            let snapshot = hasUnsavedChanges || draft.isRecoveredDraft ? SavedSessionDraft(draft) : nil
            if draftAutosave.update(snapshot, videos: draftVideos, immediately: true, onResult: completion) == nil {
                completion(nil)
            }
        } else {
            draftAutosave.clear(draftID: draft.recoveryID, allowLegacy: draft.isRecoveredDraft, onResult: completion)
        }
    }

    private func clearSavedDraft() {
        guard isNewSession, TestingDefaults.canPersistSessionDrafts else { return }
        draftAutosave.clear(draftID: draft.recoveryID, allowLegacy: draft.isRecoveredDraft) { error in
            if error != nil {
                NotificationCenter.default.post(name: .peakSessionDidSave, object: modelContext.container,
                    userInfo: ["message": "Your session was logged, but its recovery draft could not be removed. You can discard that duplicate draft from Log."])
            }
        }
    }

    private func removeMediaItem(_ item: SessionMediaDraftItem) {
        if let url = item.temporaryVideoURL {
            SessionMediaStore.deleteTemporaryFiles([url])
        }
        draft.removeMediaItem(item)
    }

    private func applyMedia(
        to session: SurfSession, context: ModelContext,
        existingMedia: [PersistentIdentifier: SessionMedia], changes: inout SessionMediaSaveTransaction,
        retiredMedia: inout Bool
    ) -> Int {
        let keptExisting = draft.mediaItems.compactMap { $0.existingMedia }
        let keptIds = Set(keptExisting.map(\.persistentModelID))
        let removed = session.media.filter { !keptIds.contains($0.persistentModelID) }
        retiredMedia = !removed.isEmpty
        changes.removedVideoNames = removed.compactMap(\.videoFileName)
        for media in removed {
            context.delete(media)
        }

        var updatedMedia: [SessionMedia] = []
        updatedMedia.reserveCapacity(draft.mediaItems.count)
        var failures = 0

        // The draft array order IS the media order; write it (and the staged crop) onto each item.
        for (offset, item) in draft.mediaItems.enumerated() {
            let crop = item.cropRect
            switch item.source {
            case .existing(let original):
                guard let media = existingMedia[original.persistentModelID] else {
                    failures += 1
                    continue
                }
                media.sortIndex = offset
                media.cropOriginX = crop.origin.x
                media.cropOriginY = crop.origin.y
                media.cropWidth = crop.width
                media.cropHeight = crop.height
                updatedMedia.append(media)
            case .newPhoto(let photoData, let thumbnailData):
                let media = SessionMedia(
                    kind: .photo,
                    photoData: photoData,
                    thumbnailData: thumbnailData,
                    sortIndex: offset,
                    cropOriginX: crop.origin.x,
                    cropOriginY: crop.origin.y,
                    cropWidth: crop.width,
                    cropHeight: crop.height,
                    createdAt: item.createdAt
                )
                context.insert(media)
                updatedMedia.append(media)
            case .newVideo(let temporaryURL, let thumbnailData):
                do {
                    let stored = try changes.stageVideo(from: temporaryURL, thumbnailData: thumbnailData)
                    let media = SessionMedia(
                        kind: .video,
                        thumbnailData: stored.thumbnailData,
                        videoFileName: stored.fileName,
                        sortIndex: offset,
                        cropOriginX: crop.origin.x,
                        cropOriginY: crop.origin.y,
                        cropWidth: crop.width,
                        cropHeight: crop.height,
                        createdAt: item.createdAt
                    )
                    context.insert(media)
                    updatedMedia.append(media)
                } catch {
                    failures += 1
                }
            }
        }

        session.media = updatedMedia
        return failures
    }
}

private struct SurfConditionsNotice: Identifiable {
    enum Style {
        case info
        case success
        case error

        var iconName: String {
            switch self {
            case .info:
                return "info.circle"
            case .success:
                return "checkmark.circle"
            case .error:
                return "exclamationmark.triangle"
            }
        }

        var accentColor: Color {
            switch self {
            case .info:
                return Theme.textMuted
            case .success:
                return Theme.surfGreen
            case .error:
                return Theme.textMuted
            }
        }
    }

    let id = UUID()
    let style: Style
    let message: String
}

private struct SessionVideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let pathExtension = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let fileName = "\(UUID().uuidString).\(pathExtension)"
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            let scoped = received.file.startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    received.file.stopAccessingSecurityScopedResource()
                }
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: received.file, to: destination)
            return SessionVideoTransferable(url: destination)
        }
    }
}

#Preview {
    SessionEditorView(mode: .new)
        .modelContainer(PreviewData.container)
}
