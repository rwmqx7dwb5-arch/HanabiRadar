import SwiftUI

/// The whole show again in under a minute: every burst in its order, with the quiet stretches
/// shortened. Pure, so it is unit-tested apart from the drawing.
struct ShowTimeline: Equatable {
    /// How long a burst glows in the replay (s).
    static let glowSeconds = 2.4
    /// Longer pauses than this (s) are cut down to it.
    static let longestPause = 1.5
    /// The last burst starts at this time (s) at the latest.
    static let longestSeconds = 40.0

    struct Cue: Equatable {
        var id: Int
        /// Seconds since the first burst, as it really was.
        var elapsed: Double
        /// When it goes off in the replay.
        var start: Double
    }

    let cues: [Cue]
    var duration: Double { (cues.last?.start ?? 0) + Self.glowSeconds }

    /// Nil when there is no order to show: fewer than two bursts, or saved without times.
    init?(_ bursts: [BurstSummary]) {
        let timed = bursts.compactMap { burst in burst.elapsedSeconds.map { (id: burst.id, elapsed: $0) } }
            .sorted { $0.elapsed < $1.elapsed }
        guard timed.count > 1, timed.count == bursts.count, let first = timed.first else { return nil }
        var cues = [Cue(id: first.id, elapsed: 0, start: 0)]
        for (previous, next) in zip(timed, timed.dropFirst()) {
            let pause = min(next.elapsed - previous.elapsed, Self.longestPause)
            cues.append(Cue(id: next.id, elapsed: next.elapsed - first.elapsed, start: (cues.last?.start ?? 0) + pause))
        }
        let length = cues.last?.start ?? 0
        if length > Self.longestSeconds {
            for index in cues.indices { cues[index].start *= Self.longestSeconds / length }
        }
        self.cues = cues
    }

    /// What there is to see this long into the replay.
    func moment(at time: Double) -> ShowMoment {
        var moment = ShowMoment()
        for (index, cue) in cues.enumerated() where cue.start <= time {
            let progress = (time - cue.start) / Self.glowSeconds
            if progress < 1 { moment.glowing[cue.id] = progress } else { moment.faded.insert(cue.id) }
            moment.count += 1
            // The clock runs on toward the next burst, faster through a pause that was cut.
            moment.elapsed = cue.elapsed
            if cues.indices.contains(index + 1) {
                let next = cues[index + 1]
                let share = next.start > cue.start ? min((time - cue.start) / (next.start - cue.start), 1) : 1
                moment.elapsed += (next.elapsed - cue.elapsed) * share
            }
        }
        return moment
    }
}

/// One moment of the replay.
struct ShowMoment: Equatable {
    /// Bursts in the sky, by number, and how far each has burnt down (0..<1).
    var glowing: [Int: Double] = [:]
    /// Those that are over.
    var faded: Set<Int> = []
    /// How many have gone off so far.
    var count = 0
    /// Seconds since the first burst, as it really was.
    var elapsed = 0.0
}

/// Plays the show in the scene. Silent and still until asked, so it needs no reduced version.
struct ShowReplayCard: View {
    let bursts: [BurstSummary]
    let timeline: ShowTimeline
    let metric: Bool

    @State private var start: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("花火大会をふり返る")
            if let start {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    content(timeline.moment(at: max(context.date.timeIntervalSince(start), 0)))
                }
            } else {
                content(nil)
            }
        }
        .cardStyle()
        .task(id: start) {
            guard let start else { return }
            try? await Task.sleep(for: .seconds(max(timeline.duration - Date().timeIntervalSince(start), 0)))
            if !Task.isCancelled { self.start = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("show-replay")
    }

    private func content(_ moment: ShowMoment?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SkyScene(
                bursts: bursts, selectedID: nil, metric: metric,
                camera: SceneViewpoint.overview.camera(for: SceneLayout(bursts: bursts)), show: moment
            )
            .frame(height: 220)
            .padding(.horizontal, -16)
            HStack(spacing: 14) {
                playButton
                VStack(alignment: .leading, spacing: 2) {
                    if let moment {
                        Text("\(moment.count) 発目")
                            .font(.headline.monospacedDigit())
                        Text("最初の花火から \(Self.clock(moment.elapsed))")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(bursts.count) 発を続けて再生")
                            .font(.headline)
                        Text("花火のない時間は短くします。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var playButton: some View {
        Button {
            start = start == nil ? Date() : nil
        } label: {
            Image(systemName: start == nil ? "play.fill" : "stop.fill")
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .background(Theme.ember, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(start == nil ? Text("測った花火を続けて再生") : Text("停止"))
        .accessibilityIdentifier("play-show")
    }

    /// Minutes and seconds, e.g. "12:05".
    static func clock(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

#Preview {
    let bursts = DemoEstimate.session.bursts.map(\.summary)
    if let timeline = ShowTimeline(bursts) {
        ShowReplayCard(bursts: bursts, timeline: timeline, metric: true)
            .padding()
            .preferredColorScheme(.dark)
    }
}
