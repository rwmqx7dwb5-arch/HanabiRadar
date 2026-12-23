import SwiftUI
import MapKit
import HanabiCore

/// Renders a session's bursts honestly: every value is labelled an estimate, the coordinate
/// precision is gated by the uncertainty, MSL / relative / above-ground heights are
/// distinguished, and the launch site is explicitly not claimed from one burst
/// (commissioning §4, §13, §14, §15).
///
/// This is a thin view over the tested core: `EstimateReporter` makes the honesty decisions and
/// `Formatting` turns them into strings, both unit-tested, so the view only lays out text. It
/// opens on the most confident burst; choosing another one updates everything above and below.
struct ResultView: View {
    let result: SessionAnalyzer.Result
    var metric = true
    /// When present, offers exporting this session as a replayable recording (§23).
    var recording: RecordingFile?

    private enum Viewpoint: Hashable { case above, side }

    @State private var selectedID: Int?
    @State private var viewpoint = Viewpoint.above
    @State private var shareImage: Image?
    @AppStorage("unit.temperatureFahrenheit") private var fahrenheit = false
    @State private var isPremium = false

    private var selected: SessionAnalyzer.Burst {
        result.bursts.first { $0.id == selectedID } ?? result.best
    }
    private var estimate: BurstEstimate { selected.estimate }
    private var uncertainty: UncertaintyResult { selected.uncertainty }
    private var mapModel: BurstMapModel {
        BurstMapModel.build(observer: result.observer, estimate: estimate, uncertainty: uncertainty)
    }

