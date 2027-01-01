import CoreGraphics
import Foundation
import SwiftData

struct SessionDraft {
    // Recovery restores an unsaved surf, rather than an untouched blank form.
    // Returning to its initial fields must retain that original recovery copy.
    var isRecoveredDraft = false
    var recoveryID = UUID()
    var date: Date = Date()
    var spotName: String = ""
    var observedSizeConfirmed: Bool?
    var surfPlan: SurfPlan?
    var selectedSpot: Spot?
    var selectedGear: [Gear] = []
    var selectedBuddies: [Buddy] = []
    var rating: Int = 0
    var durationMinutes: Int = 0
    var windCondition: WindCondition?
    var waveHeight: WaveHeight?
    var windSpeedKph: Double?
    var windDirectionDegrees: Double?
    var waveHeightMeters: Double?
    var swellWaveHeightMeters: Double?
    var swellWavePeriodSeconds: Double?
    var swellWaveDirectionDegrees: Double?
    var windWaveHeightMeters: Double?
    var windWavePeriodSeconds: Double?
    var windWaveDirectionDegrees: Double?
    var seaSurfaceTemperatureC: Double?
    var seaLevelHeightM: Double?
    var tideTrend: TideTrend?
    var conditionsSource: String?
    var conditionsFetchedAt: Date?
    var conditionsLatitude: Double?
    var conditionsLongitude: Double?
    var waveCount: Int?
    var topSpeedKph: Double?
    var longestRideSeconds: Double?
    var longestRideMeters: Double?
    var paddleDistanceMeters: Double?
    var waveStatsSource: WaveStatsSource?
    var linkedWorkoutID: String?
    var notes: String = ""
    var mediaItems: [SessionMediaDraftItem] = []
    /// True while a new session is being logged "just now": the surfer is out of
    /// the water, so the session *ends* at the moment of logging and picking a
    /// duration walks the start time back from there. Any direct edit of the
    /// start time hands the clock back to the surfer. Prefilled drafts (timer,
    /// Watch workout) and edits carry real times and never anchor.
    var isAnchoredToNow = false
    /// True while `selectedGear` is Peak's guess from history rather than the
    /// surfer's pick, so a spot change can swap in the setup last used there.
    /// Any manual gear change clears it.
    var gearIsSuggested = false
    /// Only for the initial editor presentation. Recovery stores the resolved
    /// gear, including an intentionally empty selection.
    var setupSourceID: PersistentIdentifier?
    /// Transient explanation for a fresh suggestion, never stored as session data.
    var omittedBoardNames: [String] = []

    init() {}

    init(session: SurfSession) {
        date = session.date
        selectedSpot = session.spot
        spotName = session.spot?.name ?? ""
        selectedGear = session.gear
        selectedBuddies = session.buddies
        rating = session.rating
        durationMinutes = session.durationMinutes ?? 0
        windCondition = session.windCondition
        waveHeight = session.waveHeight
        observedSizeConfirmed = session.observedWaveHeight == nil ? session.observedSizeConfirmed : true
        windSpeedKph = session.windSpeedKph
        windDirectionDegrees = session.windDirectionDegrees
        waveHeightMeters = session.waveHeightMeters
        swellWaveHeightMeters = session.swellWaveHeightMeters
        swellWavePeriodSeconds = session.swellWavePeriodSeconds
        swellWaveDirectionDegrees = session.swellWaveDirectionDegrees
        windWaveHeightMeters = session.windWaveHeightMeters
        windWavePeriodSeconds = session.windWavePeriodSeconds
        windWaveDirectionDegrees = session.windWaveDirectionDegrees
        seaSurfaceTemperatureC = session.seaSurfaceTemperatureC
        seaLevelHeightM = session.seaLevelHeightM
        tideTrend = session.tide
        conditionsSource = session.conditionsSource
        conditionsFetchedAt = session.conditionsFetchedAt
        conditionsLatitude = session.conditionsLatitude
        conditionsLongitude = session.conditionsLongitude
        waveCount = session.waveCount
        topSpeedKph = session.topSpeedKph
        longestRideSeconds = session.longestRideSeconds
        longestRideMeters = session.longestRideMeters
        paddleDistanceMeters = session.paddleDistanceMeters
        waveStatsSource = session.waveStats
        linkedWorkoutID = session.linkedWorkoutID
        notes = session.notes
        mediaItems = session.media
            .sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
            .map { SessionMediaDraftItem(existing: $0) }
    }

