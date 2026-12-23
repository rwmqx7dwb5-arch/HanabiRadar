import SwiftUI
import MapKit

/// One saved session: its representative figures, every burst, and where it was measured from.
struct SessionDetailView: View {
    let session: MeasurementSessionRecord
    let metric: Bool

    @State private var selectedID: Int?

    private var observer: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude)
    }

    var body: some View {
        // Decoded once per redraw, not once per use.
        let bursts = session.bursts
        ScrollView {
            VStack(spacing: 16) {
                summaryCard
                if !bursts.isEmpty {
                    burstsCard(bursts)
                }
                launchAreaCard
                observerCard
                recordCard
            }
            .padding()
        }
        .background(NightBackground())
        .navigationTitle(Text(session.startedAt, format: .dateTime.year().month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("session-detail")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("花火までの距離（代表値）")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(verbatim: length(session.representativeDistanceMeters))
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Theme.ember)
            ValueRow("高さ（海抜）", length(session.representativeAltitudeMeters))
        }
        .cardStyle()
    }

    private func burstsCard(_ bursts: [BurstSummary]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            CardTitle("測定した花火")
            RadarPlot(bursts: bursts, selectedID: selectedID, metric: metric)
                .frame(maxWidth: 340)
                .frame(maxWidth: .infinity)
            BurstList(bursts: bursts, metric: metric, selectedID: selectedID) { id in
                withAnimation(.snappy) { selectedID = selectedID == id ? nil : id }
            }
        }
        .cardStyle()
    }

    private var launchAreaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("推定打ち上げ区域")
            ValueRow("区域の数", String(localized: "\(session.launchClusterCount) か所"))
            if session.launchClusterCount > 0 {
                ValueRow("最大の区域の半径（95%）", length(session.largestClusterRadiusMeters))
            }
        }
        .cardStyle()
    }

    private var observerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("観測地点")
            Map(
                initialPosition: .region(MKCoordinateRegion(
                    center: observer, latitudinalMeters: 2000, longitudinalMeters: 2000
                )),
                interactionModes: []
            ) {
                Marker("観測地点", systemImage: "figure.stand", coordinate: observer)
                    .tint(Color.blue)
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .allowsHitTesting(false)
        }
        .cardStyle()
    }

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("測定の記録")
            ValueRow("検出した花火", String(localized: "\(session.burstCount) 発"))
            ValueRow("推定に使った花火", String(localized: "\(session.usedBurstCount) 発"))
            ValueRow("開始", session.startedAt.formatted(.dateTime.hour().minute()))
            ValueRow("終了", session.endedAt.formatted(.dateTime.hour().minute()))
        }
        .cardStyle()
    }

    private func length(_ meters: Double?) -> String {
        meters.map { Formatting.distance(meters: $0, metric: metric) } ?? "—"
    }
}
