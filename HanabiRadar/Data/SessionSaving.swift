import SwiftData
import UIKit

/// Puts a result into the history, whether it was just measured or recovered.
@MainActor
enum SessionSaving {
    /// Retention follows the tier: premium is unlimited, free keeps the most recent few (§18).
    static func save(
        _ result: SessionAnalyzer.Result, startedAt: Date, endedAt: Date, context: ModelContext,
        purchaseService: PurchaseService = PurchaseServices.shared
    ) async throws -> MeasurementSessionRecord {
        let premium = await purchaseService.isPremium()
        let store = SessionStore(context: context, retentionLimit: premium ? nil : SessionStore.freeRetentionLimit)
        let record = MeasurementSessionRecord.from(
            summary: result.summary,
            observer: result.observer,
            startedAt: startedAt,
            endedAt: endedAt,
            deviceModel: UIDevice.current.model,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
            bursts: result.bursts.map(\.summary),
            launchSites: result.launchSites,
            hasAltitude: result.best.hasAltitude
        )
        let pictures = result.bursts.compactMap { burst in burst.picture.map { (burst.id, $0) } }
        record.picturesData = PictureAlbum.encode(Dictionary(uniqueKeysWithValues: pictures))
        try store.save(record)
        return record
    }
}
