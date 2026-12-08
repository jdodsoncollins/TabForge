import Foundation
import Testing
@testable import KeyboardCore

struct UserVocabularyTests {
    @Test func cleansTermsAndIgnoresCaseDuplicates() {
        var vocabulary = UserVocabulary(["  GitHub ", "github", "Next.js", "two   words", "", "bad\u{200B}word", "tab\tbed"])
        #expect(vocabulary.terms == ["GitHub", "Next.js", "two words", "tab bed"])
        #expect(vocabulary.contains("GITHUB") && !vocabulary.contains("gitlab"))
        #expect(vocabulary.preferredCasing(for: "github") == "GitHub")
        #expect(vocabulary.preferredCasing(for: "Github") == nil)
        #expect(vocabulary.preferredCasing(for: "next.js") == "Next.js")
        #expect(vocabulary.lexiconWords == ["GitHub"])
        let removed = vocabulary.remove("GITHUB"), removedAgain = vocabulary.remove("github")
        #expect(removed && !removedAgain && !vocabulary.contains("github"))
        #expect(UserVocabulary.cleaned(String(repeating: "a", count: 65)) == nil)
        #expect(UserVocabulary.cleaned("e\u{301}") == "é")
    }

    @Test func listIsBoundedAndStarterListIsUsable() {
        var vocabulary = UserVocabulary((0..<600).map { "term\($0)" })
        #expect(vocabulary.terms.count == UserVocabulary.maximumTerms)
        let added = vocabulary.add("one more")
        #expect(!added)
        let starter = UserVocabulary.starter
        #expect(starter.terms.count > 150)
        #expect(starter.preferredCasing(for: "github") == "GitHub" && starter.preferredCasing(for: "ios") == "iOS")
        // Ordinary English words must not be recapitalized by the starter list.
        for word in ["swift", "rust", "go", "react", "flask", "next", "angular", "spring", "ruby", "java"] {
            #expect(starter.preferredCasing(for: word) == nil, "\(word)")
        }
        let merged = UserVocabulary(["github"]).merging(starter)
        #expect(merged.preferredCasing(for: "github") == nil && merged.contains("Kubernetes"))
    }

    @Test func settingsStoreACleanedListAndOldRecordsStillDecode() throws {
        var settings = KeyboardSettings()
        settings.vocabulary = ["GitHub", "github", " tmux "]
        #expect(settings.vocabulary == ["GitHub", "tmux"])
        settings.style = .everyday
        settings.labs = [.emojiShortcodes]
        settings.gestureOverrides = ["a": "command:lineEnd", "1": "control", "b": "nonsense"]
        settings.replacements = [WordReplacement(heard: "jet hub", write: "GitHub")]
        #expect(settings.gestureOverrides == ["a": "command:lineEnd"])
        let restored = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored == settings && restored.showsSuggestionBar)
        // A record from 1.2 has none of the new fields and reads as defaults.
        let old = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(KeyboardSettings()))
        #expect(old.style == .code && !old.suggestionBar && old.vocabulary.isEmpty && old.labs.isEmpty)
        #expect(old.keyGestures && old.calculator && old.contextPrediction && old.starterVocabulary)
        let defaults = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(KeyboardSettings())) as? [String: Any])
        for key in ["selectedStyle", "barVisible", "wordPairs", "vocabularyTerms", "starterTerms", "replacementPairs",
                    "pullGestures", "gestureMap", "barCalculator", "labFeatures"] {
            #expect(defaults[key] == nil, "\(key) should be absent by default")
        }
        // Build 27 put Dictate in the default toolbar; the other nine are as in 1.2.
        #expect(ToolbarKey.defaults.count == 10 && ToolbarKey.defaults.last == .dictate)
        #expect(!ToolbarKey.defaults.contains(.paste) && !ToolbarKey.defaults.contains(.nextKeyboard))
    }

    @Test func newSettingsMergeBetweenAppAndKeyboard() {
        var app = SettingsRecord(), keyboard = SettingsRecord()
        var changed = app.settings
        changed.vocabulary = ["Kubernetes"]
        changed.style = .everyday
        app.update(to: changed, at: Date(timeIntervalSince1970: 100))
        var local = keyboard.settings
        local.enabledFullAccessFeatures = [.pasteKey]
        keyboard.update(to: local, at: Date(timeIntervalSince1970: 50))
        let merged = keyboard.merge(app, at: Date(timeIntervalSince1970: 200))
        #expect(merged)
        #expect(keyboard.settings.vocabulary == ["Kubernetes"] && keyboard.settings.style == .everyday)
        #expect(keyboard.settings.enabledFullAccessFeatures == [.pasteKey])
    }
}

