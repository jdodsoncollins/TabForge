import SwiftUI
import UIKit
import UniformTypeIdentifiers
import KeyboardCore
@preconcurrency import AVFoundation

/// A request from the keyboard's Dictate key.
struct DictationTicket: Identifiable, Hashable {
    let id: UUID
}

/// Records speech for the keyboard. iOS does not let a keyboard record
/// without Full Access, so the Dictate key opens this screen. The person
/// reviews the text, sends it, and returns to the app they were typing in,
/// where the keyboard inserts it once. Speech is recognized on the device and
/// the audio is never stored. The keyboard accepts the text once, within five
/// minutes; after that it is ignored, and the app deletes the file the next
/// time it opens (the keyboard can delete it only with Full Access).
struct DictationView: View {
    let ticket: DictationTicket
    let handoff: DictationHandoffFile?
    var startsRecording = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PreferencesStore.self) private var preferences
    @State private var recorder = SpeechRecorder.dictation()
    @AppStorage("dictation.spokenSymbols") private var convertSymbols = false
    @State private var sent = false
    @State private var copied = false
    @State private var problem: String?

    private var result: String {
        let replaced = WordsFile.apply(preferences.settings.replacements, to: recorder.transcript)
        return convertSymbols ? SpokenCode.convert(replaced) : replaced
    }

    private var busy: Bool { recorder.isPreparing || recorder.isRecording || recorder.isFinalizing }
    private var isEmpty: Bool { result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                if sent { sentSection } else { recordSection }
                if !sent {
                    Section("Text") {
                        TextEditor(text: $recorder.transcript).frame(minHeight: 120)
                            .accessibilityLabel("Dictated text")
                            .accessibilityIdentifier("dictation.text")
                            .disabled(busy)
                        Toggle("Convert spoken symbols to code", isOn: $convertSymbols)
                        if convertSymbols || !preferences.settings.replacements.isEmpty, !isEmpty, result != recorder.transcript {
                            Text(result).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                                .accessibilityIdentifier("dictation.preview")
                        }
                    }
                    Section {
                        Button("Send to the keyboard", systemImage: "keyboard", action: send)
                            .disabled(isEmpty || busy || handoff == nil)
                            .accessibilityIdentifier("dictation.send")
                        Button(copied ? "Copied" : "Copy instead", systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                            .disabled(isEmpty || busy)
                            .accessibilityIdentifier("dictation.copy")
                        if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                    } footer: {
                        Text(handoff == nil
                             ? "This build can’t pass text to the keyboard, so copy it and paste it where you were typing."
                             : "Speech is recognized on this device and the audio is not kept. The keyboard accepts the text once, within five minutes. Copy keeps it on this device’s clipboard for five minutes.")
                    }
                }
            }
            .navigationTitle("Dictate").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { recorder.cancel(); dismiss() }
                        .accessibilityIdentifier("dictation.close")
                }
            }
            .task { if startsRecording { await recorder.start() } }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.didBecomeInactiveNotification)) { notification in
                if let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext,
                   context.source == .system { recorder.cancel() }
            }
            .onDisappear { recorder.cancel() }
            .onChange(of: scenePhase) { _, phase in
                guard phase != .active else { return }
                recorder.cancel()
                // Once the text is on its way there is nothing left to do here.
                if sent, phase == .background { dismiss() }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder private var recordSection: some View {
        Section {
            Button {
                if recorder.isRecording { recorder.finishRecording() } else { Task { await recorder.start() } }
            } label: {
                Label(recorder.isRecording ? "Stop" : recorder.isPreparing ? "Preparing…" : recorder.isFinalizing ? "Finishing…" : "Record",
                      systemImage: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).disabled(recorder.isPreparing || recorder.isFinalizing)
            .accessibilityIdentifier("dictation.record")
            if recorder.isRecording {
                Label("Listening", systemImage: "waveform").foregroundStyle(.secondary)
            }
            if let error = recorder.error { Text(error).font(.footnote).foregroundStyle(.red) }
            if recorder.needsPermission {
                Button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .accessibilityIdentifier("dictation.openSettings")
            }
        } footer: {
            Text("Say what you want typed, then stop. Your replacements from “Your words” are applied. The first time, iOS asks for the microphone and Speech Recognition. Its message says speech can be sent to Apple; TabForge requires recognition on this device and does not record if that is unavailable.")
        }
    }

    @ViewBuilder private var sentSection: some View {
        Section {
            Label("Ready for the keyboard", systemImage: "checkmark.circle.fill").font(.headline)
                .accessibilityIdentifier("dictation.sent")
            Text("Go back to the app you were typing in. Tap the back link at the top-left corner of the screen, or switch apps. TabForge inserts the text when its keyboard appears.")
            Text("If the cursor has moved to a different field, the keyboard asks before inserting.").foregroundStyle(.secondary)
        }
        Section {
            Button("Remove the text", systemImage: "trash", role: .destructive) {
                handoff?.remove()
                sent = false
            }
            .accessibilityIdentifier("dictation.remove")
        } footer: {
            Text("The keyboard accepts the text once, within five minutes. After that it is ignored, and TabForge deletes it the next time this app opens.")
        }
    }

    private func send() {
        recorder.cancel()
        guard let handoff, handoff.write(DictationResult(id: ticket.id, text: result)) else {
            problem = "The text couldn’t be passed to the keyboard. Copy it instead."
            return
        }
        problem = nil
        sent = true
    }

    private func copy() {
        // Kept on this device, and only as long as the handoff would last.
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: result]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(DictationResult.lifetime)])
        copied = true
    }
}
