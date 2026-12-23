import XCTest

/// Drives a whole measurement with a scripted fireworks show: live distance, result, saving, and
/// the saved session in the history. Also keeps screenshots of the main screens, which the CI
/// publishes as an artifact so the layout can be looked at without a Mac.
final class MeasurementFlowUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] + arguments
        app.launch()
        return app
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testMeasureReviewAndSave() {
        let app = launch(["-demo-capture"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.byID("go-measurement").tap()

        XCTAssertTrue(app.byID("sound-count-up").waitForExistence(timeout: 20), "a flash starts the count-up")
        snapshot("10-measure-counting")
        XCTAssertTrue(app.byID("live-distance").waitForExistence(timeout: 20), "the bang gives a distance at once")
        snapshot("11-measure-distance")

        // Let the rest of the show play, then look at the result.
        let analyze = app.byID("analyze-button")
        let allMeasured = NSPredicate(format: "label CONTAINS '3'")
        wait(for: [expectation(for: allMeasured, evaluatedWith: analyze)], timeout: 40)
        snapshot("12-measure-three")

        // Leaving now must ask first.
        app.byID("close-measurement").tap()
        let keepGoing = app.buttons["測定を続ける"].firstMatch
        if keepGoing.waitForExistence(timeout: 5) {
            keepGoing.tap()
        } else {
            // The system may show a popover without its cancel button; tapping outside cancels.
            XCTAssertTrue(app.buttons["保存せずに終了"].firstMatch.exists, "leaving should ask first")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        }

        XCTAssertTrue(analyze.waitForExistence(timeout: 5))
        analyze.tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        snapshot("13-result")
        XCTAssertTrue(app.scrollTo("burst-row-1").exists, "every measured burst is listed")
        app.byID("burst-row-1").tap()
        snapshot("14-result-bursts")

        app.byID("save-to-history").tap()
        let finish = app.byID("finish-measurement")
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()

        let latest = app.scrollTo("latest-session")
        XCTAssertTrue(latest.exists, "the saved session appears on the home screen")
        snapshot("15-home-with-session")
        latest.tap()
        XCTAssertTrue(app.byID("session-detail").waitForExistence(timeout: 10))
        snapshot("16-session-detail")
        app.openTab(.history)
        XCTAssertTrue(app.byID("history-view").waitForExistence(timeout: 10))
        snapshot("17-history")
    }

    func testScreenshotsOfTheOtherScreens() {
        let app = launch()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        snapshot("01-home")
        app.scrollTo("go-result").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 15))
        snapshot("02-sample")
        app.swipeUp()
        snapshot("03-sample-middle")
        app.swipeUp()
        snapshot("04-sample-bottom")
        app.openTab(.history)
        snapshot("05-history-empty")
        app.openTab(.settings)
        snapshot("06-settings")
        app.byID("go-purchase").tap()
        XCTAssertTrue(app.byID("purchase-view").waitForExistence(timeout: 10))
        snapshot("07-purchase")
    }

    func testMeasurementFitsInLandscape() {
        let app = launch(["-demo-capture"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.byID("go-measurement").tap()
        XCTAssertTrue(app.byID("measurement-view").waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.byID("live-distance").waitForExistence(timeout: 30))
        snapshot("20-measure-landscape")
        XCTAssertTrue(app.byID("analyze-button").isHittable)
        let middle = app.windows.firstMatch.frame.midX
        XCTAssertGreaterThan(app.byID("analyze-button").frame.minX, middle + 48, "the panel must not cover the aim point")
        XCTAssertTrue(app.byID("close-measurement").isHittable)
    }

    func testGuidePages() {
        let app = launch(["-force-onboarding"])
        let next = app.byID("guide-next")
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        for page in 1...3 {
            Thread.sleep(forTimeInterval: 1)       // let the page finish sliding in
            snapshot("30-guide-\(page)")
            next.tap()
        }
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 10))
        XCTAssertTrue(next.waitForNonExistence(timeout: 10))
    }
}