@MainActor
struct CaseConverterTests {
    @Test(arguments: [
        ("parseHTTPResponse", ["parse", "HTTP", "Response"]), ("user_id", ["user", "id"]), ("my-var-name", ["my", "var", "name"]),
        ("hello world", ["hello", "world"]), ("utf8String", ["utf8", "String"]), ("XMLParser", ["XML", "Parser"]),
        ("MAX_VALUE", ["MAX", "VALUE"]), ("single", ["single"]), ("__private__", ["private"]), ("", [])
    ] as [(String, [String])])
    func splitsNamesIntoWords(_ text: String, _ expected: [String]) {
        #expect(CaseConverter.words(in: text) == expected)
    }

    @Test func convertsBetweenStyles() {
        #expect(CaseConverter.convert("user name id", to: .camel) == "userNameId")
        #expect(CaseConverter.convert("userNameId", to: .snake) == "user_name_id")
        #expect(CaseConverter.convert("user_name_id", to: .kebab) == "user-name-id")
        #expect(CaseConverter.convert("user-name-id", to: .constant) == "USER_NAME_ID")
        #expect(CaseConverter.convert("USER_NAME_ID", to: .pascal) == "UserNameId")
        #expect(CaseConverter.convert("parseHTTPResponse", to: .snake) == "parse_http_response")
        #expect(CaseConverter.convert("", to: .snake) == "")
        #expect(CaseConverter.style(of: "userName") == .camel && CaseConverter.style(of: "user_name") == .snake)
        #expect(CaseConverter.style(of: "UserName") == .pascal && CaseConverter.style(of: "USER_NAME") == .constant)
        #expect(CaseConverter.style(of: "user-name") == .kebab && CaseConverter.style(of: "user") == nil)
        #expect(CaseConverter.next(after: "userName") == .snake && CaseConverter.next(after: "UserName") == .camel)
    }

    @Test func engineRewritesTheNameBeforeTheCursorOrTheSelection() {
        let document = MemoryDocument(text: "let userName")
        let editor = EditingEngine(document: document)
        #expect(editor.convertCase() == .snake)
        #expect(document.text == "let user_name")
        #expect(editor.convertCase(to: .constant) == .constant)
        #expect(document.text == "let USER_NAME")
        let selected = MemoryDocument(text: "say hello world now", selection: NSRange(location: 4, length: 11))
        #expect(EditingEngine(document: selected).convertCase(to: .camel) == .camel)
        #expect(selected.text == "say helloWorld now")
        let empty = MemoryDocument(text: "x = ")
        #expect(EditingEngine(document: empty).convertCase() == nil && empty.text == "x = ")
        let terminal = MemoryDocument(text: "userName")
        let shell = EditingEngine(document: terminal)
        shell.settings.compatibility = .terminal
        #expect(shell.convertCase() == nil && terminal.text == "userName")
        let hidden = MemoryDocument(text: "userName")
        hidden.exposesContext = false
        #expect(EditingEngine(document: hidden).convertCase() == nil)
    }
}

