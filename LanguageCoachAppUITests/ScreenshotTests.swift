import XCTest

/// Walks through the app like a person would and photographs each screen.
/// Run by .github/workflows/screenshots.yml, not by the normal build.
@MainActor
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        // One missing button should not cost us the rest of the pictures.
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    func testGerman() {
        launch("de-DE")
        snap("de-01-practice")
        app.swipeUp()
        snap("de-01-practice-scrolled")
        open("Speaking")
        snap("de-02-speaking")
        goBack()

        open("Spelling")
        snap("de-03-writing")
        app.buttons["Next Card"].tap()
        type("madchen")
        snap("de-04-writing-mistake")
    }

    func testMandarin() {
        launch("zh-CN")
        snap("zh-01-practice")
        open("Speaking")
        snap("zh-02-speaking")
        goBack()

        open("Writing")
        snap("zh-03-writing")
        drawPerson()
        snap("zh-04-handwriting")
        app.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        snap("zh-04b-pinyin-hides-hint")
        app.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        type("你们")
        snap("zh-05-writing-mistake")
    }

    /// Named to run first, while there is no practice history yet.
    func testFirstLaunch() {
        launch("de-DE")
        tab("Progress")
        snap("app-01-progress-empty")
        tab("Settings")
        snap("app-02-settings-top")
        app.swipeUp()
        snap("app-03-settings-bottom")
    }

    func testSampleResultsGerman() {
        launch("de-DE", spoken: "über")
        showResults(name: "de")
        goBack()
        tab("Progress")
        snap("app-04-progress-sample")
    }

    /// The pretend learner says "hǎo" with a high flat tone instead of a low one.
    func testSampleResultsMandarin() {
        launch("zh-CN", spoken: "泥蒿")
        showResults(name: "zh")
    }

    func testCourse() {
        launch("de-DE")
        row("Next lesson").tap()
        XCTAssertTrue(app.staticTexts["The wrong name"].waitForExistence(timeout: 10))
        snap("course-01-scene")
        button("Continue", scrolling: true).tap()
        snap("course-02-note")
        button("Continue", scrolling: true).tap()
        snap("course-03-new-sentence")
        button("Try it", scrolling: true).tap()
        snap("course-04-exercise")
        goBack()
        row("All units and goals").tap()
        snap("course-05-map")
        row("Mission: The flat party").tap()
        snap("course-06-mission")
    }

    func testLiveConversation() {
        launch("de-DE")
        row("Chat with Lena").tap()
        snap("live-01-start")
        for (number, state) in [("02", "talking"), ("03", "ended")] {
            launch("de-DE", extra: ["SAMPLE_LIVE": state])
            row("Chat with Lena").tap()
            snap("live-\(number)-sample-\(state)")
        }
    }

    /// Going back to the home screen once froze the app on iPad.
    func testHomeStaysResponsive() {
        launch("de-DE")
        app.swipeUp()
        for _ in 0..<12 {
            open("Speaking")
            goBack()
            XCTAssertTrue(button("Spelling").waitForExistence(timeout: 20))
            open("Spelling")
            goBack()
        }
        row("All units and goals").tap()
        for _ in 0..<6 {
            app.swipeUp()
            row("Mission: Coffee for two").tap()
            XCTAssertTrue(app.buttons["Start the check"].waitForExistence(timeout: 20))
            goBack()
        }
        XCTAssertTrue(button("Mission: Coffee for two").waitForExistence(timeout: 20))
    }

    /// The workflow switches the simulator to dark mode and then runs only this test.
    func testDarkMode() {
        launch("zh-CN")
        snap("dark-01-practice")
        open("Writing")
        snap("dark-02-writing")
    }

    func testLandscape() {
        launch("zh-CN")
        open("Writing")
        XCUIDevice.shared.orientation = .landscapeLeft
        snap("landscape-01-writing")
    }

    // MARK: - Steps

    private func launch(_ language: String, spoken: String? = nil, extra: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchArguments = ["-selected_language_pack_id", language]
        app.launchEnvironment = extra
        if let spoken {
            app.launchEnvironment = ["SAMPLE_SPOKEN_TEXT": spoken, "SAMPLE_LOCALE": language]
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["Language Coach"].waitForExistence(timeout: 30))
    }

    private func showResults(name: String) {
        open("Speaking")
        button("Record").tap()
        let check = button("Quick Check")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: check)
        waitForExpectations(timeout: 45)

        check.tap()
        XCTAssertTrue(app.staticTexts["Quick check"].waitForExistence(timeout: 30))
        snap("\(name)-10-sample-free-check")

        button("Detailed Score").tap()
        XCTAssertTrue(app.staticTexts["Detailed score"].waitForExistence(timeout: 30))
        app.swipeUp()
        snap("\(name)-11-sample-full-score")
    }

    private func open(_ title: String) {
        row(title).tap()
        XCTAssertTrue(app.buttons["Next Card"].waitForExistence(timeout: 10))
    }

    private func goBack() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    private func tab(_ title: String) {
        // On iPad the tabs sit at the top and are not always reported as a tab bar.
        let inBar = app.tabBars.buttons[title]
        (inBar.exists ? inBar : app.buttons[title].firstMatch).tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10))
    }

    private func type(_ text: String) {
        let field = app.textFields["Type what you recall…"]
        field.tap()
        field.typeText(text + "\n")
        app.buttons["Check spelling"].tap()
        XCTAssertTrue(app.staticTexts["Your answer compared"].waitForExistence(timeout: 10))
    }

    /// Two strokes of 人 with a finger, to check that the canvas takes ink inside a scrolling page.
    private func drawPerson() {
        let caption = app.staticTexts["Use an Apple Pencil or your finger."]
        reveal(caption)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            origin.withOffset(CGVector(dx: app.frame.midX + x, dy: caption.frame.minY - 118 + y))
        }
        point(0, -70).press(forDuration: 0.05, thenDragTo: point(-70, 70))
        point(-10, -20).press(forDuration: 0.05, thenDragTo: point(75, 70))
    }

    private func button(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func button(_ title: String, scrolling: Bool) -> XCUIElement {
        let found = app.buttons[title]
        if scrolling { reveal(found) }
        return found
    }

    private func row(_ title: String) -> XCUIElement {
        let found = button(title)
        _ = found.waitForExistence(timeout: 10)
        reveal(found)
        return found
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<5 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    private func snap(_ name: String) {
        // Let animations finish.
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
