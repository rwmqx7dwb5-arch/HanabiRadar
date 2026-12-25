import Foundation
import HanabiCore
import HanabiCapture

/// A measurement under way, as kept on disk until it is saved or discarded. An evening of
/// fireworks must not be lost because the phone overheated or the app was closed by the system.
struct MeasurementDraft: Codable, Equatable, Identifiable {
    var startedAt: Date
    var savedAt: Date
    /// Onsets of the flashes the user took out.
    var excludedFlashes: [Double]
    /// Which bang belongs to which flash, where the user corrected it (onsets).
    var chosenBangs: [Double: Double]?
    var recording: RecordedMeasurement

    var id: Date { startedAt }

    /// How many fireworks were measured; the same pairing as on the measurement screen.
    var burstCount: Int {
        LiveMeasurements.resolve(
            flashes: recording.flashCandidates(), transients: recording.transientCandidates(),
            nowSeconds: 0, excludedFlashes: Set(excludedFlashes), chosenBangs: chosenBangs ?? [:]
        ).measured.count
    }

    /// Works out the result as the measurement screen would have.
    func analyze(now: Date = Date()) async -> SessionAnalyzer.Result? {
        // The weather service tells the weather of now, which says nothing about yesterday's show.
        let isRecent = now.timeIntervalSince(savedAt) < 3600
        return await recording.replay(
            elevationProvider: ElevationProviderFactory.makeDefault(),
            weatherProvider: isRecent && !AppLaunch.useMockSensors ? WeatherKitProvider() : nil,
            excludedFlashes: Set(excludedFlashes), chosenBangs: chosenBangs ?? [:]
        )
    }
}

/// Keeps the draft of the running measurement, and the one an earlier run of the app left behind,
/// in two files. All file work happens in order on one queue, so a slow write can't bring back a
/// draft that has been cleared since.
final class MeasurementDraftStore: @unchecked Sendable {
    static let shared = MeasurementDraftStore(folder: AppLaunch.isUITest ? .temporaryDirectory : .applicationSupportDirectory)

    private let queue = DispatchQueue(label: "app.hanabiradar.draft", qos: .utility)
    private let folder: URL
    private var running: URL { folder.appendingPathComponent("measurement-draft.json") }
    private var leftover: URL { folder.appendingPathComponent("measurement-leftover.json") }

    init(folder: URL) { self.folder = folder }

    /// Replaces the draft of the running measurement. `make` runs in the background.
    func save(_ make: @escaping @Sendable () -> MeasurementDraft) {
        queue.async { [self] in
            guard let data = try? JSONEncoder().encode(make()) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Holds where the user stood, so it stays encrypted and out of backups.
            try? data.write(to: running, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var file = running
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? file.setResourceValues(values)
        }
    }

    /// The running measurement was saved or discarded.
    func clear() {
        queue.async { [self] in try? FileManager.default.removeItem(at: running) }
    }

    /// What an earlier run of the app left unsaved, if anything. To be called once, before a new
    /// measurement begins.
    func takeLeftover() async -> MeasurementDraft? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let files = FileManager.default
                if files.fileExists(atPath: running.path) {
                    try? files.removeItem(at: leftover)
                    try? files.moveItem(at: running, to: leftover)
                }
                guard let data = try? Data(contentsOf: leftover) else { return continuation.resume(returning: nil) }
                let draft = try? JSONDecoder().decode(MeasurementDraft.self, from: data)
                guard let draft, draft.recording.version == RecordedMeasurement.currentVersion, draft.burstCount > 0 else {
                    try? files.removeItem(at: leftover)
                    return continuation.resume(returning: nil)
                }
                continuation.resume(returning: draft)
            }
        }
    }

    func clearLeftover() {
        queue.async { [self] in try? FileManager.default.removeItem(at: leftover) }
    }

    /// Waits until everything asked for so far is done.
    func finish() async {
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
    }
}

/// The measurement an earlier run of the app left unsaved, for the home screen to offer.
@MainActor
final class LeftoverMeasurement: ObservableObject {
    static let shared = LeftoverMeasurement(store: .shared)

    @Published private(set) var draft: MeasurementDraft?
    private let store: MeasurementDraftStore
    private var hasLooked = false

    init(store: MeasurementDraftStore) { self.store = store }

    func look() async {
        guard !hasLooked else { return }
        hasLooked = true
        if AppLaunch.isUITest { Self.prepareForUITest(store) }
        draft = await store.takeLeftover()
    }

    /// UI tests start from a known state, whatever the test before them left behind.
    private static func prepareForUITest(_ store: MeasurementDraftStore) {
        store.clear()
        store.clearLeftover()
        ViewingPlanStore.save(nil)
        guard AppLaunch.seedLeftover else { return }
        store.save {
            MeasurementDraft(
                startedAt: Date().addingTimeInterval(-600), savedAt: Date().addingTimeInterval(-60),
                excludedFlashes: [], recording: .syntheticSample()
            )
        }
    }

    /// Saved or not wanted.
    func discard() {
        draft = nil
        store.clearLeftover()
    }
}
