import SwiftUI
import MapKit
import HanabiCore

/// Lets the user set the observer location by hand when Core Location is denied (§21). The
/// map needs no location permission to pan, so this works precisely when GPS does not: the
/// user lines a fixed crosshair up with where they are standing and confirms. The chosen
/// point (with an optional altitude) is fed into the capture timeline as the observer fix so
/// the estimator can still produce absolute positions — with a manual-grade accuracy so the
/// error bars stay honest.
struct ManualLocationView: View {
    var onConfirm: (GeodeticCoordinate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition
    @State private var centerCoordinate: CLLocationCoordinate2D
    @State private var altitudeText: String

    /// Reopens on the previously chosen point; the first time it starts at Tokyo Station.
    init(initialObserver: GeodeticCoordinate? = nil, onConfirm: @escaping (GeodeticCoordinate) -> Void) {
        let start = initialObserver ?? GeodeticCoordinate(latitude: 35.681, longitude: 139.767)
        let initialCoordinate = CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)
        self.onConfirm = onConfirm
        _altitudeText = State(initialValue: String(format: "%.0f", start.altitude))
        let region = MKCoordinateRegion(
            center: initialCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )
        _cameraPosition = State(initialValue: .region(region))
        _centerCoordinate = State(initialValue: initialCoordinate)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Map(position: $cameraPosition)
                    .onMapCameraChange(frequency: .continuous) { context in
                        centerCoordinate = context.region.center
                    }
                    .ignoresSafeArea(edges: .bottom)
                Image(systemName: "plus.viewfinder")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Theme.ember)
                    .shadow(color: .black, radius: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle("観測地点を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
            .accessibilityIdentifier("manual-location-view")
        }
    }

    /// The typed altitude, or nil when it isn't a number (an empty field counts as sea level).
    private var altitude: Double? {
        let text = altitudeText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? 0 : Double(text)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text("地図を動かして、立っている場所に十字を合わせてください。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(verbatim: String(format: "%.5f, %.5f", centerCoordinate.latitude, centerCoordinate.longitude))
                .font(.footnote.monospaced())
            HStack {
                Text("標高 (m)")
                TextField("0", text: $altitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityIdentifier("manual-altitude-field")
            }
            if altitude == nil {
                Text("標高は数字で入力してください。")
                    .font(.footnote)
                    .foregroundStyle(Theme.rose)
            }
            Button("この位置を使う") {
                guard let altitude else { return }
                onConfirm(GeodeticCoordinate(
                    latitude: centerCoordinate.latitude,
                    longitude: centerCoordinate.longitude,
                    altitude: altitude
                ))
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(altitude == nil)
            .accessibilityIdentifier("confirm-manual-location")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }
}
