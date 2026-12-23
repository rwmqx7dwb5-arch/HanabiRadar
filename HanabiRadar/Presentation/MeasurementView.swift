import SwiftUI
import SwiftData
import UIKit
import HanabiCapture

/// Measurement screen. One `AVCaptureSession` drives both the live camera preview and the
/// capture pipeline (mock services in UI tests / Simulator, device services at runtime).
/// The preview fills the screen; a panel at the bottom always says what to do next, shows
/// live flash / blast detections, and offers "解析する" once there is something to analyze.
///
/// No haptics here on purpose: the vibration would be picked up by the microphone.
struct MeasurementView: View {
    @StateObject private var model = MeasurementViewModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var flashActive = false
    @State private var bangActive = false
    @State private var showingManualLocation = false
    @State private var showingSensors = false

    var body: some View {
        ZStack {
            preview
                .ignoresSafeArea()

            VStack(spacing: 12) {
                // Scrolls when short on height (landscape), so the panel below stays reachable.
                ScrollView {
                    VStack(spacing: 12) {
                        if let banner = PermissionBanner.forCapability(model.capability) {
                            PermissionBannerView(banner: banner)
                        }
                        if model.capability == .manualLocation {
                            manualLocationButton
                        }
                        if showingSensors {
                            sensorCard
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                controlPanel
            }
            .padding()
            // The HUD shares the screen with the camera, so cap the largest text sizes.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .navigationTitle("測定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if AppLaunch.diagnosticsEnabled {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSensors.toggle()
                    } label: {
                        Label("センサー情報", systemImage: "waveform.path.ecg")
                    }
                    .accessibilityIdentifier("toggle-sensors")
                }
            }
        }
        .onAppear {
            // Waiting for the next firework involves no touches; keep the screen on.
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.assessPermissions() }
        }
        .onChange(of: model.flashEventID) { _, _ in pulse($flashActive) }
        .onChange(of: model.bangEventID) { _, _ in pulse($bangActive) }
        .sheet(isPresented: resultSheetBinding) {
            if let result = model.analysis {
                MeasurementResultSheet(model: model, result: result)
            }
        }
        .alert("花火を検出できませんでした", isPresented: $model.analysisError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("発光と爆発音のペアが見つかりませんでした。カメラを花火に向けてもう一度お試しください。")
        }
    }

    private var resultSheetBinding: Binding<Bool> {
        Binding(get: { model.analysis != nil }, set: { if !$0 { model.dismissResult() } })
    }

    // MARK: - Bottom panel

    private var controlPanel: some View {
        VStack(spacing: 14) {
            guidance
            if let aim = model.aim {
                Label("向き \(aim.azimuth) ・ 仰角 \(aim.elevation)", systemImage: "location.north.line")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("aim-readout")
            }
            HStack(spacing: 12) {
                detectionChip(symbol: "sparkles", label: "発光", count: model.flashCount,
                              active: flashActive, tint: Theme.ember)
                    .accessibilityIdentifier("flash-chip")
                detectionChip(symbol: "waveform", label: "爆発音", count: model.bangCount,
                              active: bangActive, tint: Theme.rose)
                    .accessibilityIdentifier("bang-chip")
            }
            actions
        }
        .padding(16)
        .frame(maxWidth: 520)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.14)))
    }

    private var guidance: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if model.phase == .preparing || model.phase == .analyzing {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: phaseSymbol)
                        .font(.title2)
                        .foregroundStyle(Theme.ember)
                }
            }
            .frame(width: 30)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(phaseTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("measurement-view")
                Text(phaseMessage)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if model.phase == .failed {
            Button("もう一度試す") { model.retry() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("retry-capture")
        } else {
            HStack(spacing: 12) {
                if model.flashCount + model.bangCount > 0 {
                    Button {
                        model.restartDetection()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .disabled(model.analyzing)
                    .accessibilityLabel(Text("最初から測り直す"))
                    .accessibilityIdentifier("restart-detection")
                }
                Button {
                    Task { await model.analyze() }
                } label: {
                    Text(model.analyzing ? "解析中…" : "解析する")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.phase != .ready)
                .accessibilityHint(Text("発光と爆発音のペアから花火の位置を推定します"))
                .accessibilityIdentifier("analyze-button")
            }
        }
    }

    private var phaseSymbol: String {
        switch model.phase {
        case .preparing, .analyzing: return "hourglass"
        case .cameraBlocked: return "video.slash"
        case .failed: return "exclamationmark.triangle"
        case .soundUnavailable: return "mic.slash"
        case .waitingForFlash: return "viewfinder"
        case .waitingForBang: return "ear"
        case .ready: return "checkmark.circle.fill"
        }
    }

    private var phaseTitle: LocalizedStringKey {
        switch model.phase {
        case .preparing: return "準備中"
        case .cameraBlocked: return "測定できません"
        case .failed: return "カメラを開始できませんでした"
        case .soundUnavailable: return "音を検出できません"
        case .waitingForFlash: return "花火にカメラを向けてください"
        case .waitingForBang: return "音が届くのを待っています"
        case .ready: return "解析できます"
        case .analyzing: return "解析中…"
        }
    }

    private var phaseMessage: LocalizedStringKey {
        switch model.phase {
        case .preparing: return "カメラとマイクを準備しています。"
        case .cameraBlocked: return "設定でカメラを許可すると測定できます。"
        case .failed: return "ほかのアプリがカメラを使っていないか確認してください。"
        case .soundUnavailable: return "距離の推定には爆発音が必要です。設定でマイクを許可してください。"
        case .waitingForFlash: return "発光と爆発音を自動で検出します。"
        case .waitingForBang: return "そのまま動かさずに待ってください。1 km 先の音は約 3 秒で届きます。"
        case .ready: return "このまま続けて測ると、打ち上げ区域も推定しやすくなります。"
        case .analyzing: return "気象と標高を取得しています。数秒かかることがあります。"
        }
    }

    /// A running count that lights up when a new detection arrives.
    private func detectionChip(
        symbol: String, label: LocalizedStringKey, count: Int, active: Bool, tint: Color
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(count > 0 ? tint : .white.opacity(0.7))
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 4)
            Text(verbatim: "\(count)")
                .font(.title3.monospacedDigit().bold())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(active ? tint.opacity(0.35) : .white.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(active ? tint : .clear, lineWidth: 2))
        .scaleEffect(active && !reduceMotion ? 1.05 : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: active)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: "\(count)"))
    }

    /// Briefly lights a chip when a detection fires, then relaxes it.
    private func pulse(_ active: Binding<Bool>) {
        active.wrappedValue = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            active.wrappedValue = false
        }
    }

    // MARK: - Location, preview, sensor details

    /// Shown when location is denied: lets the user set the observer position by hand so the
    /// estimate still has an origin (§21). The picker sheet is attached here (not on the root
    /// view) so it never contends with the result sheet — two `.sheet`s on one view conflict.
    private var manualLocationButton: some View {
        Button {
            showingManualLocation = true
        } label: {
            Label(
                model.manualLocationSet ? "観測地点: 設定済み（変更）" : "観測地点を手動で設定",
                systemImage: model.manualLocationSet ? "mappin.circle.fill" : "mappin.and.ellipse"
            )
        }
        .buttonStyle(SecondaryButtonStyle())
        .background(.black.opacity(0.5), in: Capsule())
        .accessibilityIdentifier("set-manual-location")
        .sheet(isPresented: $showingManualLocation) {
            ManualLocationView(initialObserver: model.manualObserver) { coordinate in
                model.setManualLocation(coordinate)
            }
        }
    }

    /// The live camera feed, or a placeholder when there is no session (Simulator / mock).
    private var preview: some View {
        ZStack {
            if let session = model.previewSession {
                CameraPreviewView(session: session)
            } else {
                NightBackground()
            }
            viewfinder
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("カメラプレビュー"))
        .accessibilityIdentifier("camera-preview")
    }

    /// Marks the middle of the frame, where a burst is least likely to be cut off.
    private var viewfinder: some View {
        Image(systemName: "viewfinder")
            .font(.system(size: 150, weight: .ultraLight))
            .foregroundStyle(flashActive ? Theme.ember : .white.opacity(0.4))
            .offset(y: -70)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: flashActive)
    }

    /// Raw sensor readings for developers (only offered when diagnostics are enabled).
    private var sensorCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("映像フレーム: \(model.videoFrames)")
            Text("最大輝度: \(Int((model.latestPeakLuminance * 100).rounded()))％")
            Text("音声フレーム: \(model.audioSamples)")
            Text("音圧: \(String(format: "%.3f", model.latestAudioEnergy))")
            Text("姿勢: \(model.attitudeCount) / 位置: \(model.locationCount)")
        }
        .font(.footnote.monospaced())
        .foregroundStyle(.white.opacity(0.9))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("sensor-card")
    }
}

