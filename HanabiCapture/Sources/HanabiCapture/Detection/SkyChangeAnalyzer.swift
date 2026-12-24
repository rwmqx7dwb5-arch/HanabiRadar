import Foundation

/// Finds NEW light in a stream of downsampled luma grids, so a firework is seen even with street
/// lamps, the moon or earlier fireworks in the picture.
///
/// Each cell is compared with the brightest it, or a close neighbor, was a moment ago. Steady
/// lights cancel out, and so do lights that shift a little because the phone is held by hand.
/// What remains goes into a `FrameLuminanceSample`, whose figures then describe the new light
/// only. The analyzer also follows how wide the light spreads after each flash.
public final class SkyChangeAnalyzer {

    public struct Config: Sendable {
        /// How much brighter (0...1) than a moment ago a cell must be to count as new light.
        public var minRise = 0.2
        /// How bright (0...1) a lit cell must be at least.
        public var minLuminance = 0.35
        /// How far (in cells) a steady light may move between the compared frames.
        public var tolerance = 2
        /// The newest frames are left out of the comparison, so a flash has time to open.
        public var lagFrames = 3
        /// How many frames before those are compared with.
        public var memoryFrames = 8
        /// Fewer new cells than this can also come from lights sweeping by as the phone turns.
        public var sweepingCells = 12
        /// How many frames a firework may stay hidden behind light that was already there.
        public var maxHiddenFrames = 6
        /// Lights shifting a little may change the number of lit cells by less than this.
        public var minGrowth = 4
        /// How long (s) a firework is watched while it opens.
        public var bloomSeconds = 1.5
        /// Fewer lit cells than this are no basis for a size.
        public var minBloomCells = 5
        /// After a pause (s) in the pictures, e.g. a phone call, the old ones show another scene.
        public var maxGapSeconds = 0.5

        public init() {}
    }

    private struct Grid {
        var time: CaptureTimestamp
        var luma: [UInt8]
        /// Every cell raised to its brightest neighbor within the tolerance.
        var spread: [UInt8]
    }

    private struct Opening {
        var onset: CaptureTimestamp
        /// What was lit before the flash.
        var before: [UInt8]
        var width = 0.0
        var touchesEdge = false
    }

    /// The grid is this many blocks wide when lights are sorted into groups.
    private static let blocksAcross = 24

    private let config: Config
    private let minRise: Int
    private let minLuminance: Int
    private var history: [Grid] = []
    private var size = (width: 0, height: 0)
    /// The same detector the app runs on the samples, so both agree on when a flash began.
    private let detector: FlashDetector
    private var opening: Opening?
    private var isConfirmed = false

    public init(config: Config = Config(), flashConfig: FlashDetectorConfig = FlashDetectorConfig()) {
        self.config = config
        minRise = Int((config.minRise * 255).rounded())
        minLuminance = Int((config.minLuminance * 255).rounded())
        detector = FlashDetector(config: flashConfig)
    }

    /// Feeds one frame: row-major 8-bit luma, at least `width * height` elements.
    public func process(luma: [UInt8], width: Int, height: Int, time: CaptureTimestamp) -> FrameLuminanceSample {
        guard width > 0, height > 0, luma.count >= width * height else { return Self.dark(time) }
        let paused = history.last.map { time.seconds - $0.time.seconds > config.maxGapSeconds } ?? false
        if paused || size.width != width || size.height != height {
            history.removeAll()
            opening = nil
            size = (width, height)
        }
        let grid = Grid(
            time: time, luma: luma,
            spread: Self.spread(luma, width: width, height: height, by: config.tolerance)
        )
        history.append(grid)
        let compared = history.dropLast(config.lagFrames).suffix(config.memoryFrames)
        defer {
            let kept = config.lagFrames + config.memoryFrames
            if history.count > kept { history.removeFirst(history.count - kept) }
        }
        guard !compared.isEmpty else { return Self.dark(time) }

        let count = width * height
        var before = [UInt8](repeating: 0, count: count)
        var wasLit = [UInt8](repeating: 0, count: count)
        for old in compared {
            for cell in 0..<count {
                before[cell] = max(before[cell], old.spread[cell])
                wasLit[cell] = max(wasLit[cell], old.luma[cell])
            }
        }
        var sample = newLight(in: grid, before: before, wasLit: wasLit, time: time)

        let wasRising = detector.risingSince != nil
        let flash = detector.process(sample)
        if !wasRising, let onset = detector.risingSince {
            opening = Opening(onset: onset, before: before)
            isConfirmed = false
        } else if flash != nil {
            isConfirmed = true
        } else if detector.risingSince == nil, !isConfirmed {
            opening = nil       // it was too small to be a firework
        }
        sample.bloom = followOpening(grid.luma, time: time)
        return sample
    }

