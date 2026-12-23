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

    var confidenceCategory: ConfidenceCategory { ConfidenceCategory(rawValue: confidenceLevel) ?? .low }
}

extension BurstSummary {
    init(id: Int, estimate: BurstEstimate, uncertainty: UncertaintyResult) {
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
            confidenceLevel: uncertainty.confidenceCategory.rawValue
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
                HStack(spacing: 8) {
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
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
            .onChange(of: selectedID) { _, id in withAnimation { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    private func chip(_ burst: BurstSummary) -> some View {
        let isSelected = burst.id == selectedID
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("\(burst.id) 発目")
                    .foregroundStyle(isSelected ? Theme.ember : Color.white.opacity(0.75))
                Image(systemName: ConfidenceStyle.symbol(burst.confidenceCategory))
                    .foregroundStyle(ConfidenceStyle.color(burst.confidenceCategory))
                    .accessibilityLabel(Text("信頼度 \(Formatting.confidenceLabel(burst.confidenceCategory))"))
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

/// Every burst of a session, one row each. With `onSelect` the rows act as a picker.
struct BurstList: View {
    let bursts: [BurstSummary]
    let metric: Bool
    var selectedID: Int?
    var onSelect: ((Int) -> Void)?

    var body: some View {
        VStack(spacing: 6) {
            ForEach(bursts) { burst in
                if let onSelect {
                    Button {
                        onSelect(burst.id)
                    } label: {
                        row(burst)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(burst.id == selectedID ? .isSelected : [])
                    .accessibilityIdentifier("burst-row-\(burst.id)")
                } else {
                    row(burst)
                }
            }
        }
    }

    private func row(_ burst: BurstSummary) -> some View {
        let isSelected = burst.id == selectedID
        return HStack(spacing: 12) {
            Text(verbatim: "\(burst.id)")
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(isSelected ? Theme.ink : .white)
                .frame(minWidth: 30, minHeight: 30)
                .background(isSelected ? Theme.ember : Color.white.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Formatting.distance(meters: burst.distanceMeters, metric: metric))
                    .font(.headline.monospacedDigit())
                Text("\(Formatting.azimuth(burst.azimuthDegrees))・高さ \(Formatting.distance(meters: burst.heightMeters, metric: metric))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: ConfidenceStyle.symbol(burst.confidenceCategory))
                .foregroundStyle(ConfidenceStyle.color(burst.confidenceCategory))
                .accessibilityLabel(Text("信頼度 \(Formatting.confidenceLabel(burst.confidenceCategory))"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            isSelected ? Theme.ember.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
