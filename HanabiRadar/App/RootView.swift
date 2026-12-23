import SwiftUI

/// Hosts the app's tabs, the first-launch guide, and app-wide appearance. Measuring is not a
/// tab: it takes over the whole screen, so it can't be left by accident.
struct RootView: View {
    enum AppTab: Hashable {
        case home, history, settings
    }

    @AppStorage("onboarding.completed") private var onboardingCompleted = false
    @State private var showingOnboarding = false
    @State private var tab = AppTab.home
    /// Chosen in the guide, then started by the home screen once the guide is gone.
    @State private var wantsPractice = false
    @State private var startsPractice = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("ホーム", systemImage: "sparkles", value: AppTab.home) {
                NavigationStack {
                    HomeView(startsPractice: $startsPractice, onShowHistory: { tab = .history })
                }
            }
            Tab("履歴", systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                NavigationStack {
                    HistoryScreen()
                }
            }
            Tab("設定", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack {
                    SettingsScreen()
                }
            }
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
        .onAppear {
            if AppLaunch.forceOnboarding || !(onboardingCompleted || AppLaunch.isUITest) {
                showingOnboarding = true
            } else {
                configureAds()
            }
        }
    }

    /// Practice comes before the ad-consent form; the home screen asks for that afterwards.
    private func finishOnboarding() {
        if wantsPractice {
            wantsPractice = false
            startsPractice = true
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