    var isReadyToSave: Bool {
        selectedSpot != nil
    }

    mutating func selectSpot(_ spot: Spot) {
        selectedSpot = spot
        spotName = spot.name
    }

    /// Duration writes go through here so an anchored draft keeps its end
    /// pinned to `now` (rounded down to the minute, which is all the start-time
    /// picker shows).
    mutating func setDuration(_ minutes: Int, now: Date = Date()) {
        durationMinutes = max(0, minutes)
        guard isAnchoredToNow else { return }
        let end = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        date = end.addingTimeInterval(-TimeInterval(durationMinutes) * 60)
    }

    /// The surfer set the start time themselves; from here on it is theirs.
    mutating func setStartDate(_ newDate: Date) {
        date = newDate
        isAnchoredToNow = false
    }

    /// When the session ends, if a duration is known.
    var endDate: Date? {
        durationMinutes > 0 ? date.addingTimeInterval(TimeInterval(durationMinutes) * 60) : nil
    }

    mutating func toggleGear(_ gear: Gear) {
        gearIsSuggested = false
        if let index = selectedGear.firstIndex(where: { $0.persistentModelID == gear.persistentModelID }) {
            selectedGear.remove(at: index)
        } else {
            selectedGear.append(gear)
        }
    }

    mutating func toggleBuddy(_ buddy: Buddy) {
        if let index = selectedBuddies.firstIndex(where: { $0.persistentModelID == buddy.persistentModelID }) {
            selectedBuddies.remove(at: index)
        } else {
            selectedBuddies.append(buddy)
        }
    }

    mutating func removeMediaItem(_ item: SessionMediaDraftItem) {
        mediaItems.removeAll { $0.id == item.id }
    }

    mutating func setCrop(_ rect: CGRect, for id: UUID) {
        guard let index = mediaItems.firstIndex(where: { $0.id == id }) else { return }
        mediaItems[index].cropRect = rect
    }

    var hasSurfConditions: Bool {
        windCondition != nil ||
        waveHeight != nil ||
        windSpeedKph != nil ||
        windDirectionDegrees != nil ||
        waveHeightMeters != nil ||
        swellWaveHeightMeters != nil ||
        swellWavePeriodSeconds != nil ||
        swellWaveDirectionDegrees != nil ||
        windWaveHeightMeters != nil ||
        windWavePeriodSeconds != nil ||
        windWaveDirectionDegrees != nil ||
        seaSurfaceTemperatureC != nil ||
        seaLevelHeightM != nil ||
        tideTrend != nil ||
        conditionsSource != nil ||
        conditionsFetchedAt != nil
    }

    var hasWaveStats: Bool {
        waveCount != nil ||
        topSpeedKph != nil ||
        longestRideSeconds != nil ||
        longestRideMeters != nil ||
        paddleDistanceMeters != nil
    }

    /// Flips the source the moment the surfer touches any wave figure.
    ///
    /// Every wave-stat control in the editor routes its write through here, which
    /// is what guarantees a later workout import can never quietly overwrite a
    /// number a person put there by hand — `SurfSession.applyDerivedWaveStats`
    /// refuses to touch anything that is not `auto`.
    mutating func markWaveStatsEdited() {
        switch waveStatsSource {
        case .auto, .edited: waveStatsSource = .edited
        case .manual, .none: waveStatsSource = linkedWorkoutID == nil ? .manual : .edited
        }
    }

