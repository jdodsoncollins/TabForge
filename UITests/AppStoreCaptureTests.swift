import XCTest
import UIKit

/// Captures the shipping interface using synthetic bundled examples only.
/// Opt in through the UI-test runner environment: TABFORGE_STORE_SHOTS=1.
@MainActor
final class AppStoreCaptureTests: XCTestCase {
    func testCaptureAppStoreScreenshots() throws {
        guard ProcessInfo.processInfo.environment["TABFORGE_STORE_SHOTS"] == "1" else {
            throw XCTSkip("Set TABFORGE_STORE_SHOTS=1 to produce listing captures.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        var captures: [[String: Any]] = []
        defer {
            if !captures.isEmpty {
                do { try attachGeometry(captures) }
                catch { XCTFail("Could not preserve the capture manifest: \(error)") }
            }
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        // One mode, or several separated by commas, each from a fresh launch.
        // Without a mode the original full sequence below runs.
        let modes = (ProcessInfo.processInfo.environment["TABFORGE_STORE_SHOTS_MODE"] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !modes.isEmpty {
            for mode in modes {
                XCUIDevice.shared.orientation = .portrait
                app.terminate()
                captureMode(mode, app: app, into: &captures)
            }
            return
        }

        XCUIDevice.shared.orientation = .portrait
        launch(app, appearance: "Light")
        capture("standard", app: app, profile: "Code editor", theme: "iOS Standard",
                appearance: "Light", into: &captures)

        // Select the real keyboard's appearance setting, preserving the app's
        // ordinary response to the simulator's system appearance.
        app.terminate()
        launch(app, appearance: "Dark")
        capture("dark", app: app, profile: "Code editor", theme: "iOS Standard",
                appearance: "Dark", into: &captures)

        chooseGearMenu("Keyboard theme", option: "Darcula", app: app)
        capture("darcula", app: app, profile: "Code editor", theme: "Darcula",
                appearance: "Dark", into: &captures)

        // Keep the bundled synthetic Swift draft. This shows an input profile,
        // not a fabricated shell or a connection to a remote computer.
        chooseGearMenu("Input profile", option: "Terminal · ANSI", app: app)
        XCTAssertEqual(app.buttons["keyboard.deleteLine"].label, "Send Ctrl-U")
        capture("terminal", app: app, profile: "Terminal · ANSI", theme: "Darcula",
                appearance: "Dark", into: &captures)

        captureSourceSettings(app, into: &captures)

        if ProcessInfo.processInfo.environment["TABFORGE_STORE_SHOTS_SKIP_COMPACT"] != "1" {
            captureCompact(app, into: &captures)
        }
    }

    /// Drives the real keys for an App Store preview while `simctl io
    /// recordVideo` records the screen. Seed `playground.draft` in the app's
    /// preferences first; this launch keeps it. Prints `PREVIEW-MARK` times.
    /// Opt in with TABFORGE_PREVIEW=phone, ipad or duo.
    func testRecordAppPreview() throws {
        guard let mode = ProcessInfo.processInfo.environment["TABFORGE_PREVIEW"] else {
            throw XCTSkip("Set TABFORGE_PREVIEW to record an App Store preview take.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--show-keyboard"]
        app.launch()
        focusKeyboard(app)
        func element(_ identifier: String) -> XCUIElement {
            let found = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(found.waitForExistence(timeout: 5), identifier)
            return found
        }
        func mark(_ label: String) { print("PREVIEW-MARK \(label) \(Date().timeIntervalSince1970)") }
        func press(_ identifier: String, pause: TimeInterval = 2.0) {
            mark(identifier)
            element(identifier).tap()
            Thread.sleep(forTimeInterval: pause)
        }
        func cursor() -> (line: Int, column: Int) {
            let label = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ln '")).firstMatch.label
            let numbers = label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            return numbers.count >= 2 ? (numbers[0], numbers[1]) : (0, 0)
        }
        func place(line: Int, column: Int) {
            for _ in 0..<12 where cursor().line != line {
                element(cursor().line < line ? "keyboard.arrow.down" : "keyboard.arrow.up").tap()
            }
            for _ in 0..<40 where cursor().column != column {
                element(cursor().column < column ? "keyboard.arrow.right" : "keyboard.arrow.left").tap()
            }
            XCTAssertEqual(cursor().line, line)
            XCTAssertEqual(cursor().column, column)
        }
        switch mode {
        case "phone":
            place(line: 2, column: 1)
            Thread.sleep(forTimeInterval: 2)
            mark("start")
            Thread.sleep(forTimeInterval: 0.5)
            press("key.Tab", pause: 2.4)
            press("keyboard.modifier.command", pause: 0.4); press("keyboard.arrow.right", pause: 2.4)
            press("key.Return", pause: 2.4)
            press("key.Outdent", pause: 2.4)
            press("key.(", pause: 3)
        case "ipad":
            place(line: 3, column: 5)
            Thread.sleep(forTimeInterval: 2)
            mark("start")
            Thread.sleep(forTimeInterval: 0.5)
            press("key.Outdent", pause: 2.4); press("key.Tab", pause: 2.4); press("keyboard.deleteLine", pause: 2.4)
            press("keyboard.modifier.command", pause: 0.4); press("keyboard.arrow.right", pause: 2.4)
            press("key.Return", pause: 3)
        case "duo":
            place(line: 1, column: 13)
            Thread.sleep(forTimeInterval: 2)
            mark("start")
            Thread.sleep(forTimeInterval: 1)
            press("key.["); press("key.]")
            press("keyboard.modifier.command", pause: 0.6); press("keyboard.arrow.left")
            press("keyboard.modifier.command", pause: 0.6); press("keyboard.arrow.right")
        case "themes":
            // The recorder switches the simulator to dark appearance when it
            // sees the appearance-dark mark; the keyboard follows it live.
            Thread.sleep(forTimeInterval: 2)
            mark("start")
            Thread.sleep(forTimeInterval: 2)
            mark("appearance-dark")
            Thread.sleep(forTimeInterval: 3.5)
            mark("theme-menu")
            chooseGearMenu("Keyboard theme", option: "Darcula", app: app)
            Thread.sleep(forTimeInterval: 2.5)
            mark("profile-menu")
            chooseGearMenu("Input profile", option: "Terminal · ANSI", app: app)
            Thread.sleep(forTimeInterval: 2.5)
        default:
            XCTFail("Unknown preview mode \(mode)")
        }
        mark("end")
    }

    /// A single listing state from a fresh launch. The iOS Standard theme
    /// shows the system keyboard material, which follows the device
    /// appearance: run the Dark modes (dark, darcula, terminal, calculator,
    /// settings, fullaccess) with the simulator in dark appearance, and the
    /// Light ones (standard, everyday, compact) with it in light.
    private func captureMode(_ mode: String, app: XCUIApplication, into captures: inout [[String: Any]]) {
        switch mode {
        case "standard":
            launch(app, appearance: "Light")
            capture("standard", app: app, profile: "Code editor", theme: "iOS Standard",
                    appearance: "Light", into: &captures)
        case "dark":
            launch(app, appearance: "Dark")
            capture("dark", app: app, profile: "Code editor", theme: "iOS Standard",
                    appearance: "Dark", into: &captures)
        case "darcula", "terminal":
            launch(app, appearance: "Dark")
            chooseGearMenu("Keyboard theme", option: "Darcula", app: app)
            if mode == "darcula" {
                capture("darcula", app: app, profile: "Code editor", theme: "Darcula",
                        appearance: "Dark", into: &captures)
            } else {
                chooseGearMenu("Input profile", option: "Terminal · ANSI", app: app)
                XCTAssertEqual(app.buttons["keyboard.deleteLine"].label, "Send Ctrl-U")
                capture("terminal", app: app, profile: "Terminal · ANSI", theme: "Darcula",
                        appearance: "Dark", into: &captures)
            }
        case "settings":
            launch(app, appearance: "Dark")
            captureSourceSettings(app, into: &captures)
        case "compact":
            captureCompact(app, into: &captures)
        case "everyday":
            captureEveryday(app, into: &captures)
        case "calculator":
            captureCalculator(app, into: &captures)
        case "fullaccess":
            captureFullAccess(app, into: &captures)
        default:
            XCTFail("Unknown TABFORGE_STORE_SHOTS_MODE \(mode)")
        }
    }

    /// The Everyday style with genuine word suggestions: a comment typed
    /// with the keys on the draft's empty last line, ending in a partial word.
    private func captureEveryday(_ app: XCUIApplication, into captures: inout [[String: Any]]) {
        launch(app, appearance: "Light")
        moveToEmptyLastLine(app)
        chooseGearMenu("Keyboard style", option: "Everyday", app: app)
        XCTAssertTrue(app.descendants(matching: .any)["keyboard.suggestions"].firstMatch.waitForExistence(timeout: 5),
                      "Everyday always shows the suggestion bar")
        typeWithKeys("// Back in a few minu", app: app)
        let suggestion = waitForSuggestion(app) { $0.hasPrefix("minu") }
        XCTAssertNotNil(suggestion, "The Everyday bar offers a word for “minu”")
        capture("everyday", app: app, profile: "Code editor", theme: "iOS Standard",
                appearance: "Light", into: &captures, style: "Everyday")
    }

    /// The calculator in the Code style's suggestion bar. The bar is turned
    /// on in the app's Typing & suggestions settings before the keyboard
    /// appears: on an iPad Pro 11-inch (iOS 27.2), turning it on from the
    /// gear while the Playground shows the keyboard stopped the app
    /// responding. The expression is typed with the keys.
    private func captureCalculator(_ app: XCUIApplication, into captures: inout [[String: Any]]) {
        app.launchArguments = ["--uitesting"]
        app.launch()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let typing = app.descendants(matching: .any)["settings.typing"].firstMatch
        for _ in 0..<12 where !(typing.exists && typing.isHittable && visibleRegion(app).contains(typing.frame)) {
            dragContent(app, from: 0.75, to: 0.45)
        }
        typing.tap()
        XCTAssertTrue(app.navigationBars["Typing & suggestions"].waitForExistence(timeout: 5))
        let bar = app.switches["Suggestion bar in the Code style"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        if bar.value as? String != "1" { bar.tap() }
        if bar.value as? String != "1" { bar.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        XCTAssertEqual(bar.value as? String, "1", "The suggestion bar is on for the Code style")
        let calculator = app.switches["Calculator results"].firstMatch
        if calculator.exists { XCTAssertEqual(calculator.value as? String, "1", "Calculator results are on by default") }
        // The tab bar stays on screen, so go straight back to the Playground.
        let playground = app.buttons["Playground"].firstMatch
        XCTAssertTrue(playground.waitForExistence(timeout: 5))
        playground.tap()
        focusKeyboard(app)
        chooseGearMenu("Appearance", option: "Dark", app: app)
        XCTAssertTrue(app.descendants(matching: .any)["keyboard.suggestions"].firstMatch.waitForExistence(timeout: 5))
        moveToEmptyLastLine(app)
        typeWithKeys("let mask = 0x1F + 0b10", app: app)
        for value in ["33", "0x21", "0b100001"] {
            XCTAssertNotNil(waitForSuggestion(app) { $0 == "Result " + value }, "The bar offers \(value)")
        }
        // Back to the letters, as after typing a number in any text.
        let letters = key("ABC", app: app)
        if letters.exists && letters.isHittable { letters.tap() }
        XCTAssertTrue(key("q", app: app).waitForExistence(timeout: 3))
        XCTAssertNotNil(waitForSuggestion(app) { $0 == "Result 33" })
        capture("calculator", app: app, profile: "Code editor", theme: "iOS Standard",
                appearance: "Dark", into: &captures, style: "Code with the suggestion bar")
    }

    /// The companion's Full Access screen, from Settings, scrolled so every
    /// optional feature is on screen.
    private func captureFullAccess(_ app: XCUIApplication, into captures: inout [[String: Any]]) {
        app.launchArguments = ["--uitesting"]
        app.launch()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Configure TabForge from the keyboard."].waitForExistence(timeout: 5))
        let row = app.descendants(matching: .any)["settings.fullAccess"].firstMatch
        for _ in 0..<12 where !(row.exists && row.isHittable && visibleRegion(app).contains(row.frame)) {
            dragContent(app, from: 0.75, to: 0.45)
        }
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.navigationBars["Full Access"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["TabForge works without Full Access."].waitForExistence(timeout: 5))
        let features = ["haptics", "pasteKey", "saveWords", "dictation"].map {
            app.descendants(matching: .any)["fullAccess.\($0)"].firstMatch
        }
        func shown(_ element: XCUIElement) -> Bool { element.exists && visibleRegion(app).contains(element.frame) }
        // A large screen shows the whole page, so leave it at the top. On a
        // smaller one, one slow, held stroke puts the first feature just
        // below the section title, so momentum cannot carry it off screen.
        let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Allowing Full Access turns none")).firstMatch
        let wholePage = features.allSatisfy(shown) && shown(footer)
        for _ in 0..<(wholePage ? 0 : 3) {
            let region = visibleRegion(app)
            let target = region.minY + 48
            let distance = features[0].frame.minY - target
            if abs(distance) < 8 { break }
            let window = primaryWindow(app)
            let x = window.frame.width * 0.3
            let startY = distance > 0 ? region.maxY - 20 : region.minY + 20
            let endY = min(max(startY - distance, region.minY + 4), region.maxY - 4)
            let origin = window.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: x, dy: startY - window.frame.minY))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: x, dy: endY - window.frame.minY)),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
        }
        let rows = features[3].frame.maxY - features[0].frame.minY
        let fits = rows <= visibleRegion(app).height - 48
        for (name, feature) in zip(["haptics", "pasteKey", "saveWords", "dictation"], features) where fits || name != "dictation" {
            XCTAssertTrue(shown(feature), "The Full Access capture must show the complete \(name) row")
        }
        capture("fullaccess", app: app, profile: "Not applicable", theme: "Not applicable",
                appearance: "Dark", into: &captures, requiresKeyboard: false)
    }

    /// The part of the window that content scrolls under: below the
    /// navigation bar and above a bottom tab bar.
    private func visibleRegion(_ app: XCUIApplication) -> CGRect {
        var region = windowBounds(app)
        let navigation = app.navigationBars.firstMatch
        if navigation.exists, navigation.frame.maxY < region.midY { region = region.divided(atDistance: navigation.frame.maxY - region.minY, from: .minYEdge).remainder }
        let tabs = app.tabBars.firstMatch
        if tabs.exists, tabs.frame.minY > region.midY { region.size.height = tabs.frame.minY - region.minY }
        return region
    }

    private func dragContent(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let scroller = app.collectionViews.firstMatch
        XCTAssertTrue(scroller.waitForExistence(timeout: 5))
        // Stay away from a closed Duo's side tab bar.
        let x: CGFloat = scroller.frame.midX <= windowBounds(app).midX ? 0.3 : 0.6
        scroller.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
            .press(forDuration: 0.05, thenDragTo: scroller.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)))
    }

    /// The Playground's cursor position, from the editor's status label.
    private func cursor(_ app: XCUIApplication) -> (line: Int, column: Int) {
        let label = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ln '")).firstMatch.label
        let numbers = label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return numbers.count >= 2 ? (numbers[0], numbers[1]) : (0, 0)
    }

    /// The bundled draft ends with a newline; put the cursor on that empty line.
    private func moveToEmptyLastLine(_ app: XCUIApplication) {
        let down = app.descendants(matching: .any)["keyboard.arrow.down"].firstMatch
        if down.waitForExistence(timeout: 3) && down.isHittable {
            for _ in 0..<12 where cursor(app).line < 10 { down.tap() }
        }
        XCTAssertEqual(cursor(app).line, 10, "The cursor starts on the draft’s empty last line")
        XCTAssertEqual(cursor(app).column, 1)
    }

    /// Types with taps on the keyboard's own keys, switching letter, number
    /// and symbol pages and Shift the way a person would.
    private func typeWithKeys(_ text: String, app: XCUIApplication) {
        func hittable(_ title: String) -> XCUIElement? {
            let element = key(title, app: app)
            return element.exists && element.isHittable ? element : nil
        }
        for character in text {
            let title = character == " " ? "space" : String(character)
            var typed = false
            for _ in 0..<5 {
                if let target = hittable(title) { target.tap(); typed = true; break }
                if character.isLetter {
                    if let letters = hittable("ABC") { letters.tap() }
                    else if let shift = hittable("Shift") ?? hittable("Caps lock") { shift.tap() }
                } else if let page = hittable("123") ?? hittable("#+=") ?? hittable("symbolPage") {
                    page.tap()
                }
                _ = key(title, app: app).waitForExistence(timeout: 1)
            }
            XCTAssertTrue(typed, "No key for “\(character)”")
        }
    }

    /// The first suggestion-bar entry whose spoken label matches, once it appears.
    private func waitForSuggestion(_ app: XCUIApplication, matching predicate: @escaping (String) -> Bool) -> String? {
        let chips = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'keyboard.suggestion.'"))
        let deadline = Date().addingTimeInterval(8)
        repeat {
            if let label = chips.allElementsBoundByIndex.map(\.label).first(where: predicate) { return label }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < deadline
        print("Suggestion bar: \(chips.allElementsBoundByIndex.map(\.label))")
        return nil
    }

    private func captureSourceSettings(_ app: XCUIApplication, into captures: inout [[String: Any]]) {
        app.buttons["keyboard.quickSettings"].tap()
        tapMenuItem("Dismiss keyboard", app: app)
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Configure TabForge from the keyboard."].waitForExistence(timeout: 5))
        revealSourceLinks(app)
        capture("settings", app: app, profile: "Not applicable", theme: "Not applicable",
                appearance: "Dark", into: &captures, requiresKeyboard: false)
    }

    private func attachGeometry(_ captures: [[String: Any]]) throws {
        let manifest: [String: Any] = [
            "schemaVersion": 2,
            "coordinateSpace": "XCTest screen points; screenshotPixels records raster size",
            "content": "Bundled synthetic examples, captured through native app interactions",
            "terminalIsRemoteConnection": false,
            "captures": captures
        ]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        let geometry = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        geometry.name = "capture-geometry"
        geometry.lifetime = .keepAlways
        add(geometry)
    }

    private func captureCompact(_ app: XCUIApplication, into captures: inout [[String: Any]]) {
        app.terminate()
        launch(app, appearance: "Light")
        XCUIDevice.shared.orientation = .landscapeLeft
        let bounds = windowBounds(app)
        if min(bounds.width, bounds.height) < 650 {
            let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let currentBounds = self.windowBounds(app)
                return currentBounds.width > currentBounds.height
            }, object: nil)
            // A physically closed Duo may keep portrait window geometry even
            // after an XCTest orientation request. Its real Compact preference
            // below is the fallback; retain the observed orientation in JSON.
            _ = XCTWaiter.wait(for: [rotated], timeout: 5)
        }
        // A Duo's physical hinge pose is owned by Device Hub. Large windows may
        // retain their bounds after an orientation request, so use the real
        // Compact preference instead of changing a simulator's fold pose.
        if windowBounds(app).height > 500 {
            chooseGearMenu("Keyboard height", option: "Compact", app: app)
        }
        let function = key("Fn", app: app)
        XCTAssertTrue(function.waitForExistence(timeout: 5))
        XCTAssertTrue(function.isHittable)
        capture("compact", app: app, profile: "Code editor", theme: "iOS Standard",
                appearance: "Light", into: &captures)
    }

