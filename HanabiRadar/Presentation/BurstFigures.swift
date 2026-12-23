import SwiftUI
import MapKit
import HanabiCore

/// Everything people ask first about one burst, in one view: how far, how sure, how high, which
/// way. Shown both for a new result and for a saved session.
struct BurstFigures<Accessory: View>: View {
    let summary: BurstSummary
    let metric: Bool
    @ViewBuilder let accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("花火までの距離（推定）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("result-view")
                Spacer()
                accessory
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: length(summary.distanceMeters))
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Theme.ember)
                    .contentTransition(.numericText())
                Text("\(length(summary.distanceLow95)) – \(length(summary.distanceHigh95)) の間（95％の確率）")
                    .font(.subheadline)
            }
            ConfidenceBadge(category: summary.confidenceCategory)
            Divider()
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .topLeading)],
                alignment: .leading, spacing: 14
            ) {
                MetricTile(
                    summary.isHeightAboveGround ? "地上からの高さ" : "目線からの高さ", length(summary.heightMeters)
                )
                MetricTile("方位", Formatting.azimuth(summary.azimuthDegrees))
                MetricTile("音が届くまで", Formatting.seconds(summary.soundDelay))
            }
            comparisons
        }
        .cardStyle()
    }

    /// The same figures in terms people can picture.
    private var comparisons: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("まっすぐ歩くと約 \(Formatting.walkingMinutes(meters: summary.horizontalMeters)) 分", systemImage: "figure.walk")
            if let height = Formatting.heightComparison(meters: summary.heightMeters) {
                Label {
                    Text(verbatim: height)
                } icon: {
                    Image(systemName: "ruler")
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}

extension BurstFigures where Accessory == EmptyView {
    init(summary: BurstSummary, metric: Bool) {
        self.init(summary: summary, metric: metric) { EmptyView() }
    }
}

/// Icon and words together, so the level never depends on color alone.
struct ConfidenceBadge: View {
    let category: ConfidenceCategory

    var body: some View {
        let color = ConfidenceStyle.color(category)
        Label {
            Text("信頼度 \(Formatting.confidenceLabel(category))")
        } icon: {
            Image(systemName: ConfidenceStyle.symbol(category))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.16), in: Capsule())
    }
}

/// A still map that opens the full one. Give it a new `id` when the model changes:
/// `initialPosition` applies once per map.
struct BurstMapCard: View {
    let model: BurstMapModel

    var body: some View {
        NavigationLink {
            BurstMapView(model: model)
        } label: {
            VStack(spacing: 0) {
                Map(initialPosition: .region(model.region), interactionModes: []) {
                    BurstMapContent(model: model)
                }
                .frame(height: 170)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                HStack {
                    Label("地図で見る", systemImage: "map")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(16)
            }
            .background(Theme.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("result-map-link")
    }
}
