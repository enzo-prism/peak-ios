import Foundation
import SwiftData

nonisolated struct PeakExport: Codable, Sendable {
    let schemaVersion: String
    let exportedAt: String
    let sessions: [SessionExport]
    let spots: [SpotExport]
    let gear: [GearExport]
    let buddies: [BuddyExport]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case exportedAt = "exported_at"
        case sessions
        case spots
        case gear
        case buddies
    }
}

nonisolated struct SessionExport: Codable, Sendable {
    let id: String
    let date: String
    let spotId: String?
    let spotName: String?
    let rating: Int
    let durationMinutes: Int?
    let windCondition: String?
    let waveHeight: String?
    let windSpeedKph: Double?
    let windDirectionDegrees: Double?
    let waveHeightMeters: Double?
    let swellWaveHeightMeters: Double?
    let swellWavePeriodSeconds: Double?
    let swellWaveDirectionDegrees: Double?
    let windWaveHeightMeters: Double?
    let windWavePeriodSeconds: Double?
    let windWaveDirectionDegrees: Double?
    let seaSurfaceTemperatureC: Double?
    let seaLevelHeightM: Double?
    let tideTrend: String?
    let conditionsSource: String?
    let conditionsFetchedAt: String?
    let conditionsLatitude: Double?
    let conditionsLongitude: Double?
    let waveCount: Int?
    let topSpeedKph: Double?
    let longestRideSeconds: Double?
    let longestRideMeters: Double?
    let paddleDistanceMeters: Double?
    let waveStatsSource: String?
    let linkedWorkoutID: String?
    var nextTimeNote: String? = nil
    var wouldRideBoardAgain: Bool? = nil
    var observedSizeConfirmed: Bool? = nil
    var surfPlanSnapshot: Data? = nil
    let notes: String
    let buddyIds: [String]
    let gearIds: [String]
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case date
        case spotId = "spot_id"
        case spotName = "spot_name"
        case rating
        case durationMinutes = "duration_minutes"
        case windCondition = "wind_condition"
        case waveHeight = "wave_height"
        case windSpeedKph = "wind_speed_kph"
        case windDirectionDegrees = "wind_direction_degrees"
        case waveHeightMeters = "wave_height_meters"
        case swellWaveHeightMeters = "swell_wave_height_meters"
        case swellWavePeriodSeconds = "swell_wave_period_seconds"
        case swellWaveDirectionDegrees = "swell_wave_direction_degrees"
        case windWaveHeightMeters = "wind_wave_height_meters"
        case windWavePeriodSeconds = "wind_wave_period_seconds"
        case windWaveDirectionDegrees = "wind_wave_direction_degrees"
        case seaSurfaceTemperatureC = "sea_surface_temperature_c"
        case seaLevelHeightM = "sea_level_height_m"
        case tideTrend = "tide_trend"
        case conditionsSource = "conditions_source"
        case conditionsFetchedAt = "conditions_fetched_at"
        case conditionsLatitude = "conditions_latitude"
        case conditionsLongitude = "conditions_longitude"
        case waveCount = "wave_count"
        case topSpeedKph = "top_speed_kph"
        case longestRideSeconds = "longest_ride_seconds"
        case longestRideMeters = "longest_ride_meters"
        case paddleDistanceMeters = "paddle_distance_meters"
        case waveStatsSource = "wave_stats_source"
        case linkedWorkoutID = "linked_workout_id"
        case nextTimeNote = "next_time_note"
        case wouldRideBoardAgain = "would_ride_board_again"
        case observedSizeConfirmed = "observed_size_confirmed"
        case surfPlanSnapshot = "surf_plan_snapshot"
        case notes
        case buddyIds = "buddy_ids"
        case gearIds = "gear_ids"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

nonisolated struct SpotExport: Codable, Sendable {
    let id: String
    let name: String
    let locationName: String?
    let latitude: Double?
    let longitude: Double?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case locationName = "location_name"
        case latitude
        case longitude
        case createdAt = "created_at"
    }
}

nonisolated struct GearExport: Codable, Sendable {
    let id: String
    let name: String
    let kind: String
    let brand: String?
    let model: String?
    let size: String?
    let volumeLiters: Double?
    let notes: String?
    let photoData: String?
    let isArchived: Bool?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case brand
        case model
        case size
        case volumeLiters = "volume_liters"
        case notes
        case photoData = "photo_data"
        case isArchived = "is_archived"
        case createdAt = "created_at"
    }
}

