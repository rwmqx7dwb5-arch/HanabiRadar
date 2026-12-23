import SwiftUI
import SwiftData

/// The home screen: one obvious action (measure), the latest result, and an explanation for
/// people who have not measured anything yet.
struct HomeView: View {
    /// Set to start a practice run right away; reset once it has started.
    @Binding private var startsPractice: Bool
    private let onShowHistory: () -> Void

    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var showingGuide = false
    @State private var session: MeasuringSession?
    @State private var sawResult = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum MeasuringSession: Int, Identifiable {
        case real, practice
        var id: Int { rawValue }
    }

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(startsPractice: Binding<Bool> = .constant(false), onShowHistory: @escaping () -> Void = {}) {
        _startsPractice = startsPractice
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
                tiles
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(NightBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
        .fullScreenCover(item: $session, onDismiss: sessionEnded) { current in
            MeasurementView(practice: current == .practice) { hadResult in
                sawResult = hadResult
                session = nil
            }
            .preferredColorScheme(.dark)
            .tint(Theme.ember)
        }
        .onChange(of: startsPractice) { _, starts in
            guard starts else { return }
            startsPractice = false
            session = .practice
        }
    }

    /// An ad only once the measurement screen is gone, and only if it produced something.
    private func sessionEnded() {
        let showsAd = sawResult
        sawResult = false
        Task {
            await AdsController.shared.configure()      // not done yet after practice from the guide
            if showsAd { await AdsController.shared.show(.sessionEnd) }
        }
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

    /// Ways to get to know the app. Practice stands out until there is a real measurement.
    @ViewBuilder
    private var tiles: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        if sessions.isEmpty {
            Button {
                session = .practice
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
                    session = .practice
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
