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

    @AppStorage(FireworkPicture.settingKey) private var keepsPictures = true

    /// Provided by the host once a persistent store exists; nil hides the deletion row.
    var onDeleteAllData: (() -> Void)?

    @State private var confirmingDelete = false
    @State private var privacyOptionsRequired = false
    @State private var showingGuide = false
    @State private var isPremium = false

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
        // Runs again after returning from the purchase screen.
        .task {
            isPremium = await PurchaseServices.shared.isPremium()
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
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.title2)
                        .foregroundStyle(Theme.ember)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("プレミアム")
                            .font(.headline)
                        Text(isPremium ? "ご利用中です" : "広告なし・履歴は無制限・データの書き出し")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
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
            unitRow("距離", selection: $distanceMetric, ("km / m", true), ("mi / ft", false))
            unitRow("気温", selection: $temperatureFahrenheit, ("°C", false), ("°F", true))
        }

        Section("写真") {
            Toggle("花火の写真を残す", isOn: $keepsPictures)
                .accessibilityIdentifier("keep-pictures")
            Text("測定中に、開いた花火を自動で 1 枚ずつ撮ります。写真は端末内の履歴にだけ保存し、送信しません。")
                .font(.footnote)
                .foregroundStyle(.secondary)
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
                Text("端末内に保存した測定履歴と下見をすべて削除します。")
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

    /// Both choices in view, switched with one tap.
    private func unitRow(
        _ title: LocalizedStringKey, selection: Binding<Bool>, _ first: (String, Bool), _ second: (String, Bool)
    ) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 16)
            Picker(title, selection: selection) {
                Text(verbatim: first.0).tag(first.1)
                Text(verbatim: second.0).tag(second.1)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 190)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "—" }
        return (info?["CFBundleVersion"] as? String).map { "\(version) (\($0))" } ?? version
    }
}

/// The live settings screen: wires "delete all data" to the SwiftData store so the row
/// appears and actually clears saved history.
struct SettingsScreen: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        SettingsView(onDeleteAllData: {
            try? SessionStore(context: context, retentionLimit: nil).deleteAll()
            LeftoverMeasurement.shared.discard()
            ViewingPlanStore.save(nil)
        })
    }
}

#Preview {
    NavigationStack {
        SettingsView(onDeleteAllData: {})
    }
}
