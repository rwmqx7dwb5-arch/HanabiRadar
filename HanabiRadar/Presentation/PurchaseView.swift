import SwiftUI

/// The premium (one-time, non-consumable) purchase screen (§16.5, §19.2). It is bound to a
/// `PurchaseService` via `PurchaseViewModel`; the price shown is the one StoreKit returns, so
/// it is never hard-coded (§19.2). No ads appear on this screen.
struct PurchaseView: View {
    @StateObject private var model: PurchaseViewModel

    init(service: PurchaseService) {
        _model = StateObject(wrappedValue: PurchaseViewModel(service: service))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                VStack(alignment: .leading, spacing: 18) {
                    feature("rectangle.slash", "広告を非表示")
                    feature("tray.full", "履歴を無制限に保存")
                    feature("square.and.arrow.up", "CSV / JSON / GeoJSON エクスポート")
                    feature("plus.magnifyingglass", "詳細な誤差情報")
                }
                .cardStyle()

                purchaseControls

                Text("測定の精度は無料版と同じです。プレミアムは一度の購入で使い続けられ、定期課金はありません。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .background(NightBackground())
        .navigationTitle("プレミアム")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Theme.ember)
                .accessibilityHidden(true)
            Text("プレミアムでできること")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("purchase-view")
        }
        .padding(.top, 12)
    }

    private var purchaseControls: some View {
        VStack(spacing: 12) {
            if model.isPremium {
                Label("プレミアムをご利用中です。", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
            } else {
                Button {
                    Task { await model.buy() }
                } label: {
                    if model.isWorking {
                        ProgressView().tint(.white)
                    } else if let price = model.displayPrice {
                        Text("プレミアムを購入（\(price)）")
                    } else {
                        Text("プレミアムを購入")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isWorking)
                .accessibilityIdentifier("buy-premium")
            }

            if let messageKey {
                Text(messageKey)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
            }

            Button("購入を復元") {
                Task { await model.restore() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(model.isWorking)
            .accessibilityIdentifier("restore-premium")
        }
    }

    private var messageKey: LocalizedStringKey? {
        switch model.message {
        case .none: return nil
        case .purchased: return "購入が完了しました。ありがとうございます。"
        case .cancelled: return "購入をキャンセルしました。"
        case .pending: return "購入は保留中です。承認をお待ちください。"
        case .failed: return "購入を完了できませんでした。"
        case .restored: return "購入を復元しました。"
        case .nothingToRestore: return "復元できる購入はありませんでした。"
        case .restoreFailed: return "復元を完了できませんでした。"
        }
    }

    private func feature(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.ember)
        }
    }
}

#Preview {
    NavigationStack {
        PurchaseView(service: MockPurchaseService(premium: false))
    }
}