nonisolated struct BuddyExport: Codable, Sendable {
    let id: String
    let name: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case createdAt = "created_at"
    }
}

// MARK: - Full-backup file (`.peakbackup`)

/// A single self-contained `.peakbackup` document: the standard JSON `export`
/// plus a `manifest` that inlines every piece of session media as base64 so the
/// backup is portable in one file (no sidecars, no zip/AppleArchive framework).
nonisolated struct PeakBackupFile: Codable, Sendable {
    let export: PeakExport
    let manifest: PeakBackupManifest

    enum CodingKeys: String, CodingKey {
        case export
        case manifest
    }
}

/// Media manifest carried alongside the export inside a `.peakbackup` file.
/// Extends the JSON export with media entries WITHOUT touching the SwiftData
/// schema: each media binary is inlined as a base64 string on its entry and
/// linked back to its owning session by `sessionId`.
nonisolated struct PeakBackupManifest: Codable, Sendable {
    let backupVersion: String
    let exportedAt: String
    let media: [SessionMediaBackupEntry]

    enum CodingKeys: String, CodingKey {
        case backupVersion = "backup_version"
        case exportedAt = "exported_at"
        case media
    }
}

nonisolated struct SessionMediaBackupEntry: Codable, Sendable {
    /// Stable identifier minted at backup time (diagnostics only; not persisted).
    let id: String
    /// Matches `SessionExport.id` (the owning session's UUID, or a legacy timestamp).
    let sessionId: String
    let kind: String
    let sortIndex: Int
    let cropOriginX: Double
    let cropOriginY: Double
    let cropWidth: Double
    let cropHeight: Double
    let createdAt: String
    /// Inlined binaries as base64 (nil when that binary isn't part of the entry).
    let photoBase64: String?
    let thumbnailBase64: String?
    let videoBase64: String?

    enum CodingKeys: String, CodingKey {
        case id
        case sessionId = "session_id"
        case kind
        case sortIndex = "sort_index"
        case cropOriginX = "crop_origin_x"
        case cropOriginY = "crop_origin_y"
        case cropWidth = "crop_width"
        case cropHeight = "crop_height"
        case createdAt = "created_at"
        case photoBase64 = "photo_base64"
        case thumbnailBase64 = "thumbnail_base64"
        case videoBase64 = "video_base64"
    }
}

enum ImportMode {
    case merge
    case replace
}

enum PeakExportManager {
    static let schemaVersion = "peak_export_v2"

    static func makeExport(
        sessions: [SurfSession],
        spots: [Spot],
        gear: [Gear],
        buddies: [Buddy],
        now: Date = Date()
    ) -> PeakExport {
        let exportedAt = ExportDateFormatter.string(from: now)
        let spotExports = spots.sorted { $0.name < $1.name }.map { spot in
            SpotExport(
                id: spot.key,
                name: spot.name,
                locationName: spot.locationName,
                latitude: spot.latitude,
                longitude: spot.longitude,
                createdAt: ExportDateFormatter.string(from: spot.createdAt)
            )
        }
        let gearExports = gear.sorted { $0.name < $1.name }.map { item in
            GearExport(
                id: item.key,
                name: item.name,
                kind: item.kind.rawValue,
                brand: item.brand,
                model: item.model,
                size: item.size,
                volumeLiters: item.volumeLiters,
                notes: item.notes,
                photoData: item.photoData?.base64EncodedString(),
                isArchived: item.isArchived,
                createdAt: ExportDateFormatter.string(from: item.createdAt)
            )
        }
        let buddyExports = buddies.sorted { $0.name < $1.name }.map { buddy in
            BuddyExport(
                id: buddy.key,
                name: buddy.name,
                createdAt: ExportDateFormatter.string(from: buddy.createdAt)
            )
        }
        let sessionExports = sessions.sorted { $0.createdAt < $1.createdAt }.map { session in
            SessionExport(
                id: SessionIntentQueries.identifier(for: session),
                date: ExportDateFormatter.string(from: session.date),
                spotId: session.spot?.key,
                spotName: session.spot?.name,
                rating: session.rating,
                durationMinutes: session.durationMinutes,
                windCondition: session.windCondition?.rawValue,
                waveHeight: session.waveHeight?.rawValue,
                windSpeedKph: session.windSpeedKph,
                windDirectionDegrees: session.windDirectionDegrees,
                waveHeightMeters: session.waveHeightMeters,
                swellWaveHeightMeters: session.swellWaveHeightMeters,
                swellWavePeriodSeconds: session.swellWavePeriodSeconds,
                swellWaveDirectionDegrees: session.swellWaveDirectionDegrees,
                windWaveHeightMeters: session.windWaveHeightMeters,
                windWavePeriodSeconds: session.windWavePeriodSeconds,
                windWaveDirectionDegrees: session.windWaveDirectionDegrees,
                seaSurfaceTemperatureC: session.seaSurfaceTemperatureC,
                seaLevelHeightM: session.seaLevelHeightM,
                tideTrend: session.tideTrend,
                conditionsSource: session.conditionsSource,
                conditionsFetchedAt: session.conditionsFetchedAt.map(ExportDateFormatter.string(from:)),
                conditionsLatitude: session.conditionsLatitude,
                conditionsLongitude: session.conditionsLongitude,
                waveCount: session.waveCount,
                topSpeedKph: session.topSpeedKph,
                longestRideSeconds: session.longestRideSeconds,
                longestRideMeters: session.longestRideMeters,
                paddleDistanceMeters: session.paddleDistanceMeters,
                waveStatsSource: session.waveStatsSource,
                linkedWorkoutID: session.linkedWorkoutID,
                nextTimeNote: session.nextTimeNote,
                wouldRideBoardAgain: session.wouldRideBoardAgain,
                observedSizeConfirmed: session.observedSizeConfirmed,
                surfPlanSnapshot: session.surfPlanSnapshot,
                notes: session.notes,
                buddyIds: session.buddies.map(\.key),
                gearIds: session.gear.map(\.key),
                createdAt: ExportDateFormatter.string(from: session.createdAt),
                updatedAt: ExportDateFormatter.string(from: session.updatedAt)
            )
        }

        return PeakExport(
            schemaVersion: schemaVersion,
            exportedAt: exportedAt,
            sessions: sessionExports,
            spots: spotExports,
            gear: gearExports,
            buddies: buddyExports
        )
    }

