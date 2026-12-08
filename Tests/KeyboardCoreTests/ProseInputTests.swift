import Foundation
import Testing
@testable import KeyboardCore

struct ProseInputTests {
    @Test(arguments: [
        (nil, true), ("", true), ("Hello.", false), ("Hello. ", true), ("Why?  ", true),
        ("Wow! ", true), ("line\n", true), ("word ", false), ("e.g ", false), ("3.5", false), ("\n  ", true)
    ] as [(String?, Bool)])
    func sentenceStarts(_ before: String?, _ expected: Bool) {
        #expect(ProseInputPolicy.startsSentence(before: before) == expected)
    }

    @Test(arguments: [
        ("word ", true), ("42 ", true), ("word", false), ("word. ", false), ("  ", false), (" ", false), (nil, false)
    ] as [(String?, Bool)])
    func doubleSpacePeriod(_ before: String?, _ expected: Bool) {
        #expect(ProseInputPolicy.doubleSpaceMakesPeriod(before: before) == expected)
    }

    @Test func heldKeysOfferHintedDigitsAndOperators() {
        #expect(KeyAlternates.alternates(for: "q") == ["1"])
        #expect(KeyAlternates.alternates(for: "P") == ["0"])
        #expect(KeyAlternates.alternates(for: "=").first == "==")
        #expect(KeyAlternates.alternates(for: ".").first == ",")
        #expect(KeyAlternates.alternates(for: "{").isEmpty)
        #expect(KeyAlternates.alternates(for: "x").isEmpty)
    }

    @Test func heldLettersOfferAccentsAfterAnyDigit() {
        #expect(KeyAlternates.alternates(for: "a").first == "à")
        #expect(KeyAlternates.alternates(for: "e").prefix(2) == ["3", "é"])
        #expect(KeyAlternates.alternates(for: "E").prefix(2) == ["3", "É"])
        #expect(KeyAlternates.alternates(for: "n") == ["ñ", "ń"])
        #expect(KeyAlternates.alternates(for: "S").contains("ß"))
        for letter in "abcdefghijklmnopqrstuvwxyz" {
            #expect(KeyAlternates.alternates(for: String(letter)).count <= KeyAlternates.maximumCount)
        }
    }

    @Test func toolbarKeysKeepTheirFixedOrderAndOlderRecordsKeepDefaults() throws {
        var settings = KeyboardSettings()
        #expect(settings.toolbarKeys == ToolbarKey.defaults)
        settings.toolbarKeys = [.right, .tab, .escape]
        #expect(settings.toolbarKeys == [.escape, .tab, .right])
        let data = try JSONEncoder().encode(settings)
        var record = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        record["selectedToolbarKeys"] = ["escape", "futureKey", "pipe"]
        let future = try JSONDecoder().decode(KeyboardSettings.self, from: JSONSerialization.data(withJSONObject: record))
        #expect(future.toolbarKeys == [.escape, .pipe])
        record.removeValue(forKey: "selectedToolbarKeys")
        let older = try JSONDecoder().decode(KeyboardSettings.self, from: JSONSerialization.data(withJSONObject: record))
        #expect(older.toolbarKeys == ToolbarKey.defaults)
        #expect(older.autoCapitalize && older.periodShortcut && older.tipsShown == 0)
        #expect(ToolbarKey.defaults.count <= ToolbarKey.maximumCount)
    }

