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

    private func launch(_ arguments: [String] = [], language: String = "ja") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US"] + arguments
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
        XCTAssertTrue(app.byID("sky-marker").waitForExistence(timeout: 5), "the burst is marked in the sky")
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
        app.swipeUp()
        XCTAssertTrue(app.byID("firework-picture").waitForExistence(timeout: 5), "the firework was photographed")
        snapshot("13-result-picture")
        _ = app.scrollTo("burst-row-3")
        XCTAssertTrue(app.byID("burst-row-3").exists, "every measured burst is listed")
        app.byID("burst-row-3").tap()

        // A false detection can be taken out before saving.
        app.byID("exclude-burst").tap()
        let confirm = app.buttons["除く"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        snapshot("14-result-exclude")
        confirm.tap()
        XCTAssertTrue(app.byID("burst-row-3").waitForNonExistence(timeout: 5))

        app.byID("save-to-history").tap()
        let finish = app.byID("finish-measurement")
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        app.byID("name-session").tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sumida River")
        app.alerts.buttons["保存"].firstMatch.tap()
        finish.tap()

        let latest = app.scrollTo("latest-session")
        XCTAssertTrue(latest.exists, "the saved session appears on the home screen")
        snapshot("15-home-with-session")
        latest.tap()
        XCTAssertTrue(app.byID("session-detail").waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Sumida River"].exists, "the session carries its name")
        snapshot("16-session-detail")
        // The swipe starts on the scene, which turns sideways but must not hold the page.
        let headline = app.byID("result-view")
        let before = headline.frame.minY
        app.swipeUp()
        XCTAssertLessThan(headline.frame.minY, before - 100, "the page scrolls")
        snapshot("16-session-detail-summary")
        app.swipeDown()       // the sections are behind the navigation bar, where taps don't reach them
        app.scrollTo("section-show").tap()
        XCTAssertTrue(app.byID("show-summary").waitForExistence(timeout: 5))
        snapshot("16-session-detail-show")
        app.scrollTo("section-map").tap()
        app.swipeUp()
        snapshot("16-session-detail-map")
        // The real launch site is pointed out, compared, and taken back.
        app.scrollTo("check-site").tap()
        let confirmSite = app.byID("confirm-known-site")
        XCTAssertTrue(confirmSite.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)       // map tiles
        snapshot("19-known-site")
        confirmSite.tap()
        XCTAssertTrue(app.scrollTo("undo-site-check").waitForExistence(timeout: 10))
        snapshot("19-site-check")
        app.byID("undo-site-check").tap()
        XCTAssertTrue(app.byID("undo-site-check").waitForNonExistence(timeout: 5))
        app.goBack()
        app.openTab(.history)
        XCTAssertTrue(app.byID("history-view").waitForExistence(timeout: 10))
        snapshot("17-history")
        app.byID("history-map-toggle").tap()
        XCTAssertTrue(app.byID("history-map-session").waitForExistence(timeout: 15), "the map names the newest session")
        Thread.sleep(forTimeInterval: 3)       // map tiles
        snapshot("17-history-map")
    }

    func testWrongDetectionsAreUndoneAndASavedSessionCanBeDeleted() {
        let app = launch(["-demo-capture", "-stray-light"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.byID("go-measurement").tap()

        // The first light "wasn't a firework": the count-up ends without a measurement.
        XCTAssertTrue(app.byID("skip-flash").waitForExistence(timeout: 20))
        app.byID("skip-flash").tap()
        XCTAssertTrue(app.byID("skip-flash").waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.byID("live-distance").exists)

        // The other two are measured; nothing goes off after them, so there is time to tap.
        let analyze = app.byID("analyze-button")
        let two = NSPredicate(format: "exists == true AND label CONTAINS '2'")
        wait(for: [expectation(for: two, evaluatedWith: analyze)], timeout: 60)
        XCTAssertTrue(app.byID("exclude-newest").waitForExistence(timeout: 5))
        snapshot("18-measure-correction")
        app.byID("exclude-newest").tap()
        let confirm = app.buttons["除く"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        let one = NSPredicate(format: "exists == true AND label CONTAINS '1'")
        wait(for: [expectation(for: one, evaluatedWith: analyze)], timeout: 30)
        analyze.tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        XCTAssertFalse(app.byID("burst-row-2").exists)
        app.byID("save-to-history").tap()
        let finish = app.byID("finish-measurement")
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()

        app.scrollTo("latest-session").tap()
        XCTAssertTrue(app.byID("session-menu").waitForExistence(timeout: 10))
        app.byID("session-menu").tap()
        let delete = app.buttons["削除"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(app.staticTexts["この操作は取り消せません。"].waitForExistence(timeout: 5), "deleting asks first")
        app.buttons["削除"].firstMatch.tap()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.byID("latest-session").waitForNonExistence(timeout: 10))
    }

    /// Without a microphone the bangs are marked by hand; with one, a missed flash can be.
    func testMeasuringByHandWithoutAMicrophone() {
        let app = launch(["-demo-capture", "-force-mic-denied"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.byID("go-measurement").tap()
        XCTAssertTrue(app.byID("mark-flash").waitForExistence(timeout: 20))
        snapshot("60-by-hand-waiting")
        let heard = app.byID("mark-bang")
        XCTAssertTrue(heard.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)       // a bang can't come at once
        snapshot("61-by-hand-listening")
        heard.tap()
        XCTAssertTrue(app.byID("analyze-button").waitForExistence(timeout: 10), "the tap gives a distance")
        app.byID("analyze-button").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '手で記録した時刻です'")).firstMatch
        for _ in 0..<4 where !note.exists { app.swipeUp() }
        XCTAssertTrue(note.exists, "the result says how it was timed")
        snapshot("62-by-hand-result")
    }

    func testAnotherSoundCanBeChosen() {
        let app = launch(["-demo-capture"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.byID("go-measurement").tap()
        let two = NSPredicate(format: "exists == true AND label CONTAINS '2'")
        wait(for: [expectation(for: two, evaluatedWith: app.byID("analyze-button"))], timeout: 40)
        app.byID("analyze-button").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        app.byID("burst-row-1").tap()
        XCTAssertTrue(app.byID("choose-bang").waitForExistence(timeout: 5))
        app.byID("choose-bang").tap()
        let other = app.buttons.matching(NSPredicate(format: "label CONTAINS '秒後の音'")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        snapshot("63-choose-bang")
        other.tap()
        let farther = app.staticTexts.matching(NSPredicate(format: "label MATCHES '2\\\\.[0-9]+ km'")).firstMatch
        XCTAssertTrue(farther.waitForExistence(timeout: 20), "8 s of sound are nearly 3 km")
        snapshot("64-other-bang")
    }

    func testAnUnsavedMeasurementIsOfferedAgain() {
        let app = launch(["-seed-leftover", "-demo-capture"])
        XCTAssertTrue(app.byID("open-leftover").waitForExistence(timeout: 30), "it is offered on the home screen")
        snapshot("50-leftover-home")
        app.byID("open-leftover").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        snapshot("51-leftover-result")
        app.byID("save-leftover").tap()
        XCTAssertTrue(app.byID("latest-session").waitForExistence(timeout: 15), "it is in the history now")
        XCTAssertFalse(app.byID("open-leftover").exists)

        // With a second measurement the home screen starts to add them up.
        app.byID("go-measurement").tap()
        XCTAssertTrue(app.byID("live-distance").waitForExistence(timeout: 30))
        app.byID("analyze-button").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        app.byID("save-to-history").tap()
        let finish = app.byID("finish-measurement")
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        XCTAssertTrue(app.byID("latest-session").waitForExistence(timeout: 15))
        app.swipeUp()
        snapshot("52-home-records")
    }

    func testAnUnsavedMeasurementCanBeDiscarded() {
        let app = launch(["-seed-leftover"])
        XCTAssertTrue(app.byID("discard-leftover").waitForExistence(timeout: 30))
        app.byID("discard-leftover").tap()
        XCTAssertTrue(app.staticTexts["この操作は取り消せません。"].waitForExistence(timeout: 5), "discarding asks first")
        app.buttons.matching(NSPredicate(format: "label == '破棄' AND identifier != 'discard-leftover'")).firstMatch.tap()
        XCTAssertTrue(app.byID("discard-leftover").waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.byID("latest-session").exists)
    }

    func testPracticeNeedsNoFireworksAndSavesNothing() {
        let app = launch()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.scrollTo("go-practice").tap()
        XCTAssertTrue(app.byID("practice-badge").waitForExistence(timeout: 10))
        XCTAssertTrue(app.byID("sound-count-up").waitForExistence(timeout: 20))
        snapshot("21-practice-counting")
        let analyze = app.byID("analyze-button")
        XCTAssertTrue(analyze.waitForExistence(timeout: 20))
        // The second firework: the count-up now knows when to expect the bang.
        XCTAssertTrue(app.byID("sound-count-up").waitForExistence(timeout: 20))
        snapshot("22-practice-second")
        analyze.tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        XCTAssertFalse(app.byID("save-to-history").exists)
        snapshot("23-practice-result")
        app.byID("finish-practice").tap()
        XCTAssertTrue(app.byID("go-practice").waitForExistence(timeout: 10))
        XCTAssertFalse(app.byID("latest-session").exists, "practice leaves no trace")
    }

    func testEnglishScreens() {
        let app = launch(["-demo-capture"], language: "en")
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        snapshot("40-en-home")
        app.byID("go-measurement").tap()
        XCTAssertTrue(app.byID("live-distance").waitForExistence(timeout: 30))
        snapshot("41-en-measure")
        app.byID("analyze-button").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 20))
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS '95% likely'")).firstMatch.exists,
            "the percent sign must survive formatting"
        )
        snapshot("42-en-result")
    }

    func testScreenshotsOfTheOtherScreens() {
        let app = launch()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        snapshot("01-home")
        app.scrollTo("go-result").tap()
        XCTAssertTrue(app.byID("result-view").waitForExistence(timeout: 15))
        snapshot("02-sample")
        app.scrollTo("replay-sound").tap()
        Thread.sleep(forTimeInterval: 2)
        snapshot("02-sample-replay")
        app.byID("replay-sound").tap()
        app.buttons["上から"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)       // the scene turns
        snapshot("02-sample-above")
        app.buttons["横から"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        snapshot("02-sample-side")
        app.swipeUp()
        snapshot("02-sample-facts")
        app.scrollTo("section-show").tap()
        XCTAssertTrue(app.byID("show-summary").waitForExistence(timeout: 5))
        XCTAssertTrue(app.byID("play-show").exists)
        app.scrollTo("play-show").tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '最初の花火から'")).firstMatch
                .waitForExistence(timeout: 5), "the show plays"
        )
        snapshot("02-sample-summary")
        app.scrollTo("section-map").tap()
        XCTAssertTrue(app.scrollTo("result-map-link").exists)
        XCTAssertTrue(app.byID("launch-site").exists)
        snapshot("02-sample-map")
        app.scrollTo("section-burst").tap()
        app.scrollTo("result-numbers").tap()
        app.swipeUp()
        snapshot("03-sample-middle")
        app.swipeUp()
        snapshot("04-sample-bottom")
        // A record in the summary leads back to its burst.
        app.scrollTo("section-show").tap()
        let record = app.byID("show-summary").buttons.firstMatch
        for _ in 0..<3 where !record.isHittable { app.swipeUp() }
        record.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.byID("result-view").isHittable, "its figures come into view")
        snapshot("04-sample-record")
        app.goBack()
        app.openTab(.history)
        XCTAssertTrue(app.byID("history-measure").waitForExistence(timeout: 10), "an empty history leads on")
        snapshot("05-history-empty")
        app.openTab(.settings)
        app.buttons["使い方"].firstMatch.tap()
        let next = app.byID("guide-next")
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for _ in 1...3 {
            next.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        snapshot("08-guide-tips")
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 10))
        snapshot("06-settings")
        app.byID("go-purchase").tap()
        XCTAssertTrue(app.byID("purchase-view").waitForExistence(timeout: 10))
        snapshot("07-purchase")
    }

    /// A spot and a launch site are chosen before the show; the measurement then points there.
    func testPlanningAheadPointsToTheLaunchSite() {
        let app = launch(["-demo-capture", "-quiet-sky"])
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 30))
        app.scrollTo("go-plan").tap()
        let map = app.byID("plan-map")
        XCTAssertTrue(map.waitForExistence(timeout: 15))
        XCTAssertTrue(app.byID("plan-figures").waitForExistence(timeout: 5))
        XCTAssertFalse(app.byID("delete-plan").exists, "nothing is kept before a choice")
        Thread.sleep(forTimeInterval: 2)       // map tiles
        map.swipeLeft()
        XCTAssertTrue(app.byID("delete-plan").waitForExistence(timeout: 10), "moving the map is a choice")
        map.swipeDown()        // northeast of the spot, where the simulated phone points
        app.buttons["10号玉"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)       // the map glides to a stop
        snapshot("70-plan")
        app.buttons["見る場所"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        snapshot("71-plan-spot")
        app.goBack()

        XCTAssertTrue(app.byID("go-measurement").waitForExistence(timeout: 10))
        app.byID("go-measurement").tap()
        let hint = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN {'planned-marker', 'sky-arrow'}")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 20), "the way to the launch site is shown")
        snapshot("72-plan-measure")
        app.byID("close-measurement").tap()

        app.scrollTo("go-plan").tap()
        XCTAssertTrue(app.byID("delete-plan").waitForExistence(timeout: 10), "the plan is kept")
        app.byID("delete-plan").tap()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 10))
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

    func testTheGuideLeadsIntoPractice() {
        let app = launch(["-force-onboarding"])
        let next = app.byID("guide-next")
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        for _ in 1...2 {
            next.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        app.byID("guide-practice").tap()
        XCTAssertTrue(app.byID("practice-badge").waitForExistence(timeout: 15))
        app.byID("close-measurement").tap()
        XCTAssertTrue(app.byID("root-title").waitForExistence(timeout: 10))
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
