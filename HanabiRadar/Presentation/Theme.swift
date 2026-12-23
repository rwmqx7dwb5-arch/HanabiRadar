import SwiftUI

/// Shared look of the app: a night sky, translucent cards and warm firework accents. The app
/// is used outdoors in the dark, so it is dark-only (set once in `RootView`).
enum Theme {
    static let nightTop = Color(red: 0.04, green: 0.04, blue: 0.13)
    static let nightBottom = Color(red: 0.17, green: 0.08, blue: 0.27)
    /// Text on top of the bright primary button.
    static let ink = Color(red: 0.10, green: 0.05, blue: 0.14)

    static let ember = Color(red: 1.00, green: 0.76, blue: 0.38)
    static let rose = Color(red: 1.00, green: 0.50, blue: 0.67)
    static let sky = Color(red: 0.50, green: 0.78, blue: 1.00)

    static let cardFill = Color.white.opacity(0.08)
    static let cardStroke = Color.white.opacity(0.10)
    static let cornerRadius: CGFloat = 20
}

/// The full-screen backdrop behind every non-camera screen.
struct NightBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Theme.nightTop, Theme.nightBottom], startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

/// The one main action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration)
    }

    private struct PrimaryButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(isEnabled ? Theme.ink : Color.white.opacity(0.6))
                .padding(.vertical, 16)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity)
                .background { fill }
                .opacity(configuration.isPressed ? 0.8 : 1)
                .contentShape(Capsule())
        }

        @ViewBuilder
        private var fill: some View {
            if isEnabled {
                Capsule().fill(
                    LinearGradient(colors: [Theme.ember, Theme.rose], startPoint: .leading, endPoint: .trailing)
                )
            } else {
                Capsule().fill(Color.white.opacity(0.15))
            }
        }
    }
}

/// A supporting action next to a primary one.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.14), in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

extension View {
    /// A translucent rounded panel spanning the available width.
    func cardStyle() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.cardStroke)
            )
    }

    /// Puts a `List` on the night backdrop instead of the system grouped background.
    func nightList() -> some View {
        scrollContentBackground(.hidden)
            .background(NightBackground())
    }
}
