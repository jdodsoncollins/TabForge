import SwiftUI
import KeyboardCore

/// Screens inside Settings that the keyboard can also open by link.
enum SettingsRoute: Hashable {
    case typing, words, gestures, labs, fullAccess, trust, deviceChecks
}

/// Rows, suggestions and the everyday typing options.
struct TypingOptionsView: View {
    @Environment(PreferencesStore.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                Picker("Keyboard style", selection: $preferences.settings.style) {
                    ForEach(KeyboardStyle.allCases, id: \.self) { style in Text(style.rawValue).tag(style) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("typing.style")
                Text(preferences.settings.style.detail).font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Style") } footer: {
                Text("Everyday applies in the Code editor profile. Terminal and Remote desktop keep the Code rows, which have the Tab, Escape and modifier keys those hosts need.")
            }
            Section {
                Toggle("Suggestion bar in the Code style", isOn: $preferences.settings.suggestionBar)
                Toggle("Suggestions", isOn: $preferences.settings.suggestions)
                Toggle("Use the previous word", isOn: $preferences.settings.contextPrediction)
                Toggle("Calculator results", isOn: $preferences.settings.calculator)
            } header: { Text("Suggestion bar") } footer: {
                Text("The bar offers words, the result of arithmetic you type (in decimal, hex and binary), snippet stops, and a way to take back a correction. Everything is worked out on this device from bundled word lists. The Everyday style shows the bar whenever the keyboard has room. On a short keyboard, such as a phone held sideways, the bar is hidden and settings are on the Fn layer.")
            }
            Section {
                Toggle("Autocorrect prose (English)", isOn: $preferences.settings.autocorrectProse)
                Toggle("Auto-capitalization", isOn: $preferences.settings.autoCapitalize)
                Toggle("“.” shortcut", isOn: $preferences.settings.periodShortcut)
                Toggle("Number row in full layouts", isOn: $preferences.settings.showNumberRow)
            } header: { Text("Everyday typing") } footer: {
                Text("Autocorrect is off until you turn it on. It runs only in fields that ask for it, weighs where you tapped and which word came before, repairs a missed space such as “ofthe”, and never changes a word on your list. Before Space changes a word, the suggestion bar shows the change with your word in quotation marks beside it: tap your word to keep it, or hold it to add it to your list. Press Delete right after a correction, or tap the ↩ suggestion, to take it back. A correction you decline twice is not made again.")
            }
            Section {
                Toggle("Drag or hold the space bar to move the cursor", isOn: $preferences.settings.cursorScrubbing)
            } footer: {
                Text("Drag the space bar sideways to move along the line. Hold it still for a moment, then move in any direction, to steer the cursor like a trackpad.")
            }
        }
        .navigationTitle("Typing & suggestions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What pulling down on each letter does.
struct GesturesView: View {
    @Environment(PreferencesStore.self) private var preferences
    @State private var editingLetter: String?
    @State private var customText = ""
    private static let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)

    var body: some View {
        @Bindable var preferences = preferences
        List {
            Section {
                Toggle("Pull down on a letter", isOn: $preferences.settings.keyGestures)
            } footer: {
                Text("Touch a letter, pull down until its shortcut appears, and let go. Letting go sooner types the letter as usual. In the Terminal profile every letter sends Control with that letter unless you change it here. Shortcuts pause while swipe typing is on, because both use the same movement. In the Everyday style the default shortcuts that delete (D, W, K and U) are off, so a thumb sliding down a key cannot erase what you wrote. Choose one for a letter here and it works in both styles.")
            }
            Section("Letters") {
                ForEach(Self.letters, id: \.self) { letter in row(letter) }
            }
            Section {
                Button("Restore the defaults", role: .destructive) { preferences.settings.gestureOverrides = [:] }
                    .disabled(preferences.settings.gestureOverrides.isEmpty)
            }
        }
        .navigationTitle("Pull-down shortcuts")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Text for \((editingLetter ?? "").uppercased())", isPresented: Binding(get: { editingLetter != nil }, set: { if !$0 { editingLetter = nil } })) {
            TextField("Text to type", text: $customText).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save") {
                if let letter = editingLetter, !customText.isEmpty { set(letter, .text(String(customText.prefix(GestureAction.maximumText)))) }
                editingLetter = nil
            }
            Button("Cancel", role: .cancel) { editingLetter = nil }
        } message: {
            Text("Up to \(GestureAction.maximumText) characters.")
        }
    }

    private func row(_ letter: String) -> some View {
        let settings = preferences.settings
        let override = settings.gestureOverrides[letter].flatMap(GestureAction.init(rawValue:))
        let standard = KeyGestureMap.defaultAction(for: letter, compatibility: settings.compatibility)
        return Menu {
            Button("Default: " + name(standard, letter)) { set(letter, nil) }
            Button("Nothing") { set(letter, .off) }
            Button("Control-\(letter.uppercased()) (Terminal profile)") { set(letter, .control) }
            ForEach(EditingCommand.allCases, id: \.self) { command in
                Button(command.title) { set(letter, .command(command)) }
            }
            Button("Type text…") {
                if case .text(let text)? = override { customText = text } else { customText = "" }
                editingLetter = letter
            }
        } label: {
            LabeledContent {
                Text(name(override ?? standard, letter)).foregroundStyle(override == nil ? Color.secondary : Color.primary)
            } label: {
                Text(letter.uppercased()).font(.system(.body, design: .monospaced)).foregroundStyle(Color.primary)
            }
        }
        .accessibilityIdentifier("gesture.\(letter)")
    }

    private func set(_ letter: String, _ action: GestureAction?) {
        var map = preferences.settings.gestureOverrides
        map[letter] = action?.rawValue
        preferences.settings.gestureOverrides = map
    }

    private func name(_ action: GestureAction, _ letter: String) -> String {
        KeyGestureMap.label(for: action, letter: letter) ?? "Nothing"
    }
}

/// Features that are still being proven. Each is off until turned on.
struct LabsView: View {
    @Environment(PreferencesStore.self) private var preferences

    var body: some View {
        Form {
            Section {
                ForEach(LabFeature.allCases, id: \.self) { feature in
                    Toggle(isOn: Binding(
                        get: { preferences.settings.labs.contains(feature) },
                        set: { on in
                            var labs = preferences.settings.labs
                            if on { labs.insert(feature) } else { labs.remove(feature) }
                            preferences.settings.labs = labs
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feature.title)
                            Text(feature.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("labs.\(feature.rawValue)")
                }
            } footer: {
                Text("Labs features work on this device like everything else in TabForge, and each stays off until you turn it on. They may change or be removed. Features that load extra data are skipped when iOS reports little free memory for the keyboard.")
            }
        }
        .navigationTitle("Labs")
        .navigationBarTitleDisplayMode(.inline)
    }
}
