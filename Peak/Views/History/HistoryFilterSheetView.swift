import SwiftUI
import SwiftData

struct HistoryFilterSheetView: View {
    @Binding var filters: HistoryFilters
    var resultCount: Int? = nil
    var onConfirm: (() -> Void)? = nil
    var showsCancel: Bool = false
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Spot.name) private var spots: [Spot]
    @Query(sort: \Gear.name) private var gear: [Gear]
    @Query(sort: \Buddy.name) private var buddies: [Buddy]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                List {
                    surfFilters

                    Section {
                        FilterRow(title: "All spots", isSelected: filters.spots.isEmpty) {
                            filters.spots.removeAll()
                        }
                        ForEach(spots) { spot in
                            FilterRow(title: spot.name, isSelected: filters.spots.contains(spot)) {
                                filters.toggleSpot(spot)
                            }
                        }
                    } header: {
                        headerLabel("Spots")
                    }

                    Section {
                        FilterRow(title: "All gear", isSelected: filters.gear.isEmpty) {
                            filters.gear.removeAll()
                        }
                        ForEach(gear) { item in
                            FilterRow(title: "\(item.name) (\(item.kind.label))", isSelected: filters.gear.contains(item)) {
                                filters.toggleGear(item)
                            }
                        }
                    } header: {
                        headerLabel("Gear")
                    }

                    Section {
                        FilterRow(title: "Everyone", isSelected: filters.buddies.isEmpty) {
                            filters.buddies.removeAll()
                        }
                        ForEach(buddies) { buddy in
                            FilterRow(title: buddy.name, isSelected: filters.buddies.contains(buddy)) {
                                filters.toggleBuddy(buddy)
                            }
                        }
                    } header: {
                        headerLabel("Buddies")
                    }

                    Section {
                        minimumRatingRow
                    } header: {
                        headerLabel("Minimum rating")
                    }

                    Section {
                        ForEach(HistoryFilters.DateRange.allCases) { range in
                            FilterRow(title: range.label, isSelected: filters.dateRange == range) {
                                filters.dateRange = range
                            }
                        }
                    } header: {
                        headerLabel("Date range")
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsCancel {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onConfirm?()
                        dismiss()
                    }
                }
                if let resultCount {
                    ToolbarItem(placement: .bottomBar) {
                        Text(resultCount == 1 ? "1 session" : "\(resultCount) sessions")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.kelp)
                            .accessibilityIdentifier("history.filters.count")
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Clear") {
                        filters.clear()
                    }
                    .disabled(!filters.isActive)
                    .accessibilityIdentifier("history.filters.clear")
                }
            }
        }
        .tint(Theme.textPrimary)
    }

    private var surfFilters: some View {
        Section {
            Picker("Observed size", selection: $filters.surf.size) {
                Text("Any size").tag(nil as WaveHeight?)
                ForEach(WaveHeight.allCases) { Text($0.label).tag(Optional($0)) }
            }
            Picker("Wind", selection: $filters.surf.wind) {
                Text("Any wind").tag(nil as WindCondition?)
                ForEach(WindCondition.allCases) { Text($0.label).tag(Optional($0)) }
            }
            Picker("Tide", selection: $filters.surf.tide) {
                Text("Any tide").tag(nil as TideTrend?)
                ForEach(TideTrend.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            Picker("Ride again?", selection: $filters.surf.rideAgain) {
                Text("Any answer").tag(nil as Bool?)
                Text("Yes").tag(Optional(true))
                Text("No").tag(Optional(false))
            }
            Toggle("Has a next-time note", isOn: $filters.surf.hasTakeaway)
                .tint(Theme.kelp)
                .accessibilityIdentifier("history.filters.takeaway")
        } header: {
            headerLabel("Conditions & feedback")
        } footer: {
            Text("Observed size uses the size you saw. Modeled heights alone won’t match.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.paper)
    }

    private var minimumRatingRow: some View {
        HStack {
            RatingPickerView(rating: $filters.minimumRating)
            Spacer()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Shows sessions rated at least this many stars.")
        .accessibilityIdentifier("history.filters.minimumRating")
    }

    @ViewBuilder
    private func headerLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textMuted)
    }
}

private struct FilterRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                        .foregroundStyle(Theme.kelp)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Theme.paper)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