@MainActor
struct CalculatorTests {
    @Test(arguments: [
        ("2+2", "4"), ("2 + 3 * 4", "14"), ("(2 + 3) * 4", "20"), ("10 / 4", "2.5"), ("10 / 5", "2"), ("7 % 3", "1"),
        ("2 ** 10", "1024"), ("-2 ** 2", "-4"), ("2 ** 3 ** 2", "512"), ("0xFF + 1", "256"), ("0b1010 | 0b0101", "15"),
        ("1 << 10", "1024"), ("0xF0 >> 4", "15"), ("~0 & 0xFF", "255"), ("6 ^ 3", "5"), ("1.5 * 2", "3"),
        ("0.1 + 0.2", "0.3"), ("1_000 * 3", "3000"), ("2 ** -1", "0.5"), ("9223372036854775807 + 1", "9.223372037e+18"),
        ("- 3 + 5", "2"), ("0o17 + 1", "16"), ("1 / 3", "0.3333333333")
    ])
    func evaluates(_ example: (String, String)) {
        #expect(Calculator.answer(example.0) == example.1)
    }

    @Test(arguments: ["", "2 +", "1 / 0", "5 % 0", "abc", "2 ** ", "(2 + 3", "2 + 3)", "1.2.3", "0x", "03 + 4", "1 << 70",
                      "1.5 & 2", "2 2", "++", "0xFG", "12abc + 1", String(repeating: "(", count: 40) + "1"])
    func refusesWhatIsNotArithmetic(_ expression: String) {
        #expect(Calculator.answer(expression) == nil)
    }

    @Test func findsArithmeticBeforeTheCursor() {
        #expect(Calculator.result(before: "total = 12 * 3")?.values == ["36"])
        #expect(Calculator.result(before: "total = 12 * 3")?.expression == "12 * 3")
        #expect(Calculator.result(before: "12 * 3 =") == Calculator.Result(expression: "12 * 3 =", values: ["36"]))
        #expect(Calculator.result(before: "2+2=")?.expression == "2+2=")
        #expect(Calculator.result(before: "mask 0xFF")?.values == ["255", "0b11111111"])
        #expect(Calculator.result(before: "0b1010")?.values == ["10", "0xA"])
        #expect(Calculator.result(before: "0xF0 | 0x0F")?.values == ["255", "0xFF"])
        #expect(Calculator.result(before: "bad 0x10 + 1")?.expression == "0x10 + 1")
        #expect(Calculator.result(before: "see (2 + 3) * 4")?.values == ["20"])
        #expect(Calculator.result(before: "x = -5 + 3")?.values == ["-2"])
        #expect(Calculator.result(before: "-5 + 3")?.expression == "-5 + 3")
        #expect(Calculator.result(before: "x - 5 + 3") == nil)
        #expect(Calculator.result(before: "x -5 + 3") == nil)
    }

    @Test(arguments: ["42", "hello", "version 1.2.3", "2026-12-03", "width2 + 3", "value_2 * 3", "3.14", "x = 5", "call(2)",
                      "2 +", "", "abc", "$5 + 3", "1.5.2 + 1", "face", "bed + cab", "10 /"])
    func ignoresPlainNumbersNamesDatesAndVersions(_ text: String) {
        #expect(Calculator.result(before: text) == nil, "\(text)")
    }

    @Test func engineReplacesTheExpressionOnlyInAnEditor() {
        let document = MemoryDocument(text: "width = 320 / 2")
        let editor = EditingEngine(document: document)
        let result = try! #require(editor.calculation)
        #expect(editor.acceptCalculation("160", for: result))
        #expect(document.text == "width = 160")
        #expect(!editor.acceptCalculation("999", for: result))
        editor.settings.calculator = false
        document.insert(" + 2 * 2")
        #expect(editor.calculation == nil)
        editor.settings.calculator = true
        editor.settings.compatibility = .terminal
        #expect(editor.calculation == nil)
    }
}

