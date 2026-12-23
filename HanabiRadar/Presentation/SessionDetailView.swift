import SwiftUI
import MapKit

/// One saved session: its representative figures and where it was measured from.
struct SessionDetailView: View {
    let session: MeasurementSessionRecord
    let metric: Bool

    private var observer: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude)
    }

    var body: some View {
        List {
            Group {
                Section("代表値（推定）") {
                    row("距離", meters: session.representativeDistanceMeters)
                    row("高さ（海抜）", meters: session.representativeAltitudeMeters)
                }

                Section("推定打ち上げ区域") {
                    LabeledContent("区域の数") { Text(verbatim: "\(session.launchClusterCount)") }
                    if session.launchClusterCount > 0 {
                        row("最大の区域の半径（95%）", meters: session.largestClusterRadiusMeters)
                    }
                }

                Section("観測地点") {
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
                    .listRowInsets(EdgeInsets())
                }

                Section("測定の記録") {
                    LabeledContent("検出した花火") { Text(verbatim: "\(session.burstCount)") }
                    LabeledContent("推定に使った花火") { Text(verbatim: "\(session.usedBurstCount)") }
                    LabeledContent("開始") {
                        Text(session.startedAt, format: .dateTime.hour().minute())
                    }
                    LabeledContent("終了") {
                        Text(session.endedAt, format: .dateTime.hour().minute())
                    }
                }
            }
            .listRowBackground(Theme.cardFill)
        }
        .nightList()
        .navigationTitle(Text(session.startedAt, format: .dateTime.year().month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("session-detail")
    }

    private func row(_ label: LocalizedStringKey, meters: Double?) -> some View {
        LabeledContent(label) {
            Text(verbatim: meters.map { Formatting.distance(meters: $0, metric: metric) } ?? "—")
        }
    }
}
