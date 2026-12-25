import SwiftUI
import MapKit
import HanabiCore

/// The head of a burst's story: how far and how sure, the session's bursts to choose from, and
/// where they stood in the sky. Shown both for a new result and for a saved session; what else is
/// known follows in the sections below it.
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
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("花火までの距離（推定）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("result-view")
                Spacer(minLength: 8)
                CertaintyBadge(category: selected.distanceCertainty ?? selected.confidenceCategory)
            }
            Text(verbatim: length(selected.distanceMeters))
                .font(.system(size: 68, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
                .contentTransition(.numericText())
            Text("\(length(selected.distanceLow95)) – \(length(selected.distanceHigh95)) の間（95％の確率）")
                .font(.subheadline)
            accessory
                .frame(maxWidth: .infinity, alignment: .trailing)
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
struct BurstFacts: View {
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
                    note: Text("見上げる角度 \(String(format: "%.0f°", summary.elevationDegrees))"),
                    certainty: summary.directionCertainty
                )
            }
            row {
                FactTile(
                    label: "音が届くまで", symbol: "ear", value: Formatting.seconds(summary.soundDelay),
                    note: Text(summary.isTimedByHand == true ? "手で記録した時刻です" : "光はほぼ同時に届きます")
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
    /// Said where it differs from that of the distance above.
    var certainty: ConfidenceCategory?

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
            if let certainty {
                Label {
                    Text("確かさ \(Formatting.confidenceLabel(certainty))")
                } icon: {
                    Image(systemName: ConfidenceStyle.symbol(certainty))
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ConfidenceStyle.color(certainty))
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

/// What can be looked at below the scene, one at a time so no screen runs on for pages.
enum ResultSection: String, CaseIterable, Identifiable {
    case burst, show, map

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .burst: return "この花火"
        case .show: return "全体"
        case .map: return "地図"
        }
    }

    var symbol: String {
        switch self {
        case .burst: return "sparkle"
        case .show: return "chart.bar"
        case .map: return "map"
        }
    }
}

struct SectionSwitcher: View {
    let sections: [ResultSection]
    let selection: ResultSection
    let onSelect: (ResultSection) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(sections) { section in
                let isSelected = section == selection
                Button {
                    onSelect(section)
                } label: {
                    Label(section.title, systemImage: section.symbol)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isSelected ? Theme.ink : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isSelected ? Theme.ember : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("section-\(section.rawValue)")
            }
        }
        .padding(4)
        .background(Theme.cardFill, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.cardStroke))
    }
}

/// Icon and words together, so the level never depends on color alone.
struct CertaintyBadge: View {
    let category: ConfidenceCategory

    var body: some View {
        let color = ConfidenceStyle.color(category)
        Label {
            Text("確かさ \(Formatting.confidenceLabel(category))")
        } icon: {
            Image(systemName: ConfidenceStyle.symbol(category))
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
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
