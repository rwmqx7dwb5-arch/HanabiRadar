import Foundation
import HanabiCore

/// Pure, UI-independent formatting helpers (unit-tested without UIKit).
///
/// The honesty-critical decisions (how precisely a coordinate may be shown, whether a
/// height above ground exists, whether weather was fully applied) come from the core's
/// `EstimateReporter` / `BurstEstimate`; these helpers only turn those into strings, so
/// the presentation stays testable and never over-states precision (commissioning §4, §14).
enum Formatting {

    /// Language of the value strings built here. Explicit so unit tests do not depend on the
    /// simulator's language; the app uses `.current`, which follows the bundle's resolved
    /// localization (Japanese source, English translation).
    enum Language {
        case ja, en

        static var current: Language {
            Bundle.main.preferredLocalizations.first?.hasPrefix("ja") == false ? .en : .ja
        }
    }

    /// Formats a distance in meters, switching to km / miles at sensible thresholds.
    static func distance(meters: Double, metric: Bool) -> String {
        if metric {
            return meters >= 1000
                ? String(format: "%.2f km", meters / 1000)
                : String(format: "%.0f m", meters)
        } else {
            let feet = meters / 0.3048
            return feet >= 5280
                ? String(format: "%.2f mi", feet / 5280)
                : String(format: "%.0f ft", feet)
        }
    }

    /// A live figure before the analysis has worked out its error: rounded to what the timing
    /// alone supports, e.g. "860 m" or "1.4 km".
    static func roughDistance(meters: Double, metric: Bool) -> String {
        if metric {
            return meters >= 995
                ? String(format: "%.1f km", meters / 1000)
                : String(format: "%.0f m", (meters / 10).rounded() * 10)
        }
        let feet = meters / 0.3048
        return feet >= 2640
            ? String(format: "%.1f mi", feet / 5280)
            : String(format: "%.0f ft", (feet / 50).rounded() * 50)
    }

    /// A scale label without needless zeros, e.g. "500 m", "1 km", "1.5 km", "0.25 mi".
    static func shortDistance(meters: Double, metric: Bool) -> String {
        if metric {
            return meters >= 1000 ? "\(trimmed(meters / 1000)) km" : "\(trimmed(meters)) m"
        }
        let miles = meters / 1609.344
        return miles >= 0.24 ? "\(trimmed(miles)) mi" : "\(trimmed((meters / 0.3048).rounded())) ft"
    }

