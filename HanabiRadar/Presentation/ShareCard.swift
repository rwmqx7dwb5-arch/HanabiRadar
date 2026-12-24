import SwiftUI

/// The picture that goes out with a shared result. It carries no coordinates and no direction
/// (the scene is always turned the same way), so sharing it never gives away where the user stood.
struct ShareCard: View {
    let summary: BurstSummary
    let metric: Bool

    var body: some View {
        VStack(spacing: 0) {
            SkyScene(
                bursts: [summary], selectedID: summary.id, metric: metric,
                camera: SceneViewpoint.overview.camera(for: SceneLayout(bursts: [summary])), showsCompass: false
            )
            .frame(width: 360, height: 230)
            Spacer(minLength: 0)
            Text("花火まで")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.8))
            Text("約 \(Formatting.distance(meters: summary.distanceMeters, metric: metric))")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
            Text("高さ 約 \(Formatting.distance(meters: summary.heightMeters, metric: metric))・光と音から推定")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
            if let bloom = summary.bloomMeters, let shell = Formatting.shellName(bloomMeters: bloom) {
                Text("大きさ 約 \(Formatting.roughDistance(meters: bloom, metric: metric))・\(shell)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 0)
            Text(verbatim: "Hanabi Radar")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(24)
        .frame(width: 360, height: 450)
        .background(NightBackground())
        .environment(\.colorScheme, .dark)
    }

    /// Draws the card as a picture; nil only if rendering fails.
    @MainActor
    func rendered() -> Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Shares one burst as a picture with a line of text, or just the text until the picture is drawn.
struct ShareResultButton: View {
    let summary: BurstSummary
    let metric: Bool

    @State private var image: Image?

    private struct Key: Equatable {
        var summary: BurstSummary
        var metric: Bool
    }

    var body: some View {
        Group {
            let text = Formatting.shareText(summary: summary, metric: metric)
            if let image {
                ShareLink(
                    item: image, message: Text(verbatim: text),
                    preview: SharePreview(Text(verbatim: "Hanabi Radar"), image: image)
                ) {
                    label
                }
            } else {
                ShareLink(item: text) { label }
            }
        }
        .accessibilityIdentifier("share-result")
        .task(id: Key(summary: summary, metric: metric)) {
            image = ShareCard(summary: summary, metric: metric).rendered()
        }
    }

    private var label: some View {
        Label("結果を共有", systemImage: "square.and.arrow.up")
    }
}

#Preview {
    ShareCard(summary: DemoEstimate.session.best.summary, metric: true)
}
