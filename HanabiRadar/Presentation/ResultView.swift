import SwiftUI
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
    /// Says that this is not a real measurement, when it isn't. The title says so, too: it stays in
    /// view when the notice has scrolled away.
    var sampleNotice: LocalizedStringKey?
    var title: LocalizedStringKey = "結果"
    /// When present, a burst that was detected by mistake can be taken out.
    var onExclude: ((_ burstID: Int) -> Void)?
    /// When present, another sound can be named as the bang of a burst.
    var onChooseBang: ((_ burstID: Int, _ bang: SessionAnalyzer.BangChoice) -> Void)?
    /// Off while a measurement is still listening behind this screen.
    var allowsHaptics = false

    /// By its flash, not its number: numbers change when bursts are taken out.
    @State private var selectedFlash: Double?
    @State private var choosingBang = false
    @State private var section = ResultSection.burst
    @State private var showsNumbers = false
    @State private var confirmingExclusion = false
    @AppStorage("unit.temperatureFahrenheit") private var fahrenheit = false
    @State private var isPremium = false

    private var selected: SessionAnalyzer.Burst {
        result.bursts.first { $0.flashSeconds == selectedFlash } ?? result.best
    }
    private func select(_ id: Int) { selectedFlash = result.bursts.first { $0.id == id }?.flashSeconds }
    private var estimate: BurstEstimate { selected.estimate }
    private var uncertainty: UncertaintyResult { selected.uncertainty }
    private var mapModel: BurstMapModel {
        var model = BurstMapModel.build(observer: result.observer, estimate: estimate, uncertainty: uncertainty)
        model.add(result.launchSites, observer: result.observer)
        return model
    }

    private var report: BurstReport {
        EstimateReporter.report(estimate: estimate, uncertainty: uncertainty)
    }

    var body: some View {
        ScrollViewReader { proxy in
            scroll { id in
                withAnimation(.snappy) {
                    select(id)
                    section = .burst
                    proxy.scrollTo(Self.storyID, anchor: .top)
                }
            }
        }
        .background(NightBackground())
        .opaqueTopEdge()
        .focusedScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Sharing made-up figures as a measurement would mislead whoever receives them.
            if sampleNotice == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareResultButton(summary: selected.summary, show: result.bursts.map(\.summary), metric: metric, picture: selected.picture)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected.id) { _, _ in allowsHaptics }
        .task { isPremium = await PurchaseServices.shared.isPremium() }
    }

    private static let storyID = "story"

    /// `onShow` selects a burst from further down and brings its figures into view.
    private func scroll(onShow: @escaping (Int) -> Void) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if let sampleNotice {
                    Text(sampleNotice)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Theme.ember, in: RoundedRectangle(cornerRadius: 16))
                }
                BurstStory(
                    bursts: result.bursts.map(\.summary), selected: selected.summary, metric: metric,
                    allowsHaptics: allowsHaptics,
                    onSelect: { id in withAnimation(.snappy) { select(id) } }
                ) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 18) { corrections }
                        VStack(alignment: .trailing, spacing: 0) { corrections }
                    }
                }
                .id(Self.storyID)
                sections(onShow: onShow)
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
        .sensoryFeedback(.selection, trigger: section) { _, _ in allowsHaptics }
    }

    /// What is below the scene, one section at a time.
    @ViewBuilder
    private func sections(onShow: @escaping (Int) -> Void) -> some View {
        let statistics = ShowStatistics(result.bursts.map(\.summary))
        let launchSites = result.launchSites
        // A single burst adds up to nothing, so there is no section for the whole.
        let available = ResultSection.allCases.filter { $0 != .show || statistics != nil }
        let shown = available.contains(section) ? section : .burst
        SectionSwitcher(sections: available, selection: shown) { section = $0 }
        switch shown {
        case .burst:
            if let picture = selected.picture {
                FireworkPictureCard(picture: picture)
            }
            BurstFacts(summary: selected.summary, metric: metric)
            if report.confidenceCategory != .high {
                tipCard
            }
            numbersCard
        case .show:
            if let timeline = ShowTimeline(result.bursts.map(\.summary)) {
                ShowReplayCard(bursts: result.bursts.map(\.summary), timeline: timeline, metric: metric)
            }
            if let statistics {
                ShowSummaryCard(statistics: statistics, metric: metric, onSelect: onShow)
            }
        case .map:
            BurstMapCard(model: mapModel)
                .id(selected.flashSeconds)
            if !launchSites.isEmpty {
                LaunchSiteCard(sites: launchSites, metric: metric)
            }
        }
    }

    // MARK: - Cards

    /// Ways to put a wrong detection right.
    @ViewBuilder
    private var corrections: some View {
        if onChooseBang != nil, !selected.bangChoices.isEmpty {
            chooseBangButton
        }
        if onExclude != nil, result.bursts.count > 1 {
            excludeButton
        }
    }

    private var chooseBangButton: some View {
        Button {
            choosingBang = true
        } label: {
            Label("別の音を選ぶ", systemImage: "ear")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("choose-bang")
        .confirmationDialog(
            "\(selected.id) 発目の音はどれでしたか？", isPresented: $choosingBang, titleVisibility: .visible
        ) {
            ForEach(selected.bangChoices) { choice in
                Button(bangTitle(choice)) { onChooseBang?(selected.id, choice) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("いまは \(Formatting.seconds(selected.summary.soundDelay))後の音で計算しています。別の音がこの花火の音だったときに選んでください。")
        }
    }

    private func bangTitle(_ choice: SessionAnalyzer.BangChoice) -> LocalizedStringKey {
        let meters = choice.delaySeconds * estimate.effectiveSoundSpeed
        return "\(Formatting.seconds(choice.delaySeconds))後の音（約 \(Formatting.roughDistance(meters: meters, metric: metric))）"
    }

    private var excludeButton: some View {
        Button {
            confirmingExclusion = true
        } label: {
            Label("この花火を除く", systemImage: "minus.circle")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("exclude-burst")
        .confirmationDialog(
            "\(selected.id) 発目を結果から除きますか？", isPresented: $confirmingExclusion, titleVisibility: .visible
        ) {
            Button("除く", role: .destructive) {
                let id = selected.id
                selectedFlash = nil
                onExclude?(id)
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("花火ではない光や音を拾ったときに使います。")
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
            ValueRow("総合の信頼度", "\(Int((report.confidence * 100).rounded()))%")
            ValueRow("水平距離", distance(estimate.horizontalDistance))
            ValueRow("仰角", String(format: "%.0f°", estimate.elevationDegrees))
            footnote(Text(verbatim: Formatting.heightLine(
                estimate: estimate, metric: metric, hasAltitude: selected.hasAltitude
            )))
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
                ValueRow("最大の区域の半径（95%）", distance(result.launchSites.first?.radiusMeters ?? area.confidenceRadiusMeters))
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
            sampleNotice: "これはサンプルです。実際の測定結果ではありません。", title: "サンプル結果", allowsHaptics: true
        )
    }
}

#Preview {
    NavigationStack {
        DemoResultScreen()
    }
    .preferredColorScheme(.dark)
}
