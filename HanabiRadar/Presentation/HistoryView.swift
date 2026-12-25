import SwiftUI
import SwiftData
import MapKit
import HanabiCore

/// Lists saved measurement sessions (§16.4). Thin: it renders passed-in records and
/// forwards deletes; the persistence and free-tier retention logic live in `SessionStore`
/// (unit-tested with an in-memory store).
struct HistoryView: View {
    let sessions: [MeasurementSessionRecord]
    var metric = true
    /// Export is a premium feature (§18); free users get a path to the purchase screen instead.
    var isPremium = true
    var purchaseService: PurchaseService = PurchaseServices.shared
    var onDelete: ((MeasurementSessionRecord) -> Void)?
    /// Starts a measurement; offered while there is nothing to list yet.
    var onMeasure: ((MeasuringSession) -> Void)?

    @State private var showsMap = false
    @State private var renaming: MeasurementSessionRecord?
    @State private var showsRename = false

    var body: some View {
        Group {
            if sessions.isEmpty {
                emptyState
            } else if showsMap {
                HistoryMap(sessions: sessions, metric: metric)
            } else {
                List {
                    if sessions.count > 1 {
                        Section {
                            HistoryTotals(sessions: sessions, metric: metric)
                        }
                        .listRowBackground(Theme.cardFill)
                    }
                    let months = HistoryMonth.group(sessions)
                    ForEach(months) { month in
                        Section {
                            ForEach(month.sessions, id: \.id) { row($0) }
                                .listRowBackground(Theme.cardFill)
                        } header: {
                            Text(month.start, format: .dateTime.year().month())
                        } footer: {
                            if !isPremium, month.id == months.last?.id {
                                Text("無料版では最新 \(SessionStore.freeRetentionLimit) 件まで保存されます。")
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .nightList()
        .navigationTitle("履歴")
        .navigationBarTitleDisplayMode(showsMap ? .inline : .automatic)
        .toolbar {
            if sessions.isEmpty == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsMap.toggle()
                    } label: {
                        Label(showsMap ? "一覧" : "地図", systemImage: showsMap ? "list.bullet" : "map")
                    }
                    .accessibilityIdentifier("history-map-toggle")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if isPremium {
                        SessionExportMenu(sessions: sessions)
                    } else {
                        NavigationLink {
                            PurchaseView(service: purchaseService)
                        } label: {
                            Label("書き出し（プレミアム）", systemImage: "lock")
                        }
                        .accessibilityIdentifier("export-locked")
                    }
                }
            }
        }
        .sessionNameAlert(isPresented: $showsRename, session: renaming)
        // A container of its own; otherwise its identifier would replace those of everything inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-view")
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("履歴はまだありません", systemImage: "sparkles")
        } description: {
            Text("花火を測定すると、ここにセッションが保存されます。")
        } actions: {
            if let onMeasure {
                VStack(spacing: 12) {
                    Button("測定をはじめる") { onMeasure(.real) }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("history-measure")
                    Button("練習してみる") { onMeasure(.practice) }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("history-practice")
                }
                .frame(maxWidth: 300)
                .padding(.top, 8)
            }
        }
    }

    private func row(_ session: MeasurementSessionRecord) -> some View {
        NavigationLink {
            SessionDetailView(session: session, metric: metric)
        } label: {
            SessionRow(session: session, metric: metric)
        }
        // No full swipe: a deleted measurement can't be brought back.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { rowActions(session) }
        .contextMenu { rowActions(session) }
    }

    @ViewBuilder
    private func rowActions(_ session: MeasurementSessionRecord) -> some View {
        if let onDelete {
            Button(role: .destructive) {
                onDelete(session)
            } label: {
                Label("削除", systemImage: "trash")
            }
            .tint(.red)
        }
        Button {
            renaming = session
            showsRename = true
        } label: {
            Label("名前をつける", systemImage: "pencil")
        }
        .tint(.gray)
    }
}

/// The sessions of one calendar month. Pure, so the grouping is unit-tested.
struct HistoryMonth: Identifiable {
    let start: Date
    let sessions: [MeasurementSessionRecord]
    var id: Date { start }

    /// Newest month first; the order within a month is kept.
    static func group(_ sessions: [MeasurementSessionRecord], calendar: Calendar = .current) -> [HistoryMonth] {
        Dictionary(grouping: sessions) {
            calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt
        }
        .map { HistoryMonth(start: $0.key, sessions: $0.value) }
        .sorted { $0.start > $1.start }
    }
}

/// What the saved sessions add up to.
struct HistoryTotals: View {
    let sessions: [MeasurementSessionRecord]
    let metric: Bool

    var body: some View {
        let distances = sessions.compactMap(\.representativeDistanceMeters)
        let bursts = sessions.flatMap(\.bursts)
        let heights = bursts.map(\.heightMeters)
        let widest = bursts.compactMap(\.bloomMeters).max()
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
            total("花火の合計", String(localized: "\(sessions.map(\.usedBurstCount).reduce(0, +)) 発"))
            total("測定した回数", String(localized: "\(sessions.count) 回"))
            total("最も近い", length(distances.min()))
            total("最も遠い", length(distances.max()))
            total("最も高い", length(heights.max()))
            total("最も大きい", widest.map { Formatting.roughDistance(meters: $0, metric: metric) } ?? "—")
        }
        .padding(.vertical, 6)
    }

    private func total(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: value)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.ember)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func length(_ meters: Double?) -> String {
        meters.map { Formatting.distance(meters: $0, metric: metric) } ?? "—"
    }
}

