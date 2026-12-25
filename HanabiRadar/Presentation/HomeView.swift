import SwiftUI
import SwiftData

/// The home screen. The main action stays within reach of the thumb; above it the latest
/// measurement as a scene, or an introduction for people who have not measured anything yet.
struct HomeView: View {
    private let onMeasure: (MeasuringSession) -> Void
    private let onShowHistory: () -> Void

    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @ObservedObject private var leftover = LeftoverMeasurement.shared
    @State private var showingGuide = false
    @State private var openedDraft: MeasurementDraft?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(onMeasure: @escaping (MeasuringSession) -> Void = { _ in }, onShowHistory: @escaping () -> Void = {}) {
        self.onMeasure = onMeasure
        self.onShowHistory = onShowHistory
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let latest = sessions.first {
                    title
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                    leftoverCard
                    latestSession(latest)
                    if sessions.count > 1 {
                        records
                    }
                } else {
                    leftoverCard
                        .padding(.top, 8)
                    welcome
                        .padding(.bottom, 14)
                }
                tiles
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .sheet(item: $openedDraft) { draft in
                RecoveredSessionView(draft: draft) { leftover.discard() }
            }
        }
        .safeAreaInset(edge: .bottom) { measureBar }
        .background(NightBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
    }

    /// First of all, because it is easily lost.
    @ViewBuilder
    private var leftoverCard: some View {
        if let draft = leftover.draft {
            LeftoverCard(draft: draft, onOpen: { openedDraft = draft }, onDiscard: { leftover.discard() })
        }
    }

    private var title: some View {
        Text(verbatim: "Hanabi Radar")
            .font(.system(.largeTitle, design: .rounded).bold())
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("root-title")
    }

    /// Always in the same place, above the tab bar, whatever is scrolled behind it.
    private var measureBar: some View {
        Button {
            onMeasure(.real)
        } label: {
            Label("測定をはじめる", systemImage: "camera.viewfinder")
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("go-measurement")
        .nightBar()
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                FireworkCanvas()
                    .frame(height: 230)
                    .padding(.bottom, 40)
                GroundRings()
                    .frame(height: 84)
            }
            title
            Text("光と音のずれで、花火までの距離がわかります。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func latestSession(_ session: MeasurementSessionRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近の測定")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if sessions.count > 1 {
                    Button("すべて見る", action: onShowHistory)
                        .font(.subheadline)
                        .accessibilityIdentifier("go-history")
                }
            }
            NavigationLink {
                SessionDetailView(session: session, metric: metric)
            } label: {
                LatestSessionCard(session: session, metric: metric)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("latest-session")
        }
    }

    /// What has been collected so far, and the measurements before the latest.
    private var records: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("これまでの記録")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            HistoryTotals(sessions: sessions, metric: metric)
                .cardStyle()
            ForEach(sessions.dropFirst().prefix(2), id: \.id) { session in
                NavigationLink {
                    SessionDetailView(session: session, metric: metric)
                } label: {
                    SessionRow(session: session, metric: metric)
                        .cardStyle()
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Ways to get to know the app. Practice stands out until there is a real measurement.
    @ViewBuilder
    private var tiles: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        if sessions.isEmpty {
            Button {
                onMeasure(.practice)
            } label: {
                MenuCard(title: "練習してみる", detail: "花火がなくても、模擬の花火で測定の流れを試せます。", symbol: "hand.tap")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("go-practice")
        }
        layout {
            if sessions.isEmpty {
                NavigationLink {
                    DemoResultScreen()
                } label: {
                    MenuTile(title: "サンプル結果", detail: "何がわかるか見る", symbol: "scope")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("go-result")
            } else {
                Button {
                    onMeasure(.practice)
                } label: {
                    MenuTile(title: "練習", detail: "模擬の花火で試す", symbol: "hand.tap")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("go-practice")
            }
            Button {
                showingGuide = true
            } label: {
                MenuTile(title: "使い方", detail: "しくみと測るコツ", symbol: "questionmark.circle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("go-guide")
        }
        .fixedSize(horizontal: false, vertical: true)       // both tiles as tall as the taller one
        NavigationLink {
            ViewingPlanScreen(metric: metric, lastObserver: sessions.first?.observer)
        } label: {
            MenuCard(title: "下見", detail: "見る場所から花火がどう見えるか、行く前に確かめられます。", symbol: "map")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-plan")
    }
}

/// The latest session as a scene, with its name and distance below.
private struct LatestSessionCard: View {
    let session: MeasurementSessionRecord
    let metric: Bool

    var body: some View {
        let bursts = session.bursts
        VStack(spacing: 0) {
            if !bursts.isEmpty {
                SkyScene(
                    bursts: bursts, selectedID: bursts.max { $0.confidence < $1.confidence }?.id, metric: metric,
                    camera: SceneViewpoint.overview.camera(for: SceneLayout(bursts: bursts))
                )
                .frame(height: 230)
            }
            SessionRow(session: session, metric: metric, showsThumbnail: false)
                .padding(16)
        }
        .background(Theme.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.cardStroke))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }
}

/// A tappable card: an icon, what it opens, and a chevron.
private struct MenuCard: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Theme.ember)
                .frame(width: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .cardStyle()
    }
}

/// Half the width of a card, two to a row.
private struct MenuTile: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Theme.ember)
                .frame(minHeight: 32)       // symbols differ in height; the titles should line up
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .cardStyle()
    }
}