    // MARK: - New light

    private func newLight(
        in grid: Grid, before: [UInt8], wasLit: [UInt8], time: CaptureTimestamp
    ) -> FrameLuminanceSample {
        let (width, height) = size
        var lit: [Int] = []
        var gone = 0, peak = 0, total = 0
        for y in 0..<height {
            for x in 0..<width {
                let cell = y * width + x
                let now = Int(grid.luma[cell])
                let rise = now - Int(before[cell])
                if rise > 0 { total += rise }
                if rise >= minRise, now >= minLuminance {
                    lit.append(cell)
                    peak = max(peak, rise)
                }
                let was = Int(wasLit[cell])
                if was >= minLuminance, was - Int(grid.spread[cell]) >= minRise { gone += 1 }
            }
        }
        // As much light left as appeared: the phone turned, nothing went off.
        guard !lit.isEmpty, lit.count >= config.sweepingCells || gone < lit.count else { return Self.dark(time) }

        // Where it is, is told by one firework alone: the middle of two is where neither of them is.
        let main = largestGroup(of: lit)
        var sumX = 0, sumY = 0
        var touchesEdge = false
        var columns = main[0] % width...main[0] % width, rows = main[0] / width...main[0] / width
        for cell in main {
            let x = cell % width, y = cell / width
            columns = min(columns.lowerBound, x)...max(columns.upperBound, x)
            rows = min(rows.lowerBound, y)...max(rows.upperBound, y)
            sumX += x
            sumY += y
            if x == 0 || y == 0 || x == width - 1 || y == height - 1 { touchesEdge = true }
        }
        let count = Double(width * height)
        return FrameLuminanceSample(
            time: time,
            meanLuminance: Double(total) / count / 255,
            peakLuminance: Double(peak) / 255,
            brightArea: Double(lit.count) / count,
            brightCentroid: NormalizedPoint(
                x: (Double(sumX) / Double(main.count) + 0.5) / Double(width),
                y: (Double(sumY) / Double(main.count) + 0.5) / Double(height)
            ),
            atFrameEdge: touchesEdge,
            growingSince: growthStart(columns: columns, rows: rows)
        )
    }

    /// The cells of the largest firework among `cells`, which must not be empty. Cells belong together
    /// when no wide dark gap lies between them, so the scattered sparks of one shell stay one group.
    private func largestGroup(of cells: [Int]) -> [Int] {
        let (width, height) = size
        let side = max(1, width / Self.blocksAcross)
        let columns = (width + side - 1) / side, rows = (height + side - 1) / side
        func block(_ cell: Int) -> Int { cell / width / side * columns + cell % width / side }

        var weights = [Int](repeating: 0, count: columns * rows)
        for cell in cells { weights[block(cell)] += 1 }
        var groups = [Int](repeating: 0, count: weights.count)      // 0: none yet
        var best = (group: 0, weight: 0), groupCount = 0
        for start in weights.indices where weights[start] > 0 && groups[start] == 0 {
            groupCount += 1
            groups[start] = groupCount
            var open = [start], weight = 0
            while let current = open.popLast() {
                weight += weights[current]
                let x = current % columns, y = current / columns
                // One empty block in between is still the same firework.
                for nearY in max(0, y - 2)...min(rows - 1, y + 2) {
                    for nearX in max(0, x - 2)...min(columns - 1, x + 2) {
                        let near = nearY * columns + nearX
                        guard weights[near] > 0, groups[near] == 0 else { continue }
                        groups[near] = groupCount
                        open.append(near)
                    }
                }
            }
            if weight > best.weight { best = (groupCount, weight) }
        }
        return groupCount == 1 ? cells : cells.filter { groups[block($0)] == best.group }
    }