    mutating func clearWaveStats() {
        waveCount = nil
        topSpeedKph = nil
        longestRideSeconds = nil
        longestRideMeters = nil
        paddleDistanceMeters = nil
        waveStatsSource = nil
        // The workout link survives a stats clear on purpose: the route is still
        // the route, and the user may well want the estimate back.
    }

    /// Seeds wave stats derived from a Watch route, mirroring
    /// `SurfSession.applyDerivedWaveStats`: zero speed/ride/paddle figures are
    /// not facts worth showing, so they stay nil, and the source is `auto` until
    /// the surfer touches a number.
    mutating func applyDerivedWaveStats(_ stats: WaveStats, workoutID: String) {
        waveCount = stats.waveCount
        topSpeedKph = stats.topSpeedKph > 0 ? stats.topSpeedKph : nil
        longestRideSeconds = stats.longestRideSeconds > 0 ? stats.longestRideSeconds : nil
        longestRideMeters = stats.longestRideMeters > 0 ? stats.longestRideMeters : nil
        paddleDistanceMeters = stats.paddleDistanceMeters > 0 ? stats.paddleDistanceMeters : nil
        waveStatsSource = .auto
        linkedWorkoutID = workoutID
    }

    /// Capture values, not a mutable Spot reference. A response may arrive
    /// after a break change, a pin edit, a time change or a manual wind edit.
    struct ConditionsRequest: Equatable {
        let spotID: PersistentIdentifier?
        let latitude: Double?
        let longitude: Double?
        let date: Date
        let durationMinutes: Int
        let wind: WindCondition?
        let readings: [Double?]
        let tide: TideTrend?
        let source: String?
        let fetchedAt: Date?
    }

    private var conditionValues: [Double?] {
        [
            windSpeedKph, windDirectionDegrees, waveHeightMeters,
            swellWaveHeightMeters, swellWavePeriodSeconds, swellWaveDirectionDegrees,
            windWaveHeightMeters, windWavePeriodSeconds, windWaveDirectionDegrees,
            seaSurfaceTemperatureC, seaLevelHeightM, conditionsLatitude, conditionsLongitude
        ]
    }

    var conditionsRequest: ConditionsRequest {
        ConditionsRequest(spotID: selectedSpot?.persistentModelID,
                          latitude: selectedSpot?.latitude, longitude: selectedSpot?.longitude,
                          date: date, durationMinutes: durationMinutes, wind: windCondition,
                          readings: conditionValues, tide: tideTrend,
                          source: conditionsSource, fetchedAt: conditionsFetchedAt)
    }

    mutating func applySurfConditions(_ snapshot: SurfConditionsSnapshot) {
        windCondition = snapshot.windCondition
        // A marine model cannot report the wave face the surfer saw.
        windSpeedKph = snapshot.windSpeedKph
        windDirectionDegrees = snapshot.windDirectionDegrees
        waveHeightMeters = snapshot.waveHeightMeters
        swellWaveHeightMeters = snapshot.swellWaveHeightMeters
        swellWavePeriodSeconds = snapshot.swellWavePeriodSeconds
        swellWaveDirectionDegrees = snapshot.swellWaveDirectionDegrees
        windWaveHeightMeters = snapshot.windWaveHeightMeters
        windWavePeriodSeconds = snapshot.windWavePeriodSeconds
        windWaveDirectionDegrees = snapshot.windWaveDirectionDegrees
        seaSurfaceTemperatureC = snapshot.seaSurfaceTemperatureC
        seaLevelHeightM = snapshot.seaLevelHeightMeters
        tideTrend = snapshot.tideTrend
        conditionsSource = snapshot.source
        conditionsFetchedAt = snapshot.fetchedAt
        conditionsLatitude = snapshot.latitude
        conditionsLongitude = snapshot.longitude
    }