    private static func trimmed(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// A distance with its 95% interval, e.g. "1.84 km（1.77 km–1.91 km）".
    static func distanceLine(
        median: Double, low95: Double, high95: Double, metric: Bool, language: Language = .current
    ) -> String {
        let m = distance(meters: median, metric: metric)
        let lo = distance(meters: low95, metric: metric)
        let hi = distance(meters: high95, metric: metric)
        return language == .ja ? "\(m)（\(lo)–\(hi)）" : "\(m) (\(lo)–\(hi))"
    }

    /// Latitude/longitude formatted at the precision the uncertainty justifies — never
    /// more decimal places than `precision.latLonDecimalPlaces` (commissioning §14).
    static func coordinate(_ coord: GeodeticCoordinate, precision: CoordinatePrecision) -> String {
        let dp = precision.latLonDecimalPlaces
        return String(format: "%.\(dp)f, %.\(dp)f", coord.latitude, coord.longitude)
    }

    /// An honest height line distinguishing MSL / relative / above-ground (commissioning §13).
    /// Only claims a height above ground when the estimate actually resolved one.
    /// `hasAltitude` is false when the user's own height above the sea is unknown.
    static func heightLine(
        estimate: BurstEstimate, metric: Bool, hasAltitude: Bool = true, language: Language = .current
    ) -> String {
        let ja = language == .ja
        guard hasAltitude else {
            let height = distance(meters: estimate.relativeHeight, metric: metric)
            return ja
                ? "観測点から約 \(height)（観測地点の標高が不明のため、海抜と地上高は表示しません）"
                : "≈\(height) above you (your altitude is unknown, so no height above sea level or ground)"
        }
        let altitude = distance(meters: estimate.burst.altitude, metric: metric)
        let msl = ja ? "海抜約 \(altitude)" : "≈\(altitude) above sea level"
        if let agl = estimate.heightAboveGround {
            let ground = distance(meters: agl, metric: metric)
            return ja ? "地上高約 \(ground) / \(msl)" : "≈\(ground) above ground / \(msl)"
        }
        let rel = estimate.relativeHeight
        let sign = rel >= 0 ? "+" : "−"
        let offset = "\(sign)\(distance(meters: abs(rel), metric: metric))"
        return ja
            ? "\(msl) / 観測点から \(offset)（地上高: 標高データなし）"
            : "\(msl) / \(offset) from observer (height above ground: no elevation data)"
    }

    /// Note shown when weather correction did not run at the burst point (commissioning §5).
    static func weatherPartialNote(estimate: BurstEstimate, language: Language = .current) -> String? {
        guard estimate.iterations < 1 else { return nil }
        return language == .ja ? "気象補正: 一部未適用" : "Weather correction: partly not applied"
    }

    /// Confidence bucket label.
    static func confidenceLabel(_ category: ConfidenceCategory, language: Language = .current) -> String {
        let ja = language == .ja
        switch category {
        case .high: return ja ? "高" : "High"
        case .medium: return ja ? "中" : "Medium"
        case .low: return ja ? "低" : "Low"
        }
    }

    /// Human label for the dominant uncertainty factor (so the app can say *why*).
    static func dominantFactorLabel(_ factor: UncertaintyFactor, language: Language = .current) -> String {
        let ja = language == .ja
        switch factor {
        case .timeDifference: return ja ? "時間差" : "Flash-to-bang delay"
        case .temperature: return ja ? "気温" : "Air temperature"
        case .soundSpeed: return ja ? "音速" : "Speed of sound"
        case .heading: return ja ? "方位精度" : "Heading accuracy"
        case .elevationAngle: return ja ? "仰角" : "Elevation angle"
        case .attitude: return ja ? "姿勢" : "Device attitude"
        case .gpsHorizontal: return ja ? "GPS水平精度" : "GPS horizontal accuracy"
        case .gpsVertical: return ja ? "GPS垂直精度" : "GPS vertical accuracy"
        case .pairing: return ja ? "対応付け" : "Flash/bang pairing"
        }
    }

    /// What the user can do about the dominant uncertainty factor next time.
    static func improvementTip(_ factor: UncertaintyFactor, language: Language = .current) -> String {
        let ja = language == .ja
        switch factor {
        case .timeDifference, .pairing:
            return ja
                ? "単発の花火を選んで測ると、光と音の対応がはっきりします。"
                : "Pick single, well-separated bursts so each flash clearly matches its bang."
        case .temperature, .soundSpeed:
            return ja
                ? "通信できる場所で測ると、現在の気温で音速を補正できます。"
                : "Measure with a network connection so the current air temperature can correct the speed of sound."
        case .heading:
            return ja
                ? "磁石や金属、車から離れて測ると、方位が安定します。"
                : "Keep away from magnets, metal and vehicles so the compass stays steady."
        case .elevationAngle, .attitude:
            return ja
                ? "両手や三脚で iPhone を固定し、動かさずに測ってください。"
                : "Hold the iPhone still with both hands or a tripod."
        case .gpsHorizontal, .gpsVertical:
            return ja
                ? "空が開けた場所でしばらく待つと、現在地の精度が上がります。"
                : "Wait a little under open sky for a more accurate location."
        }
    }

    /// Azimuth with a compass direction, e.g. "北東 45°".
    static func azimuth(_ degrees: Double, language: Language = .current) -> String {
        "\(compassName(degrees, language: language)) \(Int(normalizedDegrees(degrees).rounded()) % 360)°"
    }

    /// How far a direction was turned, e.g. "右へ 12°".
    static func turn(degrees: Double, language: Language = .current) -> String {
        let size = Int(abs(degrees).rounded())
        guard size > 0 else { return language == .ja ? "なし" : "None" }
        if language == .ja { return "\(degrees > 0 ? "右" : "左")へ \(size)°" }
        return "\(size)° to the \(degrees > 0 ? "right" : "left")"
    }

    /// The nearest of the eight compass directions, e.g. "北東".
    static func compassName(_ degrees: Double, language: Language = .current) -> String {
        compassNames(language)[Int((normalizedDegrees(degrees) / 45).rounded()) % 8]
    }

    /// North, east, south, west.
    static func cardinalNames(language: Language = .current) -> [String] {
        let names = compassNames(language)
        return [names[0], names[2], names[4], names[6]]
    }

    private static func compassNames(_ language: Language) -> [String] {
        language == .ja
            ? ["北", "北東", "東", "南東", "南", "南西", "西", "北西"]
            : ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    }

    private static func normalizedDegrees(_ degrees: Double) -> Double {
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// Seconds with one decimal, e.g. "3.2 秒".
    static func seconds(_ value: Double, language: Language = .current) -> String {
        String(format: "%.1f", max(value, 0)) + (language == .ja ? " 秒" : " s")
    }

    /// Minutes to walk a distance as the crow flies, at the 80 m per minute Japanese property
    /// listings use.
    static func walkingMinutes(meters: Double) -> Int {
        max(1, Int((max(meters, 0) / 80).rounded()))
    }

    static func towerName(language: Language = .current) -> String {
        language == .ja ? "東京タワー" : "Tokyo Tower"
    }

    /// A height compared with a well-known tower, or nil when none is a sensible yardstick.
    static func heightComparison(meters: Double, language: Language = .current) -> String? {
        let ja = language == .ja
        let towers: [(name: String, meters: Double)] = [
            (ja ? "東京スカイツリー" : "Tokyo Skytree", 634),
            (towerName(language: language), 333),
            (ja ? "通天閣" : "Tsutenkaku Tower", 108),
        ]
        guard let tower = towers.first(where: { meters >= $0.meters * 0.9 }) else { return nil }
        let ratio = meters / tower.meters
        if ratio < 1.1 {
            return ja ? "\(tower.name)とほぼ同じ高さ" : "About as high as \(tower.name)"
        }
        let times = String(format: "%.1f", ratio)
        return ja ? "\(tower.name)の約 \(times) 倍の高さ" : "About \(times)× the height of \(tower.name)"
    }

    /// The shell that usually opens about this wide. Neighboring sizes differ less than the
    /// measurement can tell apart, so some share a name; nil when no firework is that wide.
    static func shellName(bloomMeters: Double, language: Language = .current) -> String? {
        let ja = language == .ja
        switch bloomMeters {
        case ..<20: return nil
        case ..<95: return ja ? "3号玉以下" : "a 3-inch shell or smaller"
        case ..<150: return ja ? "4号玉くらい" : "about a 5-inch shell"
        case ..<195: return ja ? "5号玉くらい" : "about a 6-inch shell"
        case ..<260: return ja ? "6〜7号玉くらい" : "about a 7–8-inch shell"
        case ..<400: return ja ? "8〜10号玉（尺玉）くらい" : "about a 10–12-inch shell"
        case ..<530: return ja ? "20号玉くらい" : "about a 24-inch shell"
        case ..<900: return ja ? "30号玉以上" : "a 36-inch shell or larger"
        default: return nil
        }
    }

    /// Plain text for the share sheet. Leaves out coordinates on purpose, so sharing a result
    /// never gives away where the user was standing.
    static func shareText(
        estimate: BurstEstimate, uncertainty: UncertaintyResult, metric: Bool, language: Language = .current
    ) -> String {
        shareText(
            summary: BurstSummary(id: 1, estimate: estimate, uncertainty: uncertainty),
            metric: metric, language: language
        )
    }

    static func shareText(summary: BurstSummary, metric: Bool, language: Language = .current) -> String {
        let range = distanceLine(
            median: summary.distanceMeters, low95: summary.distanceLow95,
            high95: summary.distanceHigh95, metric: metric, language: language)
        let height = distance(meters: summary.heightMeters, metric: metric)
        if language == .ja {
            let base = summary.isHeightAboveGround ? "地上から" : "観測点から"
            return "花火までの距離は約 \(range)、高さは\(base)約 \(height)（いずれも推定）— Hanabi Radar"
        }
        let base = summary.isHeightAboveGround ? "above ground" : "above me"
        return "Fireworks ≈\(range) away, ≈\(height) \(base) (estimates) — Hanabi Radar"
    }

    /// The whole show in a line, without coordinates or direction like the text above.
    static func shareText(show: ShowStatistics, metric: Bool, language: Language = .current) -> String {
        let near = distance(meters: show.nearest.distanceMeters, metric: metric)
        let far = distance(meters: show.farthest.distanceMeters, metric: metric)
        let height = distance(meters: show.highest.heightMeters, metric: metric)
        return language == .ja
            ? "花火 \(show.count) 発を測りました。距離は \(near)〜\(far)、いちばん高い花火は約 \(height)（いずれも推定）— Hanabi Radar"
            : "Measured \(show.count) fireworks, \(near) to \(far) away, the highest at ≈\(height) (estimates) — Hanabi Radar"
    }

    /// Temperature formatted in the user's preferred unit (°C default, °F optional).
    static func temperature(celsius: Double, fahrenheit: Bool) -> String {
        fahrenheit
            ? String(format: "%.0f°F", celsius * 9 / 5 + 32)
            : String(format: "%.0f°C", celsius)
    }
}
