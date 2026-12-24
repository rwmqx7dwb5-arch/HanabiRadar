import SwiftUI
import Charts

/// What the bursts of a session add up to: its records, and its pace over time. Pure, so it is
/// unit-tested apart from the drawing.
struct ShowStatistics: Equatable {
    /// One bar of the pace chart.
    struct Bin: Equatable, Identifiable {
        var id: Int
        var count: Int
    }

    let count: Int
    /// From the first burst to the last.
    let durationSeconds: Double
    /// The time one bar stands for.
    let binSeconds: Double
    /// Empty for sessions too short to have a pace, or saved without times.
    let bins: [Bin]
    /// The most bursts measured within any one minute; nil when there is no pace.
    let busiestMinute: Int?
    let nearest: BurstSummary
    let farthest: BurstSummary
    let highest: BurstSummary
    /// Nil when no size could be measured.
    let widest: BurstSummary?

    private static let shortestPace = 120.0

    /// Nil for fewer than two bursts: there is nothing to compare.
    init?(_ bursts: [BurstSummary]) {
        guard bursts.count > 1,
              let nearest = bursts.min(by: { $0.distanceMeters < $1.distanceMeters }),
              let farthest = bursts.max(by: { $0.distanceMeters < $1.distanceMeters }),
              let highest = bursts.max(by: { $0.heightMeters < $1.heightMeters }) else { return nil }
        count = bursts.count
        self.nearest = nearest
        self.farthest = farthest
        self.highest = highest
        widest = bursts.filter { $0.bloomMeters != nil }.max { ($0.bloomMeters ?? 0) < ($1.bloomMeters ?? 0) }

        let times = bursts.compactMap(\.elapsedSeconds).sorted()
        let first = times.first ?? 0
        durationSeconds = (times.last ?? 0) - first
        guard times.count == bursts.count, durationSeconds >= Self.shortestPace else {
            binSeconds = 60
            bins = []
            busiestMinute = nil
            return
        }
        let duration = durationSeconds
        let width = [10.0, 30, 60, 120, 300].first { duration / $0 < 24 } ?? 600
        binSeconds = width
        var counts = [Int](repeating: 0, count: Int(duration / width) + 1)
        for time in times { counts[min(Int((time - first) / width), counts.count - 1)] += 1 }
        bins = counts.enumerated().map { Bin(id: $0.offset, count: $0.element) }

        var busiest = 0, start = 0
        for end in times.indices {
            while times[end] - times[start] >= 60 { start += 1 }
            busiest = max(busiest, end - start + 1)
        }
        busiestMinute = busiest
    }
}

/// The session at a glance. Each record leads to its burst.
struct ShowSummaryCard: View {
    let statistics: ShowStatistics
    let metric: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("この測定のまとめ")
            if !statistics.bins.isEmpty {
                // With never more than one burst to a bar, the chart shows nothing to compare.
                if statistics.bins.contains(where: { $0.count > 1 }) {
                    chart
                }
                if let busiest = statistics.busiestMinute {
                    ValueRow("最も多かった1分間", String(localized: "\(busiest) 発"))
                }
            }
            record("最も高い", statistics.highest, length(statistics.highest.heightMeters))
            if let widest = statistics.widest, let bloom = widest.bloomMeters {
                record("最も大きい", widest, Formatting.roughDistance(meters: bloom, metric: metric))
            }
            record("最も近い", statistics.nearest, length(statistics.nearest.distanceMeters))
            record("最も遠い", statistics.farthest, length(statistics.farthest.distanceMeters))
        }
        .cardStyle()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("show-summary")
    }

    private var chart: some View {
        let width = statistics.binSeconds / 60
        let end = Double(statistics.bins.count) * width
        return VStack(alignment: .leading, spacing: 6) {
            Text("測れた花火の数の移り変わり")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Chart(statistics.bins) { bin in
                RectangleMark(
                    xStart: .value("Start", (Double(bin.id) + 0.08) * width),
                    xEnd: .value("End", (Double(bin.id) + 0.92) * width),
                    yStart: .value("Zero", 0),
                    yEnd: .value("Count", bin.count)
                )
                .foregroundStyle(Theme.ember)
                .cornerRadius(2)
            }
            .chartXScale(domain: 0...end)
            .chartXAxis {
                AxisMarks(values: .stride(by: max((end / 5).rounded(.up), 1))) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let minutes = value.as(Double.self) { Text("\(Int(minutes)) 分") }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3))
            }
            .frame(height: 120)
            .accessibilityHidden(true)      // the figures below say it in words
        }
    }

    private func record(_ label: LocalizedStringKey, _ burst: BurstSummary, _ value: String) -> some View {
        Button {
            onSelect(burst.id)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(verbatim: value)
                    .foregroundStyle(.white)
                Text("\(burst.id) 発目")
                    .foregroundStyle(Theme.ember)
            }
            .font(.subheadline)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}

#Preview {
    if let statistics = ShowStatistics(DemoEstimate.session.bursts.map(\.summary)) {
        ShowSummaryCard(statistics: statistics, metric: true, onSelect: { _ in })
            .padding()
            .preferredColorScheme(.dark)
    }
}
