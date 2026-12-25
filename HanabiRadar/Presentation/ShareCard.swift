import SwiftUI
import UIKit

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

}

/// The same for the whole show: every burst in the sky, and its records.
struct ShowShareCard: View {
    let bursts: [BurstSummary]
    let statistics: ShowStatistics
    let metric: Bool

    var body: some View {
        VStack(spacing: 0) {
            SkyScene(
                bursts: bursts, selectedID: statistics.highest.id, metric: metric,
                camera: SceneViewpoint.overview.camera(for: SceneLayout(bursts: bursts)), showsCompass: false
            )
            .frame(width: 360, height: 220)
            Spacer(minLength: 0)
            Text("測った花火")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.8))
            Text("\(statistics.count) 発")
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ember)
            VStack(spacing: 6) {
                ValueRow("最も高い", length(statistics.highest.heightMeters))
                if let bloom = statistics.widest?.bloomMeters {
                    ValueRow("最も大きい", Formatting.roughDistance(meters: bloom, metric: metric))
                }
                ValueRow("最も近い", length(statistics.nearest.distanceMeters))
                ValueRow("最も遠い", length(statistics.farthest.distanceMeters))
            }
            .foregroundStyle(.white)
            .padding(.top, 8)
            Spacer(minLength: 0)
            Text("光と音から推定")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
            Text(verbatim: "Hanabi Radar")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(24)
        .frame(width: 360, height: 500)
        .background(NightBackground())
        .environment(\.colorScheme, .dark)
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}

/// The firework itself with its distance. Unlike the other cards it may show the surroundings.
struct PictureShareCard: View {
    let image: UIImage
    let summary: BurstSummary
    let metric: Bool

    var body: some View {
        let isWide = image.size.width > image.size.height
        VStack(spacing: 0) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: isWide ? 480 : 360)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("花火まで")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("約 \(Formatting.distance(meters: summary.distanceMeters, metric: metric))")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ember)
                    Text("高さ 約 \(Formatting.distance(meters: summary.heightMeters, metric: metric))・光と音から推定")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: "Hanabi Radar")
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            .padding(16)
        }
        .frame(width: isWide ? 480 : 360)
        .background(Theme.ink)
        .environment(\.colorScheme, .dark)
    }
}

private extension View {
    /// Draws a card as a picture; nil only if rendering fails.
    @MainActor
    func rendered() -> Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Shares the chosen burst, or the whole show when there are several, as a picture with a line of
/// text; just the text until the picture is drawn.
struct ShareResultButton: View {
    let summary: BurstSummary
    /// Every burst of the session.
    let show: [BurstSummary]
    let metric: Bool

    /// The picture of the chosen burst, if there is one. Offered apart from the card, which never
    /// gives a place away.
    var picture: FireworkPicture?

    @State private var image: Image?
    @State private var pictureImage: Image?
    @State private var showImage: Image?

    private struct Key: Equatable {
        var bursts: [BurstSummary]
        var metric: Bool
        var picture: FireworkPicture?
    }

    var body: some View {
        let statistics = ShowStatistics(show)
        Group {
            if statistics != nil || picture != nil {
                Menu {
                    if let pictureImage {
                        link("写真つきで共有", image: pictureImage, text: Formatting.shareText(summary: summary, metric: metric))
                    }
                    link("この花火を共有", image: image, text: Formatting.shareText(summary: summary, metric: metric))
                    if let statistics {
                        link("測定全体を共有", image: showImage, text: Formatting.shareText(show: statistics, metric: metric))
                    }
                } label: {
                    label("結果を共有")
                }
            } else {
                link("結果を共有", image: image, text: Formatting.shareText(summary: summary, metric: metric))
            }
        }
        .accessibilityIdentifier("share-result")
        .task(id: Key(bursts: [summary], metric: metric)) {
            image = ShareCard(summary: summary, metric: metric).rendered()
        }
        .task(id: Key(bursts: [summary], metric: metric, picture: picture)) {
            pictureImage = picture?.image.flatMap {
                PictureShareCard(image: $0, summary: summary, metric: metric).rendered()
            }
        }
        .task(id: Key(bursts: show, metric: metric)) {
            showImage = ShowStatistics(show).flatMap {
                ShowShareCard(bursts: show, statistics: $0, metric: metric).rendered()
            }
        }
    }

    @ViewBuilder
    private func link(_ title: LocalizedStringKey, image: Image?, text: String) -> some View {
        if let image {
            ShareLink(
                item: image, message: Text(verbatim: text),
                preview: SharePreview(Text(verbatim: "Hanabi Radar"), image: image)
            ) {
                label(title)
            }
        } else {
            ShareLink(item: text) { label(title) }
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Label(title, systemImage: "square.and.arrow.up")
    }
}

#Preview {
    ShareCard(summary: DemoEstimate.session.best.summary, metric: true)
}

#Preview("Show") {
    let bursts = DemoEstimate.session.bursts.map(\.summary)
    if let statistics = ShowStatistics(bursts) {
        ShowShareCard(bursts: bursts, statistics: statistics, metric: true)
    }
}
