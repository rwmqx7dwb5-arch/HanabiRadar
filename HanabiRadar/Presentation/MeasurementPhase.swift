import HanabiCapture

/// Lifecycle of the camera + microphone session.
enum CaptureStage: Equatable {
    case preparing, running, failed
}

/// What the measurement screen asks of the user right now. Pure, so the guidance is
/// unit-tested independently of the view.
enum MeasurementPhase: Equatable {
    case preparing
    /// The camera is not allowed: nothing can be measured.
    case cameraBlocked
    /// The sensors could not be started.
    case failed
    /// No microphone: flashes are seen, but the user has to mark the bangs.
    case soundUnavailable
    case waitingForFlash
    /// A flash was seen and its bang is on the way (earlier bursts may already be measured).
    case waitingForBang
    /// At least one burst is measured and none is pending.
    case ready
    case analyzing

    static func resolve(
        stage: CaptureStage, capability: MeasurementCapability,
        measuredCount: Int, awaitingSound: Bool, analyzing: Bool
    ) -> MeasurementPhase {
        if analyzing { return .analyzing }
        if capability == .unavailable { return .cameraBlocked }
        switch stage {
        case .failed: return .failed
        case .preparing: return .preparing
        case .running: break
        }
        if awaitingSound { return .waitingForBang }
        if measuredCount > 0 { return .ready }
        return capability == .directionOnly ? .soundUnavailable : .waitingForFlash
    }
}
