import AppIntents

/// Starts measuring from Siri, Spotlight, the Shortcuts app or the Action button: a show doesn't wait
/// for anyone to find the app.
struct StartMeasuringIntent: AppIntent {
    static let title: LocalizedStringResource = "花火を測る"
    static let description = IntentDescription("カメラを開いて、花火までの距離の測定をはじめます。")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        MeasureRequest.shared.isPending = true
        return .result()
    }
}

struct HanabiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartMeasuringIntent(),
            phrases: ["\(.applicationName)で花火を測る", "\(.applicationName)で測定をはじめる"],
            shortTitle: "花火を測る",
            systemImageName: "camera.viewfinder"
        )
    }
}

/// Carries the wish to measure from the intent to the screen that can start it.
@MainActor
final class MeasureRequest: ObservableObject {
    static let shared = MeasureRequest()
    @Published var isPending = false
}
