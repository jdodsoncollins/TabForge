import SwiftUI
import KeyboardCore

@main
struct ScriptKeyboardApp: App {
    @State private var preferences: PreferencesStore
    @State private var tipStore = TipStore()
    init() {
        let uiTesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
        if uiTesting {
            UserDefaults.standard.removeObject(forKey: "playground.draft")
        }
        _preferences = State(initialValue: PreferencesStore(local: nil, sharing: Self.sharing(uiTesting: uiTesting)))
    }

    /// The app's keyboard settings are the copy it shares with the keyboard,
    /// so the Playground, Layouts and Themes configure TabForge in other apps.
    /// UI tests use a fresh temporary file and never change the installed keyboard.
    private static func sharing(uiTesting: Bool) -> PreferencesStore.Sharing {
        guard !uiTesting else {
            let url = URL.temporaryDirectory.appending(path: "ui-testing-" + SharedSettingsFile.fileName, directoryHint: .notDirectory)
            try? FileManager.default.removeItem(at: url)
            return .publish(SharedSettingsFile(url: url))
        }
        return SharedSettingsFile.appGroup().map(PreferencesStore.Sharing.publish) ?? .off
    }
    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environment(preferences)
                .environment(tipStore)
                .tint(Color(uiColor: ScriptTheme.accent))
                .task { tipStore.startTransactionListener() }
        }
    }
}

private enum AppTab: Hashable { case playground, layouts, settings }

struct AppRootView: View {
    @Environment(PreferencesStore.self) private var preferences
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = AppTab.playground
    @State private var settingsPath: [SettingsRoute] = []
    @State private var report: DeviceCheckReport?
    @State private var dictation: DictationTicket?
    private let uiTesting: Bool
    /// Where dictated text waits for the keyboard. UI tests use a temporary
    /// file and never touch the installed keyboard's folder.
    private let handoff: DictationHandoffFile?

    init() {
        let uiTesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
        self.uiTesting = uiTesting
        handoff = uiTesting
            ? DictationHandoffFile(url: URL.temporaryDirectory.appending(path: "ui-testing-" + DictationResult.fileName, directoryHint: .notDirectory))
            : DictationHandoffFile.appGroup()
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Playground", systemImage: "chevron.left.forwardslash.chevron.right", value: .playground) {
                NavigationStack { PlaygroundView(openSettings: { tab = .settings }) }
            }
            Tab("Layouts", systemImage: "keyboard", value: .layouts) {
                NavigationStack { LayoutsView() }
            }
            Tab("Settings", systemImage: "slider.horizontal.3", value: .settings) {
                NavigationStack(path: $settingsPath) {
                    SettingsView()
                        .navigationDestination(for: SettingsRoute.self) { route in destination(route) }
                }
            }
        }
        .onOpenURL { url in
            if let link = TabForgeLink(url: url) { open(link) }
        }
        .fullScreenCover(item: $dictation) { ticket in
            DictationView(ticket: ticket, handoff: handoff, startsRecording: !uiTesting)
                .environment(preferences)
                .tint(Color(uiColor: ScriptTheme.accent))
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { activate() } }
        .task {
            activate()
            // UI tests open a link the way the keyboard would.
            let arguments = ProcessInfo.processInfo.arguments
            if uiTesting, let index = arguments.firstIndex(of: "--link"), arguments.indices.contains(index + 1),
               let url = URL(string: arguments[index + 1]), let link = TabForgeLink(url: url) { open(link) }
        }
    }

    @ViewBuilder private func destination(_ route: SettingsRoute) -> some View {
        switch route {
        case .typing: TypingOptionsView()
        case .words: WordsView()
        case .gestures: GesturesView()
        case .labs: LabsView()
        case .fullAccess: FullAccessView()
        case .trust: TrustView()
        case .deviceChecks: DeviceChecksView(report: $report)
        }
    }

    /// Picks up what changed while the app was away: the shared settings,
    /// words the keyboard saved for the app, and dictated text nobody collected.
    private func activate() {
        preferences.refresh()
        preferences.mergeSavedWords()
        handoff?.removeIfExpired()
    }

    /// A link from the keyboard. Links carry a screen to show, a random
    /// request number, or measurements; never typed text.
    private func open(_ link: TabForgeLink) {
        switch link {
        case .settings: show([])
        case .fullAccess: show([.fullAccess])
        case .words: show([.words])
        case .checks(let received):
            report = received
            show([.deviceChecks])
        case .dictate(let id):
            dictation = DictationTicket(id: id)
        }
    }

    private func show(_ path: [SettingsRoute]) {
        dictation = nil
        tab = .settings
        settingsPath = path
    }
}