    nonisolated static func jsonData(from export: PeakExport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    nonisolated static func decodeJSON(_ data: Data) throws -> PeakExport {
        let decoder = JSONDecoder()
        return try decoder.decode(PeakExport.self, from: data)
    }

    static func exportJSONFile(
        sessions: [SurfSession],
        spots: [Spot],
        gear: [Gear],
        buddies: [Buddy]
    ) throws -> URL {
        let export = makeExport(sessions: sessions, spots: spots, gear: gear, buddies: buddies)
        return try exportJSONFile(from: export)
    }

    nonisolated static func exportJSONFile(from export: PeakExport) throws -> URL {
        let data = try jsonData(from: export)
        let url = exportURL(prefix: "Peak-Export", fileExtension: "json")
        try data.write(to: url, options: [.atomic])
        return url
    }

    static func exportCSVFile(sessions: [SurfSession]) throws -> URL {
        let csv = sessionsCSV(sessions: sessions)
        let url = exportURL(prefix: "Peak-Sessions", fileExtension: "csv")
        guard let data = csv.data(using: .utf8) else {
            throw ExportError.encodingFailed
        }
        try data.write(to: url, options: [.atomic])
        return url
    }

    nonisolated static func exportCSVFile(from export: PeakExport) throws -> URL {
        let csv = sessionsCSV(export: export)
        let url = exportURL(prefix: "Peak-Sessions", fileExtension: "csv")
        guard let data = csv.data(using: .utf8) else {
            throw ExportError.encodingFailed
        }
        try data.write(to: url, options: [.atomic])
        return url
    }

    static func sessionsCSV(sessions: [SurfSession]) -> String {
        var rows = [
            "id,date,spotName,rating,notes,buddyNames,gearSummary,windCondition,waveHeight,windSpeedKph,windDirectionDegrees,waveHeightMeters,swellWaveHeightMeters,swellWavePeriodSeconds,swellWaveDirectionDegrees,windWaveHeightMeters,windWavePeriodSeconds,windWaveDirectionDegrees,seaSurfaceTemperatureC,seaLevelHeightM,tideTrend,conditionsSource,conditionsFetchedAt,conditionsLatitude,conditionsLongitude,waveCount,topSpeedKph,longestRideSeconds,longestRideMeters,paddleDistanceMeters,waveStatsSource,nextTimeNote,wouldRideBoardAgain,observedSizeConfirmed,planSnapshotJSON"
        ]
        for session in sessions {
            let id = SessionIntentQueries.identifier(for: session)
            let date = ExportDateFormatter.string(from: session.date)
            let spotName = session.spot?.name ?? ""
            let rating = "\(session.rating)"
            let notes = session.notes
            let buddyNames = session.buddies.map(\.name).joined(separator: ", ")
            let gearSummary = session.gear.map { "\($0.name) (\($0.kind.label))" }.joined(separator: ", ")
            let windCondition = session.windCondition?.label ?? ""
            let waveHeight = session.waveHeight?.label ?? ""
            let windSpeedKph = session.windSpeedKph.map { String($0) } ?? ""
            let windDirectionDegrees = session.windDirectionDegrees.map { String($0) } ?? ""
            let waveHeightMeters = session.waveHeightMeters.map { String($0) } ?? ""
            let swellWaveHeightMeters = session.swellWaveHeightMeters.map { String($0) } ?? ""
            let swellWavePeriodSeconds = session.swellWavePeriodSeconds.map { String($0) } ?? ""
            let swellWaveDirectionDegrees = session.swellWaveDirectionDegrees.map { String($0) } ?? ""
            let windWaveHeightMeters = session.windWaveHeightMeters.map { String($0) } ?? ""
            let windWavePeriodSeconds = session.windWavePeriodSeconds.map { String($0) } ?? ""
            let windWaveDirectionDegrees = session.windWaveDirectionDegrees.map { String($0) } ?? ""
            let seaSurfaceTemperatureC = session.seaSurfaceTemperatureC.map { String($0) } ?? ""
            let seaLevelHeightM = session.seaLevelHeightM.map { String($0) } ?? ""
            let tideTrend = session.tideTrend ?? ""
            let waveCount = session.waveCount.map { String($0) } ?? ""
            let topSpeedKph = session.topSpeedKph.map { String($0) } ?? ""
            let longestRideSeconds = session.longestRideSeconds.map { String($0) } ?? ""
            let longestRideMeters = session.longestRideMeters.map { String($0) } ?? ""
            let paddleDistanceMeters = session.paddleDistanceMeters.map { String($0) } ?? ""
            let waveStatsSource = session.waveStatsSource ?? ""
            let conditionsSource = session.conditionsSource ?? ""
            let conditionsFetchedAt = session.conditionsFetchedAt.map(ExportDateFormatter.string(from:)) ?? ""
            let conditionsLatitude = session.conditionsLatitude.map { String($0) } ?? ""
            let conditionsLongitude = session.conditionsLongitude.map { String($0) } ?? ""

            let row = [
                id,
                date,
                spotName,
                rating,
                notes,
                buddyNames,
                gearSummary,
                windCondition,
                waveHeight,
                windSpeedKph,
                windDirectionDegrees,
                waveHeightMeters,
                swellWaveHeightMeters,
                swellWavePeriodSeconds,
                swellWaveDirectionDegrees,
                windWaveHeightMeters,
                windWavePeriodSeconds,
                windWaveDirectionDegrees,
                seaSurfaceTemperatureC,
                seaLevelHeightM,
                tideTrend,
                conditionsSource,
                conditionsFetchedAt,
                conditionsLatitude,
                conditionsLongitude,
                waveCount,
                topSpeedKph,
                longestRideSeconds,
                longestRideMeters,
                paddleDistanceMeters,
                waveStatsSource,
                session.nextTimeNote ?? "",
                session.wouldRideBoardAgain.map { String($0) } ?? "",
                session.observedSizeConfirmed.map { String($0) } ?? "",
                session.surfPlanSnapshot.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            ].map(csvEscape).joined(separator: ",")
            rows.append(row)
        }
        return rows.joined(separator: "\n")
    }

    nonisolated static func sessionsCSV(export: PeakExport) -> String {
        var rows = [
            "id,date,spotName,rating,notes,buddyNames,gearSummary,windCondition,waveHeight,windSpeedKph,windDirectionDegrees,waveHeightMeters,swellWaveHeightMeters,swellWavePeriodSeconds,swellWaveDirectionDegrees,windWaveHeightMeters,windWavePeriodSeconds,windWaveDirectionDegrees,seaSurfaceTemperatureC,seaLevelHeightM,tideTrend,conditionsSource,conditionsFetchedAt,conditionsLatitude,conditionsLongitude,waveCount,topSpeedKph,longestRideSeconds,longestRideMeters,paddleDistanceMeters,waveStatsSource,nextTimeNote,wouldRideBoardAgain,observedSizeConfirmed,planSnapshotJSON"
        ]
        let spotLookup = Dictionary(uniqueKeysWithValues: export.spots.map { ($0.id, $0.name) })
        let gearLookup = Dictionary(uniqueKeysWithValues: export.gear.map { ($0.id, $0) })
        let buddyLookup = Dictionary(uniqueKeysWithValues: export.buddies.map { ($0.id, $0.name) })

        for session in export.sessions {
            let spotName = session.spotName ?? (session.spotId.flatMap { spotLookup[$0] } ?? "")
            let buddyNames = session.buddyIds.compactMap { buddyLookup[$0] }.joined(separator: ", ")
            let gearSummary = session.gearIds.compactMap { id -> String? in
                guard let gear = gearLookup[id] else { return nil }
                let kindLabel = GearKind(rawValue: gear.kind)?.label ?? gear.kind
                return "\(gear.name) (\(kindLabel))"
            }.joined(separator: ", ")
            let windCondition = session.windCondition.flatMap { WindCondition(rawValue: $0)?.label } ?? ""
            let waveHeight = session.waveHeight.flatMap { WaveHeight(rawValue: $0)?.label } ?? ""
            let windSpeedKph = session.windSpeedKph.map { String($0) } ?? ""
            let windDirectionDegrees = session.windDirectionDegrees.map { String($0) } ?? ""
            let waveHeightMeters = session.waveHeightMeters.map { String($0) } ?? ""
            let swellWaveHeightMeters = session.swellWaveHeightMeters.map { String($0) } ?? ""
            let swellWavePeriodSeconds = session.swellWavePeriodSeconds.map { String($0) } ?? ""
            let swellWaveDirectionDegrees = session.swellWaveDirectionDegrees.map { String($0) } ?? ""
            let windWaveHeightMeters = session.windWaveHeightMeters.map { String($0) } ?? ""
            let windWavePeriodSeconds = session.windWavePeriodSeconds.map { String($0) } ?? ""
            let windWaveDirectionDegrees = session.windWaveDirectionDegrees.map { String($0) } ?? ""
            let seaSurfaceTemperatureC = session.seaSurfaceTemperatureC.map { String($0) } ?? ""
            let seaLevelHeightM = session.seaLevelHeightM.map { String($0) } ?? ""
            let tideTrend = session.tideTrend ?? ""
            let waveCount = session.waveCount.map { String($0) } ?? ""
            let topSpeedKph = session.topSpeedKph.map { String($0) } ?? ""
            let longestRideSeconds = session.longestRideSeconds.map { String($0) } ?? ""
            let longestRideMeters = session.longestRideMeters.map { String($0) } ?? ""
            let paddleDistanceMeters = session.paddleDistanceMeters.map { String($0) } ?? ""
            let waveStatsSource = session.waveStatsSource ?? ""
            let conditionsSource = session.conditionsSource ?? ""
            let conditionsFetchedAt = session.conditionsFetchedAt ?? ""
            let conditionsLatitude = session.conditionsLatitude.map { String($0) } ?? ""
            let conditionsLongitude = session.conditionsLongitude.map { String($0) } ?? ""

            let row = [
                session.id,
                session.date,
                spotName,
                "\(session.rating)",
                session.notes,
                buddyNames,
                gearSummary,
                windCondition,
                waveHeight,
                windSpeedKph,
                windDirectionDegrees,
                waveHeightMeters,
                swellWaveHeightMeters,
                swellWavePeriodSeconds,
                swellWaveDirectionDegrees,
                windWaveHeightMeters,
                windWavePeriodSeconds,
                windWaveDirectionDegrees,
                seaSurfaceTemperatureC,
                seaLevelHeightM,
                tideTrend,
                conditionsSource,
                conditionsFetchedAt,
                conditionsLatitude,
                conditionsLongitude,
                waveCount,
                topSpeedKph,
                longestRideSeconds,
                longestRideMeters,
                paddleDistanceMeters,
                waveStatsSource,
                session.nextTimeNote ?? "",
                session.wouldRideBoardAgain.map { String($0) } ?? "",
                session.observedSizeConfirmed.map { String($0) } ?? "",
                session.surfPlanSnapshot.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            ].map(csvEscape).joined(separator: ",")
            rows.append(row)
        }

        return rows.joined(separator: "\n")
    }

    /// Commit the import before reporting success. Existing pending UI edits
    /// are saved first, so a failed import never loses those edits.
    static func applyImport(
        _ export: PeakExport,
        mode: ImportMode,
        context: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        _ = try validateImport(export, mode: mode, context: context)
        try withImportTransaction(context: context, save: save) { transaction in
            _ = try stageImport(export, mode: mode, context: transaction)
        }
    }

    /// Use a private context for deletion-heavy imports. SwiftData rollback of
    /// a cascade-deleted SessionMedia graph can trap while creating snapshots
    /// of external-storage backing data. Failed work is instead discarded with
    /// this autosave-disabled context; the caller's live models are untouched.
    /// No model escapes this scope. Successful callers must refresh their UI
    /// context in response to peakLibraryDidImport to avoid stale cached models.
    static func withImportTransaction(
        context: ModelContext,
        save: (ModelContext) throws -> Void,
        operation: (ModelContext) throws -> Void
    ) throws {
        if context.hasChanges { try context.save() }
        let transaction = ModelContext(context.container)
        transaction.autosaveEnabled = false
        let originals = try videoFileNames(context: transaction)
        try operation(transaction)
        let retained = try videoFileNames(context: transaction)
        try save(transaction)
        for name in originals.subtracting(retained) {
            SessionMediaStore.deleteVideoFile(named: name)
        }
        NotificationCenter.default.post(name: .peakLibraryDidImport, object: context.container)
    }

    private static func videoFileNames(context: ModelContext) throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<SessionMedia>()).compactMap(\.videoFileName))
    }

    /// Identity checks run before changing any model or relationship.
    @discardableResult
    static func validateImport(
        _ export: PeakExport, mode: ImportMode, context: ModelContext
    ) throws -> [String: SurfSession] {
        guard [schemaVersion, "peak_export_v1"].contains(export.schemaVersion) else {
            throw ExportError.unsupportedSchema
        }
        // Resolve every identity before modifying relationships or deleting data.
        // Legacy timestamp collisions cannot be resolved safely from an old file.
        let existing = mode == .merge ? try context.fetch(FetchDescriptor<SurfSession>()) : []
        var matched: [String: SurfSession] = [:]
        var seenIDs: Set<String> = []
        var seenLegacyDates: Set<Int64> = []
        var matchedRows: Set<PersistentIdentifier> = []
        for row in export.sessions {
            guard let createdAt = ExportDateFormatter.date(from: row.createdAt) else {
                throw ExportError.invalidSessionIdentity
            }
            let uuid = UUID(uuidString: row.id)
            let canonical = uuid?.uuidString ?? row.id
            guard seenIDs.insert(canonical).inserted else { throw ExportError.ambiguousSessionIdentity }
            let candidates: [SurfSession]
            if let uuid {
                candidates = existing.filter { $0.sessionID == uuid }
            } else {
                guard ExportDateFormatter.date(from: row.id) != nil else { throw ExportError.invalidSessionIdentity }
                let key = SurfSession.millisecondsKey(for: createdAt)
                guard seenLegacyDates.insert(key).inserted else { throw ExportError.ambiguousSessionIdentity }
                candidates = existing.filter { SurfSession.millisecondsKey(for: $0.createdAt) == key }
            }
            guard candidates.count <= 1 else { throw ExportError.ambiguousSessionIdentity }
            if let candidate = candidates.first {
                guard matchedRows.insert(candidate.persistentModelID).inserted else { throw ExportError.ambiguousSessionIdentity }
                matched[row.id] = candidate
            }
        }
        return matched
    }

    /// Stage only; the caller must use withImportTransaction to commit and
    /// perform deferred file cleanup. Backup restore adds media in this scope.
    static func stageImport(
        _ export: PeakExport, mode: ImportMode, context: ModelContext
    ) throws -> [String: SurfSession] {
        let matched = try validateImport(export, mode: mode, context: context)
        var imported: [String: SurfSession] = [:]
        if mode == .replace {
            try context.resetAllData(deleteMediaFiles: false)
        }

        var spotById: [String: Spot] = [:]
        for spotExport in export.spots {
            let createdAt = ExportDateFormatter.date(from: spotExport.createdAt) ?? Date()
            if let existing = context.existingSpot(named: spotExport.name) {
                existing.name = spotExport.name
                existing.key = Spot.makeKey(from: spotExport.name)
                // Merge must not lose local data: only overwrite an optional field
                // when the import actually carries a value, so importing a stale
                // export can't wipe a pin/location the user added locally.
                existing.locationName = spotExport.locationName ?? existing.locationName
                existing.latitude = spotExport.latitude ?? existing.latitude
                existing.longitude = spotExport.longitude ?? existing.longitude
                existing.createdAt = createdAt
                spotById[spotExport.id] = existing
            } else {
                let spot = Spot(
                    name: spotExport.name,
                    locationName: spotExport.locationName,
                    latitude: spotExport.latitude,
                    longitude: spotExport.longitude,
                    createdAt: createdAt
                )
                context.insert(spot)
                spotById[spotExport.id] = spot
            }
        }

        var gearById: [String: Gear] = [:]
        for gearExport in export.gear {
            let kind = GearKind(rawValue: gearExport.kind) ?? .other
            let createdAt = ExportDateFormatter.date(from: gearExport.createdAt) ?? Date()
            let photoData = gearExport.photoData.flatMap { Data(base64Encoded: $0) }
            let isArchived = gearExport.isArchived ?? false
            if let existing = context.existingGear(named: gearExport.name, kind: kind) {
                existing.name = gearExport.name
                existing.kind = kind
                existing.key = Gear.makeKey(name: gearExport.name, kind: kind)
                // Merge must not lose local data: only overwrite an optional field
                // when the import carries a value (a stale export shouldn't blank
                // out gear details the user filled in locally).
                existing.brand = gearExport.brand ?? existing.brand
                existing.model = gearExport.model ?? existing.model
                existing.size = gearExport.size ?? existing.size
                existing.volumeLiters = gearExport.volumeLiters ?? existing.volumeLiters
                existing.notes = gearExport.notes ?? existing.notes
                existing.photoData = photoData ?? existing.photoData
                existing.isArchived = isArchived
                existing.createdAt = createdAt
                gearById[gearExport.id] = existing
            } else {
                let gear = Gear(
                    name: gearExport.name,
                    kind: kind,
                    brand: gearExport.brand,
                    model: gearExport.model,
                    size: gearExport.size,
                    volumeLiters: gearExport.volumeLiters,
                    notes: gearExport.notes,
                    photoData: photoData,
                    isArchived: isArchived,
                    createdAt: createdAt
                )
                context.insert(gear)
                gearById[gearExport.id] = gear
            }
        }

        var buddyById: [String: Buddy] = [:]
        for buddyExport in export.buddies {
            let createdAt = ExportDateFormatter.date(from: buddyExport.createdAt) ?? Date()
            if let existing = context.existingBuddy(named: buddyExport.name) {
                existing.name = buddyExport.name
                existing.key = Buddy.makeKey(from: buddyExport.name)
                existing.createdAt = createdAt
                buddyById[buddyExport.id] = existing
            } else {
                let buddy = Buddy(name: buddyExport.name, createdAt: createdAt)
                context.insert(buddy)
                buddyById[buddyExport.id] = buddy
            }
        }

        for sessionExport in export.sessions {
            guard let createdAt = ExportDateFormatter.date(from: sessionExport.createdAt) else { continue }
            let existingSession = matched[sessionExport.id]
            let session = existingSession ?? SurfSession(
                date: Date(),
                spot: nil,
                createdAt: createdAt,
                updatedAt: createdAt
            )

            if let uuid = UUID(uuidString: sessionExport.id) { session.sessionID = uuid }
            imported[sessionExport.id] = session
            session.date = ExportDateFormatter.date(from: sessionExport.date) ?? session.date
            session.rating = SurfSession.clampedRating(sessionExport.rating)
            session.durationMinutes = SurfSession.normalizedDuration(sessionExport.durationMinutes)
            session.windCondition = sessionExport.windCondition.flatMap(WindCondition.init)
            session.waveHeight = sessionExport.waveHeight.flatMap(WaveHeight.init)
            session.windSpeedKph = sessionExport.windSpeedKph
            session.windDirectionDegrees = sessionExport.windDirectionDegrees
            session.waveHeightMeters = sessionExport.waveHeightMeters
            session.swellWaveHeightMeters = sessionExport.swellWaveHeightMeters
            session.swellWavePeriodSeconds = sessionExport.swellWavePeriodSeconds
            session.swellWaveDirectionDegrees = sessionExport.swellWaveDirectionDegrees
            session.windWaveHeightMeters = sessionExport.windWaveHeightMeters
            session.windWavePeriodSeconds = sessionExport.windWavePeriodSeconds
            session.windWaveDirectionDegrees = sessionExport.windWaveDirectionDegrees
            session.seaSurfaceTemperatureC = sessionExport.seaSurfaceTemperatureC
            session.seaLevelHeightM = sessionExport.seaLevelHeightM
            session.tideTrend = sessionExport.tideTrend
            session.conditionsSource = sessionExport.conditionsSource
            session.conditionsFetchedAt = sessionExport.conditionsFetchedAt.flatMap(ExportDateFormatter.date(from:))
            session.conditionsLatitude = sessionExport.conditionsLatitude
            session.conditionsLongitude = sessionExport.conditionsLongitude
            session.waveCount = sessionExport.waveCount
            session.topSpeedKph = sessionExport.topSpeedKph
            session.longestRideSeconds = sessionExport.longestRideSeconds
            session.longestRideMeters = sessionExport.longestRideMeters
            session.paddleDistanceMeters = sessionExport.paddleDistanceMeters
            session.waveStatsSource = sessionExport.waveStatsSource
            session.linkedWorkoutID = sessionExport.linkedWorkoutID
            session.nextTimeNote = sessionExport.nextTimeNote
            session.wouldRideBoardAgain = sessionExport.wouldRideBoardAgain
            session.observedSizeConfirmed = sessionExport.observedSizeConfirmed
            session.surfPlanSnapshot = sessionExport.surfPlanSnapshot
            session.notes = sessionExport.notes
            session.createdAt = createdAt
            session.updatedAt = ExportDateFormatter.date(from: sessionExport.updatedAt) ?? createdAt

            if let spotId = sessionExport.spotId, let spot = spotById[spotId] {
                session.spot = spot
            } else if let spotName = sessionExport.spotName {
                session.spot = context.upsertSpot(named: spotName)
            }

            session.gear = sessionExport.gearIds.compactMap { gearById[$0] }
            session.buddies = sessionExport.buddyIds.compactMap { buddyById[$0] }

            if existingSession == nil {
                context.insert(session)
            }
        }
        return imported
    }

    nonisolated private static func exportURL(prefix: String, fileExtension: String) -> URL {
        let timestamp = ExportDateFormatter.fileSafeString(from: Date())
        let filename = "\(prefix)-\(timestamp).\(fileExtension)"
        return FileManager.default.temporaryDirectory.appendingPathComponent(filename)
    }

    nonisolated private static func csvEscape(_ value: String) -> String {
        // Neutralize spreadsheet formula/command injection: a cell beginning with
        // =, +, -, or @ is executed as a formula by Excel/Sheets. Prefix a single
        // quote — but skip values that parse as a plain number, so legitimate
        // negatives (e.g. a west longitude like -117.593) aren't mangled into text.
        var sanitized = value
        if let first = value.first, "=+-@".contains(first), Double(value) == nil {
            sanitized = "'" + value
        }
        let needsEscaping = sanitized.contains(",") || sanitized.contains("\"")
            || sanitized.contains("\n") || sanitized.contains("\r")
        if needsEscaping {
            let escaped = sanitized.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return sanitized
    }
}

