//
//  PeakApp.swift
//  Peak
//
//  Created by Enzo on 1/9/26.
//

import SwiftUI
import SwiftData
import UIKit
import UserNotifications

@main
struct PeakApp: App {
    private let container: ModelContainer
    private let storeOutcome: StoreLoadOutcome

    init() {
        let isUITest = TestingDefaults.isUITest
        // Unit tests host Peak.app; open an in-memory store so the host does not
        // fight test-local ModelContainers (SwiftData dual-store heap corruption
        // has shown up as malloc crashes in unrelated suites on Xcode 26 CI).
        let useEphemeralStore = isUITest || TestingDefaults.isRunningTests
        let result = PeakDataStore.load(isUITest: useEphemeralStore)
        container = result.container
        if isUITest, let recoveryMode = ProcessInfo.processInfo.environment["UITESTS_STORE_RECOVERY"] {
            // Exercise recovery UI/export with a fabricated fixture, never a
            // user's library. The production loader remains entirely bypassed.
            let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("Peak UI Recovery Fixture", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
                try Data("UI test recovery fixture only".utf8).write(to: fixture.appendingPathComponent("README.txt"))
                switch recoveryMode {
                case "fresh": storeOutcome = .recoveredFresh(archivedPath: fixture.path)
                case "temporary": storeOutcome = .inMemoryFallback(recovery: StoreRecoveryIssue(archivedPath: fixture.path, details: "UI test: preserved library"))
                case "preservationFailed": storeOutcome = .inMemoryFallback(recovery: StoreRecoveryIssue(archivedPath: nil, details: "UI test: incomplete preservation"))
                default: storeOutcome = result.outcome
                }
            } catch {
                storeOutcome = .inMemoryFallback(recovery: StoreRecoveryIssue(archivedPath: nil, details: "UI test fixture unavailable"))
            }
        } else {
            storeOutcome = result.outcome
        }
        // App Intents (Siri, Spotlight, Action button) read the logbook through
        // this container rather than opening a second one.
        PeakIntentStore.register(container)
        PeakTips.configure()
        if #available(iOS 26.0, *) { VoiceLogRecorder.cleanAbandonedRecordings() }

        if !isUITest {
            UNUserNotificationCenter.current().delegate = PeakNotificationDelegate.shared
        }

        if isUITest {
            // A UI-test run must never inherit an in-progress or ended-but-
            // unlogged session from an earlier run — the App Group defaults
            // outlive the in-memory store.
            ActiveSessionStore.reset()
            if ProcessInfo.processInfo.environment["UITESTS_KEEP_PLAN"] != "1" { SurfPlanStore.clear() }
            if ProcessInfo.processInfo.environment["UITESTS_EMPTY_LIBRARY"] != "1" {
                PreviewData.seed(context: container.mainContext, baseDate: TestingDefaults.fixedSeedDate ?? Date())
            }
            if ProcessInfo.processInfo.environment["UITESTS_EXPIRED_PLAN"] == "1" {
                let now = Date()
                let plan = SurfPlan(id: UUID(), spotKey: "trestles", spotName: "Trestles", gearKeys: [],
                                    start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600),
                                    fetchedAt: now.addingTimeInterval(-43200), summary: "Previous evening’s forecast")
                try? SurfPlanStore.save(plan)
            }
            if let size = ProcessInfo.processInfo.environment["UITESTS_LARGE_LIBRARY"].flatMap(Int.init), size > 0 {
                // Profiling aid: see PreviewData.largeLibrary.
                PreviewData.seedLargeLibrary(context: container.mainContext, count: size)
            }
            if ProcessInfo.processInfo.environment["UITESTS_DISABLE_ANIMATIONS"] == "1" {
                UIView.setAnimationsEnabled(false)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(outcome: storeOutcome, container: container)
                .modelContainer(container)
        }
    }
}

/// Wraps `ContentView` so a one-time informational alert can surface store
/// recovery to the user without modifying `ContentView` itself.
private struct RootView: View {
    let outcome: StoreLoadOutcome
    private let container: ModelContainer
    @State private var libraryContext: ModelContext
    @State private var libraryGeneration = UUID()
    @State private var isImportCompletePresented = false
    @State private var savedSessionWarning: String?
    @State private var resetMessage: String?

    @AppStorage(WelcomeExperience.hasSeenWelcomeKey) private var hasSeenWelcome = false
    @State private var didEvaluateOutcome = false
    @State private var isRecoveryAlertPresented = false
    @State private var isWelcomePresented = false
    @State private var wantsFirstSession = false
    @State private var recoveryExportURL: URL?
    @State private var isRecoverySharePresented = false
    @State private var isPreparingRecoveryCopy = false
    @State private var isExportErrorPresented = false
    @AppStorage("peak.recovery.acknowledgedArchive") private var acknowledgedRecoveryArchive = ""

