import UIKit
import HanabiCapture

/// A picture of a firework in full bloom, taken by itself while measuring. It never leaves the
/// device unless the user shares it.
struct FireworkPicture: Codable, Equatable {
    /// As the sensor delivered it, without any metadata.
    var jpeg: Data
    var orientation: PictureOrientation

    var image: UIImage? {
        guard let stored = UIImage(data: jpeg)?.cgImage else { return nil }
        return UIImage(cgImage: stored, scale: 1, orientation: orientation.imageOrientation)
    }

    /// The setting; on unless switched off.
    static let settingKey = "pictures.keep"
    static var isWanted: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
}

extension PictureOrientation {
    var imageOrientation: UIImage.Orientation {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        }
    }
}

/// The pictures of one session.
enum PictureAlbum {
    /// A long show has hundreds of fireworks; at about 100 KB each, this many are kept.
    static let limit = 80

    /// Which picture to give up when there are too many: one whose bang was never heard, else the
    /// smallest firework. All are identified by the onset of their flash.
    static func leastWanted(of onsets: [Double], measured: Set<Double>, sizes: [Double: Double], now: Double) -> Double? {
        let unheard = onsets.filter { !measured.contains($0) && now - $0 > LiveMeasurements.maxWaitSeconds }
        return unheard.min() ?? onsets.min { (sizes[$0] ?? 0, $0) < (sizes[$1] ?? 0, $1) }
    }

    /// By the number of the burst in its session.
    static func encode(_ pictures: [Int: FireworkPicture]) -> Data? {
        guard !pictures.isEmpty else { return nil }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary       // pictures stay as they are instead of growing by a third
        return try? encoder.encode(pictures)
    }

    static func decode(_ data: Data?) -> [Int: FireworkPicture] {
        guard let data else { return [:] }
        return (try? PropertyListDecoder().decode([Int: FireworkPicture].self, from: data)) ?? [:]
    }
}
