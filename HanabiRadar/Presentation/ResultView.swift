import SwiftUI
import MapKit
import HanabiCore

/// Renders a burst estimate honestly: every value is labelled an estimate, the coordinate
/// precision is gated by the uncertainty, MSL / relative / above-ground heights are
/// distinguished, and the launch site is explicitly not claimed from one burst
/// (commissioning §4, §13, §14, §15).
///
/// This is a thin view over the tested core: `EstimateReporter` makes the honesty
/// decisions and `Formatting` turns them into strings, both unit-tested, so the view only
/// lays out text. Written on Windows without Xcode — this SwiftUI layer is build-verified
/// by the iOS CI, not compiled in the authoring environment.
struct ResultView: View {
    let estimate: BurstEstimate
    let uncertainty: UncertaintyResult
    var metric = true
    /// Set when live WeatherKit data fed the estimate: Apple requires its attribution beside it.
    var showsWeatherAttribution = false
    /// When present, offers a link to the result map (observer, subpoint, 95% circle).
    var mapModel: BurstMapModel?
    /// When present, offers exporting this session as a replayable recording (§23).
    var recording: RecordingFile?
    /// When present, summarizes every burst of the session, not just the one shown on top.
    var session: SessionSummary?
    /// Air temperature used for the sound speed, when known.
    var temperatureCelsius: Double?

    @AppStorage("unit.temperatureFahrenheit") private var fahrenheit = false
    @State private var isPremium = false