    private func launch(_ app: XCUIApplication, appearance: String) {
        app.launchArguments = ["--uitesting", "--show-keyboard"]
        app.launch()
        focusKeyboard(app)
        chooseGearMenu("Appearance", option: appearance, app: app)
    }

    private func key(_ title: String, app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["key.\(title)"].firstMatch
    }

    private func focusKeyboard(_ app: XCUIApplication) {
        let surface = app.otherElements["keyboard.surface"].firstMatch
        let q = key("q", app: app)
        if !q.waitForExistence(timeout: 5) || !q.isHittable {
            let editor = app.textViews["playground.editor"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            editor.tap()
        }
        XCTAssertTrue(surface.waitForExistence(timeout: 10))
        XCTAssertTrue(q.waitForExistence(timeout: 5))
        XCTAssertTrue(q.isHittable)
    }

    private func chooseGearMenu(_ title: String, option: String, app: XCUIApplication) {
        let gear = app.buttons["keyboard.quickSettings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        XCTAssertTrue(gear.isHittable)
        gear.tap()
        tapMenuItem(title, app: app)
        tapMenuItem(option, app: app)
        XCTAssertTrue(key("q", app: app).waitForExistence(timeout: 5))
    }

    private func tapMenuItem(_ title: String, app: XCUIApplication) {
        // iOS 27.2 appends a menu item's subtitle to its label, and some
        // submenu titles end with their current value ("Keyboard style · Code").
        let item = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@",
                                                    title, title + ", ", title + " · ")).firstMatch
        let menu = app.collectionViews.firstMatch
        _ = item.waitForExistence(timeout: 3)
        for attempt in 0..<10 {
            if item.exists && item.isHittable { break }
            XCTAssertTrue(menu.waitForExistence(timeout: 3), "No menu while finding \(title)")
            // Long UIKit menus can initially open at their bottom. These
            // bounded strokes follow the existing menu UI-test harness; their
            // collection frame can include content outside the visible menu.
            let towardBeginning = attempt < 5
            let start = menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardBeginning ? 0.15 : 0.4))
            let end = menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardBeginning ? 0.4 : 0.15))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(item.exists && item.isHittable, "Menu item is not visible: \(title)")
        // XCTest's native hit point handles menu clipping and window routing.
        // A window-relative edge coordinate can land in another menu window
        // when a wide Duo presents a side toolbar and overlapping popovers.
        item.tap()
    }

    private func revealSourceLinks(_ app: XCUIApplication) {
        let identifiers = ["settings.sourceCode", "settings.privacyPolicy", "settings.securityPolicy"]
        let links = identifiers.map { app.descendants(matching: .any)[$0].firstMatch }
        let form = app.collectionViews.firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        for _ in 0..<14 {
            let bounds = windowBounds(app)
            if links.allSatisfy({ $0.exists && $0.isHittable && bounds.contains($0.frame) }) { break }
            // Stay away from an open Duo's central fold and side tab bar.
            let x: CGFloat = form.frame.midX <= bounds.midX ? 0.25 : 0.8
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.8))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.35))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        for (identifier, link) in zip(identifiers, links) {
            XCTAssertTrue(link.exists && link.isHittable, identifier)
            XCTAssertTrue(windowBounds(app).contains(link.frame), "Capture must include the complete \(identifier) row")
        }
    }

    private func primaryWindow(_ app: XCUIApplication) -> XCUIElement {
        // The open Duo can omit the Application accessibility frame while its
        // real windows and child elements retain correct screen coordinates.
        // Anchor taps/crops to a window instead of inventing an app rectangle.
        let windows = app.windows.allElementsBoundByIndex.filter {
            let frame = $0.frame
            return !frame.isEmpty && !frame.isNull && !frame.isInfinite
        }
        guard let window = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            XCTFail("The app has no window with valid screen geometry")
            return app.windows.firstMatch
        }
        return window
    }

    private func windowBounds(_ app: XCUIApplication) -> CGRect {
        primaryWindow(app).frame
    }

    private func capture(_ name: String, app: XCUIApplication, profile: String, theme: String,
                         appearance: String, into captures: inout [[String: Any]],
                         requiresKeyboard: Bool = true, style: String = "Code") {
        let surface = app.otherElements["keyboard.surface"].firstMatch
        let bounds = windowBounds(app)
        if requiresKeyboard {
            XCTAssertTrue(surface.waitForExistence(timeout: 5))
            XCTAssertTrue(key("q", app: app).isHittable)
            XCTAssertFalse(surface.frame.intersection(bounds).isEmpty)
        }
        // Application screenshots can be malformed during landscape/folded
        // configurations. An open Duo can also expose an inactive first screen.
        // Capture its actual app window when the application root describes a
        // different display; ordinary phones use the active screen in landscape.
        let applicationFrame = app.frame
        let rootMatchesWindow = !applicationFrame.isEmpty && !applicationFrame.isNull && !applicationFrame.isInfinite
            && abs(applicationFrame.width - bounds.width) < 1
            && abs(applicationFrame.height - bounds.height) < 1
            && abs(applicationFrame.minX - bounds.minX) < 1
            && abs(applicationFrame.minY - bounds.minY) < 1
        let isCompactPhone = name == "compact" && min(bounds.width, bounds.height) < 650
        let useWindowScreenshot = !rootMatchesWindow && !isCompactPhone
        let screenshot = useWindowScreenshot ? primaryWindow(app).screenshot() : XCUIScreen.main.screenshot()
        let image = screenshot.image
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let toolbar = app.otherElements["keyboard.toolbar"].firstMatch
        var record: [String: Any] = [
            "name": name,
            "appBounds": rectangle(bounds),
            "appBoundsSource": "Largest application window",
            "screenshotSource": useWindowScreenshot ? "Largest application window" : "XCUIScreen.main",
            "screenshotPixels": ["width": image.cgImage?.width ?? Int(image.size.width * image.scale),
                                 "height": image.cgImage?.height ?? Int(image.size.height * image.scale)],
            "screenshotUIImageOrientation": String(describing: image.imageOrientation),
            "screenshotUIImageOrientationRawValue": image.imageOrientation.rawValue,
            "deviceOrientation": String(describing: XCUIDevice.shared.orientation),
            "deviceOrientationRawValue": XCUIDevice.shared.orientation.rawValue,
            "windowOrientation": bounds.width > bounds.height ? "landscape" : "portrait",
            "inputProfile": profile,
            "theme": theme,
            "keyboardAppearance": appearance,
            "keyboardStyle": requiresKeyboard ? style : "Not applicable",
            "companionAppearance": "Follows simulator system appearance",
            "terminalIsRemoteConnection": false,
            "keyboardVisible": requiresKeyboard
        ]
        if !applicationFrame.isNull && !applicationFrame.isInfinite {
            record["applicationElementFrame"] = rectangle(applicationFrame)
        }
        if requiresKeyboard && surface.exists && !surface.frame.isEmpty {
            record["keyboardSurface"] = rectangle(surface.frame)
            record["visibleKeyboardSurface"] = rectangle(surface.frame.intersection(bounds))
        }
        if toolbar.exists && toolbar.isHittable {
            record["toolbar"] = rectangle(toolbar.frame)
        }
        let editor = app.textViews["playground.editor"].firstMatch
        if editor.exists { record["editor"] = rectangle(editor.frame) }
        if name == "compact" {
            record["requestedOrientation"] = "landscapeLeft"
            record["compactFunctionKeyVisible"] = key("Fn", app: app).isHittable
        }
        captures.append(record)
        // Preserve each frame's own geometry even if a later optional menu
        // action fails before the complete manifest can be attached.
        if let data = try? JSONSerialization.data(withJSONObject: ["schemaVersion": 2, "capture": record], options: [.prettyPrinted, .sortedKeys]) {
            let geometry = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
            geometry.name = "capture-geometry-\(name)"
            geometry.lifetime = .keepAlways
            add(geometry)
        } else {
            XCTFail("Could not preserve geometry for \(name)")
        }
    }

    private func rectangle(_ frame: CGRect) -> [String: Double] {
        ["x": Double(frame.minX), "y": Double(frame.minY),
         "width": Double(frame.width), "height": Double(frame.height)]
    }
}