    init(outcome: StoreLoadOutcome, container: ModelContainer) {
        self.outcome = outcome
        self.container = container
        _libraryContext = State(initialValue: container.mainContext)
    }

    var body: some View {
        ContentView()
            .id(libraryGeneration)
            .environment(\.modelContext, libraryContext)
            .onReceive(NotificationCenter.default.publisher(for: .peakLibraryDidImport)) { notification in
                if refreshLibrary(after: notification) {
                    isImportCompletePresented = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .peakLibraryDidChange)) { notification in
                if refreshLibrary(after: notification) {
                    savedSessionWarning = notification.userInfo?["message"] as? String
                    resetMessage = notification.userInfo?["resetMessage"] as? String
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .peakSessionDidSave)) { notification in
                guard (notification.object as? ModelContainer) === container else { return }
                // A new session only adds rows: no view holds a model it changed
                // or removed. From iOS 18, @Query picks up the staged insert, so
                // there is no full rebuild, no refetch of every tab and no
                // navigation stack popped to root. iOS 17's SwiftData does not
                // reliably refresh @Query after a commit from another context,
                // so it keeps the rebuild.
                if #available(iOS 18, *) {
                    PeakSignposts.event("Session saved in place")
                } else {
                    _ = refreshLibrary(after: notification)
                }
                savedSessionWarning = notification.userInfo?["message"] as? String
            }
            .alert("Import Complete", isPresented: $isImportCompletePresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your backup has been saved. Your updated library is ready.")
            }
            .alert(resetMessage?.contains("could not") == true ? "Reset Needs Attention" : "Reset Complete", isPresented: Binding(
                get: { resetMessage != nil },
                set: { if !$0 { resetMessage = nil } }
            )) {
                Button("OK", role: .cancel) { resetMessage = nil }
            } message: {
                Text(resetMessage ?? "")
            }
            .alert("Session Saved", isPresented: Binding(
                get: { savedSessionWarning != nil },
                set: { if !$0 { savedSessionWarning = nil } }
            )) {
                Button("OK", role: .cancel) { savedSessionWarning = nil }
            } message: {
                Text(savedSessionWarning ?? "")
            }
            .safeAreaInset(edge: .bottom) {
                if outcome != .normal {
                    HStack {
                        Text(recoveryBanner)
                            .font(.footnote)
                        Spacer()
                        Button(isPreparingRecoveryCopy ? "Preparing…" : "Details") {
                            isRecoveryAlertPresented = true
                        }
                        .disabled(isPreparingRecoveryCopy)
                    }
                    .padding()
                    .background(.regularMaterial)
                }
            }
            // The editor request waits for `onDismiss`: asking for a sheet in the
            // same turn the cover starts dismissing loses the presentation.
            .fullScreenCover(isPresented: $isWelcomePresented, onDismiss: openEditorIfRequested) {
                WelcomeView(
                    onLogFirstSession: {
                        wantsFirstSession = true
                        finishWelcome()
                    },
                    onFinish: finishWelcome
                )
            }
            .onAppear {
                guard !didEvaluateOutcome else { return }
                didEvaluateOutcome = true
                isWelcomePresented = outcome == .normal && WelcomeExperience.shouldPresent(hasSeenWelcome: hasSeenWelcome)
                if shouldAutoPresentRecoveryAlert {
                    isRecoveryAlertPresented = true
                }
            }
            .alert(recoveryTitle, isPresented: $isRecoveryAlertPresented) {
                if archivedPath != nil {
                    Button("Export Recovery Copy", action: prepareRecoveryExport)
                }
                if case .inMemoryFallback = outcome {
                    Button("Export Original Files", action: prepareOriginalFilesExport)
                }
                Button("Close", role: .cancel) { acknowledgeRecoveryIfNeeded() }
            } message: {
                Text(recoveryMessage)
            }
            .sheet(isPresented: $isRecoverySharePresented, onDismiss: removeTemporaryExport) {
                if let recoveryExportURL {
                    ShareSheet(items: [recoveryExportURL])
                }
            }
            .alert("Recovery files could not be exported", isPresented: $isExportErrorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Available recovery files remain on this device. Unlock the device, check available storage and try again. Do not delete Peak while your library needs recovery.")
            }
    }

    private func refreshLibrary(after notification: Notification) -> Bool {
        guard let changedContainer = notification.object as? ModelContainer,
              changedContainer === container else { return false }
        PeakSignposts.event("Library rebuilt")
        // Private-context commits must retire old query models and navigation
        // selections together. The shared navigation coordinator keeps the tab.
        let refreshed = ModelContext(container)
        refreshed.autosaveEnabled = true
        libraryContext = refreshed
        PeakIntentStore.register(container, context: refreshed)
        QuickLogCoordinator.shared.resetForLibraryChange()
        libraryGeneration = UUID()
        return true
    }

    private var shouldAutoPresentRecoveryAlert: Bool {
        switch outcome {
        case .normal:
            return false
        case .inMemoryFallback:
            return true
        case .recoveredFresh(let path):
            if TestingDefaults.isUITest { return true }
            return acknowledgedRecoveryArchive != path
        }
    }

    private func acknowledgeRecoveryIfNeeded() {
        if case .recoveredFresh(let path) = outcome {
            acknowledgedRecoveryArchive = path
        }
    }

    private var archivedPath: String? {
        switch outcome {
        case .normal: return nil
        case .recoveredFresh(let path): return path
        case .inMemoryFallback(let issue): return issue.archivedPath
        }
    }

    private var recoveryBanner: String {
        switch outcome {
        case .normal: return ""
        case .recoveredFresh: return "Your previous library needs recovery."
        case .inMemoryFallback: return "Temporary library. Changes will not be saved."
        }
    }

    private func prepareRecoveryExport() {
        guard let archivedPath, !isPreparingRecoveryCopy else { return }
        isPreparingRecoveryCopy = true
        Task {
            do {
                recoveryExportURL = try await Task.detached {
                    try PeakDataStore.recoveryExport(archivedPath: archivedPath)
                }.value
                isRecoverySharePresented = true
            } catch {
                isExportErrorPresented = true
            }
            isPreparingRecoveryCopy = false
        }
    }

    private func removeTemporaryExport() {
        if let recoveryExportURL { try? FileManager.default.removeItem(at: recoveryExportURL) }
        recoveryExportURL = nil
    }

    private func prepareOriginalFilesExport() {
        guard !isPreparingRecoveryCopy else { return }
        isPreparingRecoveryCopy = true
        Task {
            do {
                recoveryExportURL = try await Task.detached { try PeakDataStore.originalFilesExport() }.value
                isRecoverySharePresented = true
            } catch {
                isExportErrorPresented = true
            }
            isPreparingRecoveryCopy = false
        }
    }

    private func finishWelcome() {
        hasSeenWelcome = true
        isWelcomePresented = false
    }

    private func openEditorIfRequested() {
        guard wantsFirstSession else { return }
        wantsFirstSession = false
        QuickLogCoordinator.shared.requestNewSession()
    }

    private var recoveryTitle: String {
        switch outcome {
        case .normal:
            return ""
        case .recoveredFresh:
            return "Your previous library needs recovery"
        case .inMemoryFallback:
            return "Temporary library in use"
        }
    }

    private var recoveryMessage: String {
        switch outcome {
        case .normal:
            return ""
        case .recoveredFresh:
            return "Peak could not open your previous library. A complete copy of its files was preserved, and your current library is separate from that copy. Export the recovery copy to Files for safekeeping or to share with support. It is a recovery archive, not an importable Peak backup. Do not delete Peak before saving a copy."
        case .inMemoryFallback(let issue):
            if issue.phase == .removing {
                return "Recovery could not finish safely. Remaining original files and any preserved copy have been left on this device. Changes in this temporary library will be lost when Peak closes. Export available copies to Files for safekeeping or to share with support. These recovery files are not importable Peak backups. Close and reopen Peak to retry. Do not delete Peak."
            }
            if archivedPath != nil {
                return "Peak could not open a saved library. Changes in this temporary library will be lost when Peak closes. A complete copy of your previous library is preserved. Export it to Files for safekeeping or to share with support. It is a recovery archive, not an importable Peak backup. Do not delete Peak before saving a copy."
            }
            if issue.phase == .copying {
                return "Peak could not open or finish preserving your library. Your original files have not been removed. Close and reopen Peak to retry. Changes in this temporary library will be lost when Peak closes. You can export original files for support; they are not an importable Peak backup. Do not delete Peak."
            }
            return "Peak could not safely prepare your saved library. Changes in this temporary library will be lost when Peak closes. Existing library files have been left on this device. Export original files for safekeeping or support, then close and reopen Peak to retry. These recovery files are not an importable Peak backup. Do not delete Peak."
        }
    }
}