    private var report: BurstReport {
        EstimateReporter.report(estimate: estimate, uncertainty: uncertainty)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                distanceCard
                if report.confidenceCategory != .high {
                    tipCard
                }
                sightCard
                if let mapModel {
                    mapCard(mapModel)
                }
                positionCard
                if let session {
                    sessionCard(session)
                }
                detailCard
                if showsWeatherAttribution {
                    WeatherAttributionView().cardStyle()
                }
                if let recording {
                    ShareLink(item: recording, preview: SharePreview(recording.fileName)) {
                        Label("録画を書き出す", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("result-export-recording")
                }
                Text("実際の発射筒位置は 1 台の iPhone では確定できません。複数発の測定から「推定打ち上げ区域」として提示します。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(NightBackground())
        .navigationTitle("結果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: Formatting.shareText(estimate: estimate, uncertainty: uncertainty, metric: metric)) {
                    Label("結果を共有", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("share-result")
            }
        }
        .task { isPremium = await PurchaseServices.shared.isPremium() }
    }

    // MARK: - Cards

    private var distanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("花火までの距離（推定）")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("result-view")
            Text(verbatim: Formatting.distance(meters: uncertainty.distanceMedian, metric: metric))
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
            Text("95％の範囲: \(distance(uncertainty.distanceLow95)) – \(distance(uncertainty.distanceHigh95))")
                .font(.subheadline)
            confidenceBadge
        }
        .cardStyle()
    }

    /// Icon, words and number together, so the level never depends on color alone.
    private var confidenceBadge: some View {
        let percent = Int((report.confidence * 100).rounded())
        return Label {
            Text("信頼度 \(Formatting.confidenceLabel(report.confidenceCategory))（\(percent)％）")
        } icon: {
            Image(systemName: confidenceSymbol)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(confidenceColor)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(confidenceColor.opacity(0.16), in: Capsule())
    }

    private var confidenceSymbol: String {
        switch report.confidenceCategory {
        case .high: return "checkmark.seal.fill"
        case .medium: return "circle.lefthalf.filled"
        case .low: return "exclamationmark.triangle.fill"
        }
    }

    private var confidenceColor: Color {
        switch report.confidenceCategory {
        case .high: return .green
        case .medium: return .yellow
        case .low: return .orange
        }
    }

    private var tipCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lightbulb")
                .foregroundStyle(Theme.ember)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("主な誤差要因: \(Formatting.dominantFactorLabel(report.dominantFactor))")
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: Formatting.improvementTip(report.dominantFactor))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    private var sightCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SightDiagram(
                horizontalMeters: estimate.horizontalDistance, heightMeters: estimate.relativeHeight, metric: metric
            )
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 135), spacing: 16, alignment: .topLeading)],
                alignment: .leading, spacing: 16
            ) {
                metricTile(
                    estimate.heightAboveGround == nil ? "高さ（観測点から）" : "高さ（地上から）",
                    distance(estimate.heightAboveGround ?? estimate.relativeHeight)
                )
                metricTile("方位", Formatting.azimuth(estimate.azimuthDegrees))
                metricTile("仰角", String(format: "%.0f°", estimate.elevationDegrees))
                metricTile("音が届くまで", Formatting.soundDelay(estimate: estimate))
            }
            Text(verbatim: Formatting.heightLine(estimate: estimate, metric: metric))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private func mapCard(_ model: BurstMapModel) -> some View {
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

    private var positionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("爆発地点の直下（推定）")
            row("緯度経度", Formatting.coordinate(estimate.subpoint, precision: report.horizontalPrecision))
            row("95%範囲", String(localized: "半径約 \(distance(report.horizontalRadius95Meters))"))
            if report.horizontalPrecision == .areaOnly {
                Text("信頼度が低い / 範囲が広いため、鋭い点ではなく区域として表示しています。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    private func sessionCard(_ session: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("今回の測定全体")
            row("推定できた花火", String(localized: "\(session.burstCount) 発"))
            row("推定打ち上げ区域", String(localized: "\(session.clusters.count) か所"))
            if session.burstCount > 1 {
                Text("上の結果は、最も信頼できる 1 発のものです。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if session.clusters.isEmpty {
                Text("打ち上げ区域の推定には、同じ場所から上がる花火を何発か続けて測る必要があります。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    /// The extra error figures are a premium feature (§18); the estimate itself is identical.
    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("詳細な誤差情報")
            if isPremium {
                row("主な誤差要因", Formatting.dominantFactorLabel(report.dominantFactor))
                row("高度の95%範囲", "\(distance(uncertainty.altitudeLow95)) – \(distance(uncertainty.altitudeHigh95))")
                row("誤差楕円（長径 × 短径）", ellipseText)
                row("音速", String(format: "%.1f m/s", estimate.effectiveSoundSpeed))
                if let temperatureCelsius {
                    row("気温", Formatting.temperature(celsius: temperatureCelsius, fahrenheit: fahrenheit))
                }
                row("計算の試行回数", "\(uncertainty.sampleCount)")
            } else {
                NavigationLink {
                    PurchaseView(service: PurchaseServices.shared)
                } label: {
                    Label("プレミアムで表示", systemImage: "lock")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("detail-locked")
            }
            if let note = Formatting.weatherPartialNote(estimate: estimate) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    private var ellipseText: String {
        let ellipse = uncertainty.horizontalEllipse
        return "\(distance(ellipse.semiMajorMeters * 2)) × \(distance(ellipse.semiMinorMeters * 2))"
    }

    // MARK: - Pieces

    private func distance(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }

    private func cardTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func metricTile(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.title3.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(verbatim: value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// A result computed from fixed inputs, so people can see what a measurement yields before
/// their first one. It runs the real core and is clearly labelled as a sample.
struct DemoResultScreen: View {
    @AppStorage("unit.distanceMetric") private var metric = true
    /// Static so the Monte Carlo run happens once, when the screen first draws.
    private static let sample = DemoEstimate.sample()

    var body: some View {
        let sample = Self.sample
        return ResultView(
            estimate: sample.estimate, uncertainty: sample.uncertainty, metric: metric,
            mapModel: BurstMapModel.build(
                observer: sample.observer, estimate: sample.estimate, uncertainty: sample.uncertainty
            )
        )
        .safeAreaInset(edge: .top) {
            Text("これはサンプルです。実際の測定結果ではありません。")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(Theme.ember)
        }
    }
}

#Preview {
    NavigationStack {
        DemoResultScreen()
    }
    .preferredColorScheme(.dark)
}
