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
    /// No microphone: flashes are seen, but a distance can never be worked out.
    case soundUnavailable
    case waitingForFlash
    case waitingForBang
    case ready
    case analyzing

    static func resolve(
        stage: CaptureStage, capability: MeasurementCapability,
        flashCount: Int, bangCount: Int, analyzing: Bool
    ) -> MeasurementPhase {
        if analyzing { return .analyzing }
        if capability == .unavailable { return .cameraBlocked }
        switch stage {
        case .failed: return .failed
        case .preparing: return .preparing
        case .running: break
        }
        if capability == .directionOnly { return .soundUnavailable }
        if flashCount == 0 { return .waitingForFlash }
        return bangCount == 0 ? .waitingForBang : .ready
    }
}