    @Test func dictateIsInTheDefaultToolbarBesideTheGear() throws {
        // The toolbar draws the gear after its keys, so the last key sits beside it.
        #expect(ToolbarKey.defaults.last == .dictate)
        #expect(KeyboardSettings().toolbarKeys.contains(.dictate))
        // A record that never chose its keys has none stored and gets Dictate.
        let stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(KeyboardSettings())) as? [String: Any])
        #expect(stored["selectedToolbarKeys"] == nil)
        // A row the person chose stays as chosen, with or without Dictate.
        var settings = KeyboardSettings()
        settings.toolbarKeys = ToolbarKey.defaults.filter { $0 != .dictate }
        let kept = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(!kept.toolbarKeys.contains(.dictate) && kept.toolbarKeys.count == 9)
        settings.toolbarKeys = ToolbarKey.defaults
        #expect(settings == KeyboardSettings())
    }

    @Test func aNarrowToolbarLeavesTheDefaultDictateKeyToTheGearMenu() {
        // A 375 pt phone gives the toolbar 363 pt: eleven targets of 33 pt.
        #expect(ToolbarKey.shown(ToolbarKey.defaults, width: 363, offersDictate: true) == ToolbarKey.defaults)
        // 320 pt (Display Zoom, Slide Over) gives 308 pt: 28 pt each with
        // Dictate, 30.8 pt without it.
        let narrow = ToolbarKey.shown(ToolbarKey.defaults, width: 308, offersDictate: true)
        #expect(narrow == ToolbarKey.defaults.filter { $0 != .dictate })
        #expect(308 / Double(narrow.count + 1) >= ToolbarKey.minimumDefaultKeyWidth)
        // The width where the eleventh target first fits.
        #expect(ToolbarKey.shown(ToolbarKey.defaults, width: 329.9, offersDictate: true).count == 9)
        #expect(ToolbarKey.shown(ToolbarKey.defaults, width: 330, offersDictate: true).count == 10)
        // A row the person chose is shown as chosen, however narrow.
        let chosen: [ToolbarKey] = [.escape, .tab, .control, .option, .command, .deleteLine, .left, .right, .nextKeyboard, .dictate]
        #expect(ToolbarKey.shown(chosen, width: 308, offersDictate: true) == chosen)
        // Never more than the toolbar holds.
        #expect(ToolbarKey.shown(ToolbarKey.allCases, width: 1000, offersDictate: true).count == ToolbarKey.maximumCount)
        #expect(ToolbarKey.shown([], width: 0, offersDictate: true).isEmpty)
    }

    @Test func aKeyboardWithoutFullAccessShowsNoDictateKeyInAnyRow() {
        // Without Full Access the keyboard cannot record and may not be able
        // to open the app, so the key is not drawn: not in the default row,
        // however wide, and not in a row the person put it in.
        let plain = ToolbarKey.defaults.filter { $0 != .dictate }
        for width in [308.0, 363, 822, 1354] {
            #expect(ToolbarKey.shown(ToolbarKey.defaults, width: width, offersDictate: false) == plain)
        }
        let chosen: [ToolbarKey] = [.escape, .tab, .left, .right, .dictate, .paste]
        #expect(ToolbarKey.shown(chosen, width: 363, offersDictate: false) == [.escape, .tab, .left, .right, .paste])
        #expect(ToolbarKey.shown(chosen, width: 363, offersDictate: true) == chosen)
        // The stored choice is untouched, so the key returns with Full Access.
        var settings = KeyboardSettings()
        settings.toolbarKeys = chosen
        _ = ToolbarKey.shown(settings.toolbarKeys, width: 363, offersDictate: false)
        #expect(settings.toolbarKeys == chosen)
        #expect(ToolbarKey.shown(ToolbarKey.allCases, width: 1000, offersDictate: false).count <= ToolbarKey.maximumCount)
    }

    @Test func toolbarGlobeIsOptionalAndSitsNextToSettings() throws {
        // The bottom row already has a globe; the toolbar's is an extra choice.
        #expect(!ToolbarKey.defaults.contains(.nextKeyboard))
        var settings = KeyboardSettings()
        // The default row is full, so the globe takes a key's place: here
        // Dictate's, which the gear menu then offers.
        let withoutDictate = ToolbarKey.defaults.filter { $0 != .dictate }
        settings.toolbarKeys = [.nextKeyboard] + withoutDictate
        // The toolbar draws the gear after these, so the globe sits beside it.
        #expect(settings.toolbarKeys == withoutDictate + [.nextKeyboard])
        #expect(settings.toolbarKeys.count <= ToolbarKey.maximumCount)
        let decoded = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.toolbarKeys.last == .nextKeyboard)
        #expect(ToolbarKey.nextKeyboard.text == nil)
    }
}
