import SwiftUI
import SwiftData
import UIKit
import HanabiCapture

/// Measurement screen, shown full screen. One `AVCaptureSession` drives both the live camera
/// preview and the capture pipeline (mock services in UI tests / Simulator, device services at
/// runtime). The preview fills the screen; the panel at the bottom says what to do next, follows
/// the sound while a bang is on its way, and shows the distance the moment it arrives.
///
/// No haptics or sounds here on purpose: the microphone would pick them up.
struct MeasurementView: View {
    /// Called when the user leaves; true when a result was shown during the session.
    private let onClose: (_ hadResult: Bool) -> Void

    @StateObject private var model: MeasurementViewModel
    @AppStorage("unit.distanceMetric") private var metric = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var flashActive = false
    @State private var bangActive = false
    @State private var showingManualLocation = false
    @State private var showingSensors = false
    @State private var confirmingClose = false
    @State private var confirmingRestart = false
    /// The burst the user is asked about; the next firework may go off while they decide.
    @State private var excluding: LiveMeasurement?
    @State private var confirmingExclusion = false
    @State private var projector = PreviewProjector()
    @State private var isDimmed = false
    /// The brightness to go back to; nil while the screen is as the user set it.
    @State private var normalBrightness: CGFloat?

    /// `practice` plays simulated fireworks, so the flow can be tried without any.
    init(practice: Bool = false, onClose: @escaping (_ hadResult: Bool) -> Void = { _ in }) {
        _model = StateObject(wrappedValue: MeasurementViewModel(practice: practice))
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            preview
                .ignoresSafeArea()
            SkyOverlay(
                model: model.aimModel, projector: projector, metric: metric, arrowRadius: bracketSize / 2 + 34
            )
            .ignoresSafeArea()
            overlay
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                // The HUD shares the screen with the camera, so cap the largest text sizes.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .onAppear {
            // Waiting for the next firework involves no touches; keep the screen on.
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            applyDimming(false)
            model.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            // Other apps must not inherit the dark screen.
            applyDimming(isDimmed && phase == .active)
            guard phase == .active else {
                model.saveDraft()
                return
            }
            Task { await model.assessPermissions() }
        }
        .onChange(of: isDimmed) { _, dimmed in applyDimming(dimmed) }
        .onChange(of: model.flashEventID) { _, _ in pulse($flashActive) }
        .onChange(of: model.bangEventID) { _, _ in pulse($bangActive) }
        .sheet(isPresented: resultSheetBinding) {
            if let result = model.analysis {
                MeasurementResultSheet(model: model, result: result, onFinish: leave)
            }
        }
        .alert(issueTitle, isPresented: issueBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(issueMessage)
        }
    }

    /// Ends the measurement on the user's word, so nothing of it is offered again later.
    private func leave() {
        model.discardDraft()
        onClose(model.hasShownResult)
    }

    /// A bright screen spoils the night for everyone around, and for the user's own eyes.
    private func applyDimming(_ dimmed: Bool) {
        let screens = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }
        guard let screen = screens.first else { return }
        if dimmed, normalBrightness == nil {
            normalBrightness = screen.brightness
            screen.brightness = min(screen.brightness, 0.12)
        } else if !dimmed, let normal = normalBrightness {
            normalBrightness = nil
            screen.brightness = normal
        }
    }

    private var resultSheetBinding: Binding<Bool> {
        Binding(get: { model.analysis != nil }, set: { if !$0 { model.dismissResult() } })
    }

    private var issueBinding: Binding<Bool> {
        Binding(get: { model.analysisIssue != nil }, set: { if !$0 { model.analysisIssue = nil } })
    }

    private var issueTitle: LocalizedStringKey {
        switch model.analysisIssue {
        case .noLocation: return "現在地がまだわかりません"
        case .noAttitude: return "iPhone の向きがわかりません"
        case .noBurst, .none: return "花火を検出できませんでした"
        }
    }

    private var issueMessage: LocalizedStringKey {
        switch model.analysisIssue {
        case .noLocation:
            return "空が開けた場所で少し待ってから、もう一度お試しください。測定した花火は残っています。"
        case .noAttitude:
            return "iPhone をゆっくり動かしてから、もう一度お試しください。測定した花火は残っています。"
        case .noBurst, .none:
            return "発光と爆発音のペアが見つかりませんでした。カメラを花火に向けてもう一度お試しください。"
        }
    }

    // MARK: - Layout

    /// Panel below the camera picture in portrait, beside it in landscape.
    @ViewBuilder
    private var overlay: some View {
        if verticalSizeClass == .compact {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(spacing: 10) {
                    topBar
                    HeadingTape(model: model.aimModel)
                    notices
                }
                ViewThatFits(in: .vertical) {
                    controlPanel
                    ScrollView { controlPanel }
                }
                // Narrow enough to leave the middle of the picture, the point being aimed at, in view.
                .frame(width: 264)
            }
        } else {
            VStack(spacing: 10) {
                topBar
                HeadingTape(model: model.aimModel)
                notices
                controlPanel
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                if model.hasUnsavedMeasurements { confirmingClose = true } else { leave() }
            } label: {
                OverlayIconLabel(symbol: "xmark")
            }
            .accessibilityLabel(Text("測定を終了"))
            .accessibilityIdentifier("close-measurement")
            .confirmationDialog(
                "保存していない測定があります", isPresented: $confirmingClose, titleVisibility: .visible
            ) {
                Button("結果を見て保存する") { Task { await model.analyze() } }
                Button("保存せずに終了", role: .destructive, action: leave)
                Button("測定を続ける", role: .cancel) {}
            }

            Spacer()

            if model.practice {
                Text("練習")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.ember, in: Capsule())
                    .accessibilityIdentifier("practice-badge")
                Spacer()
            }

            if AppLaunch.diagnosticsEnabled && !model.practice {
                Button {
                    showingSensors.toggle()
                } label: {
                    OverlayIconLabel(symbol: "waveform.path.ecg")
                }
                .accessibilityLabel(Text("センサー情報"))
                .accessibilityIdentifier("toggle-sensors")
            }
            Button {
                isDimmed.toggle()
            } label: {
                OverlayIconLabel(symbol: isDimmed ? "moon.fill" : "moon", caption: "減光")
            }
            .accessibilityLabel(Text("画面を暗くする"))
            .accessibilityValue(isDimmed ? Text("オン") : Text("オフ"))
            .accessibilityIdentifier("dim-screen")
            if !model.practice, model.flashCount + model.bangCount > 0 {
                Button {
                    if model.hasUnsavedMeasurements { confirmingRestart = true } else { model.restartDetection() }
                } label: {
                    OverlayIconLabel(symbol: "arrow.counterclockwise", caption: "やり直す")
                }
                .disabled(model.analyzing)
                .accessibilityLabel(Text("最初から測り直す"))
                .accessibilityIdentifier("restart-detection")
                .confirmationDialog(
                    "これまでの測定を消して、最初から測り直しますか？",
                    isPresented: $confirmingRestart, titleVisibility: .visible
                ) {
                    Button("測り直す", role: .destructive) { model.restartDetection() }
                    Button("測定を続ける", role: .cancel) {}
                }
            }
        }
    }

    /// Scrolls when short on height, so the panel stays reachable.
    private var notices: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let banner = PermissionBanner.forCapability(model.capability) {
                    PermissionBannerView(banner: banner)
                }
                if model.needsManualLocation, model.capability != .unavailable {
                    manualLocationButton
                }
                if model.isInterrupted {
                    notice("カメラかマイクがほかで使われているため、測定を中断しています。", symbol: "pause.circle")
                }
                if model.usesExternalMicrophone {
                    notice("外部のマイクが使われています。音が遅れて距離がずれるので、イヤホンなどを外してください。", symbol: "headphones")
                }
                if model.compassIsPoor {
                    notice("方位の誤差が大きくなっています。磁石や金属から離し、iPhone を 8 の字に動かしてください。", symbol: "location.north.circle")
                }
                if model.stage == .running, model.capability == .full, model.locationCount == 0 {
                    notice("現在地を取得しています…", symbol: "location.magnifyingglass")
                }
                if showingSensors {
                    sensorCard
                }
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func notice(_ text: LocalizedStringKey, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 17))
    }

    // MARK: - Bottom panel

    private var controlPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Left out in landscape, where the panel has no height to spare.
            if showsSoundTrack, verticalSizeClass != .compact {
                MeasurementSteps(phase: model.phase)
            }
            readout
            if showsSoundTrack {
                SoundTrack(
                    measured: model.live.measured.map(\.distanceMeters),
                    since: model.phase == .waitingForBang ? model.pendingFlashDate : nil, metric: metric
                )
            }
            actions
        }
        .padding(14)
        .frame(maxWidth: 520)
        .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.14)))
        // Here and not on its button, which goes away when the next firework goes off.
        .confirmationDialog(
            "\(excluding?.id ?? 0) 発目を結果から除きますか？",
            isPresented: $confirmingExclusion, titleVisibility: .visible, presenting: excluding
        ) { burst in
            Button("除く", role: .destructive) { model.exclude(burst) }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in
            Text("花火ではない光や音を拾ったときに使います。")
        }
    }

    private var showsSoundTrack: Bool {
        switch model.phase {
        case .waitingForFlash, .waitingForBang, .ready, .analyzing: return true
        case .preparing, .cameraBlocked, .failed, .soundUnavailable: return false
        }
    }

    /// The heart of the screen: guidance, then the running count, then the distance.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if model.phase == .preparing || model.phase == .analyzing {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: phaseSymbol).foregroundStyle(Theme.ember)
                }
                Text(phaseTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("measurement-view")
                Spacer(minLength: 8)
                if showsSoundTrack, model.capability != .directionOnly {
                    MicrophoneMeter(
                        level: AudioLevel.normalized(energy: model.latestAudioEnergy), bangDetected: bangActive
                    )
                }
            }
            .font(.headline)
            .foregroundStyle(.white)

            if model.phase == .waitingForBang, let since = model.pendingFlashDate {
                SoundCountUp(since: since, usualDelay: model.live.usualDelaySeconds, metric: metric)
            } else if model.phase == .ready, let latest = model.live.measured.last {
                bigNumber(Text("約 \(Formatting.roughDistance(meters: latest.distanceMeters, metric: metric))"))
                    .accessibilityIdentifier("live-distance")
                caption(liveDetail(latest))
            } else {
                caption(Text(phaseMessage))
            }
            correction
                .padding(.top, verticalSizeClass == .compact ? 0 : 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// The size once it is known, else encouragement; never both, as the panel is small.
    private func liveDetail(_ burst: LiveMeasurement) -> Text {
        let delay = Formatting.seconds(burst.delaySeconds)
        guard let bloom = burst.bloomMeters, let shell = Formatting.shellName(bloomMeters: bloom) else {
            return Text("光ってから \(delay)で音が届きました。続けて測ると、より確かになります。")
        }
        let size = Formatting.roughDistance(meters: bloom, metric: metric)
        return Text("光ってから \(delay)で音が届きました。開いた大きさは約 \(size)（\(shell)）です。")
    }

    /// Undoes a wrong detection on the spot, before it spoils the measurements after it.
    @ViewBuilder
    private var correction: some View {
        switch model.phase {
        case .waitingForBang:
            buttonRow {
                markButton("音が聞こえた", id: "mark-bang") { model.markBang() }
                correctionButton("花火の光ではなかった", id: "skip-flash") { model.skipPendingFlash() }
            }
        case .waitingForFlash, .soundUnavailable:
            markButton("いま光った", id: "mark-flash") { model.markFlash() }
        case .ready:
            buttonRow {
                markButton("いま光った", id: "mark-flash") { model.markFlash() }
                correctionButton("この花火を除く", id: "exclude-newest") {
                    excluding = model.live.measured.last
                    confirmingExclusion = excluding != nil
                }
            }
        default:
            EmptyView()
        }
    }

    /// Side by side if they fit, else one below the other.
    private func buttonRow<Buttons: View>(@ViewBuilder _ buttons: () -> Buttons) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: verticalSizeClass == .compact ? 8 : 14) { buttons() }
            VStack(alignment: .leading, spacing: 4) { buttons() }
        }
    }

    /// Reports by hand what the camera or the microphone missed.
    private func markButton(
        _ title: LocalizedStringKey, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: "hand.tap")
                .font(verticalSizeClass == .compact ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, verticalSizeClass == .compact ? 10 : 14)
                .frame(minHeight: 44)
                .background(.white.opacity(0.18), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func correctionButton(
        _ title: LocalizedStringKey, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: "minus.circle")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var actions: some View {
        if model.phase == .failed {
            Button("もう一度試す") { model.retry() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("retry-capture")
        } else if !model.live.measured.isEmpty {
            Button {
                Task { await model.analyze() }
            } label: {
                if model.analyzing {
                    Text("解析中…")
                } else {
                    Text("結果を見る（\(model.live.measured.count) 発）")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.analyzing)
            .accessibilityHint(Text("発光と爆発音のペアから花火の位置を推定します"))
            .accessibilityIdentifier("analyze-button")
        }
    }

    private func bigNumber(_ text: Text) -> some View {
        text
            .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .foregroundStyle(Theme.ember)
    }

    private func caption(_ text: Text) -> some View {
        text
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var phaseSymbol: String {
        switch model.phase {
        case .preparing, .analyzing: return "hourglass"
        case .cameraBlocked: return "video.slash"
        case .failed: return "exclamationmark.triangle"
        case .soundUnavailable: return "hand.tap"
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
        case .soundUnavailable: return "手で記録できます"
        case .waitingForFlash: return model.practice ? "まもなく花火が上がります" : "花火にカメラを向けてください"
        case .waitingForBang: return model.capability == .directionOnly ? "音が聞こえたらボタンを押してください" : "音が届くのを待っています"
        case .ready: return "いまの花火までの距離"
        case .analyzing: return "解析中…"
        }
    }

    private var phaseMessage: LocalizedStringKey {
        switch model.phase {
        case .preparing: return "カメラとマイクを準備しています。"
        case .cameraBlocked: return "設定でカメラを許可すると測定できます。"
        case .failed: return "ほかのアプリがカメラを使っていないか確認してください。"
        case .soundUnavailable: return "花火にカメラを向けてください。光ったあと、音が聞こえた瞬間にボタンを押すと距離が出ます。"
        case .waitingForFlash:
            if model.missedBang {
                return "さきほどの光の音は聞き取れませんでした。次は、聞こえた瞬間に「音が聞こえた」を押しても測れます。"
            }
            return model.practice
                ? "本番では、花火が開くあたりにカメラを向けて待ちます。"
                : "花火が光って音が届くと、距離が自動で表示されます。"
        case .waitingForBang: return "そのまま動かさずに待ってください。"
        case .ready: return "続けて測るほど、結果が確かになります。"
        case .analyzing: return "気象と標高を取得しています。数秒かかることがあります。"
        }
    }

    /// Briefly lights an indicator when a detection fires, then relaxes it.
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
            ManualLocationView(
                initialObserver: model.manualObserver, altitudeIsKnown: model.manualAltitudeIsKnown
            ) { coordinate, altitudeIsKnown in
                model.setManualLocation(coordinate, altitudeIsKnown: altitudeIsKnown)
            }
        }
    }

    /// Smaller in landscape, where the compass strip and the panel sit close to the middle.
    private var bracketSize: CGFloat { verticalSizeClass == .compact ? 96 : 150 }

    /// The live camera feed, or a placeholder when there is no session (Simulator / mock).
    private var preview: some View {
        ZStack {
            if let session = model.previewSession {
                CameraPreviewView(session: session, projector: projector)
            } else {
                NightBackground()
                if let since = model.pendingFlashDate {
                    TimedFirework(since: since, at: model.pendingFlashPoint)
                }
            }
            // The middle of the picture, which is the direction the compass strip reads.
            ViewfinderBrackets()
                .stroke(
                    flashActive ? Theme.ember : .white.opacity(0.5),
                    style: StrokeStyle(lineWidth: flashActive ? 4 : 2, lineCap: .round)
                )
                .frame(width: bracketSize, height: bracketSize)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: flashActive)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("カメラプレビュー"))
        .accessibilityIdentifier("camera-preview")
    }

    /// Raw sensor readings for developers (only offered when diagnostics are enabled).
    private var sensorCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("映像フレーム: \(model.videoFrames)")
            Text("最大輝度: \(Int((model.latestPeakLuminance * 100).rounded()))％")
            Text("音声フレーム: \(model.audioSamples)")
            Text("音圧: \(String(format: "%.3f", model.latestAudioEnergy))")
            Text("発光: \(model.flashCount) / 爆発音: \(model.bangCount)")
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

/// Where the measurement of one firework stands: light, then sound, then the distance. The panel
/// says the same in words, so this is left out for VoiceOver.
private struct MeasurementSteps: View {
    let phase: MeasurementPhase

    private var current: Int {
        switch phase {
        case .waitingForBang: return 1
        case .ready, .analyzing: return 2
        default: return 0
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            step(0, "光")
            step(1, "音")
            step(2, "距離")
        }
        .accessibilityHidden(true)
    }

    /// A short bar with its name: the panel has to stay low enough to leave the aim point clear.
    private func step(_ index: Int, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 3) {
            Capsule()
                .fill(index <= current ? Theme.ember : Color.white.opacity(0.18))
                .frame(height: 3)
            Text(title)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(index == current ? Theme.ember : Color.white.opacity(0.55))
        }
    }
}