@MainActor
struct SnippetTemplateTests {
    @Test func parsesStopsAndLeavesShellTextAlone() {
        let template = SnippetTemplate("for ${1:item} in ${2:list} {\n    ${0}\n}")
        #expect(template.text == "for  in  {\n    \n}")
        #expect(template.stops.map(\.number) == [1, 2, 0])
        #expect(template.stops.map(\.placeholder) == ["item", "list", ""])
        #expect(template.stops.map(\.offset) == [4, 8, 15])
        for literal in ["awk '{print $1}'", "echo ${HOME}", "cost: $5", "${name}", "${1", "$0 $1 $2", "${123}", "a ${1:too\nlong}"] {
            #expect(SnippetTemplate(literal).text == literal && !SnippetTemplate(literal).hasStops, "\(literal)")
        }
        #expect(SnippetTemplate("\\${1:-default}").text == "${1:-default}")
        #expect(SnippetTemplate("é${1}👍${2}").stops.map(\.offset) == [1, 3])
        #expect(SnippetTemplate(String(repeating: "${1}", count: 40)).stops.count == SnippetTemplate.maximumStops)
    }

    @Test func tabWalksTheStopsInOrder() {
        let document = MemoryDocument(text: "x\n")
        let editor = EditingEngine(document: document)
        editor.insertSnippet("if ${1:condition} {\n    ${2:body}\n}")
        #expect(document.text == "x\nif  {\n    \n}")
        #expect(document.cursor == 5)
        #expect(editor.snippetHint == SnippetHint(placeholder: "condition", index: 1, count: 3))
        editor.type("ok")
        editor.tab()
        #expect(document.text == "x\nif ok {\n    \n}")
        #expect(document.cursor == 14 && editor.snippetHint?.placeholder == "body")
        editor.type("run()")
        editor.tab()
        #expect(document.cursor == document.text.utf16.count && editor.snippetHint == nil)
        editor.tab()
        #expect(document.text.hasSuffix("}   "))
    }

    @Test func movingAwayEndsTheSessionAndTabBehavesNormally() {
        let document = MemoryDocument(text: "")
        let editor = EditingEngine(document: document)
        editor.insertSnippet("a(${1:x}, ${2:y})")
        #expect(editor.snippetHint != nil)
        document.selection = NSRange(location: 0, length: 0)
        editor.validateSnippetSession()
        #expect(editor.snippetHint == nil)
        #expect(!editor.advanceSnippet())
        editor.insertSnippet("b(${1})")
        document.selection = NSRange(location: 0, length: 0)
        let before = document.text
        editor.tab()
        #expect(document.text != before && editor.snippetHint == nil)
    }

    @Test func plainSnippetsAndOtherModesInsertWholeText() {
        let document = MemoryDocument(text: "")
        let editor = EditingEngine(document: document)
        editor.insertSnippet(" => ")
        #expect(document.text == " => " && editor.snippetHint == nil)
        let terminal = MemoryDocument(text: "")
        let shell = EditingEngine(document: terminal)
        shell.settings.compatibility = .terminal
        shell.insertSnippet("git commit -m \"${1:message}\"")
        #expect(terminal.text == "git commit -m \"\"" && terminal.cursor == 16 && shell.snippetHint == nil)
        let hidden = MemoryDocument(text: "")
        hidden.exposesContext = false
        let blind = EditingEngine(document: hidden)
        blind.insertSnippet("f(${1:x})")
        #expect(hidden.text == "f()" && blind.snippetHint == nil)
        let end = MemoryDocument(text: "")
        let last = EditingEngine(document: end)
        last.insertSnippet("return ${1}")
        #expect(end.cursor == 7 && last.snippetHint == nil)
    }
}

@MainActor
struct EmojiTests {
    static let index = EmojiIndex.bundled()!

