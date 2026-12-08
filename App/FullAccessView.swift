import SwiftUI
import UIKit
import KeyboardCore

/// What Full Access is, what each feature uses it for, and how to turn it on.
/// The keyboard works without it, so this screen never pushes for it.
struct FullAccessView: View {
    var body: some View {
        List {
            Section {
                Text("TabForge works without Full Access.").font(.headline)
                Text("Typing, the suggestion bar, autocorrect, swipe, snippets, shortcuts and themes all work with Full Access off. It is there for a few extras that iOS allows only with it, such as the keyboard’s Dictate key.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(FullAccessFeature.allCases, id: \.self) { feature in
                    VStack(alignment: .leading, spacing: 5) {
                        Label(feature.title, systemImage: feature.symbol).font(.headline)
                        Text(feature.detail).foregroundStyle(.secondary)
                        Text(feature.access).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("fullAccess.\(feature.rawValue)")
                }
            } header: { Text("What it allows") } footer: {
                Text("Each has its own switch in the keyboard’s gear menu, under “Full Access features”. Dictation inside the keyboard is on as soon as you allow Full Access, because that is what most people allow it for; turn it off there to dictate through this app instead. The others stay off until you turn them on.")
            }
            Section {
                Text("1. Open the Settings app and go to General, Keyboard, Keyboards, TabForge.")
                Text("2. Turn on Allow Full Access.")
                Text("3. Tap Dictate in any app to record right in the keyboard. The first time, TabForge asks for microphone and speech recognition permission in this app. To use the other features, tap the gear and turn them on.")
                Button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .accessibilityIdentifier("fullAccess.openSettings")
            } header: { Text("Turning it on") } footer: {
                Text("Turn it off the same way at any time. The features that need it stop, and everything else keeps working.")
            }
            Section {
                Text("iOS shows the same warning for every keyboard: Full Access lets a keyboard’s developer transmit what you type. That is what the permission makes possible, so it is fair to be careful.")
                Text("TabForge’s keyboard makes no network requests, with or without Full Access. It has no analytics and never stores or sends what you type. The source is public, so this can be checked.")
                NavigationLink(value: SettingsRoute.trust) { Label("What TabForge can see", systemImage: "eye") }
                    .accessibilityIdentifier("fullAccess.trust")
            } header: { Text("The iOS warning") }
        }
        .navigationTitle("Full Access")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension FullAccessFeature {
    var symbol: String {
        switch self {
        case .haptics: "iphone.radiowaves.left.and.right"
        case .pasteKey: "doc.on.clipboard"
        case .saveWords: "text.badge.plus"
        case .dictation: "mic"
        }
    }
}

/// A plain account of what the keyboard reads, keeps and passes on.
struct TrustView: View {
    var body: some View {
        List {
            Section("While you type") {
                Text("iOS gives the keyboard the text near the cursor and tells it which kind of field is in focus. TabForge uses that, in memory, to pair brackets, suggest and correct words, and choose which keys to show. It is gone when the keyboard closes.")
                Text("iOS never shows TabForge passwords typed in secure fields; it swaps in its own keyboard there.").foregroundStyle(.secondary)
            }
            Section("What the keyboard keeps") {
                Text("Your settings, snippets, shortcuts and themes.")
                Text("Words you choose to add from the suggestion bar.")
                Text("If you turn on “Learn my tap positions”: the average offset of your taps on each key. No words or text.")
                Text("Nothing else. What you type, swipe or dictate is never stored, logged or used to train anything.").foregroundStyle(.secondary)
            }
            Section("Between this app and the keyboard") {
                Text("This app writes your settings, snippets and word lists to a folder the two share on this device. The keyboard reads it.")
                Text("When you dictate through this app, the text you approve waits in that folder. The keyboard accepts it once, within five minutes. After that it is ignored, and this app deletes it the next time it opens.")
                Text("With Full Access and the “Save added words to the app” switch on, the keyboard writes the words you added to that folder so this app can list them. That is the only thing the keyboard ever writes there. With Full Access it also deletes dictated text from the folder once it has used it.")
            }
            Section("With Full Access on") {
                Text("Paste reads the clipboard only at the moment you press the Paste key.")
                Text("Dictation inside the keyboard uses the microphone only from when you tap Dictate until you tap the check or the X, while a moving line shows it is listening. It recognizes speech on the device and reaches the microphone through a small page built into the keyboard, which loads nothing from the internet.")
                Text("The keyboard still makes no network requests.").foregroundStyle(.secondary)
            }
            Section("Diagnostics") {
                Text("The keyboard can show measurements about itself, such as memory in use and whether it could read its settings. A report contains numbers and fixed words only, and leaves the keyboard only when you send it to this app or type it somewhere yourself.")
            }
        }
        .navigationTitle("What TabForge can see")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A report the keyboard sent about the device it runs on.
struct DeviceChecksView: View {
    /// A binding, so a report that arrives while the app is already open shows
    /// up even when the navigation destination was built before it arrived.
    @Binding var report: DeviceCheckReport?
    @State private var copied = false

    var body: some View {
        List {
            if let report {
                Section {
                    ForEach(report.lines, id: \.self) { Text($0) }
                } header: { Text("Report from the keyboard") } footer: {
                    Text("Measured by the keyboard just before it opened this screen. It contains numbers and fixed words only.")
                }
                Section("What this tells you") {
                    ForEach(Self.findings(report), id: \.self) { Text($0) }
                }
                if !report.recentSteps.isEmpty {
                    Section("Recent steps") {
                        ForEach(Array(report.recentSteps.enumerated()), id: \.offset) { _, entry in
                            LabeledContent(entry.step.rawValue, value: entry.footprintMB.map { "\($0) MB" } ?? "")
                                .font(.system(.footnote, design: .monospaced))
                        }
                    }
                }
                Section {
                    Button(copied ? "Copied" : "Copy the report", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = Self.text(report)
                        copied = true
                    }
                    .accessibilityIdentifier("checks.copy")
                }
            } else {
                Section {
                    Text("No report yet.").font(.headline)
                    Text("Open TabForge in another app, tap the gear, choose Diagnostics, then “Send this report to the TabForge app”. The keyboard measures its memory and whether it can read its settings, and opens this screen with the result.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text("Some behavior can only be checked on a real iPhone or iPad: whether the keyboard reads this app’s settings with Full Access off, how much memory iOS allows it, and whether it can open this app. This screen shows what your device reports.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Device checks")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func findings(_ report: DeviceCheckReport) -> [String] {
        var findings: [String] = []
        switch (report.sharedSettings, report.fullAccess) {
        case (.readable, false): findings.append("The keyboard reads this app’s settings with Full Access off.")
        case (.readable, true): findings.append("The keyboard reads this app’s settings. Send a report with Full Access off to check that case.")
        case (.noFile, _): findings.append("The keyboard reached the shared folder, but this app has not saved settings there yet. Change a setting here and send another report.")
        case (.unreadable, _): findings.append("The keyboard could not read the shared settings on this device. It is using its own saved settings.")
        case (.notConfigured, _): findings.append("This build has no shared folder, so the keyboard keeps its own settings.")
        }
        findings.append(report.fullAccess
            ? "The keyboard opened this app, so the Dictate key can hand off to it."
            : "The keyboard opened this app with Full Access off, so the links in its gear menu work here. The Dictate key itself needs Full Access.")
        if let limit = report.limitMB {
            findings.append("iOS allows the keyboard about \(limit) MB on this device. TabForge turns off its larger features well before that.")
        } else {
            findings.append("iOS did not report a memory limit for the keyboard.")
        }
        return findings
    }

    static func text(_ report: DeviceCheckReport) -> String {
        var lines = report.lines
        if !report.recentSteps.isEmpty {
            lines.append("Recent steps: " + report.recentSteps.map { $0.step.rawValue + ($0.footprintMB.map { " \($0) MB" } ?? "") }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}
