import XCTest

extension XCUIApplication {
    /// The bottom tabs, by position so tests don't depend on the display language.
    enum AppTab: Int {
        case home, history, settings
    }

    func openTab(_ tab: AppTab) {
        let button = tabBars.buttons.element(boundBy: tab.rawValue)
        _ = button.waitForExistence(timeout: 10)
        button.tap()
    }

    /// Leaves a pushed screen; those hide the tab bar.
    func goBack() {
        navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// Type-agnostic lookup by accessibility identifier (robust to how SwiftUI exposes the
    /// element's type).
    func byID(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Finds an element that may be off screen: list rows don't exist until scrolled near.
    func scrollTo(_ identifier: String, maxSwipes: Int = 6) -> XCUIElement {
        let target = byID(identifier)
        _ = target.waitForExistence(timeout: 5)
        var swipes = 0
        while swipes < maxSwipes && !(target.exists && target.isHittable) {
            // Back up for something already scrolled past, else further down.
            if target.exists && target.frame.maxY < windows.firstMatch.frame.midY {
                swipeDown()
            } else {
                swipeUp()
            }
            swipes += 1
        }
        return target
    }
}
