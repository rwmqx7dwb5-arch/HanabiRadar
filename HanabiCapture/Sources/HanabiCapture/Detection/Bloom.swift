import Foundation
import HanabiCore

/// How wide a firework has opened so far, as seen in the camera picture.
public struct Bloom: Sendable, Equatable {
    /// When its flash began; equals the `onsetTime` of the `FlashCandidate`.
    public var onset: CaptureTimestamp
    /// Width as a fraction of the picture's width.
    public var width: Double
    /// Part of it is outside the picture, so it is wider than `width` says.
    public var touchesEdge: Bool

    public init(onset: CaptureTimestamp, width: Double, touchesEdge: Bool = false) {
        self.onset = onset
        self.width = width
        self.touchesEdge = touchesEdge
    }

    /// The angle (radians) it fills as seen by the user. Times the distance, that is its diameter.
    public func angle(at center: NormalizedPoint, intrinsics: CameraIntrinsics) -> Double? {
        guard !touchesEdge, width > 0, intrinsics.fx > 0, intrinsics.fy > 0 else { return nil }
        // The picture is stretched away from its middle.
        let x = (center.x * intrinsics.width - intrinsics.cx) / intrinsics.fx
        let y = (center.y * intrinsics.height - intrinsics.cy) / intrinsics.fy
        let half = width * intrinsics.width / intrinsics.fx / 2 / (1 + x * x + y * y).squareRoot()
        return 2 * atan(half)
    }
}
