import AppIntents
import SwiftData
import SwiftUI

/// Keep the examples in step with the actual App Shortcut phrases. The
/// preview buttons execute the same actions in Peak without requiring speech.
struct SiriShortcutsView: View {
    @Query(sort: \Spot.name) private var spots: [Spot]
    @State private var selectedKey: String?
    @State private var answer: String?
    @State private var showAnswer = false
    @State private var actionFailed = false
    @AppStorage("peak.showStartSiriTip") private var showTip = true

    private var selection: Spot? {
        spots.first { $0.key == selectedKey } ?? spots.first
    }

    var body: some View {
        List {
            Section {
                ShortcutsLink()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                if let spot = selection {
                    Picker("Break", selection: Binding(get: { spot.key }, set: { selectedKey = $0 })) {
                        ForEach(spots) { item in
                            Text(item.name).tag(item.key)
                        }
                    }
                    .accessibilityIdentifier("shortcuts.break")
                    action("Log a surf at \(spot.name) in Peak", symbol: "square.and.pencil") {
                        let intent = LogAtSpotIntent()
                        intent.spot = SpotEntity(spot: spot)
                        _ = try await intent.perform()
                    }
                    .accessibilityIdentifier("shortcuts.log")
                    action("Show my surfs at \(spot.name) in Peak", symbol: "clock.arrow.circlepath") {
                        let intent = ShowBreakHistoryIntent()
                        intent.spot = SpotEntity(spot: spot)
                        _ = try await intent.perform()
                    }
                    .accessibilityIdentifier("shortcuts.history")
                    action("What board did I ride at \(spot.name) in Peak", symbol: "surfboard") {
                        answer = try SurfShortcut.lastBoard(at: spot, in: PeakIntentStore.visits(at: spot)).dialog
                        actionFailed = false
                        showAnswer = true
                    }
                    .accessibilityIdentifier("shortcuts.board")
                } else {
                    NavigationLink { SpotLibraryView() } label: {
                        Label("Add a break in Spots", systemImage: "mappin.and.ellipse")
                    }
                }
            } header: {
                Text("Ask Siri about a break")
            } footer: {
                Text("Say a phrase to Siri or tap it to try it here. New logs open for review.")
            }
            Section("Surf timer") {
                if showTip {
                    SiriTipView(intent: StartSessionIntent(), isVisible: $showTip)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                example("Start my planned surf in Peak", symbol: "calendar")
                example("End my session in Peak", symbol: "stop.circle")
            }
            Section("Your logbook") {
                example("When did I last surf in Peak", symbol: "water.waves")
                example("How many sessions this month in Peak", symbol: "chart.bar")
            }
            Section("More ways to start") {
                Label("Pin a break in the Last Session widget to start a timer there.", systemImage: "rectangle.3.group")
                if #available(iOS 18.0, *) {
                    Label("Add Start at a Break to Control Center and choose a frequent spot.", systemImage: "switch.2")
                }
                Label("On a supported iPhone, choose Shortcut in Action Button settings and select Start Session in Peak.", systemImage: "iphone")
            }
            .font(.subheadline)
        }
        .alert(actionFailed ? "Shortcut unavailable" : "Last board", isPresented: $showAnswer) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(answer ?? "")
        }
        .privacySensitive()
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Siri & Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func example(_ phrase: String, symbol: String) -> some View {
        Label("“\(phrase)”", systemImage: symbol)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
    }

    private func action(_ phrase: String, symbol: String, perform: @escaping @MainActor () async throws -> Void) -> some View {
        Button {
            Task {
                do { try await perform() }
                catch {
                    actionFailed = true
                    answer = error.localizedDescription
                    showAnswer = true
                }
            }
        } label: {
            HStack(spacing: 10) {
                example(phrase, symbol: symbol)
                Spacer(minLength: 0)
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}
