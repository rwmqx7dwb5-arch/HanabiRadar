import Foundation
import AVFoundation
import CoreImage
import CoreMedia
import ImageIO
import CoreVideo
import AudioToolbox
import HanabiCore
import HanabiCapture

/// A single `AVCaptureSession` capturing BOTH video and audio, so both sample streams'
/// presentation timestamps come from one session clock (the unified time axis the
/// estimator relies on for flash-to-bang). `start`/`stop` complete asynchronously and
/// `stop` fully tears the session down.
///
/// Video frames yield luminance features + camera intrinsics; audio buffers are decoded to
/// mono PCM and windowed into audio features — both on the shared clock, feeding the flash
/// and bang detectors. Compile-verified on the iOS Simulator; the live sample-buffer
/// handling is exercised on a physical device via TestFlight.
final class DeviceUnifiedCaptureSession: NSObject, UnifiedCaptureBackend, CameraPreviewSource,
    @unchecked Sendable,
    AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {

    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let queue = DispatchQueue(label: "app.hanabiradar.capture")
    private let lock = NSLock()
    private var onEvent: (@Sendable (UnifiedEvent) -> Void)?
    private var resources: Set<CaptureResource> = []
    private var routeObserver: NSObjectProtocol?
    private var errorObserver: NSObjectProtocol?
    private var interruptionObservers: [NSObjectProtocol] = []
    /// Finds new light among steady lights; touched only on `queue`, once frames arrive.
    private var skyAnalyzer = SkyChangeAnalyzer()
    /// Windows the microphone PCM into `AudioFeatureFrame`s. Created lazily once the real
    /// sample rate is known; touched only on `queue` (captureOutput / teardown).
    private var audioExtractor: AudioFeatureExtractor?
    /// The firework (onset) photographed last; touched only on `queue`.
    private var picturedOnset: Double?
    private let pictureQueue = DispatchQueue(label: "app.hanabiradar.picture", qos: .utility)
    private let pictureContext = CIContext()
    /// Horizontal field of view of the active format; set in `configure`, before any frame.
    private var fieldOfViewDegrees = 0.0

    func start(_ onEvent: @escaping @Sendable (UnifiedEvent) -> Void) async throws {
        setHandler(onEvent)
        skyAnalyzer = SkyChangeAnalyzer()       // no frames arrive yet
        picturedOnset = nil
        try configure()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if !self.session.isRunning { self.session.startRunning() }
                continuation.resume()
            }
        }
        insert(.session)
        addRouteObserver()
        addErrorObserver()
        addInterruptionObservers()
        emitRoute(reason: "start")
    }

    func stop() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.session.isRunning { self.session.stopRunning() }
                self.session.beginConfiguration()
                self.videoOutput.setSampleBufferDelegate(nil, queue: nil)
                self.audioOutput.setSampleBufferDelegate(nil, queue: nil)
                for output in self.session.outputs { self.session.removeOutput(output) }
                for input in self.session.inputs { self.session.removeInput(input) }
                self.session.commitConfiguration()
                self.audioExtractor?.reset()
                self.audioExtractor = nil
                continuation.resume()
            }
        }
        if let observer = routeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        routeObserver = nil
        if let errorObserver {
            NotificationCenter.default.removeObserver(errorObserver)
        }
        errorObserver = nil
        interruptionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        interruptionObservers = []
        setHandler(nil)
        clearResources()
    }

    func residualResources() async -> Set<CaptureResource> {
        lock.withLock { resources }
    }

    // MARK: - Preview

    /// Exposes the single `AVCaptureSession` so a preview layer can render the live feed.
    /// The session instance is stable across start/stop, so the layer stays attached; it
    /// simply shows frames once the session is running.
    var previewSession: AVCaptureSession? { session }

    // MARK: - Helpers (lock-guarded shared state)

    private func setHandler(_ handler: (@Sendable (UnifiedEvent) -> Void)?) {
        lock.lock(); onEvent = handler; lock.unlock()
    }

    private func insert(_ resource: CaptureResource) {
        lock.lock(); resources.insert(resource); lock.unlock()
    }

    private func clearResources() {
        lock.lock(); resources.removeAll(); lock.unlock()
    }

    private func emit(_ event: UnifiedEvent) {
        lock.lock(); let handler = onEvent; lock.unlock()
        handler?(event)
    }

    private func configure() throws {
        // After the commit: applying the preset would undo the frame rate.
        prepareForNight(try addInputsAndOutputs())
    }

    /// Fireworks are far away, and a dark sky must not slow the camera down: the flash can't be
    /// timed better than one frame.
    private func prepareForNight(_ camera: AVCaptureDevice) {
        guard (try? camera.lockForConfiguration()) != nil else { return }
        defer { camera.unlockForConfiguration() }
        if camera.isAutoFocusRangeRestrictionSupported {
            camera.autoFocusRangeRestriction = .far
        }
        if camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
            camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
    }

    private func addInputsAndOutputs() throws -> AVCaptureDevice {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .high

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let videoInput = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(videoInput) else {
            throw CaptureError.unavailable("camera")
        }
        session.addInput(videoInput)
        fieldOfViewDegrees = Double(camera.activeFormat.videoFieldOfView)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        // Deliver the bi-planar 4:2:0 format so plane 0 is the luma (Y) channel the flash
        // detector reads directly, no color conversion.
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            insert(.videoOutput)
            insert(.videoDelegate)
        }
        if let connection = videoOutput.connection(with: .video) {
            // `DeviceFrames.backCameraToDevice` assumes the sensor's native, unrotated buffer.
            if connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0
            }
            // Stabilizing shifts the picture against the attitude it is combined with.
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .off
            }
            if connection.isCameraIntrinsicMatrixDeliverySupported {
                connection.isCameraIntrinsicMatrixDeliveryEnabled = true
            }
        }

        if let microphone = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: microphone),
           session.canAddInput(audioInput) {
            session.addInput(audioInput)
            audioOutput.setSampleBufferDelegate(self, queue: queue)
            if session.canAddOutput(audioOutput) {
                session.addOutput(audioOutput)
                insert(.audioOutput)
                insert(.audioDelegate)
            }
        }
        return camera
    }

    /// The system can reset its media services at any time; the session then stays stopped.
    private func addErrorObserver() {
        errorObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                let isWanted = self.lock.withLock { self.onEvent != nil }
                if isWanted, !self.session.isRunning, !self.session.inputs.isEmpty { self.session.startRunning() }
            }
        }
    }

    /// A phone call or another app can take the camera away. The session resumes by itself.
    private func addInterruptionObservers() {
        let names: [(Notification.Name, Bool)] = [
            (AVCaptureSession.wasInterruptedNotification, true),
            (AVCaptureSession.interruptionEndedNotification, false),
        ]
        interruptionObservers = names.map { name, began in
            NotificationCenter.default.addObserver(forName: name, object: session, queue: .main) { [weak self] _ in
                self?.emit(.interruption(began: began))
            }
        }
    }

    private func addRouteObserver() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.emitRoute(reason: "routeChange")
        }
    }

    private func emitRoute(reason: String) {
        // No input is reported while the route is changing; that is nothing to warn about.
        guard let input = AVAudioSession.sharedInstance().currentRoute.inputs.first else { return }
        let route = AudioRoute(portName: input.portName, isBuiltIn: input.portType == .builtInMic)
        emit(.routeChange(
            AudioRouteChange(route: route, reason: reason), CaptureTimestamp(seconds: UptimeClock.now())
        ))
    }

    // Both video and audio arrive here on the shared session clock.
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let seconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let time = CaptureTimestamp(seconds: seconds)
        if output === videoOutput {
            emit(.sample(UnifiedSample(time: time, payload: videoPayload(from: sampleBuffer, time: time))))
        } else {
            for frame in audioFrames(from: sampleBuffer, time: time) {
                emit(.sample(UnifiedSample(time: frame.time, payload: .audio(frame))))
            }
        }
    }

    // MARK: - Audio feature extraction

    /// Decodes the microphone sample buffer to mono PCM and windows it into
    /// `AudioFeatureFrame`s via the shared `AudioFeatureExtractor` (created lazily at the
    /// real sample rate). Returns an empty array for unsupported formats — audio simply
    /// stays silent rather than crashing. Called only on `queue`.
    private func audioFrames(from sampleBuffer: CMSampleBuffer, time: CaptureTimestamp) -> [AudioFeatureFrame] {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPointer = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            return []
        }
        let asbd = asbdPointer.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM, asbd.mSampleRate > 0 else { return [] }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let channels = Int(asbd.mChannelsPerFrame)
        let frameStride = nonInterleaved ? 1 : max(channels, 1)

        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.stride,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return [] }

        let buffers = UnsafeMutableAudioBufferListPointer(&audioBufferList)
        guard let first = buffers.first, let data = first.mData, first.mDataByteSize > 0 else { return [] }
        let bytes = [UInt8](UnsafeRawBufferPointer(start: data, count: Int(first.mDataByteSize)))

        let samples = PCMConverter.channelZero(
            bytes, isFloat: isFloat, bitsPerChannel: Int(asbd.mBitsPerChannel), frameStride: frameStride
        )
        guard !samples.isEmpty else { return [] }

        let extractor = audioExtractor ?? {
            let new = AudioFeatureExtractor(config: .init(sampleRate: asbd.mSampleRate))
            audioExtractor = new
            return new
        }()
        return extractor.process(samples, startTime: time)
    }

    // MARK: - Video feature extraction

    /// Builds the video payload from a sample buffer: the flash-relevant luminance features
    /// (from a downsampled Y plane) plus the frame's camera metadata.
    private func videoPayload(from sampleBuffer: CMSampleBuffer, time: CaptureTimestamp) -> UnifiedSamplePayload {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return .video(Self.emptyLuminance(time), metadata: Self.emptyMetadata())
        }
        let fullWidth = CVPixelBufferGetWidth(pixelBuffer)
        let fullHeight = CVPixelBufferGetHeight(pixelBuffer)
        let intrinsics = cameraIntrinsics(from: sampleBuffer, width: fullWidth, height: fullHeight)
        let sky = luminance(from: pixelBuffer, time: time)
        if let bloom = sky.bloom { photograph(pixelBuffer, bloom: bloom, time: time) }
        return .video(sky, metadata: FrameMetadata(intrinsics: intrinsics, lensIdentifier: "wide", frameRate: 0))
    }

    /// Keeps one picture of each firework, once it has opened. Encoded elsewhere, so no frame is
    /// dropped for it.
    private func photograph(_ pixelBuffer: CVPixelBuffer, bloom: Bloom, time: CaptureTimestamp) {
        let onset = bloom.onset
        guard picturedOnset != onset.seconds, time.seconds - onset.seconds >= Self.openingSeconds,
              FireworkPicture.isWanted else { return }
        picturedOnset = onset.seconds
        let frame = CIImage(cvPixelBuffer: pixelBuffer)
        pictureQueue.async { [weak self] in
            guard let self, let jpeg = self.jpeg(of: frame) else { return }
            self.emit(.picture(onset: onset, jpeg: jpeg))
        }
    }

    /// How long a firework takes to open.
    private static let openingSeconds = 0.5
    private static let longestPictureSide = 1280.0

    private func jpeg(of frame: CIImage) -> Data? {
        let scale = min(1, Self.longestPictureSide / Double(max(frame.extent.width, frame.extent.height)))
        let small = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return pictureContext.jpegRepresentation(of: small, colorSpace: colorSpace, options: [quality: 0.8])
    }

    /// Downsamples the Y (luma) plane of a bi-planar 4:2:0 buffer into a small grid of square
    /// cells and lets the pure `SkyChangeAnalyzer` find the new light in it.
    private func luminance(from pixelBuffer: CVPixelBuffer, time: CaptureTimestamp) -> FrameLuminanceSample {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 0,
              let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else {
            return Self.emptyLuminance(time)
        }
        let planeWidth = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let planeHeight = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let rowStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        guard planeWidth > 0, planeHeight > 0 else { return Self.emptyLuminance(time) }

        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let cols = min(96, planeWidth)
        let rows = max(1, cols * planeHeight / planeWidth)
        var grid = [UInt8](repeating: 0, count: cols * rows)
        var index = 0
        for r in 0..<rows {
            for c in 0..<cols {
                // The brightest of nine points spread over the cell: sparks are smaller than a cell.
                var brightest: UInt8 = 0
                for part in 0..<9 {
                    let y = (r * 6 + part / 3 * 2 + 1) * planeHeight / (rows * 6)
                    let x = (c * 6 + part % 3 * 2 + 1) * planeWidth / (cols * 6)
                    brightest = max(brightest, bytes[y * rowStride + x])
                }
                grid[index] = brightest
                index += 1
            }
        }
        return skyAnalyzer.process(luma: grid, width: cols, height: rows, time: time)
    }

    /// The per-frame camera intrinsic matrix delivered on the sample buffer (enabled in
    /// `configure`), or an approximation from the lens' field of view when it is missing.
    private func cameraIntrinsics(from sampleBuffer: CMSampleBuffer, width: Int, height: Int) -> CameraIntrinsics {
        let raw = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
            attachmentModeOut: nil
        ) as? Data
        return raw.flatMap {
            CameraIntrinsicsReader.parse(matrix: $0, width: Double(width), height: Double(height))
        } ?? CameraIntrinsicsReader.approximate(
            horizontalFieldOfViewDegrees: fieldOfViewDegrees, width: Double(width), height: Double(height)
        ) ?? CameraIntrinsics(fx: 0, fy: 0, cx: 0, cy: 0, width: Double(width), height: Double(height))
    }

    private static func emptyLuminance(_ time: CaptureTimestamp) -> FrameLuminanceSample {
        FrameLuminanceSample(
            time: time, meanLuminance: 0, peakLuminance: 0, brightArea: 0,
            brightCentroid: NormalizedPoint(x: 0.5, y: 0.5), atFrameEdge: false
        )
    }

    private static func emptyMetadata() -> FrameMetadata {
        FrameMetadata(
            intrinsics: CameraIntrinsics(fx: 0, fy: 0, cx: 0, cy: 0, width: 0, height: 0),
            lensIdentifier: "wide", frameRate: 0
        )
    }
}