    /// A firework that opens on top of its rising tail is hidden by the tolerance for its first
    /// frames. Goes back through the frames for as long as more was lit there than just before.
    private func growthStart(columns: ClosedRange<Int>, rows: ClosedRange<Int>) -> CaptureTimestamp? {
        let (width, height) = size
        let margin = config.tolerance
        let near = max(0, columns.lowerBound - margin)...min(width - 1, columns.upperBound + margin)
        func litCells(_ grid: Grid) -> Int {
            var lit = 0
            for y in max(0, rows.lowerBound - margin)...min(height - 1, rows.upperBound + margin) {
                for x in near where Int(grid.luma[y * width + x]) >= minLuminance { lit += 1 }
            }
            return lit
        }
        let recent = Array(history.suffix(config.maxHiddenFrames + 1))
        let lit = recent.map(litCells)
        let threshold = (lit.min() ?? 0) + config.minGrowth
        var start = recent.count - 1
        while start > 0, lit[start - 1] >= threshold { start -= 1 }
        return start < recent.count - 1 ? recent[start].time : nil
    }

    private static func dark(_ time: CaptureTimestamp) -> FrameLuminanceSample {
        FrameLuminanceSample(
            time: time, meanLuminance: 0, peakLuminance: 0, brightArea: 0,
            brightCentroid: NormalizedPoint(x: 0.5, y: 0.5)
        )
    }

    /// The brightest value within `radius` cells of each cell, first along the rows, then the columns.
    private static func spread(_ luma: [UInt8], width: Int, height: Int, by radius: Int) -> [UInt8] {
        guard radius > 0 else { return luma }
        var rows = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                var brightest: UInt8 = 0
                for near in max(0, x - radius)...min(width - 1, x + radius) {
                    brightest = max(brightest, luma[y * width + near])
                }
                rows[y * width + x] = brightest
            }
        }
        var result = rows
        for y in 0..<height {
            for x in 0..<width {
                var brightest: UInt8 = 0
                for near in max(0, y - radius)...min(height - 1, y + radius) {
                    brightest = max(brightest, rows[near * width + x])
                }
                result[y * width + x] = brightest
            }
        }
        return result
    }

    // MARK: - Size

    /// Measures how wide the light has spread since the flash; nil when none is being watched.
    private func followOpening(_ luma: [UInt8], time: CaptureTimestamp) -> Bloom? {
        guard var current = opening else { return nil }
        guard time.seconds - current.onset.seconds <= config.bloomSeconds else {
            opening = nil
            return nil
        }
        let (width, height) = size
        let cells = (0..<(width * height)).filter { cell in
            let now = Int(luma[cell])
            return now >= minLuminance && now - Int(current.before[cell]) >= minRise
        }
        if cells.count >= config.minBloomCells {
            var columns = [Int](repeating: 0, count: width)
            var rows = [Int](repeating: 0, count: height)
            // Not the span of two fireworks side by side.
            let main = largestGroup(of: cells)
            for cell in main {
                columns[cell % width] += 1
                rows[cell / width] += 1
            }
            let lit = main.count
            // The narrower way: sparks fall and the rising tail is long, but neither is wide.
            let across = Double(min(Self.extent(columns, total: lit), Self.extent(rows, total: lit)))
            current.width = max(current.width, across / Double(width))
            // A few stray cells may touch the border; a cut-off firework has many there.
            let border = columns[0] + columns[width - 1] + rows[0] + rows[height - 1]
            if border * 20 > lit { current.touchesEdge = true }
        }
        opening = current
        guard isConfirmed, current.width > 0 else { return nil }
        return Bloom(onset: current.onset, width: current.width, touchesEdge: current.touchesEdge)
    }

    /// How many cells hold the light, leaving out the outermost 2% at either end.
    private static func extent(_ counts: [Int], total: Int) -> Int {
        let ignored = total / 50
        var first = 0, last = counts.count - 1
        var seen = counts[first]
        while seen <= ignored, first < last {
            first += 1
            seen += counts[first]
        }
        seen = counts[last]
        while seen <= ignored, last > first {
            last -= 1
            seen += counts[last]
        }
        return last - first + 1
    }
}