/// Counts the seconds since the flash, with how far the sound has traveled so far: the burst is
/// at least that far away.
private struct SoundCountUp: View {
    let since: Date
    /// How long the sound took for the bursts measured before, if any.
    let usualDelay: Double?
    let metric: Bool

    /// Below this the countdown would be over before it could be read.
    private static let shortestCountdown = 0.2

    var body: some View {
        TimelineView(.periodic(from: since, by: 0.1)) { timeline in
            let elapsed = max(timeline.date.timeIntervalSince(since), 0)
            let traveled = Formatting.roughDistance(meters: elapsed * LiveMeasurements.soundSpeed, metric: metric)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: Formatting.seconds(elapsed))
                    .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Group {
                    if let usualDelay, usualDelay - elapsed >= Self.shortestCountdown {
                        Text("前の花火と同じ距離なら、あと約 \(Formatting.seconds(usualDelay - elapsed))")
                    } else {
                        Text("花火は約 \(traveled) より遠くです。動かさずに待ってください。")
                    }
                }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("sound-count-up")
    }
}

/// The result of a live measurement, with saving kept in reach. Closing it returns to the
/// measurement with every burst intact, so a look at the result never costs anything.
private struct MeasurementResultSheet: View {
    @ObservedObject var model: MeasurementViewModel
    let result: SessionAnalyzer.Result
    /// Ends the measurement altogether.
    let onFinish: () -> Void