    @Test func bundledListFindsEmojiByName() {
        #expect(Self.index.count > 1_800)
        #expect(Self.index.emoji(named: "rocket") == "🚀" && Self.index.emoji(named: "+1") == "👍")
        #expect(Self.index.emoji(named: "not_an_emoji") == nil)
        let matches = Self.index.matches(prefix: "smil", limit: 3)
        #expect(matches.first?.alias == "smile" && matches.count == 3)
        #expect(Self.index.matches(prefix: "", limit: 3).isEmpty && Self.index.matches(prefix: "zzzz", limit: 3).isEmpty)
        #expect(EmojiIndex(text: "b\tx\na\ty\n") == nil && EmojiIndex(text: "# only a comment\n") == nil)
        #expect(EmojiIndex(text: "a\n") == nil)
    }

    @Test(arguments: [(":rock", "rock"), ("go :ro", "ro"), ("line\n:+1", "+1"), ("a :white_check", "white_check")] as [(String, String?)]
          + [("time 10:30", nil), ("a:rocket", nil), (":r", nil), ("std::move", nil), ("rocket", nil), (": rocket", nil), (":Rocket", nil)])
    func findsShortcodesOnlyAtAWordStart(_ text: String, _ expected: String?) {
        #expect(EmojiIndex.query(before: text) == expected)
    }

    @Test func acceptingReplacesTheShortcode() {
        let document = MemoryDocument(text: "ship it :rock")
        let editor = EditingEngine(document: document)
        #expect(editor.acceptEmoji("🚀", for: "rock"))
        #expect(document.text == "ship it 🚀")
        #expect(!editor.acceptEmoji("🚀", for: "rock"))
    }
}

@MainActor
struct KeyGestureTests {
    @Test func defaultsDependOnTheMode() {
        var settings = KeyboardSettings()
        #expect(KeyGestureMap.action(for: "a", settings: settings) == .command(.lineStart))
        #expect(KeyGestureMap.action(for: "A", settings: settings) == .command(.lineStart))
        #expect(KeyGestureMap.action(for: "q", settings: settings) == .off)
        settings.compatibility = .terminal
        #expect(KeyGestureMap.action(for: "c", settings: settings) == .control)
        settings.compatibility = .remoteDesktop
        #expect(KeyGestureMap.action(for: "c", settings: settings) == .off)
        settings.gestureOverrides = ["c": "text:TODO: ", "a": "off"]
        #expect(KeyGestureMap.action(for: "c", settings: settings) == .text("TODO: "))
        settings.compatibility = .editor
        #expect(KeyGestureMap.action(for: "a", settings: settings) == .off)
        settings.keyGestures = false
        #expect(KeyGestureMap.action(for: "c", settings: settings) == .off)
        #expect(KeyGestureMap.action(for: "1", settings: KeyboardSettings()) == .off)
    }

    /// A thumb that slides down a key while writing a message must not erase
    /// a word or a line, so Everyday leaves the deleting defaults out.
    @Test func everydayLeavesOutTheDeletingDefaults() {
        var settings = KeyboardSettings()
        settings.style = .everyday
        for letter in ["d", "w", "k", "u"] {
            #expect(KeyGestureMap.action(for: letter, settings: settings) == .off)
            #expect(KeyGestureMap.defaultAction(for: letter, compatibility: .editor) != .off)
        }
        #expect(KeyGestureMap.action(for: "a", settings: settings) == .command(.lineStart))
        #expect(KeyGestureMap.action(for: "v", settings: settings) == .command(.paste))
        // A letter the person assigned one to still runs it.
        settings.gestureOverrides = ["x": GestureAction.command(.deleteWord).rawValue]
        #expect(KeyGestureMap.action(for: "x", settings: settings) == .command(.deleteWord))
        settings.style = .code
        #expect(KeyGestureMap.action(for: "w", settings: settings) == .command(.deleteWord))
        // Every command that deletes is left out, and nothing else.
        #expect(KeyGestureMap.everydayExclusions == Set(EditingCommand.allCases.filter { $0.rawValue.hasPrefix("delete") }))
    }

