import SwiftUI
import UIKit

/// Where the scene is looked at from.
struct SceneCamera: Equatable {
    /// Compass direction the viewer looks along; it points up the screen.
    var headingDegrees: Double
    /// 0 is level with the ground (from the side), 90 straight down (from above).
    var pitchDegrees: Double
}

/// The bursts of a session placed around the user, in meters. Pure, so it is unit-tested apart
/// from the drawing.
struct SceneLayout {
    struct Position: Equatable {
        var east = 0.0
        var north = 0.0
        /// Above the user's eye level.
        var up = 0.0
    }

    let bursts: [BurstSummary]
    /// What the scene turns around: halfway between the user and the bursts.
    let focus: Position
    /// Everything lies within this horizontal distance of the focus.
    let radius: Double
    /// Everything lies within this height of the focus.
    let halfHeight: Double

    init(bursts: [BurstSummary]) {
        self.bursts = bursts
        let places = bursts.map(Self.position)
        let count = Double(max(places.count, 1))
        let highest = places.map(\.up).max() ?? 0
        let middle = Position(
            east: places.map(\.east).reduce(0, +) / count / 2,
            north: places.map(\.north).reduce(0, +) / count / 2,
            up: highest / 2
        )
        focus = middle
        radius = (places + [Position()]).map { hypot($0.east - middle.east, $0.north - middle.north) }.max() ?? 0
        halfHeight = highest / 2
    }

    static func position(_ burst: BurstSummary) -> Position {
        let azimuth = burst.azimuthDegrees * .pi / 180
        return Position(
            east: sin(azimuth) * burst.horizontalMeters, north: cos(azimuth) * burst.horizontalMeters,
            up: max(burst.distanceMeters * sin(burst.elevationDegrees * .pi / 180), 0)
        )
    }

    /// Compass direction of the bursts as a whole.
    var azimuthDegrees: Double {
        focus.east == 0 && focus.north == 0 ? 0 : atan2(focus.east, focus.north) * 180 / .pi
    }

    /// The same size however the scene is turned, so it never pumps in and out.
    func projection(_ camera: SceneCamera, size: CGSize) -> SceneProjection {
        let pitch = camera.pitchDegrees * .pi / 180
        let halfWidth = max(Double(size.width) / 2 - 42, 1)
        let halfRise = max(Double(size.height) / 2 - 38, 1)
        let across = max(radius, 1)
        let tall = max(across * sin(pitch) + halfHeight * cos(pitch), 1)
        return SceneProjection(
            heading: camera.headingDegrees * .pi / 180, pitch: pitch,
            scale: min(halfWidth / across, halfRise / tall), focus: focus,
            center: CGPoint(x: size.width / 2, y: size.height / 2)
        )
    }
}

/// Meters around the user to points on screen, without perspective: lengths stay comparable.
struct SceneProjection {
    let heading: Double
    let pitch: Double
    /// Points per meter.
    let scale: Double
    let focus: SceneLayout.Position
    let center: CGPoint

    func point(_ position: SceneLayout.Position) -> CGPoint {
        let east = position.east - focus.east
        let north = position.north - focus.north
        let up = position.up - focus.up
        let right = east * cos(heading) - north * sin(heading)
        let away = east * sin(heading) + north * cos(heading)
        return CGPoint(
            x: Double(center.x) + right * scale,
            y: Double(center.y) - (away * sin(pitch) + up * cos(pitch)) * scale
        )
    }

    /// A circle lying on the ground.
    func groundCircle(around position: SceneLayout.Position, radius: Double) -> CGRect {
        let middle = point(position)
        let halfWidth = radius * scale
        let halfHeight = halfWidth * sin(pitch)
        return CGRect(
            x: Double(middle.x) - halfWidth, y: Double(middle.y) - halfHeight,
            width: halfWidth * 2, height: halfHeight * 2
        )
    }
}

/// The ways of looking at a scene that have a button.
enum SceneViewpoint: Hashable, CaseIterable {
    case overview, side, above

    func camera(for layout: SceneLayout) -> SceneCamera {
        switch self {
        case .overview: return SceneCamera(headingDegrees: layout.azimuthDegrees - 48, pitchDegrees: 24)
        // The user on the left and the bursts on the right.
        case .side: return SceneCamera(headingDegrees: layout.azimuthDegrees - 90, pitchDegrees: 0)
        case .above: return SceneCamera(headingDegrees: 0, pitchDegrees: 90)
        }
    }
}

/// The burst going off again, in real time.
struct SceneReplay {
    /// Seconds since the flash.
    var elapsed: Double
    /// How long the bang took.
    var delay: Double