/// The result of a live measurement, with saving kept in reach: closing without saving asks
/// first, because a measurement cannot be repeated once the fireworks are over.
private struct MeasurementResultSheet: View {
    @ObservedObject var model: MeasurementViewModel
    let result: SessionAnalyzer.Result

    @Environment(\.modelContext) private var modelContext
    @Query private var savedSessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var confirmingClose = false
    @State private var isPremium = true
    @State private var saving = false

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(model: MeasurementViewModel, result: SessionAnalyzer.Result) {
        self.model = model
        self.result = result
    }

    var body: some View {
        NavigationStack {
            ResultView(
                estimate: result.estimate, uncertainty: result.uncertainty, metric: metric,
                showsWeatherAttribution: result.weatherLive,
                mapModel: BurstMapModel.build(
                    observer: result.observer, estimate: result.estimate, uncertainty: result.uncertainty
                ),
                recording: model.recording,
                session: result.summary,
                temperatureCelsius: result.temperatureCelsius
            )
            .safeAreaInset(edge: .bottom) { saveBar }
            // On the screen itself, so it reruns after returning from the purchase screen.
            .task { isPremium = await PurchaseServices.shared.isPremium() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") {
                        if model.saved { close() } else { confirmingClose = true }
                    }
                    .accessibilityIdentifier("close-result")
                }
            }
        }
        .interactiveDismissDisabled(!model.saved)
        .confirmationDialog(
            "この結果を保存せずに閉じますか？", isPresented: $confirmingClose, titleVisibility: .visible
        ) {
            Button("保存せずに閉じる", role: .destructive) { close() }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("保存に失敗しました", isPresented: $model.saveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private var willDropOldest: Bool {
        !isPremium && !model.saved && savedSessions.count >= SessionStore.freeRetentionLimit
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if willDropOldest {
                Text("無料版の履歴は最新 \(SessionStore.freeRetentionLimit) 件までです。保存すると最も古い記録が消えます。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                saving = true
                Task {
                    await model.save(context: modelContext)
                    saving = false
                }
            } label: {
                Label(
                    model.saved ? "保存済み" : "履歴に保存",
                    systemImage: model.saved ? "checkmark" : "tray.and.arrow.down"
                )
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.saved || saving)
            .accessibilityIdentifier("save-to-history")
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private func close() {
        model.dismissResult()
        Task { await AdsController.shared.show(.sessionEnd) }
    }
}

#Preview {
    NavigationStack {
        MeasurementView()
    }
    .preferredColorScheme(.dark)
}
