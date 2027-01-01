import SwiftData
import SwiftUI

extension Notification.Name {
    static let peakSurfPlanDidChange = Notification.Name("peakSurfPlanDidChange")
}

struct SurfPlanCard: View {
    @Query(sort: \Spot.name) private var spots: [Spot]
    @Query(sort: \Gear.name) private var gear: [Gear]
    @Environment(\.modelContext) private var context
    @Query(SurfSession.sortedByDateDescending(prefetch: [\.spot])) private var sessions: [SurfSession]
    @State private var plan: SurfPlan?
    @State private var failed = false
    @State private var isLookingForWorkout = false
    @State private var matchingWorkouts: [HealthKitLogic.WorkoutSummary] = []
    @State private var showWorkoutChoices = false
    @AppStorage(HealthKitService.healthSyncEnabledKey) private var healthEnabled = false

    var body: some View {
        // onAppear needs a mounted node even before the stored plan loads.
        VStack(spacing: 0) {
            if let plan {
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    VStack(alignment: .leading, spacing: 10) {
                        Label(timeline.date >= plan.end ? "Did you surf \(plan.spotName)?" : "Your surf plan", systemImage: "sun.horizon")
                            .font(.headline)
                        Text(plan.spotName).font(.title3.weight(.semibold))
                        Text("\(plan.start.formatted(date: .abbreviated, time: .shortened)) – \(plan.end.formatted(date: .omitted, time: .shortened))")
                        Text(plan.summary).font(.subheadline)
                        Text("Checked \(plan.fetchedAt.formatted(date: .abbreviated, time: .shortened)). Forecast snapshot; conditions can change.")
                            .font(.caption).foregroundStyle(Theme.textMuted)
                        if !plan.isUsable(at: timeline.date) {
                            Text("Saved forecast · no longer current").font(.subheadline)
                        }
                        if spots.contains(where: { $0.key == plan.spotKey }) {
                            Button(timeline.date >= plan.end ? "Log surf" : "Log with this setup", systemImage: "plus") {
                                Task { await review(plan) }
                            }
                            .disabled(isLookingForWorkout)
                            .glassButtonStyle(prominent: true)
                            .accessibilityIdentifier("plan.log")
                        }
                        ForEach(sessions.filter { session in
                            session.surfPlanSnapshot == nil && session.spot?.key == plan.spotKey &&
                            session.date < plan.end &&
                            session.date.addingTimeInterval(Double(session.durationMinutes ?? 0) * 60) >= plan.start
                        }.prefix(3), id: \.persistentModelID) { session in
                            Button("Link recorded surf · \(session.date.formatted(date: .abbreviated, time: .shortened))") {
                                do {
                                    let data = try JSONEncoder().encode(plan)
                                    session.surfPlanSnapshot = data
                                    let previousDate = session.updatedAt
                                    session.updatedAt = .now
                                    do { try context.save() } catch {
                                        session.surfPlanSnapshot = nil
                                        session.updatedAt = previousDate
                                        throw error
                                    }
                                    SurfPlanStore.clear(ifMatching: plan.id)
                                    self.plan = nil
                                } catch { failed = true }
                            }
                        }
                        if timeline.date >= plan.start {
                            Button("Skipped this surf") {
                                do { try SurfPlanStore.skip(plan); self.plan = nil }
                                catch { failed = true }
                            }
                        }
                        Button("Remove plan", role: .destructive) {
                            SurfPlanStore.clear(ifMatching: plan.id); self.plan = nil
                        }
                    }
                    .padding(Theme.Spacing.l)
                    .glassCard(cornerRadius: Theme.Radius.section, tint: Theme.glassDimTint)
                    .padding(.horizontal)
                    .padding(.bottom, Theme.Spacing.l)
                }
            }
        }
        .confirmationDialog("Use a recorded Watch surf?", isPresented: $showWorkoutChoices) {
            if let plan {
                ForEach(matchingWorkouts) { workout in
                    Button("\(workout.sourceName) · \(workout.start.formatted(date: .abbreviated, time: .shortened))") {
                        Task { await use(workout, for: plan) }
                    }
                }
                Button("Log manually") { openManual(plan) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("These workouts overlap the saved window. Choose yours to review its actual time and duration.") }
        .alert("Could not update your plan", isPresented: $failed) { Button("OK") {} }
        .onAppear { plan = SurfPlanStore.load() }
        .onReceive(NotificationCenter.default.publisher(for: .peakSurfPlanDidChange)) { _ in plan = SurfPlanStore.load() }
    }
    private func openManual(_ plan: SurfPlan) {
        guard let draft = SurfPlanStore.draft(for: plan, spots: spots, gear: gear) else { return }
        QuickLogCoordinator.shared.requestLog(prefill: draft)
    }

    private func review(_ saved: SurfPlan) async {
        guard !isLookingForWorkout else { return }
        guard healthEnabled, !TestingDefaults.isRunningTests, saved.start <= Date() else {
            openManual(saved)
            return
        }
        isLookingForWorkout = true
        defer { isLookingForWorkout = false }
        do {
            let workouts = try await HealthKitService.shared.fetchUnloggedSurfWorkouts(
                existingSessions: sessions, since: saved.start.addingTimeInterval(-8 * 3600))
            guard plan?.id == saved.id else { return }
            guard QuickLogCoordinator.shared.canPresentLookup() else { return }
            matchingWorkouts = workouts.filter { $0.start < saved.end && $0.end > saved.start }
            if matchingWorkouts.isEmpty { openManual(saved) } else { showWorkoutChoices = true }
        } catch {
            // A private manual log must still work when Health is unavailable.
            if plan?.id == saved.id { openManual(saved) }
        }
    }

    private func use(_ workout: HealthKitLogic.WorkoutSummary, for saved: SurfPlan) async {
        let samples = await HealthKitService.shared.routeSamples(forWorkoutID: workout.id)
        let stats = await UnloggedSurfImporter.stats(from: samples)
        guard plan?.id == saved.id else { return }
        var draft = UnloggedSurfImporter.makeDraft(workout: workout, samples: samples, stats: stats, spots: spots)
        if draft.selectedSpot == nil, let spot = spots.first(where: { $0.key == saved.spotKey }) { draft.selectSpot(spot) }
        draft.selectedGear = gear.filter { saved.gearKeys.contains($0.key) && !$0.isArchived }
        draft.surfPlan = saved
        QuickLogCoordinator.shared.requestLog(prefill: draft)
    }
}
