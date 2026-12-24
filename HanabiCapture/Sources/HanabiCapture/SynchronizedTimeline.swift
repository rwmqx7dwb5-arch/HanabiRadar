import Foundation
import HanabiCore

/// Aggregates time-ordered sensor histories on the common capture axis and answers
/// "what was the state at the flash time?" queries. Attitude is slerp-interpolated;
/// location and heading return the nearest sample together with the time lag so the
/// estimator can down-weight stale fixes.
public struct SynchronizedTimeline: Sendable {
    public private(set) var attitude: TimedRingBuffer<Quaternion>
    public private(set) var location: TimedRingBuffer<LocationSample>
    public private(set) var heading: TimedRingBuffer<HeadingSample>

    /// Attitude arrives about 100 times as often as location, so it can have its own capacity.
    public init(capacity: Int, attitudeCapacity: Int? = nil) {
        self.attitude = TimedRingBuffer(capacity: attitudeCapacity ?? capacity)
        self.location = TimedRingBuffer(capacity: capacity)
        self.heading = TimedRingBuffer(capacity: capacity)
    }

    public mutating func recordAttitude(_ quaternion: Quaternion, at time: CaptureTimestamp) {
        attitude.append(Timed(time: time, value: quaternion))
    }

    public mutating func recordLocation(_ sample: LocationSample, at time: CaptureTimestamp) {
        location.append(Timed(time: time, value: sample))
    }

    public mutating func recordHeading(_ sample: HeadingSample, at time: CaptureTimestamp) {
        heading.append(Timed(time: time, value: sample))
    }

    /// Slerp-interpolated attitude at `time`.
    public func interpolatedAttitude(at time: CaptureTimestamp) -> Quaternion? {
        AttitudeInterpolator.attitude(at: time, in: attitude)
    }

    /// How far (degrees) the phone turned between two moments, or nil without any attitude.
    public func turnDegrees(from start: CaptureTimestamp, to end: CaptureTimestamp) -> Double? {
        guard let a = interpolatedAttitude(at: start), let b = interpolatedAttitude(at: end) else { return nil }
        let overlap = abs(a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z)
        return 2 * acos(Swift.min(overlap, 1)) * 180 / .pi
    }

    /// Nearest location fix to `time`, with the absolute time lag in seconds.
    public func nearestLocation(at time: CaptureTimestamp) -> (sample: LocationSample, lagSeconds: Double)? {
        nearest(in: location, at: time)
    }

    /// Where the user stood at `time`. The nearest fix is not the best one: the first fixes of a
    /// session can be hundreds of meters off, while spectators hardly move. So a sharper fix from
    /// within two minutes wins, at a price of half a meter per second between them.
    public func observerFix(at time: CaptureTimestamp) -> Timed<LocationSample>? {
        func cost(_ fix: Timed<LocationSample>) -> Double {
            fix.value.horizontalAccuracy + abs(fix.time.seconds - time.seconds) / 2 + (fix.value.hasAltitude ? 0 : 20)
        }
        let usable = location.orderedItems.filter { $0.value.horizontalAccuracy >= 0 }
        let near = usable.filter { abs($0.time.seconds - time.seconds) <= 120 }
        if let best = near.min(by: { cost($0) < cost($1) }) { return best }
        return usable.min { abs($0.time.seconds - time.seconds) < abs($1.time.seconds - time.seconds) }
    }

    /// Nearest heading reading to `time`, with the absolute time lag in seconds.
    public func nearestHeading(at time: CaptureTimestamp) -> (sample: HeadingSample, lagSeconds: Double)? {
        nearest(in: heading, at: time)
    }

    public mutating func prune(olderThan time: CaptureTimestamp) {
        attitude.prune(olderThan: time)
        location.prune(olderThan: time)
        heading.prune(olderThan: time)
    }

    private func nearest<V>(in buffer: TimedRingBuffer<V>, at time: CaptureTimestamp) -> (sample: V, lagSeconds: Double)? {
        let bracket = buffer.bracketing(time)
        switch (bracket.before, bracket.after) {
        case let (before?, after?):
            let lagBefore = abs(time.seconds - before.time.seconds)
            let lagAfter = abs(after.time.seconds - time.seconds)
            return lagBefore <= lagAfter ? (before.value, lagBefore) : (after.value, lagAfter)
        case let (before?, nil):
            return (before.value, abs(time.seconds - before.time.seconds))
        case let (nil, after?):
            return (after.value, abs(after.time.seconds - time.seconds))
        case (nil, nil):
            return nil
        }
    }
}

extension SynchronizedTimeline {

    /// A representative observer-fix accuracy for the whole session, so the position error
    /// bars reflect the ACTUAL GPS fixes rather than a fixed default (§14). It takes the
    /// median reported accuracy across the session's location samples (robust to a single
    /// wild fix) and ignores invalid fixes — Core Location reports a negative accuracy for
    /// those. Returns `nil` when no valid horizontal fix was recorded, so the caller can
    /// fall back to a default. When only the vertical accuracy is invalid, it falls back to
    /// 1.5× the horizontal accuracy (the typical GPS vertical:horizontal ratio).
    public func locationAccuracySummary() -> (horizontal: Double, vertical: Double)? {
        let samples = location.orderedItems.map(\.value)
        let horizontals = samples.map(\.horizontalAccuracy).filter { $0 > 0 }
        guard horizontals.isEmpty == false else { return nil }
        let verticals = samples.map(\.verticalAccuracy).filter { $0 > 0 }
        let horizontal = Self.median(horizontals)
        let vertical = verticals.isEmpty ? horizontal * 1.5 : Self.median(verticals)
        return (horizontal: horizontal, vertical: vertical)
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let count = sorted.count
        guard count > 0 else { return 0 }
        if count.isMultiple(of: 2) {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        }
        return sorted[count / 2]
    }
}
