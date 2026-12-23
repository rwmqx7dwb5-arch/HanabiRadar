import XCTest

extension XCUIApplication {
    /// Type-agnostic lookup by accessibility identifier (robust to how SwiftUI exposes the
    /// element's type).
    func byID(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Finds an element that may be below the fold: list rows don't exist until scrolled near.
    func scrollTo(_ identifier: String, maxSwipes: Int = 6) -> XCUIElement {
        let target = byID(identifier)
        _ = target.waitForExistence(timeout: 5)
        var swipes = 0
        while swipes < maxSwipes && !(target.exists && target.isHittable) {
            swipeUp()
            swipes += 1
        }
        return target
    }
}
