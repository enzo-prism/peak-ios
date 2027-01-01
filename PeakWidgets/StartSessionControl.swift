import AppIntents
import SwiftUI
import WidgetKit

/// Control Center button that starts a surf session without launching Peak.
///
/// `ControlWidget` is iOS 18+, so both the type and its registration in
/// `PeakWidgetBundle` are availability-gated; on iOS 17 the bundle simply ships
/// the two timeline widgets.
@available(iOS 18.0, *)
struct StartSessionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "PeakStartSessionControl") {
            ControlWidgetButton(action: StartSessionIntent()) {
                Label("Start Surf", systemImage: "figure.surfing")
            }
        }
        .displayName("Start Surf Session")
        .description("Start a session timer the moment you paddle out.")
    }
}

/// A separate control keeps existing Start Surf buttons on the most recent
/// break. A pinned button always rechecks its identifier when pressed.
@available(iOS 18.0, *)
struct StartAtBreakControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "PeakStartAtBreak", intent: BreakControlConfiguration.self) { configuration in
            ControlWidgetButton(action: StartPinnedSurfIntent(spotKey: configuration.spot?.id ?? "")) {
                Label(configuration.spot == nil ? "Choose Break" : "Start Surf", systemImage: "water.waves")
            }
        }
        .displayName("Start at a Break")
        .description("Choose a frequent break and start a timer there.")
    }
}

@available(iOS 18.0, *)
struct BreakControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Start at a Break"

    @Parameter(title: "Break")
    var spot: WidgetSpotEntity?
}