    /// Everything the surfer can change, reduced to plain values so the editor
    /// can tell an untouched draft from one with work in it (and only ask
    /// "Discard?" about the latter).
    struct ChangeSignature: Equatable {
        let date: Date
        let spotName: String
        let spot: PersistentIdentifier?
        let gear: [PersistentIdentifier]
        let buddies: [PersistentIdentifier]
        let rating: Int
        let durationMinutes: Int
        let windCondition: WindCondition?
        let waveHeight: WaveHeight?
        let conditions: [Double?]
        let tideTrend: TideTrend?
        let conditionsSource: String?
        let conditionsFetchedAt: Date?
        let waveCount: Int?
        let waveFigures: [Double?]
        let waveStatsSource: WaveStatsSource?
        let linkedWorkoutID: String?
        let observedSizeConfirmed: Bool?
        let notes: String
        let media: [UUID]
        let crops: [CGRect]
    }

    var changeSignature: ChangeSignature {
        ChangeSignature(
            date: date,
            spotName: spotName,
            spot: selectedSpot?.persistentModelID,
            gear: selectedGear.map(\.persistentModelID),
            buddies: selectedBuddies.map(\.persistentModelID),
            rating: rating,
            durationMinutes: durationMinutes,
            windCondition: windCondition,
            waveHeight: waveHeight,
            conditions: conditionValues,
            tideTrend: tideTrend,
            conditionsSource: conditionsSource,
            conditionsFetchedAt: conditionsFetchedAt,
            waveCount: waveCount,
            waveFigures: [topSpeedKph, longestRideSeconds, longestRideMeters, paddleDistanceMeters],
            waveStatsSource: waveStatsSource,
            linkedWorkoutID: linkedWorkoutID,
            observedSizeConfirmed: observedSizeConfirmed,
            notes: notes,
            media: mediaItems.map(\.id),
            crops: mediaItems.map(\.cropRect)
        )
    }
}

struct SessionMediaDraftItem: Identifiable {
    enum Source {
        case existing(SessionMedia)
        case newPhoto(photoData: Data, thumbnailData: Data?)
        case newVideo(temporaryURL: URL, thumbnailData: Data?)
    }

    let id: UUID
    let kind: SessionMediaKind
    let createdAt: Date
    let source: Source
    /// Staged normalized preview crop; committed to SessionMedia on Save.
    var cropRect: CGRect

    init(existing media: SessionMedia) {
        self.init(
            id: UUID(),
            kind: media.kind,
            createdAt: media.createdAt,
            source: .existing(media),
            cropRect: media.cropRect
        )
    }

    static func newPhoto(photoData: Data, thumbnailData: Data?) -> SessionMediaDraftItem {
        SessionMediaDraftItem(
            id: UUID(),
            kind: .photo,
            createdAt: Date(),
            source: .newPhoto(photoData: photoData, thumbnailData: thumbnailData),
            cropRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    static func newVideo(temporaryURL: URL, thumbnailData: Data?) -> SessionMediaDraftItem {
        SessionMediaDraftItem(
            id: UUID(),
            kind: .video,
            createdAt: Date(),
            source: .newVideo(temporaryURL: temporaryURL, thumbnailData: thumbnailData),
            cropRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    init(id: UUID, kind: SessionMediaKind, createdAt: Date, source: Source, cropRect: CGRect) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.source = source
        self.cropRect = cropRect
    }

    var existingMedia: SessionMedia? {
        if case .existing(let media) = source {
            return media
        }
        return nil
    }

    var photoData: Data? {
        switch source {
        case .existing(let media):
            return media.photoData
        case .newPhoto(let photoData, _):
            return photoData
        case .newVideo:
            return nil
        }
    }

    var thumbnailData: Data? {
        switch source {
        case .existing(let media):
            return media.thumbnailData
        case .newPhoto(_, let thumbnailData):
            return thumbnailData
        case .newVideo(_, let thumbnailData):
            return thumbnailData
        }
    }

    var temporaryVideoURL: URL? {
        if case .newVideo(let url, _) = source {
            return url
        }
        return nil
    }
}