    var hasArrived: Bool { elapsed >= delay }
    /// How far the sound has come, 0...1.
    var traveled: Double { delay > 0 ? min(max(elapsed / delay, 0), 1) : 1 }
}

/// The app's signature picture: you on the ground among range rings, and every burst standing
/// in the sky at its true direction, distance and height. All lengths are to scale.
struct SkyScene: View, Animatable {
    let bursts: [BurstSummary]
    let selectedID: Int?
    let metric: Bool
    var camera: SceneCamera
    /// A moment of the replay, or nil for the still picture.
    var replay: SceneReplay?
    /// Off where the direction must stay private, as in a shared picture.
    var showsCompass = true
    /// A moment of the whole show being replayed, or nil for the still picture.
    var show: ShowMoment?

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(camera.headingDegrees, camera.pitchDegrees) }
        set { camera = SceneCamera(headingDegrees: newValue.first, pitchDegrees: newValue.second) }
    }

    private static let towerMeters = 333.0

    var body: some View {
        let layout = SceneLayout(bursts: bursts)
        let camera = camera
        Canvas { context, size in
            let projection = layout.projection(camera, size: size)
            drawGround(layout, projection, size, in: context)
            drawTower(layout, projection, in: context)
            for burst in bursts where burst.id != selectedID {
                if show == nil || show?.faded.contains(burst.id) == true {
                    drawOther(burst, projection, in: context)
                }
            }
            if let show {
                for burst in bursts {
                    if let progress = show.glowing[burst.id] {
                        drawGlowing(burst, progress: progress, projection, in: context)
                    }
                }
            }
            // Last, so nothing covers it.
            if let selected = bursts.first(where: { $0.id == selectedID }) {
                drawSelected(selected, projection, size, in: context)
            }
            context.draw(
                Text(Image(systemName: "figure.stand")).font(.system(size: 24)).foregroundStyle(Theme.sky),
                at: projection.point(.init()), anchor: camera.pitchDegrees > 60 ? .center : .bottom
            )
        }
        // The rings run on beyond the picture; let them fade instead of being cut.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.94), .init(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .accessibilityHidden(true)
    }

    // MARK: - Ground

    private func drawGround(
        _ layout: SceneLayout, _ projection: SceneProjection, _ size: CGSize, in context: GraphicsContext
    ) {
        let user = SceneLayout.Position()
        let spacing = RadarScale.ringSpacing(farthestMeters: bursts.map(\.horizontalMeters).max() ?? 0, metric: metric)
        let ringCount = RadarScale.ringCount + 1
        for ring in 1...ringCount {
            let circle = Path(ellipseIn: projection.groundCircle(around: user, radius: spacing * Double(ring)))
            context.fill(circle, with: .color(Theme.sky.opacity(0.035)))
            context.stroke(circle, with: .color(Theme.sky.opacity(0.62 - Double(ring) * 0.11)), lineWidth: 1.2)
        }

        // Seen edge-on the ground is a line, and writing on it would pile up.
        let flatness = min(max(sin(projection.pitch) * 3 - 0.3, 0), 1)
        guard flatness > 0 else { return }
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20)
        let labelAzimuth = (layout.azimuthDegrees + 45) * .pi / 180
        for ring in 2...ringCount {
            let distance = spacing * Double(ring)
            let point = projection.point(.init(east: sin(labelAzimuth) * distance, north: cos(labelAzimuth) * distance))
            guard bounds.contains(point) else { continue }
            context.draw(
                Text(verbatim: Formatting.shortDistance(meters: distance, metric: metric))
                    .font(.caption2).foregroundStyle(.white.opacity(0.7 * flatness)),
                at: point
            )
        }
        guard showsCompass else { return }
        // The tower's name is written on the ground too; a direction there would run into it.
        let towerName = towerFoot(layout, projection).map {
            CGRect(x: Double($0.x) - 44, y: Double($0.y) - 6, width: 88, height: 30)
        }
        let feet = projection.point(user)
        let figure = CGRect(x: Double(feet.x) - 16, y: Double(feet.y) - 42, width: 32, height: 54)
        for (index, name) in Formatting.cardinalNames().enumerated() {
            let azimuth = Double(index) * .pi / 2
            func onRing(_ ring: Double) -> CGPoint {
                projection.point(.init(east: sin(azimuth) * spacing * ring, north: cos(azimuth) * spacing * ring))
            }
            // One ring further out where the user's figure stands in the way.
            let point = figure.contains(onRing(1)) ? onRing(2) : onRing(1)
            guard bounds.contains(point), towerName?.contains(point) != true else { continue }
            context.draw(
                Text(verbatim: name).font(.caption.bold())
                    .foregroundStyle(index == 0 ? Theme.sky.opacity(flatness) : .white.opacity(0.55 * flatness)),
                at: point
            )
        }
    }

    /// Where the tower stands, when the scene has room for it.
    private func towerFoot(_ layout: SceneLayout, _ projection: SceneProjection) -> CGPoint? {
        let height = Self.towerMeters * projection.scale * cos(projection.pitch)
        guard height >= 24, camera.pitchDegrees < 60, layout.radius * projection.scale >= 75,
              Self.towerMeters <= layout.halfHeight * 2.4 else { return nil }
        return projection.point(.init(east: layout.focus.east * 0.9, north: layout.focus.north * 0.9))
    }

    /// A faint outline of Tokyo Tower at the same scale, when it is big enough to recognize.
    private func drawTower(_ layout: SceneLayout, _ projection: SceneProjection, in context: GraphicsContext) {
        let height = Self.towerMeters * projection.scale * cos(projection.pitch)
        let fade = min(max((60 - camera.pitchDegrees) / 25, 0), 1)
        guard let foot = towerFoot(layout, projection) else { return }
        let half = Self.towerMeters * projection.scale * 0.14
        func at(_ dx: Double, _ up: Double) -> CGPoint {
            CGPoint(x: Double(foot.x) + dx * half, y: Double(foot.y) - up * height)
        }
        var tower = Path()
        tower.move(to: at(-1, 0))
        tower.addQuadCurve(to: at(-0.12, 0.72), control: at(-0.30, 0.25))
        tower.addLine(to: at(0, 1))
        tower.addLine(to: at(0.12, 0.72))
        tower.addQuadCurve(to: at(1, 0), control: at(0.30, 0.25))
        context.fill(tower, with: .color(.white.opacity(0.07 * fade)))
        context.stroke(tower, with: .color(.white.opacity(0.32 * fade)), lineWidth: 1)
        context.draw(
            Text(verbatim: Formatting.towerName()).font(.caption2).foregroundStyle(.white.opacity(0.6 * fade)),
            at: CGPoint(x: Double(foot.x), y: Double(foot.y) + 5), anchor: .top
        )
    }

    // MARK: - Bursts

    private func drawOther(_ burst: BurstSummary, _ projection: SceneProjection, in context: GraphicsContext) {
        let place = SceneLayout.position(burst)
        let point = projection.point(place)
        let below = projection.point(.init(east: place.east, north: place.north))
        line([below, point], .white.opacity(0.18), width: 1, in: context)
        context.fill(Path(ellipseIn: circle(point, 11)), with: .radialGradient(
            Gradient(colors: [Theme.rose.opacity(0.45), Theme.rose.opacity(0)]),
            center: point, startRadius: 0, endRadius: 11
        ))
        context.fill(Path(ellipseIn: circle(point, 3.5)), with: .color(Theme.rose))
    }

    /// One of many in the replay of a show.
    private func drawGlowing(
        _ burst: BurstSummary, progress: Double, _ projection: SceneProjection, in context: GraphicsContext
    ) {
        let place = SceneLayout.position(burst)
        let point = projection.point(place)
        line([projection.point(.init(east: place.east, north: place.north)), point], .white.opacity(0.25), width: 1, in: context)
        let reach = burst.bloomMeters.map { min(max($0 / 2 * projection.scale, 14), 56) } ?? 30
        let color = [Theme.ember, Theme.rose, Theme.sky][burst.id % 3]
        FireworkShell(center: point, reach: reach, rays: 28, color: color).draw(progress: progress, in: context)
    }

    private func drawSelected(
        _ burst: BurstSummary, _ projection: SceneProjection, _ size: CGSize, in context: GraphicsContext
    ) {
        let place = SceneLayout.position(burst)
        let ground = SceneLayout.Position(east: place.east, north: place.north)
        let point = projection.point(place)
        let below = projection.point(ground)
        let user = projection.point(.init())

        // Where the point below the burst lies with 95% probability.
        if let radius = burst.radius95Meters {
            let area = Path(ellipseIn: projection.groundCircle(around: ground, radius: radius))
            context.fill(area, with: .color(Theme.ember.opacity(0.10)))
            context.stroke(area, with: .color(Theme.ember.opacity(0.45)), lineWidth: 1)
        }
        line([user, below], .white.opacity(0.35), width: 1, in: context)
        var drop = Path()
        drop.move(to: point)
        drop.addLine(to: below)
        context.stroke(drop, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))

        if let replay {
            drawSound(replay, from: point, to: user, width: Double(size.width), in: context)
        } else {
            line([user, point], Theme.ember, width: 2.5, in: context)
        }
        // Opens at once and hangs there while its sound is on the way; the still picture is the open burst.
        // Its real size where that is known, like everything else here.
        let reach = min(max((burst.bloomMeters ?? 0) / 2 * projection.scale, 14), 56)
        let shellReach = burst.bloomMeters == nil ? 34 : reach
        let opened = replay.map { min(0.05 + $0.elapsed * 0.6, 0.5) } ?? 0.5
        FireworkShell(center: point, reach: shellReach, rays: 44, color: Theme.ember).draw(progress: opened, in: context)

        // From the side the ground line is a scale.
        if camera.pitchDegrees < 10 {
            context.draw(
                Text(verbatim: Formatting.distance(meters: burst.horizontalMeters, metric: metric))
                    .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)),
                at: CGPoint(x: min(max(Double(below.x), 44), Double(size.width) - 44), y: Double(below.y) + 5), anchor: .top
            )
        }

        // The height next to its line, once the line is long enough to carry it.
        guard Double(below.y - point.y) > shellReach + 30 else { return }
        // On the side the line to the user doesn't cross, unless the picture ends there.
        let room = 72.0
        let userIsLeft = user.x < point.x
        let isRight = userIsLeft ? Double(point.x) > Double(size.width) - room : Double(point.x) >= room
        context.draw(
            Text(verbatim: Formatting.distance(meters: burst.heightMeters, metric: metric))
                .font(.caption.weight(.semibold)).foregroundStyle(.white),
            at: CGPoint(x: Double(point.x) + (isRight ? -8 : 8), y: (Double(point.y) + shellReach + Double(below.y)) / 2),
            anchor: isRight ? .trailing : .leading
        )
    }

    /// The sound on its way from the burst to the user, with the seconds counting up.
    private func drawSound(
        _ replay: SceneReplay, from burst: CGPoint, to user: CGPoint, width: Double, in context: GraphicsContext
    ) {
        let dx = Double(user.x - burst.x), dy = Double(user.y - burst.y)
        line([burst, user], .white.opacity(0.25), width: 1.5, in: context)
        let front = CGPoint(x: Double(burst.x) + dx * replay.traveled, y: Double(burst.y) + dy * replay.traveled)
        line([burst, front], Theme.rose, width: 2.5, in: context)

        if replay.hasArrived {
            let since = replay.elapsed - replay.delay
            context.stroke(
                Path(ellipseIn: circle(user, 10 + since * 40)),
                with: .color(Theme.rose.opacity(max(1 - since, 0))), lineWidth: 3
            )
        } else {
            let heading = Angle(radians: atan2(dy, dx))
            for wave in 0..<3 {
                let radius = hypot(dx, dy) * replay.traveled - Double(wave) * 9
                guard radius > 0 else { continue }
                // About the same length all the way, instead of growing out of the picture.
                let half = Angle(radians: min(24 / radius, 0.9))
                var arc = Path()
                arc.addArc(
                    center: burst, radius: radius, startAngle: heading - half, endAngle: heading + half, clockwise: false
                )
                context.stroke(
                    arc, with: .color(Theme.rose.opacity(0.95 - Double(wave) * 0.28)),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
            }
        }
        // In the corner the burst isn't in.
        let isBurstRight = Double(burst.x) > width / 2
        context.draw(
            Text(verbatim: Formatting.seconds(min(replay.elapsed, replay.delay)))
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(replay.hasArrived ? Theme.ember : .white),
            at: CGPoint(x: isBurstRight ? 20 : width - 20, y: 22), anchor: isBurstRight ? .topLeading : .topTrailing
        )
    }

    private func line(_ points: [CGPoint], _ color: Color, width: Double, in context: GraphicsContext) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: Double(center.x) - radius, y: Double(center.y) - radius, width: radius * 2, height: radius * 2)
    }
}