/// Where the saved sessions were measured. Choosing a place shows its session below the map.
struct HistoryMap: View {
    let sessions: [MeasurementSessionRecord]
    let metric: Bool

    @State private var selection: UUID?

    var body: some View {
        Map(initialPosition: .region(Self.region(holding: sessions)), selection: $selection) {
            ForEach(sessions, id: \.id) { session in
                Marker(
                    title(session), systemImage: "sparkles",
                    coordinate: CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude)
                )
                .tint(Color.orange)
                .tag(session.id)
            }
        }
        .accessibilityIdentifier("history-map")
        .safeAreaInset(edge: .bottom) {
            if let chosen = sessions.first(where: { $0.id == selection }) {
                NavigationLink {
                    SessionDetailView(session: chosen, metric: metric)
                } label: {
                    SessionRow(session: chosen, metric: metric)
                        .cardStyle()
                }
                .buttonStyle(.plain)
                .padding(12)
                .accessibilityIdentifier("history-map-session")
            }
        }
        // The newest one, so the map never opens without saying what it shows.
        .onAppear { if selection == nil { selection = sessions.first?.id } }
    }

    /// Holds every place, and never so close that the surroundings can't be recognized.
    static func region(holding sessions: [MeasurementSessionRecord]) -> MKCoordinateRegion {
        let latitudes = sessions.map(\.latitude), longitudes = sessions.map(\.longitude)
        let south = latitudes.min() ?? 0, north = latitudes.max() ?? 0
        let west = longitudes.min() ?? 0, east = longitudes.max() ?? 0
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: min(max((north - south) * 1.6, 0.05), 170),
                longitudeDelta: min(max((east - west) * 1.6, 0.05), 350)
            )
        )
    }

    private func title(_ session: MeasurementSessionRecord) -> String {
        session.title ?? session.startedAt.formatted(.dateTime.month().day())
    }
}

/// One session in a list: when, how far, how many.
struct SessionRow: View {
    let session: MeasurementSessionRecord
    let metric: Bool
    var showsThumbnail = true

    var body: some View {
        HStack(spacing: 14) {
            if showsThumbnail {
                thumbnail
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let title = session.title {
                    Text(verbatim: title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(session.startedAt, format: dateFormat)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(session.startedAt, format: dateFormat)
                        .font(.headline)
                }
                Text("花火 \(session.usedBurstCount) 発")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let distance = session.representativeDistanceMeters {
                Text(verbatim: Formatting.distance(meters: distance, metric: metric))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ember)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// The year only when it isn't this one, so the date normally fits on one line.
    private var dateFormat: Date.FormatStyle {
        let base = Date.FormatStyle.dateTime.month().day().hour().minute()
        return Calendar.current.isDate(session.startedAt, equalTo: Date(), toGranularity: .year) ? base : base.year()
    }

    /// A small radar, or a plain symbol for sessions saved before bursts were kept.
    @ViewBuilder
    private var thumbnail: some View {
        let bursts = session.bursts
        if bursts.isEmpty {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(Theme.ember)
        } else {
            RadarThumbnail(bursts: bursts, metric: metric)
        }
    }
}

/// The live history screen, backed by the SwiftData store. `@Query` keeps the list in sync
/// as sessions are saved or deleted; deletions go straight through the model context (the
/// free-tier retention limit is enforced by `SessionStore` at save time).
struct HistoryScreen: View {
    private let onMeasure: (MeasuringSession) -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var isPremium = false

    /// Explicit: the `@Query` macro's private storage can make the memberwise init private.
    init(onMeasure: @escaping (MeasuringSession) -> Void) {
        self.onMeasure = onMeasure
    }

    var body: some View {
        HistoryView(
            sessions: sessions, metric: metric, isPremium: isPremium,
            onDelete: { record in
                context.delete(record)
                try? context.save()
            },
            onMeasure: onMeasure
        )
        .task { isPremium = await PurchaseServices.shared.isPremium() }
    }
}

/// In-memory records for the preview. Real history is fed by `SessionStore`.
private struct DemoHistoryScreen: View {
    private let demo: [MeasurementSessionRecord] = {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return [
            MeasurementSessionRecord(
                startedAt: base, endedAt: base.addingTimeInterval(1200),
                latitude: 35.681, longitude: 139.767, deviceModel: "iPhone",
                appVersion: "0.1", calculationVersion: CoreInfo.calculationVersion,
                burstCount: 12, usedBurstCount: 10,
                representativeDistanceMeters: 1840, representativeAltitudeMeters: 320,
                launchClusterCount: 1, largestClusterRadiusMeters: 95
            ),
            MeasurementSessionRecord(
                startedAt: base.addingTimeInterval(-86_400), endedAt: base.addingTimeInterval(-85_000),
                latitude: 34.70, longitude: 135.50, deviceModel: "iPhone",
                appVersion: "0.1", calculationVersion: CoreInfo.calculationVersion,
                burstCount: 6, usedBurstCount: 4,
                representativeDistanceMeters: 2200, representativeAltitudeMeters: 280,
                launchClusterCount: 2, largestClusterRadiusMeters: 160
            )
        ]
    }()

    @AppStorage("unit.distanceMetric") private var metric = true

    var body: some View {
        HistoryView(sessions: demo, metric: metric)
    }
}

#Preview {
    NavigationStack {
        DemoHistoryScreen()
    }
}
