import SwiftUI
import SwiftData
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

    @State private var renaming: MeasurementSessionRecord?
    @State private var showsRename = false

    var body: some View {
        Group {
            if sessions.isEmpty {
                ContentUnavailableView(
                    "履歴はまだありません",
                    systemImage: "sparkles",
                    description: Text("花火を測定すると、ここにセッションが保存されます。")
                )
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
        .toolbar {
            if sessions.isEmpty == false {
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
        .accessibilityIdentifier("history-view")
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
private struct HistoryTotals: View {
    let sessions: [MeasurementSessionRecord]
    let metric: Bool

    var body: some View {
        let distances = sessions.compactMap(\.representativeDistanceMeters)
        HStack(alignment: .top) {
            total("花火の合計", String(localized: "\(sessions.map(\.usedBurstCount).reduce(0, +)) 発"))
            total("最も近い", length(distances.min()))
            total("最も遠い", length(distances.max()))
        }
        .padding(.vertical, 6)
    }

    private func total(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: value)
                .font(.headline.monospacedDigit())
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

/// One session in a list: when, how far, how many.
struct SessionRow: View {
    let session: MeasurementSessionRecord
    let metric: Bool

    var body: some View {
        HStack(spacing: 14) {
            thumbnail
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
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
            RadarPlot(bursts: bursts, metric: metric, showsLabels: false)
        }
    }
}

/// The live history screen, backed by the SwiftData store. `@Query` keeps the list in sync
/// as sessions are saved or deleted; deletions go straight through the model context (the
/// free-tier retention limit is enforced by `SessionStore` at save time).
struct HistoryScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MeasurementSessionRecord.startedAt, order: .reverse)
    private var sessions: [MeasurementSessionRecord]
    @AppStorage("unit.distanceMetric") private var metric = true
    @State private var isPremium = false

    var body: some View {
        HistoryView(
            sessions: sessions, metric: metric, isPremium: isPremium
        ) { record in
            context.delete(record)
            try? context.save()
        }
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
