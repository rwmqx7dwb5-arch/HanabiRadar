import SwiftUI
import MapKit
import HanabiCore

/// One burst told from top to bottom: how far and how sure, the session's bursts to choose from,
/// where they stood in the sky, and what else is known. Shown both for a new result and for a
/// saved session.
struct BurstStory<Accessory: View>: View {
    let bursts: [BurstSummary]
    let selected: BurstSummary
    let metric: Bool
    /// Off while the microphone may still be listening for bangs.
    let allowsHaptics: Bool
    let onSelect: (Int) -> Void
    @ViewBuilder let accessory: Accessory

    var body: some View {
        VStack(spacing: 16) {
            headline
            if bursts.count > 1 {
                BurstStrip(bursts: bursts, metric: metric, selectedID: selected.id, onSelect: onSelect)
                    .padding(.horizontal, -16)      // scrolls from edge to edge
            }
            SkySceneExplorer(
                bursts: bursts, selectedID: selected.id, metric: metric, allowsHaptics: allowsHaptics, onSelect: onSelect
            )
            .padding(.horizontal, -16)
            BurstFacts(summary: selected, metric: metric)
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("花火までの距離（推定）")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("result-view")
            Text(verbatim: length(selected.distanceMeters))
                .font(.system(size: 68, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
                .contentTransition(.numericText())
            Text("\(length(selected.distanceLow95)) – \(length(selected.distanceHigh95)) の間（95％の確率）")
                .font(.subheadline)
            HStack {
                ConfidenceBadge(category: selected.confidenceCategory)
                Spacer()
                accessory
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}

extension BurstStory where Accessory == EmptyView {
    init(
        bursts: [BurstSummary], selected: BurstSummary, metric: Bool, allowsHaptics: Bool,
        onSelect: @escaping (Int) -> Void
    ) {
        self.init(
            bursts: bursts, selected: selected, metric: metric, allowsHaptics: allowsHaptics, onSelect: onSelect
        ) { EmptyView() }
    }
}

/// The other figures of a burst, each with something people can picture.
private struct BurstFacts: View {
    let summary: BurstSummary
    let metric: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 12) {
            row {
                FactTile(
                    label: summary.isHeightAboveGround ? "地上からの高さ" : "目線からの高さ", symbol: "arrow.up.to.line",
                    value: length(summary.heightMeters),
                    note: Formatting.heightComparison(meters: summary.heightMeters).map { Text(verbatim: $0) }
                )
                FactTile(
                    label: "方位", symbol: "safari", value: Formatting.azimuth(summary.azimuthDegrees),
                    note: Text("見上げる角度 \(String(format: "%.0f°", summary.elevationDegrees))")
                )
            }
            row {
                FactTile(
                    label: "音が届くまで", symbol: "ear", value: Formatting.seconds(summary.soundDelay),
                    note: Text("光はほぼ同時に届きます")
                )
                FactTile(
                    label: "真下まで歩くと", symbol: "figure.walk",
                    value: String(localized: "約 \(Formatting.walkingMinutes(meters: summary.horizontalMeters)) 分"),
                    note: Text("直線で \(length(summary.horizontalMeters))")
                )
            }
            if let bloom = summary.bloomMeters, let shell = Formatting.shellName(bloomMeters: bloom) {
                FactTile(
                    label: "開いた大きさ（目安）", symbol: "circle.dashed",
                    value: String(localized: "約 \(Formatting.roughDistance(meters: bloom, metric: metric))"),
                    note: Text(verbatim: shell)
                )
            }
        }
    }

    /// Two tiles of equal height, or one below the other for the largest text sizes.
    private func row<Tiles: View>(@ViewBuilder tiles: () -> Tiles) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout { tiles() }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}

private struct FactTile: View {
    let label: LocalizedStringKey
    let symbol: String
    let value: String
    let note: Text?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.sky)
                    .accessibilityHidden(true)
                Text(label)
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            Text(verbatim: value)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            if let note {
                note
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .cardStyle()
        .accessibilityElement(children: .combine)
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
