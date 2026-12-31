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
        XCUIDevice.shared.appearance = .light
    }

    func testGerman() {
        launch("de-DE")
        snap("de-01-practice")
        open("Speaking & Pronunciation Ladder")
        snap("de-02-speaking")
        goBack()

        open("Dictation & Spelling")
        snap("de-03-writing")
        app.buttons["Next Card"].tap()
        type("madchen")
        snap("de-04-writing-mistake")
    }

    func testMandarin() {
        launch("zh-CN")
        snap("zh-01-practice")
        open("Speaking & Pronunciation Ladder")
        snap("zh-02-speaking")
        goBack()

        open("Dictation & Handwriting")
        snap("zh-03-writing")
        drawPerson()
        snap("zh-04-handwriting")
        app.swipeDown()
        type("你们")
        snap("zh-05-writing-mistake")
    }

    func testProgressAndSettings() {
        launch("de-DE")
        tab("Progress")
        snap("app-01-progress-empty")
        tab("Settings")
        snap("app-02-settings-top")
        app.swipeUp()
        snap("app-03-settings-middle")
        app.swipeUp()
        snap("app-04-settings-bottom")
    }

    func testSampleResultsGerman() {
        launch("de-DE", spoken: "über")
        showResults(name: "de")
        goBack()
        tab("Progress")
        snap("app-05-progress-sample")
    }

    /// The pretend learner says "hǎo" with a high flat tone instead of a low one.
    func testSampleResultsMandarin() {
        launch("zh-CN", spoken: "泥蒿")
        showResults(name: "zh")
    }

    func testDarkModeAndLandscape() {
        XCUIDevice.shared.appearance = .dark
        launch("zh-CN")
        snap("dark-01-practice")
        open("Dictation & Handwriting")
        snap("dark-02-writing")
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.orientation = .landscapeLeft
        snap("landscape-01-writing")
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - Steps

    private func launch(_ language: String, spoken: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-selected_language_pack_id", language]
        if let spoken {
            app.launchEnvironment = ["SAMPLE_SPOKEN_TEXT": spoken, "SAMPLE_LOCALE": language]
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["Language Coach"].waitForExistence(timeout: 30))
    }

    private func showResults(name: String) {
        open("Speaking & Pronunciation Ladder")
        button("Record Audio").tap()
        let check = button("Check On-Device")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: check)
        waitForExpectations(timeout: 20)

        check.tap()
        XCTAssertTrue(app.staticTexts["Tier 1 (On-Device Apple Speech)"].waitForExistence(timeout: 30))
        snap("\(name)-10-sample-free-check")

        button("Score Pronunciation").tap()
        XCTAssertTrue(app.staticTexts["Tier 2 (Azure Speech Diagnostic)"].waitForExistence(timeout: 30))
        app.swipeUp()
        snap("\(name)-11-sample-full-score")
        app.swipeUp()
        snap("\(name)-12-sample-coach")
    }

    private func open(_ title: String) {
        let row = app.staticTexts[title]
        reveal(row)
        row.tap()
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
        app.buttons["Check Spelling & Diff"].tap()
        XCTAssertTrue(app.staticTexts["Character-Level Diff"].waitForExistence(timeout: 10))
    }

    /// Two strokes of 人 with a finger, to check that the canvas takes ink inside a scrolling page.
    private func drawPerson() {
        let caption = app.staticTexts["Supports Apple Pencil on iPad and finger drawing on iPhone."]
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
