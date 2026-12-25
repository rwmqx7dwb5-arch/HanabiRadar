import SwiftUI
import SwiftData

/// Offers the measurement that was under way when the app was closed.
struct LeftoverCard: View {
    let draft: MeasurementDraft
    let onOpen: () -> Void
    let onDiscard: () -> Void

    @State private var confirmingDiscard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                CardTitle("保存していない測定があります")
            } icon: {
                Image(systemName: "clock.badge.exclamationmark").foregroundStyle(Theme.ember)
            }
            Text("\(draft.startedAt.formatted(.dateTime.month().day().hour().minute())) に始めた測定です。花火 \(draft.burstCount) 発が残っています。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("破棄") { confirmingDiscard = true }
                    .accessibilityIdentifier("discard-leftover")
                Button("結果を見る", action: onOpen)
                    .accessibilityIdentifier("open-leftover")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .cardStyle()
        .confirmationDialog("この測定を破棄しますか？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("破棄", role: .destructive, action: onDiscard)
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この操作は取り消せません。")
        }
    }
}

/// The result of a leftover measurement, to look at and save.
struct RecoveredSessionView: View {
    let draft: MeasurementDraft
    /// Called once it is in the history.
    let onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var result: SessionAnalyzer.Result?
    @State private var isWorking = true
    /// The draft with what the user put right since.
    @State private var corrected: MeasurementDraft?
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    ResultView(result: result, metric: metric, onExclude: { exclude($0, from: result) }, onChooseBang: { chooseBang($1, burstID: $0, in: result) })
                        .workingOverlay(isWorking)
                        .safeAreaInset(edge: .bottom) { saveBar(result) }
                } else if isWorking {
                    ProgressView("解析中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(NightBackground())
                } else {
                    ContentUnavailableView("花火を検出できませんでした", systemImage: "sparkles")
                        .background(NightBackground())
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                        .accessibilityIdentifier("close-leftover")
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            guard result == nil else { return }
            result = await draft.analyze()
            isWorking = false
        }
        .alert("保存に失敗しました", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func exclude(_ burstID: Int, from result: SessionAnalyzer.Result) {
        guard !isWorking, let burst = result.bursts.first(where: { $0.id == burstID }) else { return }
        var draft = corrected ?? draft
        draft.excludedFlashes.append(burst.flashSeconds)
        corrected = draft
        self.result = result.removing(burstID: burstID)
    }

    private func chooseBang(_ bang: SessionAnalyzer.BangChoice, burstID: Int, in result: SessionAnalyzer.Result) {
        guard !isWorking, let burst = result.bursts.first(where: { $0.id == burstID }) else { return }
        var draft = corrected ?? draft
        draft.chosenBangs = (draft.chosenBangs ?? [:]).assigning(bang: bang.bangSeconds, to: burst.flashSeconds)
        corrected = draft
        isWorking = true
        Task {
            if let new = await draft.analyze() { self.result = new }
            isWorking = false
        }
    }

    private func saveBar(_ result: SessionAnalyzer.Result) -> some View {
        VStack(spacing: 8) {
            RetentionNotice()
            Button {
                isWorking = true
                Task {
                    do {
                        _ = try await SessionSaving.save(
                            result, startedAt: draft.startedAt, endedAt: draft.savedAt, context: context
                        )
                        onSaved()
                        dismiss()
                    } catch {
                        saveFailed = true
                    }
                    isWorking = false
                }
            } label: {
                Label("履歴に保存", systemImage: "tray.and.arrow.down")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isWorking)
            .accessibilityIdentifier("save-leftover")
        }
        .nightBar()
    }
}

/// Warns free users before saving pushes their oldest session out.
struct RetentionNotice: View {
    @Query private var savedSessions: [MeasurementSessionRecord]
    @State private var isPremium = true

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init() {}

    var body: some View {
        VStack(spacing: 0) {
            if !isPremium, savedSessions.count >= SessionStore.freeRetentionLimit {
                Text("無料版の履歴は最新 \(SessionStore.freeRetentionLimit) 件までです。保存すると最も古い記録が消えます。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        // Also reruns after returning from the purchase screen.
        .task { isPremium = await PurchaseServices.shared.isPremium() }
    }
}
