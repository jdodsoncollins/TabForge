import SwiftUI
import KeyboardCore

struct SettingsView: View {
    private static let repositoryURL = URL(string: "https://github.com/jdodsoncollins/TabForge")!
    private static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PreferencesStore.self) private var preferences
    @State private var showSetup = false

    private var keyboardSettingsNote: String {
        if !preferences.sharesWithKeyboard {
            return "This build can’t share settings with the keyboard, so changes in this app last until it closes. Use the gear on TabForge in other apps for its saved settings."
        }
        if preferences.sharingFailed {
            return "TabForge couldn’t save your latest changes for the keyboard. Try the change again; the keyboard keeps its current settings until then."
        }
        return "Change settings, words and snippets here, with the gear on the Playground keyboard, in Layouts, or in Themes. TabForge in other apps picks them up the next time it opens. Changes made with the gear in other apps stay in that keyboard: it reads this app’s settings and doesn’t send its own back."
    }

    var body: some View {
        Form {
            Section {
                let headerLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 14))
                headerLayout {
                    Image(systemName: "curlybraces").font(.title2).foregroundStyle(Color(uiColor: ScriptTheme.accent))
                        .frame(width: 48, height: 48).background(Color(uiColor: ScriptTheme.accent).opacity(0.1), in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Configure TabForge from the keyboard.").font(.headline)
                        Text("The gear keeps preferences, snippets, and editing tools close to your keys.").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 6)
            }
            Section {
                Button("Set up in other apps", systemImage: "keyboard.badge.ellipsis") { showSetup = true }
                Text(keyboardSettingsNote)
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings.sharingStatus")
            } header: { Text("Keyboard setup") }
            Section {
                NavigationLink(value: SettingsRoute.typing) { Label("Typing & suggestions", systemImage: "text.cursor") }
                    .accessibilityIdentifier("settings.typing")
                NavigationLink(value: SettingsRoute.words) { Label("Your words", systemImage: "character.book.closed") }
                    .accessibilityIdentifier("settings.words")
                NavigationLink(value: SettingsRoute.gestures) { Label("Pull-down shortcuts", systemImage: "arrow.down.to.line") }
                    .accessibilityIdentifier("settings.gestures")
                NavigationLink(value: SettingsRoute.labs) { Label("Labs", systemImage: "flask") }
                    .accessibilityIdentifier("settings.labs")
            } header: { Text("Keyboard") } footer: {
                Text("The Everyday style, the suggestion bar, your word list, what pulling down on a letter does, and features still being proven.")
            }
            Section {
                NavigationLink(value: SettingsRoute.fullAccess) { Label("About Full Access", systemImage: "lock.open") }
                    .accessibilityIdentifier("settings.fullAccess")
                ForEach(FullAccessFeature.allCases, id: \.self) { feature in
                    DescribedSettingsRow(title: feature.title, detail: feature.detail, symbol: feature.symbol)
                }
            } header: { Text("Full Access") } footer: {
                Text("Full Access is optional, and everything else in TabForge works without it. Each of these has its own switch in the keyboard’s gear menu. Dictation inside the keyboard is on once you allow Full Access; the others stay off until you turn them on. The keyboard makes no network requests either way.")
            }
            Section("Help") {
                NavigationLink { SmartInputInfoView() } label: { Label("Voice, swipe & Apple Intelligence", systemImage: "waveform") }
                NavigationLink { CompatibilityInfoView() } label: { Label("Terminal & remote compatibility", systemImage: "terminal") }
                NavigationLink(value: SettingsRoute.trust) { Label("What TabForge can see", systemImage: "eye") }
                    .accessibilityIdentifier("settings.trust")
                NavigationLink(value: SettingsRoute.deviceChecks) { Label("Device checks", systemImage: "stethoscope") }
                    .accessibilityIdentifier("settings.deviceChecks")
            }
            Section {
                NavigationLink { OpenSourceLicensesView() } label: {
                    Label("Licenses & notices", systemImage: "doc.text")
                }
                .accessibilityIdentifier("settings.licenses")
                Link(destination: Self.repositoryURL) {
                    Label("View source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .accessibilityIdentifier("settings.sourceCode")
                .accessibilityHint("Opens TabForge’s public source repository.")
                Link(destination: URL(string: "https://www.jeremycollins.net/tabforge/privacy")!) {
                    Label("Privacy details", systemImage: "hand.raised")
                }
                .accessibilityIdentifier("settings.privacyPolicy")
                Link(destination: Self.repositoryURL.appending(path: "blob/main/SECURITY.md")) {
                    Label("Security policy", systemImage: "lock.shield")
                }
                .accessibilityIdentifier("settings.securityPolicy")
            } header: { Text("Open source") } footer: {
                Text("TabForge is open source under the MIT License. Inspect how the keyboard handles your text, review its privacy protections, and contribute improvements.")
            }
            Section {
                LabeledContent("Version", value: Self.appVersion)
                LabeledContent("Requires", value: "iOS / iPadOS 27.0")
                Text("The keyboard extension does not log or transmit keystrokes. TabForge saves your playground draft, preferences, snippets and word lists on this device. Apps you type into and Apple’s system services follow their own privacy policies.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("About TabForge") }
            Section {
                NavigationLink { TipJarView() } label: {
                    DescribedSettingsRow(
                        title: "Tip Jar", detail: "Support TabForge’s development.", symbol: "gift"
                    )
                }
                .accessibilityIdentifier("settings.tipJar")
            }
            Section("Built with") {
                AttributionLink(
                    title: "SwiftUI", detail: "The native interface for TabForge’s companion app.",
                    symbol: "swift", destination: URL(string: "https://developer.apple.com/swiftui/")!
                )
                .accessibilityIdentifier("settings.attribution.swiftui")
                AttributionLink(
                    title: "UIKit", detail: "The keyboard, text editor, and on-device spelling support.",
                    symbol: "keyboard", destination: URL(string: "https://developer.apple.com/documentation/uikit")!
                )
                .accessibilityIdentifier("settings.attribution.uikit")
                AttributionLink(
                    title: "Apple Speech", detail: "On-device speech recognition for dictation and voice to code.",
                    symbol: "waveform", destination: URL(string: "https://developer.apple.com/documentation/speech")!
                )
                .accessibilityIdentifier("settings.attribution.speech")
                AttributionLink(
                    title: "English Speller Database", detail: "Kevin Atkinson’s word list (formerly SCOWL) for swipe, autocorrect, and suggestions.",
                    symbol: "character.book.closed", destination: URL(string: "https://github.com/en-wl/wordlist")!
                )
                .accessibilityIdentifier("settings.attribution.esdb")
                AttributionLink(
                    title: "SymSpell", detail: "English word and word-pair frequencies from Wolf Garbe’s SymSpell, via symspellpy (MIT), used to rank corrections, suggestions and swipe matches.",
                    symbol: "chart.bar", destination: URL(string: "https://github.com/wolfgarbe/SymSpell")!
                )
                .accessibilityIdentifier("settings.attribution.symspell")
                AttributionLink(
                    title: "Google Books Ngram", detail: "The word counts behind those frequencies, under CC BY 3.0.",
                    symbol: "books.vertical", destination: URL(string: "https://books.google.com/ngrams")!
                )
                .accessibilityIdentifier("settings.attribution.ngram")
                AttributionLink(
                    title: "FUTO swipe dataset", detail: "Real people’s swipes (MIT, © 2025 FUTO), used to tune and test swipe typing. None of it is in the app.",
                    symbol: "hand.draw", destination: URL(string: "https://huggingface.co/datasets/futo-org/swipe.futo.org")!
                )
                .accessibilityIdentifier("settings.attribution.futo")
                AttributionLink(
                    title: "gemoji", detail: "Emoji names from GitHub’s gemoji (MIT) for the emoji shortcodes in Labs.",
                    symbol: "face.smiling", destination: URL(string: "https://github.com/github/gemoji")!
                )
                .accessibilityIdentifier("settings.attribution.gemoji")
                AttributionLink(
                    title: "Hex", detail: "The open .hexwords words file format, and adapted code for opening this app from the keyboard and for the keyboard’s microphone capture (MIT, © 2026 Christopher Langton).",
                    symbol: "hexagon", destination: URL(string: "https://github.com/anomalyco/hex")!
                )
                .accessibilityIdentifier("settings.attribution.hex")
                AttributionLink(
                    title: "WebKit", detail: "Apple’s web view, used only to reach the microphone for dictation inside the keyboard, with Full Access. It loads nothing from the internet.",
                    symbol: "safari", destination: URL(string: "https://developer.apple.com/documentation/webkit")!
                )
                .accessibilityIdentifier("settings.attribution.webkit")
                AttributionLink(
                    title: "Nord", detail: "Colors adapted for the Nord keyboard theme.",
                    symbol: "paintpalette", destination: URL(string: "https://www.nordtheme.com")!
                )
                AttributionLink(
                    title: "Dracula", detail: "Colors adapted for the Dracula keyboard theme.",
                    symbol: "paintpalette", destination: URL(string: "https://draculatheme.com")!
                )
            }
            Section {
                AttributionLink(
                    title: "Created by Jeremy Collins", detail: "jeremycollins.net/tabforge",
                    symbol: "person.crop.circle", destination: URL(string: "https://www.jeremycollins.net/tabforge")!
                )
                .accessibilityIdentifier("settings.creator")
                NavigationLink { OtherAppsView() } label: {
                    DescribedSettingsRow(
                        title: "Other Apps", detail: "More apps from the same developer.", symbol: "square.grid.2x2"
                    )
                }
                .accessibilityIdentifier("settings.otherApps")
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showSetup) { SetupView() }
    }
}

private struct DescribedSettingsRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color(uiColor: ScriptTheme.accent))
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(detail).foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct AttributionLink: View {
    let title: String
    let detail: String
    let symbol: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(alignment: .top, spacing: 12) {
                DescribedSettingsRow(title: title, detail: detail, symbol: symbol)
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .padding(.top, 11)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint("Opens an external website.")
    }
}

private struct OtherAppsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            Section {
                appLink(
                    name: "Codable", icon: "CodableMark",
                    detail: "Inspect web pages in Safari, test responsive layouts, and run JavaScript in a scratchpad.",
                    destination: URL(string: "https://apps.apple.com/us/app/codable/id1324741659")!
                )
                .accessibilityIdentifier("otherApps.codable")
                appLink(
                    name: "Taktung", icon: "TaktungMark",
                    detail: "Check Vercel deployments, read build logs, and compare changes from your iPhone or iPad.",
                    destination: URL(string: "https://apps.apple.com/us/app/taktung-deployment-status/id6805738660")!
                )
                .accessibilityIdentifier("otherApps.taktung")
                appLink(
                    name: "Paper & Grain", icon: "PaperGrainMark",
                    detail: "Fold paper, follow origami lessons, and experiment with shapes in Free Fold.",
                    destination: URL(string: "https://apps.apple.com/us/app/paper-grain/id6821361967")!
                )
                .accessibilityIdentifier("otherApps.paperGrain")
            } footer: {
                Text("These links open the App Store.")
            }
        }
        .navigationTitle("Other Apps")
        .navigationBarTitleDisplayMode(.large)
    }

    private func appLink(name: String, icon: String, detail: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(alignment: .top, spacing: 12) {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                layout {
                    Image(icon).resizable().scaledToFit()
                        .frame(width: 60, height: 60)
                        .clipShape(.rect(cornerRadius: 14))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.headline).foregroundStyle(Color.primary)
                        Text(detail).foregroundStyle(Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .padding(.top, 3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(name) in the App Store.")
    }
}

private struct OpenSourceLicensesView: View {
    var body: some View {
        List {
            NavigationLink("TabForge · MIT License") {
                BundledLicenseView(title: "MIT License", resource: "LICENSE", fileExtension: nil)
            }
            .accessibilityIdentifier("licenses.mit")
            NavigationLink("Third-party notices") {
                BundledLicenseView(title: "Third-party notices", resource: "THIRD_PARTY_NOTICES", fileExtension: "md")
            }
            .accessibilityIdentifier("licenses.thirdParty")
        }
        .navigationTitle("Licenses & notices")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BundledLicenseView: View {
    let title: String
    private let contents: String?

    init(title: String, resource: String, fileExtension: String?) {
        self.title = title
        self.contents = Bundle.main.url(forResource: resource, withExtension: fileExtension)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    var body: some View {
        ScrollView {
            if let contents {
                Text(contents)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .accessibilityIdentifier("licenses.document")
            } else {
                ContentUnavailableView("License unavailable", systemImage: "doc.text",
                    description: Text("The bundled document could not be loaded. You can also find the licenses in TabForge’s source repository."))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SmartInputInfoView: View {
    var body: some View {
        List {
            Section("Autocorrect prose") {
                Text("Autocorrect is off by default. Enable it to check plain English words on device when you press Space, or type sentence punctuation in the Everyday style. It weighs where you tapped and how common each word is, and leaves words already used in the surrounding text alone. Press Delete immediately after a correction to restore what you typed.")
                Text("“Learn my tap positions” in the keyboard’s gear menu is a separate option, also off by default. When on, the keyboard keeps only the average offset of your taps on each letter key, on this device, to sharpen corrections. It never stores words or text, and turning it off erases what it learned.").foregroundStyle(.secondary)
                Text("To see it working, open the gear in another app, then Editing preferences → Tap learning. It shows whether it is learning in the field you are typing in, how many words it has learned from since the keyboard opened, how many letters it has tuned and the habit it found, such as tapping a little low. “Forget what it learned” starts over without turning it off.").foregroundStyle(.secondary)
                Text("Autocorrect follows the app’s text-field settings. It stays inactive when the app disables correction, in URL, email, and numeric fields, in Terminal and Remote desktop profiles, and in TabForge’s code playground.").foregroundStyle(.secondary)
            }
            Section("Voice to code") {
                Text("Use the microphone in the playground to dictate on device, review the result, and insert it at the cursor. Spoken punctuation such as ‘open brace’, ‘new line’, and ‘tab’ can be converted into code symbols.")
                Text("The keyboard’s Dictate key appears when Full Access is on, because iOS doesn’t let a keyboard record without it, and it records right in the keyboard. If that can’t start, or you turn “Dictate inside the keyboard” off, the key opens this app to record. You review the text, send it, and go back to where you were typing, where the keyboard inserts it once. The keyboard accepts the text within five minutes; after that it is ignored and deleted the next time this app opens.").foregroundStyle(.secondary)
                Text("Without Full Access the keyboard shows no Dictate key, and the last row of its gear menu says why. iOS’s own dictation key stays available wherever the host shows it. Recording in the keyboard uses behavior Apple does not document, so if it fails the key opens this app.").foregroundStyle(.secondary)
            }
            Section("Suggestions & the Everyday style") {
                Text("The Everyday style follows Apple’s rows and puts suggestions in a bar above the keys. Suggestions come from bundled word lists, the text near the cursor and the words you add, worked out on this device. Nothing you type is stored or used to learn from; to keep a word, add it with + in the bar.")
                Text("Hold the space bar still, then move, to steer the cursor like a trackpad. Pull down on a letter to run its shortcut. Type arithmetic such as 0x1F + 2 and the bar offers the result.").foregroundStyle(.secondary)
            }
            Section("Swipe typing · beta") {
                Text("Slide across letter keys to write English words and programming terms. Open the gear menu → Swipe alternatives to choose another match, or press Delete right away to remove the word. Matches weigh how common each word is and the word before it. The dictionary is bundled offline, and names already used in the text around the cursor can be swiped in their own spelling. Recognition remains experimental; other identifiers and other languages may need tap typing.")
                Text("When iOS reports little free memory for the keyboard, it turns swipe off first and then the bundled word list, rather than risk being closed.").foregroundStyle(.secondary)
            }
            Section("Apple Intelligence") {
                Text("The playground’s native text editor allows system Writing Tools through the text selection menu on supported devices. Availability depends on your device, language, and Apple Intelligence settings. Review generated changes carefully when working with source code.")
                Text("Apple doesn’t expose its QuickPath swipe decoder to third-party keyboards. TabForge uses its own geometric decoder, tuned on FUTO’s public dataset of real people’s swipes, and an included English dictionary. It does not download a model, and it learns only tap positions, only if you turn that on.").foregroundStyle(.secondary)
            }
        }.navigationTitle("Smart input").navigationBarTitleDisplayMode(.inline)
    }
}

struct CompatibilityInfoView: View {
    var body: some View {
        List {
            ForEach(CompatibilityMode.allCases, id: \.self) { mode in
                Section(mode.rawValue) { Text(mode.detail) }
            }
            Section("What iOS makes possible") {
                Text("A keyboard extension inserts Unicode text through UITextDocumentProxy. It can move a text cursor when the host exposes one, but cannot send HID events, Command-key combinations, or arbitrary key-down and key-up events to a remote computer.")
                Text("Some terminal apps accept literal tabs, ASCII controls, and ANSI sequences. Other apps discard or reinterpret them. Remote clients may require their own accessory keys for Tab, Escape, Control, and function keys. Test a harmless command in your chosen client before relying on terminal mode.")
            }
            Section("Broad compatibility") {
                Text("The keyboard stays functional when an app omits surrounding text: pairing, context edits, and autocorrect are bypassed, and regular character input continues. Autocorrect is off by default and only runs in eligible prose fields when enabled. Smart quotes, automatic capitalization, and double-space periods are never added.")
                Text("iOS replaces custom keyboards in secure and phone fields. Apps can opt out of keyboard extensions. The system owns text selection and may expose only a limited context around the cursor.")
                Text("Delete line requires visible line boundaries, or the full document in the playground. If a host hides a boundary, select the line and use ordinary Delete. Terminal mode exposes Ctrl-U and Ctrl-K instead; shell key mappings determine what they clear. Remote desktop mode leaves line editing to the client.")
            }
            Section("Keyboard settings") {
                Text("Change keyboard preferences and snippets with the gear on TabForge, in this app or in others. The keyboard saves them on this device without Full Access and picks up changes made in this app the next time it opens.")
            }
        }.navigationTitle("Compatibility").navigationBarTitleDisplayMode(.inline)
    }
}