    private var report: BurstReport {
        EstimateReporter.report(estimate: estimate, uncertainty: uncertainty)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                distanceCard
                viewCard
                if result.bursts.count > 1 {
                    burstsCard
                }
                mapCard(mapModel)
                if report.confidenceCategory != .high {
                    tipCard
                }
                positionCard
                launchAreaCard(result.summary)
                detailCard
                if result.weatherLive {
                    // Apple requires its attribution beside anything derived from WeatherKit.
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
                shareButton
                    .accessibilityIdentifier("share-result")
            }
        }
        .task { isPremium = await PurchaseServices.shared.isPremium() }
        .task(id: ShareKey(burst: selected.id, metric: metric)) {
            shareImage = ShareCard(summary: selected.summary, metric: metric).rendered()
        }
    }

    private struct ShareKey: Equatable {
        var burst: Int
        var metric: Bool
    }

    /// Shares a picture with the text, or just the text until the picture is drawn.
    @ViewBuilder
    private var shareButton: some View {
        let text = Formatting.shareText(estimate: estimate, uncertainty: uncertainty, metric: metric)
        if let shareImage {
            ShareLink(
                item: shareImage, message: Text(verbatim: text),
                preview: SharePreview(Text(verbatim: "Hanabi Radar"), image: shareImage)
            ) {
                Label("結果を共有", systemImage: "square.and.arrow.up")
            }
        } else {
            ShareLink(item: text) {
                Label("結果を共有", systemImage: "square.and.arrow.up")
            }
        }
    }

    // MARK: - Cards

    private var distanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("花火までの距離（推定）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("result-view")
                Spacer()
                if result.bursts.count > 1 {
                    Text("\(selected.id) 発目")
                        .font(.subheadline.weight(.semibold))
                }
            }
            Text(verbatim: Formatting.distance(meters: uncertainty.distanceMedian, metric: metric))
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
                .contentTransition(.numericText())
            RangeBar(
                low: uncertainty.distanceLow95, middle: uncertainty.distanceMedian, high: uncertainty.distanceHigh95
            )
            Text("95％の範囲: \(distance(uncertainty.distanceLow95)) – \(distance(uncertainty.distanceHigh95))")
                .font(.subheadline)
            confidenceBadge
        }
        .cardStyle()
    }

    /// Icon, words and number together, so the level never depends on color alone.
    private var confidenceBadge: some View {
        let percent = Int((report.confidence * 100).rounded())
        let color = ConfidenceStyle.color(report.confidenceCategory)
        return Label {
            Text("信頼度 \(Formatting.confidenceLabel(report.confidenceCategory))（\(percent)％）")
        } icon: {
            Image(systemName: ConfidenceStyle.symbol(report.confidenceCategory))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.16), in: Capsule())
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

    /// Where the burst was, from above or from the side.
    private var viewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("見る向き", selection: $viewpoint) {
                Text("上から").tag(Viewpoint.above)
                Text("横から").tag(Viewpoint.side)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("viewpoint-picker")
            switch viewpoint {
            case .above:
                RadarPlot(bursts: result.bursts.map(\.summary), selectedID: selected.id, metric: metric)
                    .frame(maxWidth: 340)
                    .frame(maxWidth: .infinity)
            case .side:
                SightDiagram(
                    horizontalMeters: estimate.horizontalDistance, heightMeters: estimate.relativeHeight,
                    metric: metric
                )
            }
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

    private var burstsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("測定した花火")
            Text("選ぶと、その花火の結果を表示します。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            BurstList(bursts: result.bursts.map(\.summary), metric: metric, selectedID: selected.id) { id in
                withAnimation(.snappy) { selectedID = id }
            }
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
        .id(selected.id)        // `initialPosition` applies once per map
        .buttonStyle(.plain)
        .accessibilityIdentifier("result-map-link")
    }

    private var positionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("爆発地点の直下（推定）")
            ValueRow("緯度経度", Formatting.coordinate(estimate.subpoint, precision: report.horizontalPrecision))
            ValueRow("95%範囲", String(localized: "半径約 \(distance(report.horizontalRadius95Meters))"))
            if report.horizontalPrecision == .areaOnly {
                Text("信頼度が低い / 範囲が広いため、鋭い点ではなく区域として表示しています。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .cardStyle()
    }

    private func launchAreaCard(_ session: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("推定打ち上げ区域")
            if let area = session.clusters.first {
                ValueRow("区域の数", String(localized: "\(session.clusters.count) か所"))
                ValueRow("最大の区域の半径（95%）", distance(area.confidenceRadiusMeters))
            } else {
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
            CardTitle("詳細な誤差情報")
            if isPremium {
                ValueRow("主な誤差要因", Formatting.dominantFactorLabel(report.dominantFactor))
                ValueRow("高度の95%範囲", "\(distance(uncertainty.altitudeLow95)) – \(distance(uncertainty.altitudeHigh95))")
                ValueRow("誤差楕円（長径 × 短径）", ellipseText)
                ValueRow("音速", String(format: "%.1f m/s", estimate.effectiveSoundSpeed))
                ValueRow("気温", Formatting.temperature(celsius: result.temperatureCelsius, fahrenheit: fahrenheit))
                ValueRow("計算の試行回数", "\(uncertainty.sampleCount)")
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
}

/// The 95% interval as a bar, with the best estimate marked. Its scale spans half to one and a
/// half times the estimate, so a wide interval visibly looks wide.
private struct RangeBar: View {
    let low: Double
    let middle: Double
    let high: Double

    var body: some View {
        Canvas { context, size in
            guard middle > 0 else { return }
            let width = Double(size.width)
            let midY = Double(size.height) / 2
            func x(_ value: Double) -> Double { min(max(value / middle - 0.5, 0), 1) * width }

            context.fill(
                Path(roundedRect: CGRect(x: 0, y: midY - 3, width: width, height: 6), cornerRadius: 3),
                with: .color(.white.opacity(0.14))
            )
            let from = x(low)
            context.fill(
                Path(roundedRect: CGRect(x: from, y: midY - 3, width: max(x(high) - from, 6), height: 6), cornerRadius: 3),
                with: .linearGradient(
                    Gradient(colors: [Theme.ember, Theme.rose]),
                    startPoint: .zero, endPoint: CGPoint(x: width, y: 0)
                )
            )
            context.fill(
                Path(ellipseIn: CGRect(x: x(middle) - 7, y: midY - 7, width: 14, height: 14)), with: .color(.white)
            )
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

/// A session computed from fixed inputs, so people can see what a measurement yields before
/// their first one. It runs the real core and is clearly labelled as a sample.
struct DemoResultScreen: View {
    @AppStorage("unit.distanceMetric") private var metric = true

    var body: some View {
        ResultView(result: DemoEstimate.session, metric: metric)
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
