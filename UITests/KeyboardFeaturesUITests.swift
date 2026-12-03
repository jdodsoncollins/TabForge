import XCTest

/// The screens the keyboard opens by link, and the settings added in 2.0.
/// Links are passed at launch the way the keyboard would open them. UI tests
/// use temporary files, so nothing here touches an installed keyboard.
@MainActor
final class KeyboardFeaturesUITests: XCTestCase {
    private func launch(link: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"] + (link.map { ["--link", $0] } ?? [])
        app.launch()
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let scroller = app.collectionViews.firstMatch
        XCTAssertTrue(scroller.waitForExistence(timeout: 10), file: file, line: line)
        for _ in 0..<24 where !(element.exists && element.isHittable) {
            let start = scroller.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: scroller.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        XCTAssertTrue(element.exists, file: file, line: line)
    }

    /// The Settings tab. iPad shows the tabs at the top rather than in a tab bar.
    private func settingsTab(in app: XCUIApplication) -> XCUIElement {
        app.buttons["Settings"].firstMatch
    }

    func testFullAccessLinkExplainsEveryFeatureAndLeadsToWhatTabForgeCanSee() {
        let app = launch(link: "tabforge://full-access")
        XCTAssertTrue(app.navigationBars["Full Access"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["TabForge works without Full Access."].exists)
        for feature in ["haptics", "pasteKey", "saveWords", "dictation"] {
            reveal(app.descendants(matching: .any)["fullAccess.\(feature)"].firstMatch, in: app)
        }
        let trust = app.descendants(matching: .any)["fullAccess.trust"].firstMatch
        reveal(trust, in: app)
        trust.tap()
        XCTAssertTrue(app.navigationBars["What TabForge can see"].waitForExistence(timeout: 5))
    }

    func testWordsLinkAddsAWordAndARepeatIsExplained() {
        let app = launch(link: "tabforge://words")
        XCTAssertTrue(app.navigationBars["Your words"].waitForExistence(timeout: 10))
        let field = app.textFields["words.new"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("tmuxinator")
        app.buttons["words.add"].tap()
        XCTAssertTrue(app.staticTexts["tmuxinator"].waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Tmuxinator")
        app.buttons["words.add"].tap()
        let status = app.staticTexts["words.status"]
        reveal(status, in: app)
        XCTAssertTrue(status.label.contains("already on your list"))
    }

    func testChecksLinkShowsTheKeyboardReportAsPlainFindings() {
        let link = "tabforge://checks?v=1&fa=0&shared=readable&ram=7680&clicks=1&build=2.0.0%20(23)&os=27.1&limit=77&used=31&free=46"
        let app = launch(link: link)
        XCTAssertTrue(app.navigationBars["Device checks"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Full Access: off"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Shared settings: read from the app without Full Access"].exists)
        XCTAssertTrue(app.staticTexts["The keyboard reads this app’s settings with Full Access off."].exists)
        reveal(app.buttons["checks.copy"], in: app)
    }

    func testAChecksLinkWhileTheAppIsOpenShowsTheReport() throws {
        // The keyboard usually opens this link while the app is already running.
        let app = launch()
        XCTAssertTrue(settingsTab(in: app).waitForExistence(timeout: 10))
        let link = try XCTUnwrap(URL(string: "tabforge://checks?v=1&fa=0&shared=readable&ram=7680&clicks=1&build=2.0.0%20(23)&os=27.1&limit=77&used=31&free=46"))
        app.open(link)
        XCTAssertTrue(app.navigationBars["Device checks"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Full Access: off"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No report yet."].exists)
    }

    func testAMalformedLinkOpensNothing() {
        let app = launch(link: "tabforge://dictate?request=not-a-number")
        XCTAssertTrue(settingsTab(in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Dictate"].exists)
    }

    func testDictateLinkReviewsSendsAndRemovesText() {
        let app = launch(link: "tabforge://dictate?request=5C1D0B7A-6E0F-4E1B-9B58-0D6A5F0C2A11")
        XCTAssertTrue(app.navigationBars["Dictate"].waitForExistence(timeout: 10))
        // UI tests do not start the microphone; the text is typed instead.
        XCTAssertTrue(app.buttons["dictation.record"].exists)
        let send = app.buttons["dictation.send"]
        XCTAssertFalse(send.isEnabled)
        let text = app.textViews["dictation.text"]
        text.tap()
        text.typeText("synthetic words")
        reveal(send, in: app)
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dictation.sent"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["dictation.remove"].tap()
        XCTAssertTrue(app.buttons["dictation.record"].waitForExistence(timeout: 5))
        app.buttons["dictation.close"].tap()
        XCTAssertFalse(app.navigationBars["Dictate"].waitForExistence(timeout: 2))
    }

    func testSettingsOffersTypingWordsShortcutsAndLabs() {
        let app = launch(link: "tabforge://settings")
        let typing = app.descendants(matching: .any)["settings.typing"].firstMatch
        reveal(typing, in: app)
        typing.tap()
        XCTAssertTrue(app.navigationBars["Typing & suggestions"].waitForExistence(timeout: 5))
        let style = app.segmentedControls["typing.style"]
        XCTAssertTrue(style.waitForExistence(timeout: 5))
        style.buttons["Everyday"].tap()
        XCTAssertTrue(style.buttons["Everyday"].isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        for (row, title) in [("settings.gestures", "Pull-down shortcuts"), ("settings.labs", "Labs")] {
            let link = app.descendants(matching: .any)[row].firstMatch
            reveal(link, in: app)
            link.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
        }
    }
}