enum ExportError: LocalizedError {
    case encodingFailed
    case unsupportedSchema
    case invalidSessionIdentity
    case ambiguousSessionIdentity

    var errorDescription: String? {
        switch self {
        case .encodingFailed: return "The export could not be encoded."
        case .unsupportedSchema: return "This export format is not supported by this version of Peak."
        case .invalidSessionIdentity: return "A session in this file has an invalid identity or creation date. No sessions were imported."
        case .ambiguousSessionIdentity: return "This file or your library contains sessions with the same legacy identity. Peak cannot safely decide which session to replace. No sessions were imported. Export a new backup from the original library using the latest Peak."
        }
    }
}

enum ExportDateFormatter {
    // Cache the formatter instead of allocating a fresh one per call: export and
    // restore invoke this O(sessions + media) times. Serialize all access to
    // the non-Sendable formatter, including its internal lazy initialization,
    // across main-actor export snapshots and concurrent media work.
    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated static func string(from date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return iso8601.string(from: date)
    }

    nonisolated static func date(from string: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return iso8601.date(from: string)
    }

    nonisolated static func fileSafeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}


extension Notification.Name {
    /// A private context deleted sessions (or otherwise retired models). The UI
    /// model context is recreated so no view keeps a deleted model alive.
    static let peakLibraryDidChange = Notification.Name("peakLibraryDidChange")
    /// The session editor committed a *new* session through its staging
    /// context. Nothing the UI holds changed, so on iOS 18+ the lists pick up
    /// the insert and the view tree (and every navigation stack) stays put.
    /// Edits post `peakLibraryDidChange`: held models are not refreshed by a
    /// commit from another context.
    static let peakSessionDidSave = Notification.Name("peakSessionDidSave")
    /// A private import context committed. Recreate the UI model context before
    /// showing completion so existing @Query/model caches cannot show old rows.
    static let peakLibraryDidImport = Notification.Name("peakLibraryDidImport")
}
