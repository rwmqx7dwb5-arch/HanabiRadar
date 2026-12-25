import SwiftUI

/// What a measurement is started with.
enum MeasuringSession: Int, Identifiable {
    case real
    /// Simulated fireworks, for trying the app out.
    case practice

    var id: Int { rawValue }
}

/// Hosts the app's tabs, the first-launch guide, and app-wide appearance. Measuring is not a
/// tab: it takes over the whole screen, so it can't be left by accident.
struct RootView: View {
    enum AppTab: Hashable {
        case home, history, settings
    }

    @AppStorage("onboarding.completed") private var onboardingCompleted = false
    @State private var showingOnboarding = false
    @State private var tab = AppTab.home
    /// Chosen in the guide, then started once the guide is gone.
    @State private var wantsPractice = false
    /// The measurement on screen, if any. It lives here because several tabs can start one.
    @State private var measuring: MeasuringSession?
    @State private var sawResult = false
    @ObservedObject private var request = MeasureRequest.shared

    var body: some View {
        TabView(selection: $tab) {
            Tab("ホーム", systemImage: "sparkles", value: AppTab.home) {
                NavigationStack {
                    HomeView(onMeasure: { measuring = $0 }, onShowHistory: { tab = .history })
                }
            }
            Tab("履歴", systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                NavigationStack {
                    HistoryScreen(onMeasure: { measuring = $0 })
                }
            }
            Tab("設定", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack {
                    SettingsScreen()
                }
            }
        }
        .fullScreenCover(item: $measuring, onDismiss: sessionEnded) { current in
            MeasurementView(practice: current == .practice) { hadResult in
                sawResult = hadResult
                measuring = nil
            }
            .preferredColorScheme(.dark)
            .tint(Theme.ember)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.ember)
        .fullScreenCover(isPresented: $showingOnboarding, onDismiss: finishOnboarding) {
            GuideView(isOnboarding: true, onPractice: {
                wantsPractice = true
                onboardingCompleted = true
                showingOnboarding = false
            }, onFinish: {
                onboardingCompleted = true
                showingOnboarding = false
            })
            .preferredColorScheme(.dark)
        }
        .task { await LeftoverMeasurement.shared.look() }
        .onChange(of: request.isPending, initial: true) { _, isPending in
            guard isPending else { return }
            request.isPending = false
            // The first-launch guide explains the permissions that measuring asks for.
            if onboardingCompleted, !showingOnboarding, measuring == nil { measuring = .real }
        }
        .onAppear {
            if AppLaunch.forceOnboarding || !(onboardingCompleted || AppLaunch.isUITest) {
                showingOnboarding = true
            } else {
                configureAds()
            }
        }
    }

    /// An ad only once the measurement screen is gone, and only if it produced something.
    private func sessionEnded() {
        let showsAd = sawResult
        sawResult = false
        Task {
            await AdsController.shared.configure()      // not done yet after practice from the guide
            if showsAd { await AdsController.shared.show(.sessionEnd) }
        }
    }

    /// Practice comes before the ad-consent form, which follows when it ends.
    private func finishOnboarding() {
        if wantsPractice {
            wantsPractice = false
            measuring = .practice
        } else {
            configureAds()
        }
    }

    /// Runs after the guide so the ad-consent form never covers it (idempotent per launch).
    private func configureAds() {
        Task { await AdsController.shared.configure() }
    }
}

#Preview {
    RootView()
        .modelContainer(for: MeasurementSessionRecord.self, inMemory: true)
}
