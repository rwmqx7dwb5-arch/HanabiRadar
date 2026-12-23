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
    @State private var measuring = false
    @State private var sawResult = false

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(onShowHistory: @escaping () -> Void = {}) {
        self.onShowHistory = onShowHistory
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                hero
                if let latest = sessions.first {
                    latestSession(latest)
                } else {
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
        .fullScreenCover(isPresented: $measuring, onDismiss: showSessionEndAd) {
            MeasurementView { hadResult in
                sawResult = hadResult
                measuring = false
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
                    .frame(height: 230)
                    .padding(.bottom, 46)
                GroundRings()
                    .frame(height: 92)
            }
            Text(verbatim: "Hanabi Radar")
                .font(.system(.largeTitle, design: .rounded).bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("root-title")
            Text("光と音のずれから、花火までの距離がその場でわかります。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                measuring = true
            } label: {
                Label("測定をはじめる", systemImage: "camera.viewfinder")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 8)
            .accessibilityIdentifier("go-measurement")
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
                SessionRow(session: session, metric: metric)
                    .cardStyle()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("latest-session")
        }
    }

    private var sampleCard: some View {
        NavigationLink {
            DemoResultScreen()
        } label: {
            HStack(spacing: 16) {
                RadarPlot(
                    bursts: DemoEstimate.session.bursts.map(\.summary), metric: metric, showsLabels: false
                )
                .frame(width: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("サンプル結果を見る")
                        .font(.headline)
                    Text("測定するとどんな結果が出るか、サンプルで確認できます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                chevron
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-result")
    }

    private var guideCard: some View {
        Button {
            showingGuide = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "questionmark.circle")
                    .font(.title2)
                    .foregroundStyle(Theme.ember)
                    .frame(width: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("使い方").font(.headline)
                    Text("測定のしくみとコツ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                chevron
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-guide")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.bold())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}
