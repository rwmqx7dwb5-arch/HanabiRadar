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
    /// Says that this is not a real measurement, when it isn't.
    var sampleNotice: LocalizedStringKey?
    /// When present, a burst that was detected by mistake can be taken out.
    var onExclude: ((_ burstID: Int) -> Void)?

    @State private var selectedID: Int?
    @State private var showsNumbers = false
    @State private var confirmingExclusion = false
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
                if result.bursts.count > 1 {
                    BurstStrip(bursts: result.bursts.map(\.summary), metric: metric, selectedID: selected.id) { id in
                        withAnimation(.snappy) { selectedID = id }
                    }
                    .padding(.horizontal, -16)      // scrolls from edge to edge
                }
                BurstPlots(bursts: result.bursts.map(\.summary), selectedID: selected.id, metric: metric)
                    .cardStyle()
                mapCard(mapModel)
                if report.confidenceCategory != .high {
                    tipCard
                }
                numbersCard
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
            }
            .padding()
        }
        .background(NightBackground())
        .safeAreaInset(edge: .top) {
            if let sampleNotice {
                Text(sampleNotice)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    // Only behind the text: by default it would also fill the bar above.
                    .background(Theme.ember, ignoresSafeAreaEdges: [])
            }
        }
        .navigationTitle("結果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Sharing made-up figures as a measurement would mislead whoever receives them.
            if sampleNotice == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareResultButton(summary: selected.summary, metric: metric)
                }
            }
        }
        .task { isPremium = await PurchaseServices.shared.isPremium() }
    }

    // MARK: - Cards

    /// Everything people ask first, in one view: how far, how high, which way, how sure.
    private var distanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("花火までの距離（推定）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("result-view")
                Spacer()
                if onExclude != nil, result.bursts.count > 1 {
                    excludeMenu
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: distance(uncertainty.distanceMedian))
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Theme.ember)
                    .contentTransition(.numericText())
                Text("95％の範囲: \(distance(uncertainty.distanceLow95)) – \(distance(uncertainty.distanceHigh95))")
                    .font(.subheadline)
            }
            confidenceBadge
            Divider()
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .topLeading)],
                alignment: .leading, spacing: 14
            ) {
                MetricTile(
                    estimate.heightAboveGround == nil ? "目線からの高さ" : "地上からの高さ",
                    distance(estimate.heightAboveGround ?? estimate.relativeHeight)
                )
                MetricTile("方位", Formatting.azimuth(estimate.azimuthDegrees))
                MetricTile("音が届くまで", Formatting.soundDelay(estimate: estimate))
            }
            comparisons
        }
        .cardStyle()
    }

    /// The same figures in terms people can picture.
    private var comparisons: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("まっすぐ歩くと約 \(Formatting.walkingMinutes(meters: estimate.horizontalDistance)) 分", systemImage: "figure.walk")
            if let height = Formatting.heightComparison(meters: estimate.heightAboveGround ?? estimate.relativeHeight) {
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

    private var excludeMenu: some View {
        Menu {
            Button("この花火を除く", systemImage: "minus.circle", role: .destructive) { confirmingExclusion = true }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .frame(width: 44, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("この花火の操作"))
        .accessibilityIdentifier("burst-menu")
        .confirmationDialog(
            "\(selected.id) 発目を結果から除きますか？", isPresented: $confirmingExclusion, titleVisibility: .visible
        ) {
            Button("除く", role: .destructive) {
                let id = selected.id
                selectedID = nil
                onExclude?(id)
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("花火ではない光や音を拾ったときに使います。")
        }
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
        .id(selected.flashSeconds)        // `initialPosition` applies once per map
        .buttonStyle(.plain)
        .accessibilityIdentifier("result-map-link")
    }

    /// The figures behind the estimate, folded away: few people need them, but they are all here.
    private var numbersCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            DisclosureGroup(isExpanded: $showsNumbers) {
                VStack(alignment: .leading, spacing: 24) {
                    positionRows
                    launchAreaRows(result.summary)
                    if isPremium {
                        errorRows
                    }
                    if let note = Formatting.weatherPartialNote(estimate: estimate) {
                        footnote(Text(verbatim: note))
                    }
                    footnote(Text("実際の発射筒位置は 1 台の iPhone では確定できません。複数発の測定から「推定打ち上げ区域」として提示します。"))
                }
                .padding(.top, 16)
            } label: {
                CardTitle("くわしい数値")
                    .foregroundStyle(.white)
            }
            .accessibilityIdentifier("result-numbers")
            // The extra error figures are a premium feature (§18); the estimate itself is identical.
            if !isPremium {
                NavigationLink {
                    PurchaseView(service: PurchaseServices.shared)
                } label: {
                    Label("詳細な誤差情報（プレミアム）", systemImage: "lock")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("detail-locked")
            }
        }
        .cardStyle()
    }

    private var positionRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("爆発地点の直下（推定）")
            ValueRow("緯度経度", Formatting.coordinate(estimate.subpoint, precision: report.horizontalPrecision))
            ValueRow("95%範囲", String(localized: "半径約 \(distance(report.horizontalRadius95Meters))"))
            ValueRow("水平距離", distance(estimate.horizontalDistance))
            ValueRow("仰角", String(format: "%.0f°", estimate.elevationDegrees))
            footnote(Text(verbatim: Formatting.heightLine(estimate: estimate, metric: metric)))
            if report.horizontalPrecision == .areaOnly {
                footnote(Text("信頼度が低い / 範囲が広いため、鋭い点ではなく区域として表示しています。"))
            }
        }
    }

    private func launchAreaRows(_ session: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("推定打ち上げ区域")
            if let area = session.clusters.first {
                ValueRow("区域の数", String(localized: "\(session.clusters.count) か所"))
                ValueRow("最大の区域の半径（95%）", distance(area.confidenceRadiusMeters))
            } else {
                footnote(Text("打ち上げ区域の推定には、同じ場所から上がる花火を何発か続けて測る必要があります。"))
            }
        }
    }

    private var errorRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("詳細な誤差情報")
            ValueRow("主な誤差要因", Formatting.dominantFactorLabel(report.dominantFactor))
            ValueRow("高度の95%範囲", "\(distance(uncertainty.altitudeLow95)) – \(distance(uncertainty.altitudeHigh95))")
            ValueRow("誤差楕円（長径 × 短径）", ellipseText)
            ValueRow("音速", String(format: "%.1f m/s", estimate.effectiveSoundSpeed))
            ValueRow("気温", Formatting.temperature(celsius: result.temperatureCelsius, fahrenheit: fahrenheit))
            ValueRow("計算の試行回数", "\(uncertainty.sampleCount)")
        }
    }

    private var ellipseText: String {
        let ellipse = uncertainty.horizontalEllipse
        return "\(distance(ellipse.semiMajorMeters * 2)) × \(distance(ellipse.semiMinorMeters * 2))"
    }

    // MARK: - Pieces

    private func distance(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }

    private func footnote(_ text: Text) -> some View {
        text
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// A session computed from fixed inputs, so people can see what a measurement yields before
/// their first one. It runs the real core and is clearly labelled as a sample.
struct DemoResultScreen: View {
    @AppStorage("unit.distanceMetric") private var metric = true

    var body: some View {
        ResultView(
            result: DemoEstimate.session, metric: metric,
            sampleNotice: "これはサンプルです。実際の測定結果ではありません。"
        )
    }
}

#Preview {
    NavigationStack {
        DemoResultScreen()
    }
    .preferredColorScheme(.dark)
}
