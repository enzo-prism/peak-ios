import SwiftData
import SwiftUI

struct SessionRowView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: SurfSession
    /// Log previews attached media; History stays compact for scanning.
    var showsMediaPreviews: Bool = false
    var search = SessionSearch("")
    var criteria = HistoryFilters.SurfCriteria()

    var inList = false

    var body: some View {
        Group {
            if inList {
                details
                    .padding(.vertical, 12)
            } else {
                details
                    .padding(Theme.Spacing.l)
                    .glassCard(cornerRadius: Theme.Radius.card, tint: Theme.glassDimTint)
            }
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("history.row")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerLayout {
                Text(search.isEmpty ? session.date.sessionTitle : session.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.kelp)
                if session.rating > 0 {
                    Spacer(minLength: 0)
                    RatingStarsView(rating: session.rating)
                }
            }
            Text(session.spot?.name ?? "Unknown spot")
                .font(inList ? .headline : .system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            GlassContainer(spacing: 8) {
                // Wrap chips to a second line instead of clipping the trailing edge at large
                // Dynamic Type or when several chips (incl. wave height) are present.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        sessionChips
                    }
                    LazyVGrid(
                        columns: typeSize.isAccessibilitySize ? [GridItem(.flexible(), alignment: .leading)] : [GridItem(.adaptive(minimum: 88), spacing: 8, alignment: .leading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        sessionChips
                    }
                }
            }
            .foregroundStyle(Theme.textSecondary)

            if !session.boardNames.isEmpty {
                Label(session.boardNames, systemImage: "surfboard").font(.subheadline)
            }
            if let wind = criteria.wind {
                Label(wind.label, systemImage: "wind").font(.subheadline)
            }
            if let tide = criteria.tide {
                Label(tide.label, systemImage: "water.waves").font(.subheadline)
            }
            if let again = criteria.rideAgain {
                Text(again ? "Would ride this board again" : "Would try a different board")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.kelp)
            }
            let evidence = search.evidence(for: session)
            if !evidence.isEmpty {
                SearchEvidenceView(evidence: evidence)
            } else if let note = session.recallNote {
                Text(note).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            }
            if showsMediaPreviews && !session.media.isEmpty {
                mediaPreviewStrip
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
    }

    /// Short wave-height value for the card chip: prefers the precise measured value, falls back to
    /// the qualitative category, hidden when neither is set.
    private var waveHeightChipText: String? {
        if let height = session.observedWaveHeight { return "Observed · \(height.label)" }
        if let meters = session.waveHeightMeters {
            return "\(session.numericHeightLabel) · \(SurfConditionsFormatter.meters(meters))"
        }
        return session.waveHeight.map { "\($0.label) · source unknown" }
    }

    @ViewBuilder
    private var sessionChips: some View {
        if let wave = waveHeightChipText {
            HStack(spacing: 4) {
                Image(systemName: "water.waves")
                    .foregroundStyle(Theme.surfGreen)
                Text(wave)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption.weight(.semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Wave height \(wave)")
            .accessibilityIdentifier("history.row.waveHeight")
        }
        if !session.gear.isEmpty && session.boardNames.isEmpty {
            chip(Label("\(session.gear.count)", systemImage: "surfboard"))
                .accessibilityLabel("^[\(session.gear.count) gear item](inflect: true)")
        }
        if !session.buddies.isEmpty {
            chip(Label("\(session.buddies.count)", systemImage: "person.2"))
                .accessibilityLabel("^[\(session.buddies.count) buddy](inflect: true)")
        }
        if !session.media.isEmpty && !showsMediaPreviews {
            chip(Label("\(session.media.count)", systemImage: "photo.on.rectangle"))
                .accessibilityLabel("^[\(session.media.count) attachment](inflect: true)")
        }

    }

    private func chip<Content: View>(_ content: Content) -> some View {
        content
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private var mediaPreviewStrip: some View {
        let ordered = session.media.sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
        return HStack(spacing: 6) {
            ForEach(ordered.prefix(4), id: \.persistentModelID) { media in
                SessionMediaThumbnailView(
                    imageData: media.thumbnailData ?? media.photoData,
                    isVideo: media.kind == .video,
                    crop: media.cropRect
                )
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .glassCard(cornerRadius: 10, tint: Theme.glassDimTint, isInteractive: false)
            }
            if session.media.count > 4 {
                Text("+\(session.media.count - 4)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassCapsule(tint: Theme.glassDimTint, isInteractive: false)
            }
        }
        .accessibilityIdentifier("history.row.mediaStrip")
    }
}

private struct RatingStarsView: View {
    let rating: Int

    var body: some View {
        Label("\(rating)/5", systemImage: "star.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.kelp)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rated \(rating) out of 5")
    }
}

#Preview {
    SessionRowView(session: SurfSession(date: Date(), spot: Spot(name: "Trestles"), rating: 4, notes: "Nice lefts."))
        .padding()
        .background(Theme.background)
}

struct SearchEvidenceView: View {
    let evidence: [SessionSearch.Evidence]

    var body: some View {
        ForEach(evidence.indices, id: \.self) { index in
            let field = evidence[index]
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(field.label).font(.caption.weight(.semibold)).foregroundStyle(Theme.kelp)
                Text(field.text).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
