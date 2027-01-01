import Foundation
import Observation
import SwiftUI

/// Top-level destinations in Peak's tab / sidebar shell.
///
/// The five `phoneTabs` are the iPhone tab bar. `search`, `spots`, and `buddies`
/// exist so iOS 18's sidebar-adaptable tab view can surface library destinations
/// (and a dedicated search tab) without crowding the compact tab bar.
nonisolated enum PeakTab: String, Hashable, Sendable, CaseIterable {
    case log
    case history
    case stats
    case quiver
    case more
    case search
    case spots
    case buddies

    /// Compact tab bar — five items, matching the HIG default.
    static let phoneTabs: [PeakTab] = [.log, .history, .stats, .quiver, .more]

    var title: String {
        switch self {
        case .log: return "Log"
        case .history: return "History"
        case .stats: return "Stats"
        case .quiver: return "Quiver"
        case .more: return "More"
        case .search: return "Search"
        case .spots: return "Spots"
        case .buddies: return "Buddies"
        }
    }

    var systemImage: String {
        switch self {
        case .log: return "square.and.pencil"
        case .history: return "clock.arrow.circlepath"
        case .stats: return "chart.bar.xaxis"
        case .quiver: return "surfboard"
        case .more: return "ellipsis.circle"
        case .search: return "magnifyingglass"
        case .spots: return "mappin.and.ellipse"
        case .buddies: return "person.2"
        }
    }
}

/// Stable, store-free identifier wrapper so SwiftUI `navigationDestination(item:)`
/// can push a session/spot/gear from a deep link or OpenIntent without requiring
/// the `@Model` class itself to travel across the navigation path.
nonisolated struct PeakEntityRef: Identifiable, Hashable, Sendable {
    let id: String
}

/// Routes system-initiated opens (widgets, Spotlight, Siri, Control Center)
/// into the tab shell. `QuickLogCoordinator` still owns the *new session* sheet;
/// this coordinator owns "show me this existing thing".
@MainActor
@Observable
final class PeakNavigationCoordinator {
    static let shared = PeakNavigationCoordinator()

    var selectedTab: PeakTab = .log
    // Store-free selections survive a context replacement after an edit. Views
    // resolve fresh models by ID; they never carry retired SwiftData objects.
    var historyFilters = HistoryFilterSnapshot()
    var searchFilters = HistoryFilterSnapshot()
    var historyFilterRequest: UUID?
    var historySearchText = ""
    var dedicatedSearchText = ""
    var historySelection: PeakEntityRef?
    var searchSelection: PeakEntityRef?
    var gearSelection: PeakEntityRef?
    var moreSpotSelection: PeakEntityRef?
    var pendingSessionID: String?
    var pendingSpotID: String?
    var pendingGearID: String?
    var pendingSearchQuery: String?
    /// Parents observe this to close Ask Peak. `dismiss()` is a no-op in some
    /// iPad split-view presentations, so the presenter must pop its own destination.
    var dismissAskPeakRequest: UUID?

    private init() {}

    func showHistory(filters: HistoryFilters) {
        pendingSessionID = nil
        pendingSearchQuery = nil
        historyFilters = HistoryFilterSnapshot(filters)
        historySearchText = ""
        historySelection = nil
        selectedTab = .history
        historyFilterRequest = UUID()
        dismissAskPeak()
    }

    func clearLibraryNavigation() {
        historyFilterRequest = nil
        historyFilters = HistoryFilterSnapshot()
        searchFilters = HistoryFilterSnapshot()
        historySearchText = ""
        dedicatedSearchText = ""
        historySelection = nil
        searchSelection = nil
        gearSelection = nil
        moreSpotSelection = nil
        pendingSessionID = nil
        pendingSpotID = nil
        pendingGearID = nil
        pendingSearchQuery = nil
        dismissAskPeak()
    }

    func dismissAskPeak() {
        dismissAskPeakRequest = UUID()
    }

    func handle(_ destination: PeakDeepLink.Destination) {
        switch destination {
        case .plan: selectedTab = .log
        case .newSession:
            QuickLogCoordinator.shared.requestNewSession()
        case .session(let id):
            dismissAskPeak()
            pendingSearchQuery = nil
            selectedTab = .history
            pendingSessionID = id
        case .spot(let id):
            // More exists in every shell and can always resolve the pending
            // spot. Sidebar-only tabs are intentionally absent on iPhone.
            selectedTab = .more
            pendingSpotID = id
        case .gear(let id):
            selectedTab = .quiver
            pendingGearID = id
        case .search(let query):
            // History always hosts `.searchable`. The iOS 18 Search tab is
            // user-initiated chrome and does not always mount for `TabView`
            // selection, so intents land here.
            selectedTab = .history
            dismissAskPeak()
            pendingSessionID = nil
            historySelection = nil
            historyFilterRequest = nil
            historyFilters = HistoryFilterSnapshot()
            historySearchText = query
            pendingSearchQuery = query
        }
    }

    func consumePendingSession() -> String? {
        let value = pendingSessionID
        pendingSessionID = nil
        return value
    }

    func consumePendingSpot() -> String? {
        let value = pendingSpotID
        pendingSpotID = nil
        return value
    }

    func consumePendingGear() -> String? {
        let value = pendingGearID
        pendingGearID = nil
        return value
    }

    func consumePendingSearch() -> String? {
        let value = pendingSearchQuery
        pendingSearchQuery = nil
        return value
    }

}


/// Local prediction and Spotlight continuation carry only the identifier.
/// Constrain each activity to its own destination, even for a malformed payload.
enum PeakViewingActivity: String, CaseIterable {
    case session = "com.designprism.peak.viewingSession"
    case spot = "com.designprism.peak.viewingSpot"
    case gear = "com.designprism.peak.viewingGear"

    static func attach(_ id: String, to activity: NSUserActivity) {
        activity.addUserInfoEntries(from: ["peakEntityID": id])
        activity.requiredUserInfoKeys = ["peakEntityID"]
    }

    static func destination(for activity: NSUserActivity) -> PeakDeepLink.Destination? {
        guard let kind = Self(rawValue: activity.activityType),
              let id = activity.userInfo?["peakEntityID"] as? String,
              !id.isEmpty else { return nil }
        switch kind {
        case .session: return .session(id: id)
        case .spot: return .spot(id: id)
        case .gear: return .gear(id: id)
        }
    }
}
