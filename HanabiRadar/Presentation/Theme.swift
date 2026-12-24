import SwiftUI
import HanabiCore

/// Shared look of the app: a dark blue night with the warm glow of fireworks near the horizon.
/// The app is used outdoors in the dark, so it is dark-only (set once in `RootView`). The accents
/// carry meaning: ember is light and the main action, rose is sound, sky is where you stand.
enum Theme {
    static let nightTop = Color(red: 0.02, green: 0.03, blue: 0.08)
    static let nightBottom = Color(red: 0.06, green: 0.10, blue: 0.20)
    /// The last light over the horizon, as on the app icon.
    static let dusk = Color(red: 0.80, green: 0.30, blue: 0.62)
    /// The backdrop as it looks near the bottom edge, for bars that cover it.
    static let horizon = Color(red: 0.13, green: 0.10, blue: 0.24)
    /// Text on top of the bright primary button.
    static let ink = Color(red: 0.11, green: 0.07, blue: 0.02)

    static let ember = Color(red: 1.00, green: 0.75, blue: 0.35)
    /// The lit upper edge of the main action.
    static let emberBright = Color(red: 1.00, green: 0.84, blue: 0.52)
    static let rose = Color(red: 1.00, green: 0.45, blue: 0.50)
    static let sky = Color(red: 0.50, green: 0.78, blue: 1.00)

    /// Opaque, so the stars behind a card never speckle its text.
    static let cardFill = Color(red: 0.09, green: 0.12, blue: 0.20)
    static let cardStroke = Color.white.opacity(0.10)
    static let cornerRadius: CGFloat = 20
}

/// The full-screen backdrop behind every non-camera screen.
struct NightBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Theme.nightTop, Theme.nightBottom], startPoint: .top, endPoint: .bottom
        )
        .overlay(
            RadialGradient(
                colors: [Theme.dusk.opacity(0.20), .clear], center: .bottom, startRadius: 0, endRadius: 420
            )
        )
        .overlay(Stars())
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Faint fixed stars, denser toward the top. Drawn once: nothing here animates.
    private struct Stars: View {
        /// x, y as fractions of the size, then the radius in points and the opacity.
        private static let stars: [(x: Double, y: Double, radius: Double, opacity: Double)] = {
            var generator = SplitMix64(seed: 7)
            return (0..<70).map { _ in
                let height = Double.random(in: 0...1, using: &generator)
                return (
                    x: Double.random(in: 0...1, using: &generator),
                    y: height * height * 0.8,
                    radius: Double.random(in: 0.5...1.2, using: &generator),
                    opacity: Double.random(in: 0.12...0.45, using: &generator)
                )
            }
        }()

        var body: some View {
            Canvas { context, size in
                for star in Self.stars {
                    let frame = CGRect(
                        x: star.x * Double(size.width), y: star.y * Double(size.height),
                        width: star.radius * 2, height: star.radius * 2
                    )
                    context.fill(Path(ellipseIn: frame), with: .color(.white.opacity(star.opacity)))
                }
            }
        }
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
                .opacity(configuration.isPressed ? 0.85 : 1)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .contentShape(Capsule())
        }

        @ViewBuilder
        private var fill: some View {
            if isEnabled {
                Capsule().fill(LinearGradient(
                    colors: [Theme.emberBright, Theme.ember], startPoint: .top, endPoint: .bottom
                ))
            } else {
                Capsule().fill(Color.white.opacity(0.15))
            }
        }
    }
}

/// A round icon button that stays legible on top of the camera picture.
struct OverlayIconLabel: View {
    let symbol: String
    /// Says what the button does, for icons that don't say it themselves.
    var caption: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.5), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16)))
            if let caption {
                Text(caption)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .shadow(color: .black, radius: 3)
            }
        }
        .foregroundStyle(.white)
        .frame(minWidth: 44)
        .contentShape(Rectangle())
    }
}

/// The title of a card, announced as a heading.
struct CardTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A label with its value at the trailing edge, inside a card.
struct ValueRow: View {
    let label: LocalizedStringKey
    let value: String

    init(_ label: LocalizedStringKey, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(verbatim: value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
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
    /// A rounded panel spanning the available width.
    func cardStyle() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.cardStroke)
            )
    }

    /// A screen of its own subject: the floating tab bar would only cover its content.
    func focusedScreen() -> some View {
        toolbar(.hidden, for: .tabBar)
    }

    /// Keeps the title readable while a long screen scrolls beneath the navigation bar.
    @ViewBuilder
    func opaqueTopEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            self
        }
    }

    /// Actions that stay at the bottom while the screen scrolls away beneath them.
    func nightBar() -> some View {
        padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Theme.horizon.opacity(0), Theme.horizon], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                    Theme.horizon
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
    }

    /// Puts a `List` on the night backdrop instead of the system grouped background.
    func nightList() -> some View {
        scrollContentBackground(.hidden)
            .background(NightBackground())
    }
}
