import XCTest

/// Smoke test that the result map, reached from the sample result, renders in the Simulator.
final class MapSmokeUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testNavigateFromSampleResultToMap() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()

        XCTAssertTrue(element(app, "root-title").waitForExistence(timeout: 30))

        let sample = app.scrollTo("go-result")
        XCTAssertTrue(sample.exists, "Sample result entry should exist")
        sample.tap()
        XCTAssertTrue(element(app, "result-view").waitForExistence(timeout: 10))

        app.scrollTo("section-map").tap()
        let mapLink = app.scrollTo("result-map-link")
        XCTAssertTrue(mapLink.exists, "The result should link to the map")
        mapLink.tap()

        XCTAssertTrue(
            element(app, "map-view").waitForExistence(timeout: 15),
            "Map screen should appear after navigation"
        )
        XCTAssertEqual(app.state, .runningForeground)
    }
}
