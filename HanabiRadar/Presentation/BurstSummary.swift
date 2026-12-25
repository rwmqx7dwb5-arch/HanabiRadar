import SwiftUI
import HanabiCore

/// The figures of one burst that the result screen lists and history keeps. It holds no
/// coordinates: direction and distance are enough to draw the radar.
struct BurstSummary: Codable, Equatable, Identifiable {
    /// 1-based position in the session.
    var id: Int
    var distanceMeters: Double
    var distanceLow95: Double
    var distanceHigh95: Double
    var horizontalMeters: Double
    /// Height above the ground when `isHeightAboveGround`, otherwise above the observer.
    var heightMeters: Double
    var isHeightAboveGround: Bool
    var azimuthDegrees: Double
    var elevationDegrees: Double
    var confidence: Double
    /// Raw value of `ConfidenceCategory`.
    var confidenceLevel: String
    /// Seconds between flash and bang. Optional like the next one: sessions saved by earlier
    /// versions don't have them.
    var delaySeconds: Double?
    /// Radius around the point below the burst that holds it with 95% probability.
    var radius95Meters: Double?
    /// How wide the firework opened. A rough figure; nil when it couldn't be measured.
    var bloomMeters: Double?
    /// Seconds since the first burst of the session. Missing in sessions saved by earlier versions.
    var elapsedSeconds: Double?
    /// Only there when the user marked the flash or the bang by hand.
    var isTimedByHand: Bool?
    /// How sure it is that the bang belongs to the flash, 0...1. Missing in sessions saved by earlier versions.
    var pairingConfidence: Double?

    /// The delay, or what it must have been for this distance.
    var soundDelay: Double { delaySeconds ?? distanceMeters / LiveMeasurements.soundSpeed }

    var confidenceCategory: ConfidenceCategory { ConfidenceCategory(rawValue: confidenceLevel) ?? .low }
}

/// The distance comes from the sound and the direction from the compass, which is far worse. One
/// verdict for both would call a distance doubtful that is right within a few percent.
extension BurstSummary {
    /// Nil when it isn't known how clearly flash and bang belonged together: a wrong bang makes a
    /// wrong distance, however narrow its range.
    var distanceCertainty: ConfidenceCategory? {
        guard let pairingConfidence, distanceMeters > 0 else { return nil }
        let error = (distanceHigh95 - distanceLow95) / 2 / distanceMeters
        if error > 0.12 || pairingConfidence < 0.2 { return .low }
        return error > 0.05 || pairingConfidence < 0.4 ? .medium : .high
    }

    /// From the angle under which the user sees the area that holds the burst.
    var directionCertainty: ConfidenceCategory? {
        guard let radius95Meters else { return nil }
        let degrees = atan2(radius95Meters, max(horizontalMeters, 0)) * 180 / .pi
        return degrees <= 10 ? .high : degrees <= 25 ? .medium : .low
    }
}

extension BurstSummary {
    init(id: Int, estimate: BurstEstimate, uncertainty: UncertaintyResult, bloomAngle: Double? = nil) {
        self.init(
            id: id,
            distanceMeters: uncertainty.distanceMedian,
            distanceLow95: uncertainty.distanceLow95,
            distanceHigh95: uncertainty.distanceHigh95,
            horizontalMeters: estimate.horizontalDistance,
            heightMeters: estimate.heightAboveGround ?? estimate.relativeHeight,
            isHeightAboveGround: estimate.heightAboveGround != nil,
            azimuthDegrees: estimate.azimuthDegrees,
            elevationDegrees: estimate.elevationDegrees,
            confidence: uncertainty.confidence,
            confidenceLevel: uncertainty.confidenceCategory.rawValue,
            delaySeconds: estimate.effectiveSoundSpeed > 0
                ? estimate.lineOfSightDistance / estimate.effectiveSoundSpeed : nil,
            radius95Meters: uncertainty.horizontalEllipse.semiMajorMeters,
            bloomMeters: bloomAngle.map { $0 * uncertainty.distanceMedian }
        )
    }
}

/// How a confidence level looks everywhere in the app. Symbol and words always accompany the
/// color, so the level never depends on color alone.
enum ConfidenceStyle {
    static func symbol(_ category: ConfidenceCategory) -> String {
        switch category {
        case .high: return "checkmark.seal.fill"
        case .medium: return "circle.lefthalf.filled"
        case .low: return "exclamationmark.triangle.fill"
        }
    }

    static func color(_ category: ConfidenceCategory) -> Color {
        switch category {
        case .high: return .green
        case .medium: return .yellow
        case .low: return .orange
        }
    }
}

/// The bursts of a session side by side, as a picker that stays next to the figures it changes.
struct BurstStrip: View {
    let bursts: [BurstSummary]
    let metric: Bool
    let selectedID: Int
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                Group {
                    // A long show has hundreds, of which a few are in view.
                    if bursts.count > 30 {
                        LazyHStack(spacing: 8) { chips }
                    } else {
                        HStack(spacing: 8) { chips }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
            .onChange(of: selectedID) { _, id in withAnimation { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    private var chips: some View {
        ForEach(bursts) { burst in
            Button {
                onSelect(burst.id)
            } label: {
                chip(burst)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(burst.id == selectedID ? .isSelected : [])
            .accessibilityIdentifier("burst-row-\(burst.id)")
        }
    }

    private func chip(_ burst: BurstSummary) -> some View {
        let isSelected = burst.id == selectedID
        // Next to a distance, so about the distance where that is known.
        let certainty = burst.distanceCertainty ?? burst.confidenceCategory
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("\(burst.id) 発目")
                    .foregroundStyle(isSelected ? Theme.ember : Color.white.opacity(0.75))
                Image(systemName: ConfidenceStyle.symbol(certainty))
                    .foregroundStyle(ConfidenceStyle.color(certainty))
                    .accessibilityLabel(Text("確かさ \(Formatting.confidenceLabel(certainty))"))
            }
            .font(.caption.weight(.semibold))
            Text(verbatim: Formatting.distance(meters: burst.distanceMeters, metric: metric))
                .font(.headline.monospacedDigit())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isSelected ? Theme.ember.opacity(0.16) : Theme.cardFill, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isSelected ? Theme.ember : Theme.cardStroke, lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
