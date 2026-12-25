/// A point in normalized frame coordinates (0...1 in each axis, origin top-left).
public struct NormalizedPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Per-frame luminance features extracted from a video frame by the camera layer. The live
/// camera describes only the light that is new (`SkyChangeAnalyzer`). The
/// detector is deterministic and testable because it consumes these features rather than
/// raw pixels.
public struct FrameLuminanceSample: Sendable, Equatable {
    public var time: CaptureTimestamp
    /// Mean luminance over the frame, 0...1.
    public var meanLuminance: Double
    /// Peak luminance in the frame, 0...1.
    public var peakLuminance: Double
    /// Fraction of the frame above the bright threshold, 0...1.
    public var brightArea: Double
    /// Centroid of the bright region.
    public var brightCentroid: NormalizedPoint
    /// The bright region touches the frame border (possible clipped firework).
    public var atFrameEdge: Bool
    /// When this light began to grow, if it was hidden at first; nil when it began with this frame.
    public var growingSince: CaptureTimestamp?
    /// How wide the latest firework has opened, while it is being watched.
    public var bloom: Bloom?

    public init(
        time: CaptureTimestamp,
        meanLuminance: Double,
        peakLuminance: Double,
        brightArea: Double,
        brightCentroid: NormalizedPoint,
        atFrameEdge: Bool = false,
        growingSince: CaptureTimestamp? = nil,
        bloom: Bloom? = nil
    ) {
        self.time = time
        self.meanLuminance = meanLuminance
        self.peakLuminance = peakLuminance
        self.brightArea = brightArea
        self.brightCentroid = brightCentroid
        self.atFrameEdge = atFrameEdge
        self.growingSince = growingSince
        self.bloom = bloom
    }
}

/// A detected flash: the light onset of a firework burst.
public struct FlashCandidate: Sendable, Equatable {
    public var onsetTime: CaptureTimestamp
    public var peakTime: CaptureTimestamp
    public var centroid: NormalizedPoint
    public var peakLuminance: Double
    public var brightArea: Double
    /// Visual confidence 0...1 (sharpness, localization; reduced for global brightening or edge clipping).
    public var visualConfidence: Double
    public var atFrameEdge: Bool
    /// The angle (radians) the firework filled once open; nil when it couldn't be measured.
    public var bloomAngle: Double?
    /// The user reported it with a tap (`HandMark`), so its time and place are rough.
    public var isManual: Bool

    public init(
        onsetTime: CaptureTimestamp,
        peakTime: CaptureTimestamp,
        centroid: NormalizedPoint,
        peakLuminance: Double,
        brightArea: Double,
        visualConfidence: Double,
        atFrameEdge: Bool,
        bloomAngle: Double? = nil,
        isManual: Bool = false
    ) {
        self.onsetTime = onsetTime
        self.peakTime = peakTime
        self.centroid = centroid
        self.peakLuminance = peakLuminance
        self.brightArea = brightArea
        self.visualConfidence = visualConfidence
        self.atFrameEdge = atFrameEdge
        self.bloomAngle = bloomAngle
        self.isManual = isManual
    }
}