/// A drag that only begins sideways. An up or down drag is left to the page, which a SwiftUI
/// `DragGesture` would keep from scrolling.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let onBegan: () -> Void
    let onMoved: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: onBegan()
        case .changed: onMoved(recognizer.translation(in: recognizer.view).x)
        default: break
        }
    }
}

/// The scene to look around in: drag to turn it, tap a burst to choose it, or jump to a set
/// viewpoint. The chosen burst can go off again with its sound arriving as late as it really did.
struct SkySceneExplorer: View {
    let bursts: [BurstSummary]
    let selectedID: Int?
    let metric: Bool
    /// Off while the microphone may still be listening for bangs.
    let allowsHaptics: Bool
    let onSelect: (Int) -> Void

    @State private var camera: SceneCamera
    /// The chosen button; none once the scene has been turned by hand.
    @State private var viewpoint: SceneViewpoint? = .overview
    @State private var hasEntered = false
    @State private var replayStart: Date?
    /// The heading when the current drag began.
    @State private var dragStart = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        bursts: [BurstSummary], selectedID: Int?, metric: Bool, allowsHaptics: Bool = false,
        onSelect: @escaping (Int) -> Void
    ) {
        self.bursts = bursts
        self.selectedID = selectedID
        self.metric = metric
        self.allowsHaptics = allowsHaptics
        self.onSelect = onSelect
        _camera = State(initialValue: SceneViewpoint.overview.camera(for: SceneLayout(bursts: bursts)))
    }

    private var delay: Double? { bursts.first { $0.id == selectedID }?.soundDelay }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geometry in
                scene
                    .contentShape(Rectangle())
                    .onTapGesture { location in select(near: location, in: geometry.size) }
                    .gesture(turning)
            }
            .frame(height: 264)
            HStack(spacing: 10) {
                Picker("見る向き", selection: $viewpoint) {
                    Text("立体").tag(SceneViewpoint?.some(.overview))
                    Text("横から").tag(SceneViewpoint?.some(.side))
                    Text("上から").tag(SceneViewpoint?.some(.above))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("viewpoint-picker")
                if delay != nil { replayButton }
            }
            .padding(.horizontal, 16)
        }
        .onAppear(perform: enter)
        .onChange(of: viewpoint) { _, new in if let new { look(from: new) } }
        .onChange(of: selectedID) { _, _ in replayStart = nil }
        .task(id: replayStart) { await finishReplay() }
    }

    @ViewBuilder
    private var scene: some View {
        if let replayStart, let delay {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                SkyScene(
                    bursts: bursts, selectedID: selectedID, metric: metric, camera: camera,
                    replay: SceneReplay(elapsed: max(timeline.date.timeIntervalSince(replayStart), 0), delay: delay)
                )
            }
        } else {
            SkyScene(bursts: bursts, selectedID: selectedID, metric: metric, camera: camera)
        }
    }

    private var turning: SidewaysPan {
        SidewaysPan(
            onBegan: { dragStart = camera.headingDegrees },
            onMoved: { distance in
                viewpoint = nil
                camera.headingDegrees = dragStart + Double(distance) * 0.4
            }
        )
    }

    private var replayButton: some View {
        Button {
            replayStart = replayStart == nil ? Date() : nil
        } label: {
            Image(systemName: replayStart == nil ? "play.fill" : "stop.fill")
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .background(Theme.rose, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(replayStart == nil ? Text("音が届くまでを再生") : Text("停止"))
        .accessibilityIdentifier("replay-sound")
    }

    /// Comes down from above into the scene, so it is plain that this is a space.
    private func enter() {
        guard !hasEntered else { return }
        hasEntered = true
        guard !reduceMotion, !AppLaunch.isUITest else { return }
        let resting = camera
        camera = SceneCamera(headingDegrees: resting.headingDegrees + 40, pitchDegrees: 85)
        Task { @MainActor in
            // After the first frame, or there would be nothing to animate from.
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.smooth(duration: 1.3)) { camera = resting }
        }
    }

    private func look(from viewpoint: SceneViewpoint) {
        var target = viewpoint.camera(for: SceneLayout(bursts: bursts))
        // The short way around.
        let turn = (target.headingDegrees - camera.headingDegrees).remainder(dividingBy: 360)
        target.headingDegrees = camera.headingDegrees + turn
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.7)) { camera = target }
    }

    private func select(near location: CGPoint, in size: CGSize) {
        let projection = SceneLayout(bursts: bursts).projection(camera, size: size)
        let nearest = bursts
            .map { burst -> (id: Int, distance: Double) in
                let point = projection.point(SceneLayout.position(burst))
                return (burst.id, hypot(Double(point.x - location.x), Double(point.y - location.y)))
            }
            .min { $0.distance < $1.distance }
        if let nearest, nearest.distance < 36 { onSelect(nearest.id) }
    }

    /// Waits for the bang, then returns to the still picture.
    private func finishReplay() async {
        guard let replayStart, let delay else { return }
        try? await Task.sleep(for: .seconds(max(delay - Date().timeIntervalSince(replayStart), 0)))
        guard !Task.isCancelled else { return }
        if allowsHaptics { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        self.replayStart = nil
    }
}

#Preview {
    ZStack {
        NightBackground()
        SkySceneExplorer(
            bursts: DemoEstimate.session.bursts.map(\.summary), selectedID: 2, metric: true, onSelect: { _ in }
        )
    }
}
