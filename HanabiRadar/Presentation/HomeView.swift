import SwiftUI
import SwiftData

/// The home screen: one obvious action (measure), the latest result, and an explanation for
/// people who have not measured anything yet.
struct HomeView: View {
    private let onShowHistory: () -> Void

    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var showingGuide = false
    @State private var session: MeasuringSession?
    @State private var sawResult = false

    private enum MeasuringSession: Int, Identifiable {
        case real, practice
        var id: Int { rawValue }
    }

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(onShowHistory: @escaping () -> Void = {}) {
        self.onShowHistory = onShowHistory
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                hero
                    .padding(.bottom, 14)
                if let latest = sessions.first {
                    latestSession(latest)
                        .padding(.bottom, 14)
                }
                practiceCard
                if sessions.isEmpty {
                    sampleCard
                }
                guideCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(NightBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
        .fullScreenCover(item: $session, onDismiss: showSessionEndAd) { current in
            MeasurementView(practice: current == .practice) { hadResult in
                sawResult = hadResult
                session = nil
            }
            .preferredColorScheme(.dark)
            .tint(Theme.ember)
        }
    }

    /// Only once the measurement screen is gone, and only if it produced something.
    private func showSessionEndAd() {
        guard sawResult else { return }
        sawResult = false
        Task { await AdsController.shared.show(.sessionEnd) }
    }

    private var hero: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                FireworkCanvas()
                    .frame(height: heroHeight)
                    .padding(.bottom, 40)
                GroundRings()
                    .frame(height: 84)
            }
            Text(verbatim: "Hanabi Radar")
                .font(.system(.largeTitle, design: .rounded).bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("root-title")
            Text("光と音のずれで、花火までの距離がわかります。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                session = .real
            } label: {
                Label("測定をはじめる", systemImage: "camera.viewfinder")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 8)
            .accessibilityIdentifier("go-measurement")
        }
    }

    /// Smaller once there is a measurement to show, which then fits on the first screen.
    private var heroHeight: CGFloat { sessions.isEmpty ? 230 : 180 }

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
                SessionRow(session: session, metric: metric)
                    .cardStyle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("latest-session")
        }
    }

    private var practiceCard: some View {
        Button {
            session = .practice
        } label: {
            MenuCard(title: "練習してみる", detail: "花火がなくても、模擬の花火で測定の流れを試せます。") {
                cardIcon("hand.tap")
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-practice")
    }

    private var sampleCard: some View {
        NavigationLink {
            DemoResultScreen()
        } label: {
            MenuCard(title: "サンプル結果を見る", detail: "距離や高さがどう表示されるか確認できます。") {
                RadarPlot(
                    bursts: DemoEstimate.session.bursts.map(\.summary), metric: metric, showsLabels: false
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-result")
    }

    private var guideCard: some View {
        Button {
            showingGuide = true
        } label: {
            MenuCard(title: "使い方", detail: "測定のしくみと、うまく測るコツ") {
                cardIcon("questionmark.circle")
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-guide")
    }

    private func cardIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title2)
            .foregroundStyle(Theme.ember)
    }
}

/// A tappable card: a picture, what it opens, and a chevron.
private struct MenuCard<Picture: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder let picture: Picture

    var body: some View {
        HStack(spacing: 14) {
            picture
                .frame(width: 48, height: 48)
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
