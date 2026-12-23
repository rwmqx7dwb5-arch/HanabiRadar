import SwiftUI
import SwiftData
import HanabiCore

/// Settings: unit preferences (§16.5, §26 の km/mi・℃/℉ 切替), a privacy summary, and an
/// optional destructive "delete all data" action (§20). Unit toggles are stored in
/// `@AppStorage` and read by the result / history screens, so changing them updates the
/// displayed values app-wide. Data deletion is wired via `onDeleteAllData` only when a
/// store is available, so the row never appears as a dead button.
struct SettingsView: View {
    @AppStorage("unit.distanceMetric") private var distanceMetric = true
    @AppStorage("unit.temperatureFahrenheit") private var temperatureFahrenheit = false

    /// Provided by the host once a persistent store exists; nil hides the deletion row.
    var onDeleteAllData: (() -> Void)?

    @State private var confirmingDelete = false
    @State private var privacyOptionsRequired = false
    @State private var showingGuide = false

    var body: some View {
        List {
            Group {
                sections
            }
            .listRowBackground(Theme.cardFill)
        }
        .nightList()
        .navigationTitle("設定")
        .accessibilityIdentifier("settings-view")
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
        .task {
            if AppLaunch.useMockSensors == false {
                privacyOptionsRequired = UMPConsentService.privacyOptionsRequired
            }
        }
    }

    @ViewBuilder
    private var sections: some View {
        Section {
            NavigationLink {
                PurchaseView(service: PurchaseServices.shared)
            } label: {
                Label("プレミアム", systemImage: "sparkles")
            }
            .accessibilityIdentifier("go-purchase")
            Button {
                showingGuide = true
            } label: {
                Label {
                    Text("使い方").foregroundStyle(.white)
                } icon: {
                    Image(systemName: "questionmark.circle")
                }
            }
        }

        Section("単位") {
            Picker("距離", selection: $distanceMetric) {
                Text(verbatim: "km / m").tag(true)
                Text(verbatim: "mi / ft").tag(false)
            }
            Picker("気温", selection: $temperatureFahrenheit) {
                Text(verbatim: "°C").tag(false)
                Text(verbatim: "°F").tag(true)
            }
        }

        Section("気象データ") {
            Text("音速の補正に、観測地点の現在の気象条件を使います。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            WeatherAttributionView()
        }

        Section("プライバシー") {
            Text("映像と音声は端末内だけで解析し、送信しません。観測地点の座標は気温の取得のため Apple へ、推定地点の座標は標高の取得のため国土地理院へ送信します。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if privacyOptionsRequired {
                Button("広告のプライバシー設定") {
                    Task { await UMPConsentService.presentPrivacyOptions() }
                }
                .accessibilityIdentifier("ad-privacy-options")
            }
        }

        if let onDeleteAllData {
            Section {
                Button("すべての履歴を削除", role: .destructive) { confirmingDelete = true }
                    .accessibilityIdentifier("delete-all-data")
            } footer: {
                Text("端末内に保存した測定履歴をすべて削除します。")
            }
            .confirmationDialog(
                "すべての履歴を削除しますか？",
                isPresented: $confirmingDelete,
                titleVisibility: .visible
            ) {
                Button("削除", role: .destructive) { onDeleteAllData() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("この操作は取り消せません。")
            }
        }

        Section("このアプリについて") {
            LabeledContent("バージョン") { Text(verbatim: appVersion) }
            LabeledContent("推定エンジン") { Text(verbatim: CoreInfo.calculationVersion) }
            if AppLaunch.diagnosticsEnabled {
                NavigationLink("診断（自己テスト）") {
                    DiagnosticsView()
                }
                .accessibilityIdentifier("go-diagnostics")
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}

/// The live settings screen: wires "delete all data" to the SwiftData store so the row
/// appears and actually clears saved history.
struct SettingsScreen: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        SettingsView(onDeleteAllData: {
            try? SessionStore(context: context, retentionLimit: nil).deleteAll()
        })
    }
}

#Preview {
    NavigationStack {
        SettingsView(onDeleteAllData: {})
    }
}
