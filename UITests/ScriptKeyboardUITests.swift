import XCTest

@MainActor
final class ScriptKeyboardUITests: XCTestCase {
    func testGapTapsAndCancelledKeyDrags() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        let q = app.descendants(matching: .any)["key.q"].firstMatch
        XCTAssertTrue(q.waitForExistence(timeout: 10))
        let initial = editor.value as? String ?? ""
        // The accessibility frame includes the expanded hit region. Its last
        // point lies beyond the visible key cap, inside this key’s half-gap.
        q.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -1, dy: 0)).tap()
        XCTAssertEqual(editor.value as? String, initial + "q")
        let start = q.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let outside = q.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3))
        start.press(forDuration: 0.1, thenDragTo: outside)
        XCTAssertEqual(editor.value as? String, initial + "q")
        // Holding until q's alternates open, then sliding well away from the
        // key and its callout, still cancels.
        start.press(forDuration: 0.8, thenDragTo: outside)
        XCTAssertEqual(editor.value as? String, initial + "q")
    }

    func testNavigationToolbarAndMergedToolsSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        let command = app.buttons["keyboard.modifier.command"]
        XCTAssertTrue(command.waitForExistence(timeout: 10))
        for id in ["arrow.left", "arrow.down", "arrow.up", "arrow.right", "modifier.control", "modifier.option", "modifier.command", "escape"] {
            XCTAssertTrue(app.buttons["keyboard." + id].isHittable, id)
        }
        let initial = editor.value as? String ?? ""
        app.descendants(matching: .any)["key.q"].firstMatch.tap()
        command.tap()
        XCTAssertEqual(command.value as? String, "On for next key")
        app.buttons["keyboard.arrow.left"].tap()
        XCTAssertEqual(command.value as? String, "Off")
        app.descendants(matching: .any)["key.w"].firstMatch.tap()
        XCTAssertEqual(editor.value as? String, initial + "wq")
        XCTAssertFalse(app.buttons["keyboard.editingTools"].exists)
        app.buttons["keyboard.quickSettings"].tap()
        XCTAssertTrue(app.buttons["Editing actions"].waitForExistence(timeout: 5))
        app.buttons["Editing actions"].tap()
        XCTAssertTrue(app.buttons["Reindent selection"].waitForExistence(timeout: 5))
        // Dismiss the menu without selecting an editing operation, then confirm
        // that language settings are reachable from the same gear control.
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
        app.buttons["keyboard.quickSettings"].tap()
        let language = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Language · ")).firstMatch
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        language.tap()
        app.buttons["Python"].tap()
        XCTAssertTrue(app.staticTexts["playground.py"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Navigation-toolbar"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testExtraEditingRowOnWideLayout() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let surface = app.otherElements["keyboard.surface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 10))
        guard surface.frame.width >= 650 else { throw XCTSkip("Requires a wide keyboard viewport.") }
        app.buttons["keyboard.quickSettings"].tap()
        app.buttons["Layout & keys"].tap()
        app.buttons["Extra editing row on wide layouts"].tap()
        let home = app.descendants(matching: .any)["key.Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        // Esc stays on the toolbar by default, so the row doesn't repeat it.
        XCTAssertTrue(app.buttons["keyboard.escape"].isHittable)
        for title in ["Home", "End", "Tab", "Return", "Outdent", "Indent", "{"] {
            XCTAssertTrue(app.descendants(matching: .any)["key.\(title)"].firstMatch.isHittable)
        }
        app.descendants(matching: .any)["key.q"].firstMatch.tap()
        XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("q") == true)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Full-editing-keyboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDuoTabletopLowerPanel() throws {
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["TABFORGE_TABLETOP"] == "1" else {
            throw XCTSkip("Run with TABFORGE_TABLETOP=1 on a partially open Duo.")
        }
        // Device Hub controls the physical fold axis. An XCTest orientation
        // request can rotate content without changing the simulated hinge.
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard", "--layout-diagnostics"]
        app.launch()
        let surface = app.otherElements["keyboard.surface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 10))
        guard (surface.value as? String)?.contains("horizontalDivision=true") == true else {
            throw XCTSkip("The simulator still reports a vertical book fold. Set a horizontal fold in Device Hub before running this pose check.")
        }
        let home = app.descendants(matching: .any)["key.Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), surface.value as? String ?? "No surface")
        XCTAssertTrue(home.isHittable)
        XCTAssertTrue(app.buttons["keyboard.escape"].isHittable)
        XCTAssertTrue((surface.value as? String)?.hasPrefix("Tabletop") == true)
        XCTAssertGreaterThan(surface.frame.minY, app.frame.height * 0.4)
        XCTAssertGreaterThan(surface.frame.height, app.frame.height * 0.3)
        let q = app.descendants(matching: .any)["key.q"].firstMatch
        q.tap()
        XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("q") == true)
        for title in ["Home", "End", "Tab", "Return", "Outdent", "Indent"] {
            XCTAssertTrue(app.descendants(matching: .any)["key.\(title)"].firstMatch.isHittable)
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Duo-tabletop"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOptInSwipeTypesACodeWord() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        let a = app.descendants(matching: .any)["key.a"].firstMatch
        let s = app.descendants(matching: .any)["key.s"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 10))
        let initial = editor.value as? String ?? ""
        app.buttons["keyboard.quickSettings"].tap()
        app.buttons["Editing preferences"].tap()
        app.buttons["Swipe typing · beta"].tap()
        a.press(forDuration: 0.05, thenDragTo: s)
        XCTAssertEqual(editor.value as? String, initial + "as")
    }

    func testTapLearningSettingsOpenWithTheirStatus() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let gear = app.buttons["keyboard.quickSettings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        app.buttons["Editing preferences"].tap()
        // Menu rows add their subtitles to the accessibility label, so match
        // the start. Built when Editing preferences opens, so it is current.
        func row(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        }
        let tapLearning = row("Tap learning")
        XCTAssertTrue(tapLearning.waitForExistence(timeout: 5))
        // Autocorrect is off by default, and the row says what it needs.
        XCTAssertTrue(tapLearning.label.hasSuffix("needs Autocorrect prose"), tapLearning.label)
        tapLearning.tap()
        XCTAssertTrue(row("Learn my tap positions").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Learns in TabForge in other apps").exists)
        XCTAssertTrue(row("Suggestions don’t learn from typing").exists)
    }

    func testThemeSettingsPreviewAndSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let gear = app.buttons["keyboard.quickSettings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        app.buttons["Keyboard theme"].tap()
        app.buttons["Darcula"].tap()
        let q = app.descendants(matching: .any)["key.q"].firstMatch
        XCTAssertTrue(q.waitForExistence(timeout: 5))
        q.tap()
        XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("q") == true)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Keyboard-theme-preview"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLargestAccessibilityTextKeepsSettingsThemesAndLayoutGuideUsable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let gear = app.buttons["keyboard.quickSettings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        tapMenuOption("Keyboard theme", app: app)
        tapMenuOption("Darcula", app: app)
        gear.tap()
        tapMenuOption("Keyboard height", app: app)
        tapMenuOption("Compact", app: app)
        XCTAssertTrue(app.descendants(matching: .any)["key.Fn"].firstMatch.waitForExistence(timeout: 5))
        app.open(URL(string: "tabforge://settings")!)
        XCTAssertTrue(app.staticTexts["Configure TabForge from the keyboard."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["settings.keyboardTheme"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["settings.heightMode"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Largest-text-companion-help"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAllThemesAndLandscapeTyping() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let key = app.descendants(matching: .any)["key.q"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 10))
        for theme in ["Darcula", "Dracula", "Nord", "iOS Standard"] {
            app.buttons["keyboard.quickSettings"].tap()
            app.buttons["Keyboard theme"].tap()
            app.buttons[theme].tap()
            XCTAssertTrue(key.waitForExistence(timeout: 5))
            key.tap()
            XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("q") == true)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Theme-\(theme)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        let enter = app.descendants(matching: .any)["key.Return"].firstMatch
        let tab = app.descendants(matching: .any)["key.Tab"].firstMatch
        XCTAssertTrue(enter.waitForExistence(timeout: 5))
        XCTAssertTrue(enter.isHittable)
        XCTAssertTrue(tab.isHittable)
        key.tap()
        XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("qqqqq") == true)
        enter.tap()
        XCTAssertTrue((app.textViews["playground.editor"].value as? String)?.hasSuffix("qqqqq\n") == true)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Landscape-keyboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCompactLandscapePreservesTypingFunctionToolsAndSettings() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard", "--layout-diagnostics"]
        app.launch()
        let key: (String) -> XCUIElement = { app.descendants(matching: .any)["key.\($0)"].firstMatch }
        XCTAssertTrue(key("q").waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        if min(app.frame.width, app.frame.height) < 650 {
            let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.frame.width > app.frame.height
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        }
        // Duo's physical pose is controlled in Device Hub. A large window can
        // retain its geometry despite an XCTest orientation request; exercise
        // its explicit Compact override here and its fold in the pose test.

        // A short landscape phone must compact automatically. Larger iPad and
        // open-Duo windows retain their full layout until explicitly requested.
        if app.frame.height > 500 {
            app.buttons["keyboard.quickSettings"].tap()
            app.buttons["Keyboard height"].tap()
            app.buttons["Compact"].tap()
        }
        let function = key("Fn")
        XCTAssertTrue(function.waitForExistence(timeout: 5))
        let surface = app.otherElements["keyboard.surface"]
        XCTAssertFalse(app.otherElements["keyboard.toolbar"].isHittable)
        let height = surface.frame.height
        XCTAssertGreaterThanOrEqual(height, 170)
        XCTAssertLessThanOrEqual(height, 260, surface.value as? String ?? "") // Allows the host's bottom safe area.
        let rowOrigins = ["q", "a", "z", "space"].map { key($0).frame.minY.rounded() }
        XCTAssertEqual(Set(rowOrigins).count, 4)
        for title in ["q", "Tab", "Return", "Fn"] { XCTAssertTrue(key(title).isHittable, title) }
        let editor = app.textViews["playground.editor"]
        let initial = editor.value as? String ?? ""
        key("q").tap()
        key("Return").tap()
        key("Tab").tap()
        XCTAssertEqual(editor.value as? String, initial + "q\n    ")

        function.tap()
        let settings = key("Settings")
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertTrue(settings.isHittable)
        XCTAssertEqual(surface.frame.height, height, accuracy: 1)
        settings.tap()
        // 2.0 puts Keyboard style first, so in a short landscape window this
        // menu scrolls before Keyboard height comes into view.
        tapMenuOption("Keyboard height", app: app)
        XCTAssertTrue(app.buttons["Automatic"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Compact"].exists)
        app.buttons["Compact"].tap()
        XCTAssertEqual(surface.frame.height, height, accuracy: 1)
        if !key("q").isHittable { function.tap() }
        XCTAssertTrue(key("q").waitForExistence(timeout: 5))
        key("q").tap()
        XCTAssertEqual(editor.value as? String, initial + "q\n    q")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Compact-landscape-keyboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPlaygroundPairsAndQuickSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let initial = editor.value as? String ?? ""
        let brace = app.descendants(matching: .any)["key.{"]
        XCTAssertTrue(brace.waitForExistence(timeout: 10))
        brace.tap()
        XCTAssertEqual(editor.value as? String, initial + "{}")
        app.buttons["keyboard.quickSettings"].tap()
        XCTAssertTrue(app.buttons["Editing preferences"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open app settings"].exists)
        XCTAssertFalse(app.buttons["App settings help"].exists)
        app.buttons["Editing preferences"].tap()
        XCTAssertTrue(app.buttons["Pair brackets & quotes"].waitForExistence(timeout: 5))
        app.buttons["Pair brackets & quotes"].tap()
        brace.tap()
        XCTAssertEqual(editor.value as? String, initial + "{{}")
    }

    /// Build 25 froze here on a closed Duo: with Everyday chosen in Settings
    /// before the keyboard first opened, the keyboard and UIKit traded two
    /// heights without end, and the app never came back. The keyboard must
    /// open at the height the gear menu gives the same style, keep it, and
    /// type. Run this on the closed Duo as well as on a phone.
    func testEverydayChosenInSettingsOpensAtOneHeightInThePlayground() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.buttons["Settings"].firstMatch.tap()
        let typing = app.descendants(matching: .any)["settings.typing"].firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 10))
        for _ in 0..<6 where !typing.isHittable { app.collectionViews.firstMatch.swipeUp() }
        typing.tap()
        let style = app.segmentedControls["typing.style"]
        XCTAssertTrue(style.waitForExistence(timeout: 5))
        style.buttons["Everyday"].tap()
        XCTAssertTrue(style.buttons["Everyday"].isSelected)
        app.buttons["Playground"].firstMatch.tap()

        let editor = app.textViews["playground.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        let key: (String) -> XCUIElement = { app.descendants(matching: .any)["key.\($0)"].firstMatch }
        let surface = app.otherElements["keyboard.surface"].firstMatch
        XCTAssertTrue(key("q").waitForExistence(timeout: 10), "The keyboard opens")
        XCTAssertTrue(app.descendants(matching: .any)["keyboard.suggestions"].firstMatch.exists,
                      "Everyday always shows the suggestion bar")
        let opened = surface.frame
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(surface.frame, opened, "The keyboard keeps one height")
        XCTAssertLessThanOrEqual(opened.maxY, app.frame.maxY + 0.5)
        // Every letter row is on screen, inside the keyboard.
        for title in ["q", "a", "z"] {
            XCTAssertTrue(key(title).isHittable, title)
            XCTAssertLessThanOrEqual(key(title).frame.maxY, opened.maxY + 0.5, title)
        }
        let space = key("space").frame
        let before = (editor.value as? String ?? "").count
        key("q").tap()
        XCTAssertEqual((editor.value as? String ?? "").count, before + 1, "A key types")

        // The gear menu's way to the same style ends at the same height,
        // with the bottom row in the same place. A keyboard without a toolbar
        // offers the same menu in its suggestion bar.
        let gear = {
            let toolbar = app.buttons["keyboard.quickSettings"]
            return toolbar.exists && toolbar.isHittable ? toolbar : app.buttons["keyboard.suggestions.settings"]
        }
        gear().tap()
        tapMenuOption("Keyboard style", app: app, labelBegins: true)
        // With its comma: the item's label goes on with its subtitle, and a
        // bare "Code" would also match "Code suggestions".
        tapMenuOption("Code,", app: app, labelBegins: true)
        XCTAssertTrue(key("q").waitForExistence(timeout: 10))
        gear().tap()
        tapMenuOption("Keyboard style", app: app, labelBegins: true)
        tapMenuOption("Everyday", app: app, labelBegins: true)
        XCTAssertTrue(app.descendants(matching: .any)["keyboard.suggestions"].firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(surface.frame, opened, "Both ways to Everyday give one height")
        XCTAssertEqual(key("space").frame, space, "Both ways to Everyday put the bottom row in one place")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Everyday-playground-keyboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsAndDeepLink() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.open(URL(string: "tabforge://settings")!)
        XCTAssertTrue(app.staticTexts["Configure TabForge from the keyboard."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Pair brackets and quotes"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["settings.compatibility"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["settings.keyboardTheme"].exists)
        XCTAssertFalse(app.buttons["Reset keyboard preferences"].exists)
        // UI tests share settings through a temporary file, as a signed build does through its App Group.
        let sharing = app.staticTexts["settings.sharingStatus"]
        XCTAssertTrue(sharing.waitForExistence(timeout: 5))
        XCTAssertTrue(sharing.label.hasPrefix("Change settings, words and snippets here"))
    }

    /// The Playground's keyboard is as tall as it asks to be, also with the
    /// snippet editor open. Before 2.0.0 (26) UIKit's input host kept it at
    /// its first height, squeezing rows into a keyboard that wanted more.
    func testPlaygroundKeyboardGetsTheHeightItRequests() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard", "--layout-diagnostics"]
        app.launch()
        let surface = app.otherElements["keyboard.surface"].firstMatch
        XCTAssertTrue(app.buttons["keyboard.quickSettings"].waitForExistence(timeout: 10))
        func checkHeight(_ state: String, file: StaticString = #filePath, line: UInt = #line) {
            let value = surface.value as? String ?? ""
            let requested = value.split(separator: " ").first { $0.hasPrefix("requested=") }
                .flatMap { Double($0.dropFirst("requested=".count)) }
            guard let requested else { return XCTFail("No requested height in \(value)", file: file, line: line) }
            XCTAssertEqual(Double(surface.frame.height), requested, accuracy: 0.5, state, file: file, line: line)
        }
        checkHeight("First open")
        app.buttons["keyboard.quickSettings"].tap()
        app.buttons["Snippets"].tap()
        app.buttons["Manage snippets"].tap()
        app.buttons["Add snippet"].tap()
        XCTAssertTrue(app.segmentedControls["snippet.field"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        checkHeight("Snippet editor open")
        app.buttons["snippet.cancel"].tap()
        XCTAssertFalse(app.segmentedControls["snippet.field"].waitForExistence(timeout: 2))
        Thread.sleep(forTimeInterval: 1)
        checkHeight("Snippet editor closed")
    }

    func testLocalSnippetEditorSavesSeparatelyFromInsertion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        XCTAssertTrue(app.buttons["keyboard.quickSettings"].waitForExistence(timeout: 10))
        let initial = editor.value as? String ?? ""
        app.buttons["keyboard.quickSettings"].tap()
        app.buttons["Snippets"].tap()
        app.buttons["Manage snippets"].tap()
        app.buttons["Add snippet"].tap()
        let key: (String) -> XCUIElement = { app.descendants(matching: .any)["key.\($0)"].firstMatch }
        XCTAssertTrue(app.segmentedControls["snippet.field"].waitForExistence(timeout: 5))
        key("q").tap()
        app.segmentedControls["snippet.field"].buttons["Text"].tap()
        key("w").tap()
        key("Return").tap()
        key("e").tap()
        XCTAssertEqual(editor.value as? String, initial)
        let draft = XCTAttachment(screenshot: app.screenshot())
        draft.name = "Keyboard-local-snippet-editor"
        draft.lifetime = .keepAlways
        add(draft)
        app.buttons["snippet.save"].tap()
        XCTAssertFalse(app.segmentedControls["snippet.field"].exists)
        XCTAssertEqual(editor.value as? String, initial)
        app.buttons["keyboard.quickSettings"].tap()
        app.buttons["Snippets"].tap()
        app.collectionViews.buttons["q"].firstMatch.tap()
        XCTAssertEqual(editor.value as? String, initial + "w\ne")
    }

    func testAttributionsAndOtherAppsNavigation() {
        checkAttributionsAndOtherApps(accessibilityText: false)
    }

    func testAttributionsAndOtherAppsAtLargestText() {
        checkAttributionsAndOtherApps(accessibilityText: true)
    }

    private func checkAttributionsAndOtherApps(accessibilityText: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        if accessibilityText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        app.open(URL(string: "tabforge://settings")!)
        let scroller = app.collectionViews.firstMatch
        let element: (String) -> XCUIElement = { app.descendants(matching: .any)[$0].firstMatch }
        let firstCredit = element("settings.attribution.swiftui")
        scrollToFooter(firstCredit, in: scroller, app: app)
        XCTAssertTrue(firstCredit.label.contains("SwiftUI"))
        let credits = XCTAttachment(screenshot: app.screenshot())
        credits.name = accessibilityText ? "Built-with-largest-text" : "Built-with"
        credits.lifetime = .keepAlways
        add(credits)
        for id in ["uikit", "speech", "gemoji", "hex", "webkit"] {
            scrollToVisible(element("settings.attribution.\(id)"), in: scroller, app: app)
        }
        XCTAssertTrue(element("settings.attribution.hex").label.contains("Christopher Langton"))
        let creator = element("settings.creator")
        scrollToVisible(creator, in: scroller, app: app)
        XCTAssertTrue(creator.label.contains("Jeremy Collins"))
        let otherApps = element("settings.otherApps")
        scrollToVisible(otherApps, in: scroller, app: app)
        let footer = XCTAttachment(screenshot: app.screenshot())
        footer.name = accessibilityText ? "Settings-footer-largest-text" : "Settings-footer"
        footer.lifetime = .keepAlways
        add(footer)
        otherApps.tap()
        XCTAssertTrue(app.navigationBars["Other Apps"].waitForExistence(timeout: 5))
        let appsList = app.collectionViews.firstMatch
        for (identifier, name) in [
            ("otherApps.codable", "Codable"),
            ("otherApps.taktung", "Taktung"),
            ("otherApps.paperGrain", "Paper & Grain")
        ] {
            let appLink = element(identifier)
            scrollToVisible(appLink, in: appsList, app: app)
            XCTAssertTrue(appLink.label.contains(name))
            XCTAssertGreaterThanOrEqual(appLink.frame.width, 44)
            XCTAssertGreaterThanOrEqual(appLink.frame.height, 44)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = accessibilityText ? "Other-apps-largest-text" : "Other-apps"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    func testDeleteLineAndTabOutdent() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        let editor = app.textViews["playground.editor"]
        let key: (String) -> XCUIElement = { app.descendants(matching: .any)["key.\($0)"].firstMatch }
        XCTAssertTrue(key("q").waitForExistence(timeout: 10))
        let initial = editor.value as? String ?? ""
        XCTAssertTrue(initial.hasSuffix("\n"))
        key("q").tap()
        XCTAssertEqual(editor.value as? String, initial + "q")
        app.buttons["keyboard.deleteLine"].tap()
        XCTAssertEqual(editor.value as? String, String(initial.dropLast()))
        key("Return").tap()
        key("Tab").tap()
        XCTAssertEqual(editor.value as? String, initial + "    ")
        key("Outdent").tap()
        XCTAssertEqual(editor.value as? String, initial)
    }

    /// `labelBegins` finds an item whose label carries more than its title:
    /// a submenu's current value ("Keyboard style · Code") or, from iOS 27.2,
    /// an action's subtitle.
    private func tapMenuOption(_ title: String, app: XCUIApplication, labelBegins: Bool = false) {
        let option = labelBegins
            ? app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            : app.buttons[title].firstMatch
        let menu = app.collectionViews.firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        // UIKit anchors this long keyboard menu at its bottom. Its initial
        // visible actions are the first few; preferences above them are
        // revealed by dragging the menu content downward. An expanded submenu
        // can open with its own options running below the screen, so once a
        // drag stops changing the rows in view, search the other way.
        var revealAbove = true
        var previous: [CGRect] = []
        for _ in 0..<20 {
            if option.exists && option.isHittable { option.tap(); return }
            let visible = menu.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
                .map { $0.frame.intersection(app.frame) }.filter { !$0.isEmpty }.sorted { $0.minY < $1.minY }
            guard visible.count >= 2 else { break }
            if visible == previous { revealAbove.toggle() }
            previous = visible
            // The outer items can be clipped under the menu's rounded edges or
            // the status bar. Start each drag on an interior visible row.
            let upper = revealAbove ? visible[visible.count >= 3 ? 1 : 0] : visible[0]
            let lower = revealAbove ? visible[visible.count - 1] : visible[visible.count >= 3 ? visible.count - 2 : visible.count - 1]
            let (start, end) = revealAbove ? (upper, lower) : (lower, upper)
            let point = app.coordinate(withNormalizedOffset: .zero)
            point.withOffset(CGVector(dx: start.midX - app.frame.minX, dy: start.midY - app.frame.minY))
                .press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: end.midX - app.frame.minX, dy: end.midY - app.frame.minY)))
        }
        XCTFail("Keyboard menu option could not be reached: \(title)")
    }

    private enum ScrollDirection { case towardBeginning, towardEnd }

    private func scrollToFooter(_ element: XCUIElement, in scroller: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(scroller.waitForExistence(timeout: 5))
        // This flow starts at the top of Settings. At accessibility sizes the
        // footer needs more swipes than other settings destinations; keep
        // moving toward it while SwiftUI materializes the lazy rows.
        for _ in 0..<64 {
            if element.exists && element.isHittable { return }
            let horizontal: CGFloat = scroller.frame.midX <= app.frame.midX ? 0.2 : 0.8
            let start = scroller.coordinate(withNormalizedOffset: CGVector(dx: horizontal, dy: 0.8))
            let end = scroller.coordinate(withNormalizedOffset: CGVector(dx: horizontal, dy: 0.25))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTFail("The Settings footer could not be reached.")
    }

    private func scrollToVisible(_ element: XCUIElement, in scroller: XCUIElement, app: XCUIApplication,
                                 initialDirection: ScrollDirection = .towardEnd,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(scroller.waitForExistence(timeout: 5), file: file, line: line)
        var towardEnd = initialDirection == .towardEnd
        for attempt in 0..<32 {
            // Testing isHittable on a nonexistent lazy element causes repeated
            // XCTest lookup retries; exists is a single snapshot check.
            let exists = element.exists
            if exists && element.isHittable { break }
            if exists && !element.frame.isEmpty {
                if element.frame.maxY <= scroller.frame.minY { towardEnd = false }
                else if element.frame.minY >= scroller.frame.maxY { towardEnd = true }
            } else if attempt == 16 {
                // A retained scroll position can put an unmaterialized target
                // above us. Search the other direction if it has not appeared.
                towardEnd.toggle()
            }
            // Keep the gesture on the outer part of the content, away from a
            // Duo book fold or a side tab bar. No orientation changes required.
            let horizontal: CGFloat = scroller.frame.midX <= app.frame.midX ? 0.2 : 0.8
            let start = scroller.coordinate(withNormalizedOffset: CGVector(dx: horizontal, dy: towardEnd ? 0.8 : 0.25))
            let end = scroller.coordinate(withNormalizedOffset: CGVector(dx: horizontal, dy: towardEnd ? 0.25 : 0.8))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(element.isHittable, file: file, line: line)
    }

    private func tapVisibleEdge(_ element: XCUIElement, app: XCUIApplication, within container: XCUIElement? = nil,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.isHittable, file: file, line: line)
        if app.frame.width < 650 {
            // UIKit's hittable point accounts for clipping inside large rows.
            // An ordinary phone has no central fold to work around.
            element.tap()
            return
        }
        let visible = element.frame.intersection(app.frame).intersection(container?.frame ?? app.frame)
        XCTAssertFalse(visible.isEmpty, file: file, line: line)
        let horizontal: CGFloat = visible.midX <= app.frame.midX ? 0.2 : 0.8
        let vertical: CGFloat = visible.midY <= app.frame.midY ? 0.25 : 0.75
        let point = CGPoint(x: visible.minX + visible.width * horizontal,
                            y: visible.minY + visible.height * vertical)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - app.frame.minX, dy: point.y - app.frame.minY)).tap()
    }
}
