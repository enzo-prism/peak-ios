import SwiftUI
import SwiftData

struct MoreView: View {
    @Bindable private var navigation = PeakNavigationCoordinator.shared
    @Query(sort: \Spot.name) private var spots: [Spot]
    @State private var isAskPeakPresented = false
    private var openedSpot: PeakEntityRef? {
        get { navigation.moreSpotSelection }
        nonmutating set { navigation.moreSpotSelection = newValue }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Journal") {
                    Button {
                        isAskPeakPresented = true
                    } label: {
                        HStack {
                            Label("Ask Peak", systemImage: "magnifyingglass")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("more.askPeak")
                    NavigationLink { SurfMemoriesView() } label: {
                        Label("Surf Memories", systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("more.memories")
                    NavigationLink { YearInReviewView() } label: {
                        Label("Year in Review", systemImage: "calendar")
                    }
                    .accessibilityIdentifier("more.yearInReview")
                }
                Section("Library") {
                    NavigationLink { SpotLibraryView() } label: {
                        Label("Spots", systemImage: "mappin.and.ellipse")
                    }
                    .accessibilityIdentifier("more.spots")
                    NavigationLink { BuddyLibraryView() } label: {
                        Label("Buddies", systemImage: "person.2")
                    }
                    .accessibilityIdentifier("more.buddies")
                }
                Section {
                    NavigationLink { SiriShortcutsView() } label: {
                        Label("Siri & Shortcuts", systemImage: "waveform")
                    }
                    .accessibilityIdentifier("more.shortcuts")
                    NavigationLink { SettingsView() } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("more.settings")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("More")
            .navigationDestination(item: $navigation.moreSpotSelection) { ref in
                if let spot = spots.first(where: { SessionIntentQueries.identifier(for: $0) == ref.id }) {
                    SpotDetailView(spot: spot)
                }
            }
            .navigationDestination(isPresented: $isAskPeakPresented) {
                AskPeakView(onClose: { isAskPeakPresented = false })
            }
        }
        .tint(Theme.accent)
        .onAppear {
            consumePendingSpotIfNeeded()
        }
        .onChange(of: navigation.pendingSpotID) { _, _ in
            consumePendingSpotIfNeeded()
        }
        .onChange(of: navigation.selectedTab) { _, _ in
            consumePendingSpotIfNeeded()
        }
        .onChange(of: navigation.dismissAskPeakRequest) { _, request in
            guard request != nil else { return }
            isAskPeakPresented = false
        }
    }

    private func consumePendingSpotIfNeeded() {
        guard navigation.selectedTab == .more else { return }
        guard let id = navigation.pendingSpotID else { return }
        _ = navigation.consumePendingSpot()
        openedSpot = PeakEntityRef(id: id)
    }
}

#Preview {
    MoreView()
        .modelContainer(PreviewData.container)
}