    @Test func numberHintsStartOffInEverydayAndEachStyleKeepsItsOwnChoice() throws {
        var settings = KeyboardSettings()
        #expect(settings.showsKeyHints(in: .code) && !settings.showsKeyHints(in: .everyday))
        settings.showEverydayKeyHints = true
        settings.showKeyHints = false
        #expect(!settings.showsKeyHints(in: .code) && settings.showsKeyHints(in: .everyday))
        let restored = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored == settings && restored.showEverydayKeyHints)
        // Records saved before the setting existed keep the hints off there.
        let older = try JSONDecoder().decode(KeyboardSettings.self, from: JSONEncoder().encode(KeyboardSettings()))
        #expect(!older.showEverydayKeyHints && older.showKeyHints)
    }

    @Test func actionsRoundTripThroughTheirSavedForm() {
        let actions: [GestureAction] = [.off, .control, .text("=> "), .text("a:b")] + EditingCommand.allCases.map(GestureAction.command)
        for action in actions { #expect(GestureAction(rawValue: action.rawValue) == action) }
        #expect(GestureAction(rawValue: "command:launch") == nil && GestureAction(rawValue: "text:") == nil)
        #expect(GestureAction(rawValue: "text:" + String(repeating: "x", count: 33)) == nil)
        #expect(KeyGestureMap.label(for: .control, letter: "c") == "Ctrl C" && KeyGestureMap.label(for: .off, letter: "c") == nil)
    }

    @Test func editorCommandsEditLocally() {
        let document = MemoryDocument(text: "first line\nsecond word here\nthird", cursor: 22)
        let editor = EditingEngine(document: document)
        #expect(editor.run(.command(.deleteWord), letter: "w"))
        #expect(document.text == "first line\nsecond  here\nthird")
        #expect(editor.perform(.lineStart) && document.cursor == 11)
        #expect(editor.perform(.lineEnd) && document.cursor == 23)
        #expect(editor.perform(.deleteToLineStart) && document.text == "first line\n\nthird")
        document.insert("alpha beta")
        document.selection = NSRange(location: 16, length: 0)
        #expect(editor.perform(.deleteToLineEnd) && document.text == "first line\nalpha\nthird")
        #expect(!editor.perform(.deleteToLineEnd))
        #expect(editor.perform(.deleteLine) && document.text == "first line\nthird")
        #expect(!editor.perform(.paste) && !editor.perform(.dictate))
        #expect(editor.run(.text("// "), letter: "x") && document.text.contains("// "))
        #expect(!editor.run(.control, letter: "c"))
        #expect(!editor.run(.off, letter: "c"))
    }

    @Test func deleteWordHandlesSymbolsEmojiAndLineStarts() {
        let cases: [(String, String)] = [("foo.bar", "foo."), ("foo.", "foo"), ("a 👍🏽", "a "), ("one\n", "one"), ("x   ", ""), ("naïve café", "naïve ")]
        for (text, expected) in cases {
            let document = MemoryDocument(text: text)
            #expect(EditingEngine(document: document).perform(.deleteWord))
            #expect(document.text == expected, "\(text)")
        }
        let empty = MemoryDocument(text: "")
        #expect(!EditingEngine(document: empty).perform(.deleteWord))
    }

    @Test func terminalCommandsSendControlCodes() {
        let document = MemoryDocument(text: "")
        let editor = EditingEngine(document: document)
        editor.settings.compatibility = .terminal
        #expect(editor.run(.control, letter: "c") && document.text == "\u{03}")
        #expect(editor.perform(.lineStart) && editor.perform(.deleteWord) && editor.perform(.deleteToLineEnd))
        #expect(document.text == "\u{03}\u{01}\u{17}\u{0B}")
        #expect(!editor.perform(.cycleCase))
        editor.settings.compatibility = .remoteDesktop
        #expect(!editor.perform(.lineStart) && editor.perform(.tab))
    }
}
