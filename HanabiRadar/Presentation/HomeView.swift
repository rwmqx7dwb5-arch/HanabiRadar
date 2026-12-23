import SwiftUI
import SwiftData

/// The home screen: one obvious action (measure), the latest results, and a short explanation
/// for people who have not measured anything yet.
struct HomeView: View {
    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var showingGuide = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                hero
                recentSessions
                guideCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(NightBackground())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsScreen()
                } label: {
                    Label("設定", systemImage: "gearshape")
                }
                .accessibilityIdentifier("go-settings")
            }
        }
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            FireworkCanvas()
                .frame(height: 230)
            Text("Hanabi Radar")
                .font(.system(.largeTitle, design: .rounded).bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("root-title")
            Text("光と音から、花火までの距離と位置を推定します。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            NavigationLink {
                MeasurementView()
            } label: {
                Label("測定をはじめる", systemImage: "camera.viewfinder")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 8)
            .accessibilityIdentifier("go-measurement")
        }
    }

    private var recentSessions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近の測定")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink("すべて見る") {
                    HistoryScreen()
                }
                .font(.subheadline)
                .accessibilityIdentifier("go-history")
            }

            if sessions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("履歴はまだありません")
                        .font(.headline)
                    Text("測定するとどんな結果が出るか、サンプルで確認できます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    NavigationLink {
                        DemoResultScreen()
                    } label: {
                        Label("サンプル結果を見る", systemImage: "chart.bar.doc.horizontal")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("go-result")
                }
                .cardStyle()
            } else {
                ForEach(sessions.prefix(3), id: \.id) { session in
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
    }

    private var guideCard: some View {
        Button {
            showingGuide = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "questionmark.circle")
                    .font(.title2)
                    .foregroundStyle(Theme.ember)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("使い方").font(.headline)
                    Text("測定のしくみとコツ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("go-guide")
    }
}
