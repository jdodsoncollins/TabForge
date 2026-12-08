import UIKit
import Testing
import KeyboardCore
@testable import ScriptKeyboard

@Suite @MainActor
struct KeyboardCompactLayoutTests {
    @Test(arguments: [
        CGSize(width: 568, height: 320), CGSize(width: 667, height: 375),
        CGSize(width: 852, height: 393), CGSize(width: 956, height: 440),
        CGSize(width: 951, height: 440), CGSize(width: 650, height: 500),
        CGSize(width: 1024, height: 440), CGSize(width: 1366, height: 375)
    ])
    func shortHostsRetainFourUsableTypingRows(_ host: CGSize) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        // These regular-height preferences must not grow a short host keyboard.
        preferences.settings.showNumberRow = true
        preferences.settings.showNavigationRow = true
        preferences.settings.keySize = .comfortable
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        layout(keyboard, in: host)

        #expect(keyboard.isCompactHeight)
        #expect(abs(keyboard.desiredHeight - 200) < 0.5)
        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        #expect(toolbar.isHidden)
        try assertFourRowsFit(keyboard)
        for name in ["q", "a", "z", "Tab", "Return", "Fn"] {
            _ = try button(name, in: keyboard)
        }
        #expect(!visibleKeys(in: keyboard).contains { ["key.1", "key.{", "key.Outdent"].contains($0.accessibilityIdentifier ?? "") })
    }

    @Test(arguments: [
        CGSize(width: 390, height: 844), CGSize(width: 669, height: 951),
        CGSize(width: 951, height: 669), CGSize(width: 768, height: 1024)
    ])
    func roomyHostKeepsFullHeightRequestWhenItsBoundsAreTemporarilyClipped(_ host: CGSize) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        keyboard.availableHostSize = host
        keyboard.frame = CGRect(x: 0, y: 0, width: host.width, height: 200)
        keyboard.layoutIfNeeded()
        #expect(keyboard.isCompactHeight)
        #expect(keyboard.desiredHeight > 200)
        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        #expect(toolbar.isHidden)
        let requestedHeight = keyboard.desiredHeight
        keyboard.frame.size.height = requestedHeight
        keyboard.layoutIfNeeded()
        #expect(!keyboard.isCompactHeight)
        #expect(keyboard.desiredHeight == requestedHeight)
        #expect(!toolbar.isHidden)
    }

    @Test(arguments: [160.0, 180, 200])
    func forcedShortBoundsKeepBothLayersInsideTheirHost(_ height: Double) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .full
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        keyboard.availableHostSize = CGSize(width: 320, height: 844)
        keyboard.frame = CGRect(x: 0, y: 0, width: 320, height: height)
        keyboard.layoutIfNeeded()
        #expect(keyboard.isCompactHeight)
        #expect(keyboard.desiredHeight > 200)
        for _ in 0..<2 {
            let keys = visibleKeys(in: keyboard)
            #expect(Set(keys.map { Int(($0.frame.midY * 10).rounded()) }).count == 4)
            for key in keys {
                #expect(key.frame.height >= 28 && key.frame.width >= 20)
                #expect(keyboard.bounds.contains(key.frame))
                #expect(!keys.contains { $0 !== key && $0.frame.intersects(key.frame) })
            }
            try tap("Fn", in: keyboard)
            keyboard.layoutIfNeeded()
        }
    }

    @Test func resizingAndUserOverridesUpdateHeightWithoutLosingText() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let document = MemoryDocument(text: "keep this")
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 834, height: 1194))
        #expect(!keyboard.isCompactHeight)
        layout(keyboard, in: CGSize(width: 834, height: 440))
        #expect(keyboard.isCompactHeight)
        #expect(abs(keyboard.desiredHeight - 200) < 0.5)
        layout(keyboard, in: CGSize(width: 834, height: 1194))
        #expect(!keyboard.isCompactHeight)

        preferences.settings.heightMode = .compact
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: 834, height: 1194))
        #expect(keyboard.isCompactHeight)
        #expect(abs(keyboard.desiredHeight - 200) < 0.5)
        preferences.settings.heightMode = .full
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: 834, height: 375))
        #expect(!keyboard.isCompactHeight)
        #expect(keyboard.desiredHeight > 200)
        #expect(document.text == "keep this")
    }

    @Test func functionLayerExposesEditingControlsAtTheSameHeight() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        let initialHeight = keyboard.desiredHeight
        try tap("Fn", in: keyboard)
        keyboard.layoutIfNeeded()
        #expect(keyboard.desiredHeight == initialHeight)
        try assertFourRowsFit(keyboard)
        for name in ["Ctrl", "Option", "Command", "Left", "Down", "Up", "Right", "Outdent", "Indent", "Delete line", "{", "}", "[", "]", "<", ">", "(", ")", "Esc", "Settings"] {
            let key = try button(name, in: keyboard)
            #expect(key.isAccessibilityElement)
            #expect(key.accessibilityLabel?.isEmpty == false)
            #expect(key.accessibilityTraits.contains(.keyboardKey))
        }
        #expect(!visibleKeys(in: keyboard).contains { $0.accessibilityIdentifier == "key.Tools" })
        let settings = try button("Settings", in: keyboard)
        #expect(settings.showsMenuAsPrimaryAction)
        #expect(settings.menu?.children.contains { $0.title == "Editing actions" } == true)
        #expect(settings.menu?.children.contains { $0.title == "Snippets" } == true)
        let functionKey = try button("Fn", in: keyboard)
        #expect(functionKey.accessibilityTraits.contains(.selected))
        #expect(functionKey.accessibilityValue?.isEmpty == false)
        try tap("Fn", in: keyboard)
        keyboard.layoutIfNeeded()
        #expect(keyboard.desiredHeight == initialHeight)
        try tap("q", in: keyboard)
        #expect(document.text == "q")
        let restoredFunctionKey = try button("Fn", in: keyboard)
        #expect(!restoredFunctionKey.accessibilityTraits.contains(.selected))
    }

    @Test func terminalControlLatchSurvivesReturningFromFunctionLayer() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        preferences.settings.compatibility = .terminal
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 852, height: 393))
        try tap("Fn", in: keyboard)
        let control = try button("Ctrl", in: keyboard)
        control.sendActions(for: .touchDown)
        control.sendActions(for: .touchUpInside)
        #expect(control.isSelected)
        #expect(control.accessibilityTraits.contains(.selected))
        #expect(control.accessibilityValue?.isEmpty == false)
        try tap("Fn", in: keyboard)
        try tap("c", in: keyboard)
        #expect(document.text == "\u{03}")
        try tap("c", in: keyboard)
        #expect(document.text == "\u{03}c")
        try tap("Fn", in: keyboard)
        let restoredControl = try button("Ctrl", in: keyboard)
        #expect(!restoredControl.isSelected)
    }

    @Test func functionPageWaitsForOverlappingLetterPressToFinish() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        let q = try button("q", in: keyboard)
        q.sendActions(for: .touchDown)
        try tap("Fn", in: keyboard)
        #expect(q.superview === keyboard)
        q.sendActions(for: .touchUpInside)
        #expect(document.text == "q")
        #expect(q.superview == nil)
        _ = try button("Settings", in: keyboard)
        #expect(abs(keyboard.desiredHeight - 200) < 0.5)
    }

    @Test func shiftAccessibilityActivationWorksAfterAHeldChordAndCapsLockHasAnAction() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        let shift = try button("Shift", in: keyboard)
        #expect(shift.accessibilityValue == "Off")
        #expect(!shift.accessibilityTraits.contains(.selected))
        shift.sendActions(for: .touchDown)
        #expect(shift.accessibilityValue == "On for next key")
        let q = try button("q", in: keyboard)
        q.sendActions(for: .touchDown)
        q.sendActions(for: .touchUpInside)
        shift.sendActions(for: .touchUpInside)
        #expect(document.text == "Q")
        let releasedShift = try button("Shift", in: keyboard)
        #expect(releasedShift.accessibilityValue == "Off")
        // Assistive activation can arrive without a physical touch-down event.
        releasedShift.sendActions(for: .touchUpInside)
        let activatedShift = try button("Shift", in: keyboard)
        #expect(activatedShift.accessibilityTraits.contains(.selected))
        #expect(activatedShift.accessibilityValue == "On for next key")
        let capsAction = try #require(activatedShift.accessibilityCustomActions?.first { $0.name == "Turn Caps Lock on" })
        let handler = try #require(capsAction.actionHandler)
        #expect(handler(capsAction))
        let capsKey = try button("Caps lock", in: keyboard)
        #expect(capsKey.accessibilityValue == "Caps lock")
        #expect(capsKey.accessibilityTraits.contains(.selected))
        #expect(capsKey.accessibilityCustomActions?.contains { $0.name == "Turn Caps Lock off" } == true)
    }

    @Test func previewsStayOutOfAccessibilityAndFocusFramesMatchExpandedHitAreas() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        preferences.settings.keyPreviews = true
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        let q = try button("q", in: keyboard)
        #expect(q.accessibilityFrame.width >= q.frame.width)
        #expect(q.accessibilityFrame.height >= q.frame.height)
        let gapPoint = CGPoint(x: q.frame.midX, y: q.frame.maxY + 1)
        #expect(keyboard.hitTest(gapPoint, with: nil) === q)
        #expect(q.point(inside: q.convert(gapPoint, from: keyboard), with: nil))
        q.sendActions(for: .touchDown)
        let preview = try #require(keyboard.subviews.compactMap { $0 as? UILabel }.first { $0.accessibilityElementsHidden })
        #expect(!preview.isAccessibilityElement && !preview.isUserInteractionEnabled)
        #expect(keyboard.accessibilityElements?.contains { ($0 as AnyObject) === preview } == false)
        #expect(q.subviews.allSatisfy { !$0.isAccessibilityElement })
        q.sendActions(for: .touchCancel)
        #expect(preview.superview == nil)
    }

    @Test func boldTextAndLargerTextUpdateExistingKeyLabels() async throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        keyboard.traitOverrides.legibilityWeight = .regular
        keyboard.traitOverrides.preferredContentSizeCategory = .large
        keyboard.updateTraitsIfNeeded()
        await Task.yield()
        let q = try button("q", in: keyboard)
        let legend = try #require(q.subviews.compactMap { $0 as? UILabel }.first { $0.text == "q" })
        let regularFont = try #require(legend.font)
        keyboard.traitOverrides.legibilityWeight = .bold
        keyboard.updateTraitsIfNeeded()
        await Task.yield()
        #expect(legend.font.fontName != regularFont.fontName)
        #expect(legend.font.fontDescriptor.symbolicTraits.contains(.traitBold))
        keyboard.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        keyboard.updateTraitsIfNeeded()
        await Task.yield()
        #expect(legend.font.pointSize > regularFont.pointSize)
        #expect(abs(keyboard.desiredHeight - 200) < 0.5)
        try assertFourRowsFit(keyboard)
    }

    @Test(arguments: KeyboardTheme.allCases)
    func selectedModifierLabelKeepsReadableContrast(_ theme: KeyboardTheme) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.heightMode = .compact
        preferences.settings.theme = theme
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        layout(keyboard, in: CGSize(width: 667, height: 375))
        try tap("Fn", in: keyboard)
        try tap("Ctrl", in: keyboard)
        let control = try button("Ctrl", in: keyboard)
        let legend = try #require(control.subviews.compactMap { $0 as? UILabel }.first { $0.text == "Ctrl" })
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: theme.usesDarkPalette ? .dark : style)
            let background = try #require(control.backgroundColor)
            let underlying = try #require(keyboard.backgroundColor)
            let foreground = try #require(legend.textColor)
            #expect(contrast(foreground, over: background, backing: underlying, traits: traits) >= 4.5)
        }
    }

    @Test func wideButShortHostsSkipTheAutomaticNumberRow() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let short = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        // A closed Duo's outer display: wide enough for the wide-phone layout.
        layout(short, in: CGSize(width: 466, height: 678))
        #expect(!short.isCompactHeight)
        #expect(!visibleKeys(in: short).contains { $0.accessibilityIdentifier == "key.1" })
        #expect(try button("q", in: short).subviews.compactMap { ($0 as? UILabel)?.text }.contains("1"))
        let tall = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        layout(tall, in: CGSize(width: 466, height: 1000))
        _ = try button("1", in: tall)
        #expect(try !button("q", in: tall).subviews.compactMap { ($0 as? UILabel)?.text }.contains("1"))
        #expect(tall.desiredHeight > short.desiredHeight)
        let shortRow = try button("q", in: short).frame.height
        let tallRow = try button("q", in: tall).frame.height
        #expect(shortRow >= 40 && shortRow < tallRow)
    }

    /// A closed Duo is as wide as the largest iPhones, where the system
    /// keyboard's rows are 56 pt apart. Everyday matches that there; the Code
    /// style, with a row more and a toolbar, keeps its tighter rows.
    @Test func everydayRowsOnShortScreensAreSpacedLikeTheSystemKeyboard() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        func pitch(_ style: KeyboardStyle, in host: CGSize) throws -> CGFloat {
            preferences.settings.style = style
            let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
            layout(keyboard, in: host)
            #expect(!keyboard.isCompactHeight)
            let keys = visibleKeys(in: keyboard)
            #expect(keys.allSatisfy { keyboard.bounds.contains($0.frame) })
            return try button("a", in: keyboard).frame.minY - button("q", in: keyboard).frame.minY
        }
        let closedDuo = CGSize(width: 466, height: 678), smallPhone = CGSize(width: 375, height: 667)
        #expect(try abs(pitch(.everyday, in: closedDuo) - 56) < 0.5)
        #expect(try abs(pitch(.code, in: closedDuo) - 48) < 0.5)
        // A narrow short screen gets the system keyboard's 54 pt there.
        #expect(try abs(pitch(.everyday, in: smallPhone) - 54) < 0.5)
        #expect(try abs(pitch(.code, in: smallPhone) - 48) < 0.5)
        // Taller screens are unchanged: both styles use the chosen key size.
        #expect(try abs(pitch(.everyday, in: CGSize(width: 393, height: 852)) - 54) < 0.5)
        #expect(try abs(pitch(.code, in: CGSize(width: 393, height: 852)) - 54) < 0.5)
    }

    @Test func holdingATopRowLetterTypesItsHintedDigit() async throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.haptics = false
        preferences.settings.keyClicks = false
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 390, height: 844))
        let q = try button("q", in: keyboard)
        q.sendActions(for: .touchDown)
        try await Task.sleep(for: .milliseconds(700))
        #expect(keyboard.subviews.contains { $0.accessibilityIdentifier == "keyboard.alternates" })
        q.sendActions(for: .touchUpInside)
        #expect(document.text == "1")
        #expect(!keyboard.subviews.contains { $0.accessibilityIdentifier == "keyboard.alternates" })
        try tap("q", in: keyboard)
        #expect(document.text == "1q")
        #expect(q.accessibilityCustomActions?.map(\.name) == ["Type 1"])
    }

    @Test func compactSymbolRowHasAnOperatorPage() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 375, height: 667))
        #expect(!keyboard.isCompactHeight)
        _ = try button("{", in: keyboard)
        try tap("symbolPage", in: keyboard)
        keyboard.layoutIfNeeded()
        for name in ["=", "\"", "'", ";", ":", "/", "-", "_"] { _ = try button(name, in: keyboard) }
        #expect(!visibleKeys(in: keyboard).contains { $0.accessibilityIdentifier == "key.{" })
        let equals = try button("=", in: keyboard)
        let row = visibleKeys(in: keyboard).filter { abs($0.frame.midY - equals.frame.midY) < 1 }
        #expect(row.count == 11)
        #expect(row.allSatisfy { $0.frame.width >= 24 })
        try tap(";", in: keyboard)
        #expect(document.text == ";")
        try tap("symbolPage", in: keyboard)
        _ = try button("{", in: keyboard)
    }

    @Test func sentenceCapitalsAndDoubleSpacePeriodFollowTheHost() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let document = MemoryDocument()
        document.capitalizesSentences = true
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 390, height: 844))
        keyboard.hostContextDidChange()
        try tap("H", in: keyboard)
        try tap("i", in: keyboard)
        try tap("space", in: keyboard)
        try tap("space", in: keyboard)
        #expect(document.text == "Hi. ")
        try tap("O", in: keyboard)
        #expect(document.text == "Hi. O")

        let (codePreferences, codeSuite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: codeSuite) }
        let code = MemoryDocument()
        let literal = CodingKeyboardView(document: code, preferences: codePreferences)
        layout(literal, in: CGSize(width: 390, height: 844))
        literal.hostContextDidChange()
        try tap("h", in: literal)
        try tap("space", in: literal)
        try tap("space", in: literal)
        #expect(code.text == "h  ")
    }

    @Test func comingBackFromNumbersKeepsTheSentenceCapital() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let document = MemoryDocument()
        document.capitalizesSentences = true
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 390, height: 844))
        keyboard.hostContextDidChange()
        try tap("I", in: keyboard)
        try tap("space", in: keyboard)
        // A sentence that ends on the numbers page: the capital for the next
        // one can only be shown once the letters are back.
        try tap("123", in: keyboard)
        try tap("5", in: keyboard)
        try tap(".", in: keyboard)
        try tap("space", in: keyboard)
        try tap("ABC", in: keyboard)
        try tap("T", in: keyboard)
        try tap("o", in: keyboard)
        #expect(document.text == "I 5. To")

        // A number in the middle of a sentence brings no capital with it.
        try tap("space", in: keyboard)
        try tap("123", in: keyboard)
        try tap("5", in: keyboard)
        try tap("space", in: keyboard)
        try tap("ABC", in: keyboard)
        try tap("o", in: keyboard)
        #expect(document.text == "I 5. To 5 o")
    }

    @Test func returnKeyShowsTheHostTitle() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let document = MemoryDocument()
        document.returnKeyLabel = "Send"
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: 390, height: 844))
        let send = try button("Return", in: keyboard)
        #expect(send.accessibilityLabel == "Send")
        // Like the system keyboard, an action title fills the key.
        #expect(send.backgroundColor == .systemBlue)
        // A field that enables its return key automatically keeps it grey,
        // like Apple's, until it has text.
        document.returnKeyRequiresText = true
        keyboard.refreshContext()
        #expect(send.backgroundColor != .systemBlue)
        #expect(send.superview === keyboard)
        try tap("h", in: keyboard)
        #expect(send.backgroundColor == .systemBlue)
        try tap("Delete", in: keyboard)
        #expect(document.text.isEmpty)
        #expect(send.backgroundColor != .systemBlue)
        document.returnKeyRequiresText = false
        document.returnKeyLabel = "Next"
        keyboard.refreshContext()
        #expect(try button("Return", in: keyboard).backgroundColor != .systemBlue)
        document.returnKeyLabel = nil
        keyboard.refreshContext()
        let plain = try button("Return", in: keyboard)
        #expect(plain.accessibilityLabel == "Return")
        #expect(plain.backgroundColor != .systemBlue)
    }

    @Test(arguments: [375.0, 440, 1024])
    func chosenToolbarKeysAppearInOrder(_ width: Double) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.toolbarKeys = [.escape, .tab, .control, .pipe, .left, .right]
        let document = MemoryDocument()
        let keyboard = CodingKeyboardView(document: document, preferences: preferences)
        layout(keyboard, in: CGSize(width: width, height: 1000))
        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        let controls = toolbar.subviews.compactMap { $0 as? UIButton }.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
        #expect(controls.map(\.accessibilityIdentifier) == ["keyboard.escape", "keyboard.toolbar.tab", "keyboard.modifier.control",
            "keyboard.toolbar.pipe", "keyboard.arrow.left", "keyboard.arrow.right", "keyboard.quickSettings"])
        let pipe = try #require(controls.first { $0.accessibilityIdentifier == "keyboard.toolbar.pipe" })
        pipe.sendActions(for: .touchDown); pipe.sendActions(for: .touchUpInside)
        #expect(document.text == "|")
    }

    @Test func globeFollowsIOSInPortraitPhonesAndStaysOnWiderLayouts() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        func hasGlobe() -> Bool { visibleKeys(in: keyboard).contains { $0.accessibilityIdentifier == "key.Next keyboard" } }
        // A portrait phone where iOS draws its own globe below the keyboard.
        keyboard.needsGlobe = false
        layout(keyboard, in: CGSize(width: 390, height: 844))
        #expect(!hasGlobe())
        // Rotating or unfolding can make iOS ask for one; the extension
        // reports that on its next layout pass.
        keyboard.needsGlobe = true
        keyboard.layoutIfNeeded()
        #expect(hasGlobe())
        keyboard.needsGlobe = false
        keyboard.layoutIfNeeded()
        #expect(!hasGlobe())
        // Wider layouts keep TabForge's globe even when iOS has its own, which
        // some orientations and Duo postures leave hard to find: a phone in
        // landscape, a closed Duo on its side, an open Duo, and an iPad. A closed
        // Duo's short outer display shows no iOS globe, so it keeps TabForge's
        // even if insets narrow it to the phone layout.
        for host in [CGSize(width: 852, height: 393), CGSize(width: 951, height: 669),
                     CGSize(width: 669, height: 951), CGSize(width: 1194, height: 834),
                     CGSize(width: 466, height: 678), CGSize(width: 440, height: 678)] {
            layout(keyboard, in: host)
            #expect(hasGlobe(), Comment(rawValue: "\(host)"))
        }
        // The extension may learn nothing about its host. A closed Duo's
        // keyboard is wider than any phone in portrait, though its insets
        // (452 of 466 pt usable) keep the phone layout; the widest phone in
        // portrait still leaves the globe to iOS.
        keyboard.availableHostSize = nil
        for (width, globe) in [(CGFloat(452), true), (466, true), (440, false), (390, false)] {
            keyboard.frame = CGRect(x: 0, y: 0, width: width, height: keyboard.desiredHeight)
            keyboard.layoutIfNeeded()
            #expect(hasGlobe() == globe, Comment(rawValue: "\(width) pt with no host size"))
        }
        // Other pages keep it too.
        layout(keyboard, in: CGSize(width: 852, height: 393))
        try tap("123", in: keyboard)
        #expect(hasGlobe())
        try tap("ABC", in: keyboard)
        try tap("Fn", in: keyboard)
        #expect(hasGlobe())
        // That globe sits beside the Fn layer's Settings key, so its menu leaves
        // out Next keyboard and a short screen keeps the quick settings in view.
        let settings = try button("Settings", in: keyboard)
        #expect(settings.menu?.children.first?.title == "Editing actions")
        #expect(settings.menu?.children.contains { $0.title == "Keyboard height" } == true)
    }

    @Test func globeSwitchesOnceEvenWithAPendingModifier() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        // The toolbar holds ten keys, so the globe takes the place of Dictate.
        preferences.settings.toolbarKeys = ToolbarKey.defaults.filter { $0 != .dictate } + [.nextKeyboard]
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        keyboard.hasFullAccess = true
        var switches = 0
        var forwarded = 0
        keyboard.onNextKeyboard = { switches += 1 }
        // The extension hands real touches to iOS's input-mode handler. An
        // activation without a touch, such as from assistive technology, switches here.
        keyboard.onInputModeEvent = { _, _ in forwarded += 1 }
        layout(keyboard, in: CGSize(width: 834, height: 1194))
        try tap("Next keyboard", in: keyboard)
        #expect(switches == 1 && forwarded == 0)

        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        let controls = toolbar.subviews.compactMap { $0 as? UIButton }.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
        // The optional toolbar globe sits beside the gear.
        #expect(controls.suffix(2).map(\.accessibilityIdentifier) == ["keyboard.toolbar.nextKeyboard", "keyboard.quickSettings"])
        let control = try #require(controls.first { $0.accessibilityIdentifier == "keyboard.modifier.control" })
        control.sendActions(for: .touchDown); control.sendActions(for: .touchUpInside)
        #expect(control.isSelected)
        // A latched modifier never turns the globe into an unavailable shortcut.
        let globe = try #require(controls.first { $0.accessibilityIdentifier == "keyboard.toolbar.nextKeyboard" })
        #expect(globe.accessibilityLabel == "Next keyboard")
        globe.sendActions(for: .touchDown); globe.sendActions(for: .touchUpInside)
        #expect(switches == 2)
        try tap("Next keyboard", in: keyboard)
        #expect(switches == 3 && forwarded == 0)
        let status = try #require(toolbar.subviews.first { $0.accessibilityIdentifier == "keyboard.status" })
        #expect(status.isHidden)

        // Next keyboard is also the gear menu's first item, and with Full
        // Access Dictate, which this toolbar has no button for, follows it.
        let gear = try #require(controls.last)
        let first = try #require(gear.menu?.children.first as? UIMenu)
        #expect(first.options.contains(.displayInline))
        #expect(first.children.map(\.title) == ["Next keyboard", "Dictate"])
    }

    @Test(arguments: [375.0, 402, 466, 834])
    func dictateIsOneTapAwayInTheToolbarAndLeavesTheGearMenu(_ width: Double) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        // Dictate is offered only with Full Access.
        keyboard.hasFullAccess = true
        var dictations = 0
        keyboard.onDictate = { dictations += 1 }
        layout(keyboard, in: CGSize(width: width, height: 900))
        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        func controls() -> [UIButton] {
            toolbar.subviews.compactMap { $0 as? UIButton }.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
        }
        func quick() throws -> [String] {
            let gear = try #require(controls().last)
            return try #require(gear.menu?.children.first as? UIMenu).children.map(\.title)
        }
        // By default Dictate is the last key, beside the gear.
        #expect(controls().suffix(2).map(\.accessibilityIdentifier) == ["keyboard.toolbar.dictate", "keyboard.quickSettings"])
        let dictate = try #require(controls().first { $0.accessibilityIdentifier == "keyboard.toolbar.dictate" })
        #expect(dictate.accessibilityLabel == "Dictate" && dictate.accessibilityTraits.contains(.keyboardKey))
        #expect(dictate.frame.width >= 30 && dictate.frame.height == 44)
        // A latched modifier is not spent on it, and one tap starts dictation.
        let control = try #require(controls().first { $0.accessibilityIdentifier == "keyboard.modifier.control" })
        control.sendActions(for: .touchDown); control.sendActions(for: .touchUpInside)
        dictate.sendActions(for: .touchDown); dictate.sendActions(for: .touchUpInside)
        #expect(dictations == 1 && control.isSelected)
        // A touch that leaves the key starts nothing.
        dictate.sendActions(for: .touchDown); dictate.sendActions(for: .touchUpOutside)
        #expect(dictations == 1)
        // With the button in view, the gear menu does not repeat it.
        #expect(try quick() == ["Next keyboard"])
        // Turned off in Toolbar keys, it returns to the gear menu.
        preferences.settings.toolbarKeys = ToolbarKey.defaults.filter { $0 != .dictate }
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: width, height: 900))
        #expect(!controls().contains { $0.accessibilityIdentifier == "keyboard.toolbar.dictate" })
        #expect(try quick() == ["Next keyboard", "Dictate"])
        // Restoring the default toolbar brings the button back.
        preferences.settings.toolbarKeys = ToolbarKey.defaults
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: width, height: 900))
        #expect(controls().suffix(2).map(\.accessibilityIdentifier) == ["keyboard.toolbar.dictate", "keyboard.quickSettings"])
        #expect(try quick() == ["Next keyboard"])
    }

    @Test func theEverydayBarKeepsItsDictateButtonAndThePlaygroundExplainsTheToolbarOne() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.style = .everyday
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        keyboard.hasFullAccess = true
        layout(keyboard, in: CGSize(width: 402, height: 874))
        // Everyday has no toolbar: with Full Access its bar has the Dictate
        // button, so its gear menu does not repeat it either.
        let bar = try #require(keyboard.subviews.compactMap { $0 as? SuggestionBar }.first)
        #expect(!bar.isHidden && !bar.dictateButton.isHidden && !bar.menuButton.isHidden)
        #expect(try #require(bar.menuButton.menu?.children.first as? UIMenu).children.map(\.title) == ["Next keyboard"])
        // The Playground cannot dictate into itself. Its toolbar still shows
        // the key, so the row looks like the keyboard's, and says where to go.
        let (other, otherSuite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: otherSuite) }
        let preview = CodingKeyboardView(document: MemoryDocument(), preferences: other)
        preview.isPreview = true
        var dictations = 0
        preview.onDictate = { dictations += 1 }
        layout(preview, in: CGSize(width: 402, height: 874))
        let toolbar = try #require(preview.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        let dictate = try #require(toolbar.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar.dictate" } as? UIButton)
        #expect(!dictate.isHidden)
        dictate.sendActions(for: .touchDown); dictate.sendActions(for: .touchUpInside)
        #expect(dictations == 0)
        let status = try #require(toolbar.subviews.first { $0.accessibilityIdentifier == "keyboard.status" } as? UILabel)
        #expect(!status.isHidden && status.text?.contains("Voice in the playground") == true)
        #expect(status.text?.contains("Full Access") == true)
    }

    @Test(arguments: [KeyboardStyle.code, .everyday])
    func withoutFullAccessNothingOffersDictateAndTheGearMenuEndsWithTheReason(_ style: KeyboardStyle) throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        preferences.settings.style = style
        // Even a row the person put Dictate in.
        preferences.settings.toolbarKeys = [.escape, .tab, .dictate, .left, .right]
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        var dictations = 0
        keyboard.onDictate = { dictations += 1 }
        let host = CGSize(width: 402, height: 874)
        layout(keyboard, in: host)
        let toolbar = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.toolbar" })
        let bar = try #require(keyboard.subviews.compactMap { $0 as? SuggestionBar }.first)
        let gear = try #require(toolbar.subviews.first { $0.accessibilityIdentifier == "keyboard.quickSettings" } as? UIButton)
        func dictateButtons() -> [UIButton] {
            let inToolbar = toolbar.isHidden ? [] : toolbar.subviews.compactMap { $0 as? UIButton }
                .filter { $0.accessibilityIdentifier == "keyboard.toolbar.dictate" && !$0.isHidden }
            return inToolbar + (bar.isHidden || bar.dictateButton.isHidden ? [] : [bar.dictateButton])
        }
        func quick() throws -> [String] { try #require(gear.menu?.children.first as? UIMenu).children.map(\.title) }
        func ending() throws -> [UIAction] { try #require(gear.menu?.children.last as? UIMenu).children.compactMap { $0 as? UIAction } }
        func shortcuts() throws -> [String] {
            (try button("m", in: keyboard).accessibilityCustomActions ?? []).map(\.name).filter { $0.hasPrefix("Shortcut: ") }
        }
        func status() throws -> UILabel {
            try #require(([keyboard] + keyboard.subviews + toolbar.subviews).first { $0.accessibilityIdentifier == "keyboard.status" } as? UILabel)
        }

        // Full Access is off: no key, no button in the bar, no menu entry and
        // no pull-down shortcut, so nothing is left that could do nothing.
        #expect(dictateButtons().isEmpty)
        #expect(try quick() == ["Next keyboard"])
        #expect(try shortcuts().isEmpty)
        // The end of the list says why, and a tap says how to turn it on.
        let note = try #require(try ending().first)
        #expect(try ending().count == 1 && note.title == "Dictate needs Full Access")
        #expect(note.subtitle?.contains("hidden while Full Access is off") == true)
        let trigger = UIButton()
        trigger.addAction(note, for: .primaryActionTriggered)
        trigger.sendActions(for: .primaryActionTriggered)
        #expect(try !status().isHidden && status().text?.contains("Allow Full Access") == true)
        // A shortcut that still reached Dictate would get the same answer.
        try status().isHidden = true
        keyboard.startDictation()
        #expect(dictations == 0)
        #expect(try !status().isHidden && status().text?.contains("Allow Full Access") == true)
        // The stored row is untouched.
        #expect(preferences.settings.toolbarKeys == [.escape, .tab, .dictate, .left, .right])

        // Allowing Full Access brings all of it back and drops the note.
        keyboard.hasFullAccess = true
        layout(keyboard, in: host)
        #expect(dictateButtons().count == 1)
        #expect(try quick() == ["Next keyboard"])
        #expect(try shortcuts() == ["Shortcut: Dictate"])
        #expect(try !ending().contains { $0.title == "Dictate needs Full Access" })
        let dictate = try #require(dictateButtons().first)
        dictate.sendActions(for: .touchDown); dictate.sendActions(for: .touchUpInside)
        #expect(dictations == 1)

        // Turning it off again hides it again.
        keyboard.hasFullAccess = false
        layout(keyboard, in: host)
        #expect(dictateButtons().isEmpty)
        #expect(try shortcuts().isEmpty)
        #expect(try ending().map(\.title) == ["Dictate needs Full Access"])
    }

    @Test func crowdedBottomRowsKeepTargetsWideAndMessagesLeaveLettersVisible() throws {
        let (preferences, suite) = try store()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keyboard = CodingKeyboardView(document: MemoryDocument(), preferences: preferences)
        keyboard.needsGlobe = false
        func bottomRow() -> [UIButton] {
            let keys = visibleKeys(in: keyboard)
            let lowest = keys.map(\.frame.minY).max() ?? 0
            return keys.filter { $0.frame.minY == lowest }
        }
        // A host giving a closed Duo its full 466 pt gets the wide-phone layout
        // and the globe; the toolbar's arrows replace the bottom row's.
        layout(keyboard, in: CGSize(width: 466, height: 678))
        var row = bottomRow()
        #expect(row.contains { $0.accessibilityIdentifier == "key.Next keyboard" })
        #expect(!row.contains { $0.accessibilityIdentifier == "key.Left" })
        #expect(row.allSatisfy { $0.frame.width >= 34 }, Comment(rawValue: "\(row.map(\.frame.width))"))
        // Without both arrows in the toolbar, the bottom row keeps them.
        preferences.settings.toolbarKeys = [.escape, .control, .left]
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: 466, height: 678))
        row = bottomRow()
        #expect(row.contains { $0.accessibilityIdentifier == "key.Left" } && row.contains { $0.accessibilityIdentifier == "key.Right" })
        // Wider layouts keep them as well.
        preferences.settings.toolbarKeys = ToolbarKey.defaults
        keyboard.applySettings()
        layout(keyboard, in: CGSize(width: 669, height: 951))
        #expect(bottomRow().contains { $0.accessibilityIdentifier == "key.Left" })

        // Without the toolbar, a message covers the space bar, not the letters.
        layout(keyboard, in: CGSize(width: 852, height: 393))
        #expect(keyboard.isCompactHeight)
        keyboard.showStatus("Host limits cursor movement")
        keyboard.setNeedsLayout()
        keyboard.layoutIfNeeded()
        let status = try #require(keyboard.subviews.first { $0.accessibilityIdentifier == "keyboard.status" })
        let space = try button("space", in: keyboard)
        #expect(!status.isHidden && !status.isUserInteractionEnabled && status.frame.width >= 240)
        #expect(status.frame.contains(CGPoint(x: space.frame.midX, y: space.frame.midY)))
        for letter in ["q", "a", "z", "p"] { #expect(try !status.frame.intersects(button(letter, in: keyboard).frame), Comment(rawValue: letter)) }
        // A narrow compact keyboard widens it past the space bar, inside the row.
        layout(keyboard, in: CGSize(width: 390, height: 470))
        #expect(keyboard.isCompactHeight)
        keyboard.showStatus("Host limits cursor movement")
        keyboard.setNeedsLayout()
        keyboard.layoutIfNeeded()
        #expect(status.frame.width >= 240 && status.frame.minX >= 0 && status.frame.maxX <= keyboard.bounds.width)
        #expect(try !status.frame.intersects(button("q", in: keyboard).frame))
    }

    private func store() throws -> (PreferencesStore, String) {
        let suite = "TabForge.CompactLayoutTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (PreferencesStore(local: defaults), suite)
    }

    private func layout(_ keyboard: CodingKeyboardView, in host: CGSize) {
        keyboard.availableHostSize = host
        keyboard.frame = CGRect(x: 0, y: 0, width: host.width, height: keyboard.desiredHeight)
        keyboard.layoutIfNeeded()
        keyboard.frame.size.height = keyboard.desiredHeight
        keyboard.layoutIfNeeded()
    }

    private func visibleKeys(in keyboard: CodingKeyboardView) -> [UIButton] {
        keyboard.subviews.compactMap { $0 as? UIButton }
            .filter { !$0.isHidden && $0.accessibilityIdentifier?.hasPrefix("key.") == true }
    }

    private func button(_ name: String, in keyboard: CodingKeyboardView) throws -> UIButton {
        try #require(visibleKeys(in: keyboard).first { $0.accessibilityIdentifier == "key.\(name)" })
    }

    private func tap(_ name: String, in keyboard: CodingKeyboardView) throws {
        let key = try button(name, in: keyboard)
        key.sendActions(for: .touchDown)
        key.sendActions(for: .touchUpInside)
    }

    private func assertFourRowsFit(_ keyboard: CodingKeyboardView) throws {
        let keys = visibleKeys(in: keyboard)
        #expect(!keys.isEmpty)
        #expect(Set(keys.map { Int(($0.frame.midY * 10).rounded()) }).count == 4)
        for key in keys {
            #expect(key.frame.height >= 44)
            #expect(key.frame.width >= 20)
            #expect(keyboard.bounds.contains(key.frame))
            #expect(!keys.contains { $0 !== key && $0.frame.intersects(key.frame) })
            #expect(!key.isExclusiveTouch)
        }
    }

    private func contrast(_ text: UIColor, over fill: UIColor, backing: UIColor, traits: UITraitCollection) -> Double {
        func components(_ color: UIColor) -> (Double, Double, Double, Double) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            return (Double(r), Double(g), Double(b), Double(a))
        }
        let fg = components(text), bg = components(fill), base = components(backing)
        func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let first = luminance(fg.0, fg.1, fg.2)
        let second = luminance(bg.0 * bg.3 + base.0 * (1 - bg.3), bg.1 * bg.3 + base.1 * (1 - bg.3), bg.2 * bg.3 + base.2 * (1 - bg.3))
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}
