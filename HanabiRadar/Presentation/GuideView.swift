import SwiftUI

/// Short pages on how a measurement works. Shown once on first launch, before any permission
/// prompt, and reachable later from the home and settings screens, then with tips as well.
struct GuideView: View {
    var isOnboarding = false
    /// Offered at the end of the first-launch guide: nothing explains a measurement like doing one.
    var onPractice: (() -> Void)?
    let onFinish: () -> Void

    @State private var page = 0
    private var pageCount: Int { isOnboarding ? 3 : 4 }

    private var isLastPage: Bool { page == pageCount - 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("スキップ", action: onFinish)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .opacity(isLastPage ? 0 : 1)
                    .disabled(isLastPage)
                    .accessibilityHidden(isLastPage)
                    .accessibilityIdentifier("guide-skip")
            }

            TabView(selection: $page) {
                pageView(
                    title: "花火にカメラを向ける",
                    message: "花火が開く場所が画面に入るように iPhone を構え、できるだけ動かさずに待ちます。"
                ) { AimIllustration() }.tag(0)
                pageView(
                    title: "光と音の差で距離がわかる",
                    message: "音は光よりずっと遅く届きます。発光から爆発音までの時間差で、花火までの距離を推定します。"
                ) { SoundDelayIllustration() }.tag(1)
                pageView(
                    title: "カメラ・マイク・位置情報を使います",
                    message: "映像と音声は端末内だけで解析し、送信しません。位置の座標は、気温と標高の取得にのみ送信します。"
                ) { sensorList }.tag(2)
                if !isOnboarding {
                    pageView(
                        title: "うまく測るコツ",
                        message: "3 発以上測ると、光と音の対応と打ち上げ区域の推定が確かになります。"
                    ) { tipList }.tag(3)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button {
                if isLastPage {
                    onFinish()
                } else {
                    withAnimation { page += 1 }
                }
            } label: {
                if isLastPage {
                    Text(isOnboarding ? "はじめる" : "閉じる")
                } else {
                    Text("次へ")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, onPractice == nil ? 16 : 8)
            .accessibilityIdentifier("guide-next")

            if let onPractice {
                // Keeps its space on the other pages, so the main button never moves.
                Button("まず練習してみる", action: onPractice)
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .opacity(isLastPage ? 1 : 0)
                    .disabled(!isLastPage)
                    .accessibilityHidden(!isLastPage)
                    .accessibilityIdentifier("guide-practice")
            }
        }
        .background(NightBackground())
    }

    private func pageView<Illustration: View>(
        title: LocalizedStringKey, message: LocalizedStringKey, @ViewBuilder illustration: () -> Illustration
    ) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                illustration()
                    .frame(maxWidth: 420, minHeight: 280)
                Text(title)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var sensorList: some View {
        VStack(alignment: .leading, spacing: 20) {
            sensorRow("camera", Theme.ember, "カメラ", "光った瞬間と方向をとらえます")
            sensorRow("mic", Theme.rose, "マイク", "爆発音が届いた瞬間をとらえます")
            sensorRow("location", Theme.sky, "位置情報", "花火の場所を地図に示します")
        }
        .cardStyle()
    }

    private var tipList: some View {
        VStack(alignment: .leading, spacing: 20) {
            sensorRow("sparkle", Theme.ember, "単発の花火をねらう", "連発より、間をおいて上がる花火が向いています")
            sensorRow("iphone", Theme.sky, "iPhone を固定する", "手すりや三脚で支えると、方向が安定します")
            sensorRow("hand.tap", Theme.ember, "手でも記録できる", "光や音を拾えないときは、その瞬間に画面のボタンを押します")
            sensorRow("speaker.slash", Theme.rose, "静かな場所で測る", "拍手やスピーカーの音を爆発音と間違えにくくなります")
        }
        .cardStyle()
    }

    private func sensorRow(
        _ symbol: String, _ tint: Color, _ name: LocalizedStringKey, _ purpose: LocalizedStringKey
    ) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(purpose)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }
}

/// Fireworks framed by the same brackets the measurement screen shows.
private struct AimIllustration: View {
    var body: some View {
        FireworkCanvas()
            .overlay {
                // Around the big firework in the middle.
                ViewfinderBrackets()
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 240, height: 240)
                    .offset(x: 8, y: -16)
            }
            .frame(height: 280)
            .accessibilityHidden(true)
    }
}

/// Four corner brackets.
struct ViewfinderBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.18
        var path = Path()
        let corners = [
            (CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0), (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0),
        ]
        for (corner, right, down) in corners {
            path.move(to: CGPoint(x: corner.x + arm * CGFloat(right), y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + arm * CGFloat(down)))
        }
        return path
    }
}

/// Light arrives at once, sound spreads slowly: a burst whose sound ring reaches the viewer
/// while the seconds count up.
private struct SoundDelayIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let delay = 3.0
    private let pause = 1.6

    var body: some View {
        Group {
            if reduceMotion || AppLaunch.isUITest {
                scene(elapsed: delay * 0.7)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    scene(elapsed: timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: delay + pause))
                }
            }
        }
        .frame(height: 280)
        .accessibilityHidden(true)
    }

    private func scene(elapsed: Double) -> some View {
        let shown = min(elapsed, delay)
        return Canvas { context, size in
            let burst = CGPoint(x: Double(size.width) * 0.74, y: Double(size.height) * 0.26)
            let viewer = CGPoint(x: Double(size.width) * 0.18, y: Double(size.height) * 0.80)
            let distance = hypot(Double(burst.x - viewer.x), Double(burst.y - viewer.y))
            let heading = Angle(radians: atan2(Double(viewer.y - burst.y), Double(viewer.x - burst.x)))

            var sight = Path()
            sight.move(to: burst)
            sight.addLine(to: viewer)
            context.stroke(sight, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))

            for ring in 0..<3 {
                let radius = distance * shown / delay - Double(ring) * 14
                guard radius > 0 else { continue }
                // Only the part heading for the viewer; whole rings would be cut off at the edges.
                var wave = Path()
                wave.addArc(
                    center: burst, radius: radius, startAngle: heading - .degrees(24), endAngle: heading + .degrees(24),
                    clockwise: false
                )
                context.stroke(
                    wave, with: .color(Theme.rose.opacity(0.9 - Double(ring) * 0.25)),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
            }
            // Opens at once and hangs there while its sound is still on the way.
            FireworkShell(center: burst, reach: 52, rays: 52, color: Theme.ember)
                .draw(progress: min(0.15 + elapsed * 0.4, 0.6), in: context)
            context.draw(
                Text(Image(systemName: "figure.stand")).font(.system(size: 44)).foregroundStyle(Theme.sky), at: viewer
            )
            context.draw(
                Text(verbatim: Formatting.seconds(shown))
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(elapsed >= delay ? Theme.ember : .white),
                at: CGPoint(x: Double(size.width) * 0.66, y: Double(size.height) * 0.80)
            )
            context.draw(
                Text(verbatim: elapsed >= delay
                    ? "≈ " + Formatting.roughDistance(meters: delay * LiveMeasurements.soundSpeed, metric: true)
                    : " ")
                    .font(.headline).foregroundStyle(Theme.ember),
                at: CGPoint(x: Double(size.width) * 0.66, y: Double(size.height) * 0.93)
            )
        }
    }
}

#Preview {
    GuideView {}
        .preferredColorScheme(.dark)
}
