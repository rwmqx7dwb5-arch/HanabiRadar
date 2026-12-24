import HanabiCapture

/// Builds capture components with either mock or real device backends.
///
/// UI tests (and `-mock-sensors`) always get mocks, so the app runs in the Simulator
/// without permission prompts or hardware. Camera + audio are captured by a single
/// `AVCaptureSession` (unified controller); motion + location go through the coordinator.
/// `practice` plays the scripted show instead of using any sensor or permission.
enum CaptureFactory {
    static func makeUnifiedBackend(practice: Bool = false) -> UnifiedCaptureBackend {
        if practice { return DemoCaptureBackend() }
        if AppLaunch.useMockSensors {
            return AppLaunch.demoCapture ? DemoCaptureBackend() : MockUnifiedCaptureBackend()
        }
        return DeviceUnifiedCaptureSession()
    }

    /// Motion + location run through the coordinator; camera + audio are handled by the
    /// unified session, so the coordinator's AV slots use no-op mocks.
    static func makeMotionLocationCoordinator(logger: StructuredLogging, practice: Bool = false) -> CaptureCoordinator {
        if practice || AppLaunch.useMockSensors {
            return CaptureCoordinator(
                capacity: 1800,
                camera: MockCameraCaptureService(),
                audio: MockAudioCaptureService(),
                motion: MockMotionCaptureService(),
                location: MockLocationCaptureService(),
                logger: logger
            )
        }
        return CaptureCoordinator(
            capacity: 7200,       // two hours of location and compass readings, one a second
            // Two hours at 50 Hz (about 17 MB), longer than a fireworks show: the attitude at the
            // moment of every flash must still be there when the session is analyzed.
            attitudeCapacity: 360_000,
            camera: MockCameraCaptureService(),
            audio: MockAudioCaptureService(),
            motion: DeviceMotionCaptureService(),
            location: DeviceLocationCaptureService(),
            logger: logger
        )
    }

    /// Reads sensor authorization. UI tests / `-mock-sensors` get a static reader (all
    /// authorized, so the measurement screen isn't gated); a `-force-mic-denied` UI test
    /// injects a denial to exercise the degraded-mode banner. Real builds probe the OS.
    static func makePermissionsService(practice: Bool = false) -> PermissionsReading {
        if practice { return StaticPermissionsService() }
        if AppLaunch.useMockSensors {
            if AppLaunch.forceMicrophoneDenied {
                return StaticPermissionsService(SensorPermissions(
                    camera: .authorized, microphone: .denied, location: .authorized, motion: .authorized
                ))
            }
            if AppLaunch.forceLocationDenied {
                return StaticPermissionsService(SensorPermissions(
                    camera: .authorized, microphone: .authorized, location: .denied, motion: .authorized
                ))
            }
            return StaticPermissionsService()
        }
        return DevicePermissionsService()
    }
}
