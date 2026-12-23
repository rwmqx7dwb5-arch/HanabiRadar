import SwiftUI

/// Hosts the home screen's navigation, the first-launch guide, and app-wide appearance.
struct RootView: View {
    @AppStorage("onboarding.completed") private var onboardingCompleted = false
    @State private var showingOnboarding = false

    var body: some View {
        NavigationStack {
            HomeView()
        }
        .preferredColorScheme(.dark)
        .tint(Theme.ember)
        .fullScreenCover(isPresented: $showingOnboarding, onDismiss: configureAds) {
            GuideView(finishTitle: "はじめる") {
                onboardingCompleted = true
                showingOnboarding = false
            }
            .preferredColorScheme(.dark)
        }
        .onAppear {
            if onboardingCompleted || AppLaunch.isUITest {
                configureAds()
            } else {
                showingOnboarding = true
            }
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
