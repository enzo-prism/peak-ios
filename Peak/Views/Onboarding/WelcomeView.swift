import SwiftUI

/// First-run gating. The welcome is skipped under every automation mode so the
/// UI-test and screenshot baselines keep launching straight into the Log tab;
/// `UITESTS_SHOW_WELCOME=1` forces it back on for the one test that exercises it.
enum WelcomeExperience {
    static let hasSeenWelcomeKey = "hasSeenWelcome"

    static var isSuppressedForAutomation: Bool {
        TestingDefaults.isUITest
            || TestingDefaults.isAdCapture
            || TestingDefaults.isScreenshotCapture
    }

    static func shouldPresent(hasSeenWelcome: Bool) -> Bool {
        if TestingDefaults.forcesWelcome {
            return true
        }
        return !hasSeenWelcome && !isSuppressedForAutomation
    }
}

/// One optional introduction; permissions belong to the action that needs them.
struct WelcomeView: View {
    let onLogFirstSession: () -> Void
    let onFinish: () -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Spacer()
                        Button("Skip", action: onFinish)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityIdentifier("welcome.skip")
                    }
                    JournalCover()
                        .frame(height: 172)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.section, style: .continuous))
                    Text("Your surf logbook")
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Start with the break. Add the board you rode or a note to find before your next session.")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                    Button(action: onLogFirstSession) {
                        Label("Log my last surf", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .glassButtonStyle(prominent: true)
                    .accessibilityIdentifier("welcome.cta")
                    Label("On your device. No account or tracking.", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(24)
                .readableContentWidth()
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

#Preview { WelcomeView(onLogFirstSession: {}, onFinish: {}) }
