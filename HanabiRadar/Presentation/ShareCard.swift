import SwiftUI

/// The picture that goes out with a shared result. It carries no coordinates and no direction,
/// so sharing it never gives away where the user was standing.
struct ShareCard: View {
    let summary: BurstSummary
    let metric: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                FireworkCanvas(isStill: true)
                    .frame(height: 190)
                    .padding(.bottom, 36)
                GroundRings()
                    .frame(height: 74)
            }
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

#Preview {
    ShareCard(summary: DemoEstimate.session.best.summary, metric: true)
}