    @Environment(\.modelContext) private var modelContext
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var saving = false
    @State private var naming = false

    var body: some View {
        NavigationStack {
            ResultView(
                result: result, metric: metric, recording: model.practice ? nil : model.recording,
                sampleNotice: model.practice ? "これは練習です。実際の測定結果ではありません。" : nil,
                title: model.practice ? "練習の結果" : "結果",
                onExclude: model.saved ? nil : { model.exclude(burstID: $0) },
                onChooseBang: model.saved ? nil : { id, bang in Task { await model.chooseBang(bang, burstID: id) } }
            )
                .workingOverlay(model.analyzing)
                .safeAreaInset(edge: .bottom) { bottomBar }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("測定に戻る") { model.dismissResult() }
                            .disabled(model.analyzing)
                            .accessibilityIdentifier("close-result")
                    }
                }
        }
        .interactiveDismissDisabled(model.analyzing)
        .sessionNameAlert(isPresented: $naming, session: model.savedRecord)
        .alert("保存に失敗しました", isPresented: $model.saveError) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if model.practice {
            Button("練習を終える", action: onFinish)
                .disabled(model.analyzing)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("finish-practice")
                .nightBar()
        } else {
            saveBar
        }
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if model.saved {
                HStack {
                    Label("履歴に保存しました", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    if model.savedRecord != nil {
                        Button("名前をつける") { naming = true }
                            .accessibilityIdentifier("name-session")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 4)
                Button("測定を終える", action: onFinish)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("finish-measurement")
            } else {
                RetentionNotice()
                Button {
                    saving = true
                    Task {
                        await model.save(context: modelContext)
                        saving = false
                    }
                } label: {
                    Label("履歴に保存", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving || model.analyzing)
                .accessibilityIdentifier("save-to-history")
            }
        }
        .nightBar()
    }
}

#Preview {
    MeasurementView()
        .preferredColorScheme(.dark)
}
