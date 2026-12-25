import SwiftUI
import MapKit
import HanabiCore

/// One saved session, told the way the result screen tells it: the chosen burst's figures, all
/// bursts to choose from, the drawings, the map, and how the session went.
struct SessionDetailView: View {
    let session: MeasurementSessionRecord
    let metric: Bool

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: Int?
    @State private var section = ResultSection.burst
    @State private var naming = false
    @State private var confirmingDelete = false
    @State private var choosingSite = false
    /// Read once: it is a large file.
    @State private var pictures: [Int: FireworkPicture] = [:]

    var body: some View {
        // Decoded once per redraw, not once per use.
        let bursts = session.bursts
        let selected = bursts.first { $0.id == selectedID } ?? best(of: bursts)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    if let selected {
                        burstCards(bursts, selected: selected) { id in
                            withAnimation(.snappy) {
                                selectedID = id
                                section = .burst
                                proxy.scrollTo(Self.storyID, anchor: .top)
                            }
                        }
                    } else {
                        summaryCard
                        observerCard
                        recordCard
                    }
                }
                .padding()
            }
        }
        .background(NightBackground())
        .opaqueTopEdge()
        .focusedScreen()
        .navigationTitle(session.title.map { Text(verbatim: $0) } ?? dateText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let selected {
                    ShareResultButton(summary: selected, show: bursts, metric: metric, picture: pictures[selected.id])
                }
                menu
            }
        }
        .sessionNameAlert(isPresented: $naming, session: session)
        .confirmationDialog("この測定を削除しますか？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive, action: delete)
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この操作は取り消せません。")
        }
        .sheet(isPresented: $choosingSite) {
            KnownSiteView(
                observer: session.observer, bursts: session.measuredBursts, sites: session.measuredLaunchSites,
                chosen: session.knownSite ?? ViewingPlanStore.load()?.site(seenFrom: session.observer), metric: metric, onConfirm: setKnownSite
            )
        }
        .sensoryFeedback(.selection, trigger: selectedID)
        .sensoryFeedback(.selection, trigger: section)
        .task { pictures = session.pictures }
        .accessibilityIdentifier("session-detail")
    }

    private var menu: some View {
        Menu {
            Button {
                naming = true
            } label: {
                Label("名前をつける", systemImage: "pencil")
            }
            .accessibilityIdentifier("rename-session")
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                Label("削除", systemImage: "trash")
            }
            .accessibilityIdentifier("delete-session")
        } label: {
            Label("その他", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("session-menu")
    }

    private func setKnownSite(_ site: GeodeticCoordinate?) {
        withAnimation(.snappy) { session.knownSite = site }
        try? context.save()
    }

    /// Leaves first: this screen must not draw a record that no longer exists.
    private func delete() {
        let context = context
        let session = session
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            context.delete(session)
            try? context.save()
        }
    }

    private var dateText: Text {
        Text(session.startedAt, format: .dateTime.year().month().day())
    }

    private func best(of bursts: [BurstSummary]) -> BurstSummary? {
        bursts.max { $0.confidence < $1.confidence }
    }

    private static let storyID = "story"

    /// `onShow` selects a burst from further down and brings its figures into view.
    @ViewBuilder
    private func burstCards(
        _ bursts: [BurstSummary], selected: BurstSummary, onShow: @escaping (Int) -> Void
    ) -> some View {
        let sites = session.launchSites
        BurstStory(bursts: bursts, selected: selected, metric: metric, allowsHaptics: true) { id in
            withAnimation(.snappy) { selectedID = id }
        }
        .id(Self.storyID)
        SectionSwitcher(sections: ResultSection.allCases, selection: section) { section = $0 }
        switch section {
        case .burst:
            if let picture = pictures[selected.id] {
                FireworkPictureCard(picture: picture)
            }
            BurstFacts(summary: selected, metric: metric)
        case .show:
            if let timeline = ShowTimeline(bursts) {
                ShowReplayCard(bursts: bursts, timeline: timeline, metric: metric)
            }
            if let statistics = ShowStatistics(bursts) {
                ShowSummaryCard(statistics: statistics, metric: metric, onSelect: onShow)
            }
            recordCard
        case .map:
            BurstMapCard(model: mapModel(of: selected, sites: sites))
                .id(MapKey(burstID: selected.id, site: session.knownSite))
            if !sites.isEmpty {
                LaunchSiteCard(sites: sites, metric: metric)
            }
            SiteCheckCard(
                check: session.siteCheck, metric: metric,
                onChoose: { choosingSite = true }, onUndo: { setKnownSite(nil) }
            )
        }
    }

    /// What the small map shows; it has to be made anew for each.
    private struct MapKey: Hashable {
        let burstID: Int
        let latitude: Double?
        let longitude: Double?

        init(burstID: Int, site: GeodeticCoordinate?) {
            self.burstID = burstID
            latitude = site?.latitude
            longitude = site?.longitude
        }
    }

    private func mapModel(of burst: BurstSummary, sites: [LaunchSite]) -> BurstMapModel {
        let observer = session.observer
        var model = BurstMapModel.build(observer: observer, summary: burst)
        model.add(sites, observer: observer)
        if let site = session.knownSite { model.add(knownSite: site) }
        return model
    }

    /// For sessions saved before the bursts were kept.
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
        }
        .cardStyle()
    }

    private var observerCard: some View {
        let observer = CLLocationCoordinate2D(latitude: session.latitude, longitude: session.longitude)
        return VStack(alignment: .leading, spacing: 12) {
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
            ValueRow("日付", session.startedAt.formatted(.dateTime.year().month().day()))
            ValueRow("時刻", "\(time(session.startedAt)) – \(time(session.endedAt))")
            ValueRow("検出した花火", String(localized: "\(session.burstCount) 発"))
            ValueRow("推定に使った花火", String(localized: "\(session.usedBurstCount) 発"))
            ValueRow("花火までの距離（代表値）", length(session.representativeDistanceMeters))
            ValueRow("高さ（海抜）", length(session.representativeAltitudeMeters))
            if session.launchClusterCount > 0 {
                ValueRow("推定打ち上げ区域", String(localized: "\(session.launchClusterCount) か所"))
                ValueRow("最大の区域の半径（95%）", length(session.largestClusterRadiusMeters))
            }
        }
        .cardStyle()
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    private func length(_ meters: Double?) -> String {
        meters.map { Formatting.distance(meters: $0, metric: metric) } ?? "—"
    }
}

/// Asks for the name of a session, e.g. the festival it was measured at.
private struct SessionNameAlert: ViewModifier {
    @Binding var isPresented: Bool
    let session: MeasurementSessionRecord?

    @Environment(\.modelContext) private var context
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, shown in
                if shown { name = session?.title ?? "" }
            }
            .alert("測定の名前", isPresented: $isPresented) {
                TextField("例: 夏まつり花火大会", text: $name)
                Button("保存") {
                    session?.rename(to: name)
                    try? context.save()
                }
                Button("キャンセル", role: .cancel) {}
            }
    }
}

extension View {
    func sessionNameAlert(isPresented: Binding<Bool>, session: MeasurementSessionRecord?) -> some View {
        modifier(SessionNameAlert(isPresented: isPresented, session: session))
    }
}
