# Working on TabForge

TabForge is a native iOS/iPadOS programming keyboard. A keyboard handles sensitive input, so small, reviewable changes and accurate privacy documentation matter as much as new features. Read [DESIGN.md](DESIGN.md), [PRIVACY.md](PRIVACY.md), and [SECURITY.md](SECURITY.md) before changing input or storage behavior.

## Project map

- `Sources/KeyboardCore`: platform-independent editing, shortcuts, formatting, preferences models, autocorrection policy, and experimental swipe decoding. This is the local Swift package.
- `Sources/KeyboardUI`: shared UIKit keyboard, document adapters, palettes, geometry, spelling service, and preference persistence. Compiled into both the app and extension.
- `KeyboardExtension`: `UIInputViewController` lifecycle, the host application's `UITextDocumentProxy` bridge, opening the companion app, and in-keyboard dictation.
- `App`: companion settings and information, playground, keyboard/layout previews, native UIKit editor, word lists, and on-device dictation and voice input.
- `Tests/KeyboardCoreTests`: Swift package tests. `UnitTests`: hosted UIKit tests. `UITests`: app UI flows.
- `project.yml`: XcodeGen source of truth. Regenerate `ScriptKeyboard.xcodeproj` after changing targets, files, or build settings.

Use Xcode 27.1 or later with Swift 6. The deployment minimum is iOS/iPadOS 27.0; Duo-specific APIs must remain guarded by availability checks for 27.1. Use your own signing team, bundle identifiers and provisioning for device builds. Copy `.env.example` to ignored `.env`, then run `python3 Scripts/configure-build.py` to generate the ignored local Xcode configuration. The keyboard requests Full Access as an option and must work fully without it. The app and keyboard share an App Group (`TABFORGE_APP_GROUP`) that the app writes; the keyboard writes there only as described under Privacy and dependencies. Keep signing credentials and local signing overrides out of version control.

## Build and verification

Run platform-independent tests with:

```sh
swift test
```

For UIKit and UI tests, choose an available simulator from `xcrun simctl list devices available` and run:

```sh
xcodebuild -project ScriptKeyboard.xcodeproj -scheme ScriptKeyboard \
  -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' \
  CODE_SIGNING_ALLOWED=NO test
```

When changing `project.yml`, run `xcodegen generate` and include the generated project changes. Run focused tests during development, then the suites relevant to the final change. Add regression coverage for input correctness, lifecycle, or layout failures; avoid tests that merely repeat implementation details.

Local StoreKit tests require exclusive simulator ownership: wait for the previous `xcodebuild` process to exit before starting another run on that simulator. A serial test plan does not serialize independent processes. See [StoreKit testing](docs/storekit-testing.md).

The checked-in project references public `Configuration/Build.xcconfig`, which optionally includes ignored `Configuration/Signing.local.xcconfig`. Normal regeneration from `project.yml` preserves symbolic identifiers and does not copy local values into the project. Ignored legacy `project.local.yml` and private release records may also exist on a maintainer's machine. Do not publish them. If a private spec was used to regenerate the project, regenerate from public `project.yml` before committing so personal team/profile configuration stays out of the public project. Treat env files as data; do not source or evaluate them.

Input and layout changes need coverage across a narrow phone, landscape phone, iPad, and the relevant Duo poses. Include short windows, safe areas, compact height, and accessibility settings when affected. A change to row heights or to the requested keyboard height must also be opened in the companion's Playground, in both styles, with the style chosen before the keyboard first opens as well as from the gear menu, on the closed Duo and a phone: the Playground hosts the keyboard as an input view, UIKit sets that view's safe area from the height it is given, and neither the hosted layout tests nor the keyboard in another app exercises that (build 25 froze there; `testEverydayChosenInSettingsOpensAtOneHeightInThePlayground` and `testPlaygroundKeyboardGetsTheHeightItRequests` are the UI tests to run on the closed Duo). Simulator coverage does not prove physical multitouch, palm rejection, microphone availability, memory-pressure survival, or compatibility with every terminal client. Record those limits honestly.

## Input correctness

- Keep UIKit work on the main actor and preserve Swift 6 concurrency checks.
- Keep `KeyboardCore` free of UIKit. Extend `TextDocument` or its adapters when a platform capability is needed.
- Treat proxy context as partial and nullable. Never interpret missing text as proof of a document boundary. Decline destructive edits when the required range or cursor movement cannot be verified. UIKit reports an empty field as missing context, not as an empty string, and test documents do the opposite: cover both. The two places that read missing context as empty are deliberate and narrow: a word this keyboard typed in full may begin there only while the host shows it with nothing before it, and `replaceTextBeforeCursor` accepts it only after deleting everything it could see.
- Respect UTF-16 offsets for UIKit selection and movement, and composed-character boundaries for user-facing character operations. Test emoji and combining marks when touching these paths.
- Preserve release-inside/cancellation behavior, overlapping presses, rollover (a held character key is typed when the next key goes down, and its own release then types nothing), modifier snapshots, and deferred grid rebuilds while keys are held. Do not turn typing into an exclusive-touch interaction.
- Keep Code editor, Terminal, and Remote desktop behavior explicit. Text insertion is not hardware-key injection. Do not silently send unsupported shortcuts as ordinary characters.
- Leave autocorrection and swipe opt-in. Respect host field traits and profile restrictions. Keep immediate correction rejection safe across cursor changes and host callbacks. The preview of a correction, on the suggestion bar and on the space bar, must come from the same code path as the correction, so the two cannot disagree, a preview must never learn from or act on the word, and it must not be worked out between two key presses.

## Privacy and dependencies

- Never log, transmit, analyze, or persist host typing, surrounding text, selected text, swipe traces, speech audio, transcripts, or supplementary lexicon entries for diagnostics or model training.
- Existing deliberate storage is limited to the keyboard extension's local preferences/snippets, the words a person adds in the keyboard, a pending dictation request (a random number, time and document identifier, never text), the companion's shared keyboard settings file and dictation handoff file in the App Group, and the companion playground draft. Document any intentional change to storage, permissions, or data flow in the same change.
- The companion writes keyboard settings and snippets to the shared file; the keyboard only reads it and merges per field and per snippet (`SettingsRecord`). The extension changes the App Group in exactly two ways, both only with Full Access: `publishSavedWords` writes the words the person added when they turned on that switch, and the keyboard deletes dictated text it has used. Add no other write without updating PRIVACY.md and the website policy. Never put host text, typing context, tap offsets, the playground draft, or Full Access opt-ins in a shared file. Preserve the existing keyboard-local record without importing or erasing records from builds before 11 or older companion preferences.
- Full Access is requested as an option (`RequestsOpenAccess` and `KeyboardCapabilities.requestsFullAccess` must agree; a hosted test checks it). Working well without it comes first: route any feature that needs it through `FullAccessFeature` and `KeyboardCapabilities`, give it its own switch in the keyboard, and never make an existing feature depend on it. The Dictate key is the one feature that became Full Access only after it existed (the maintainer's choice in December 2026, before 2.0.0 shipped): without Full Access the keyboard cannot record and iOS may silently ignore its request to open the app. New features stay off until the person turns them on. In-keyboard dictation is the one exception (`FullAccessFeature.startsOn`, chosen by the maintainer in December 2026): it is on as soon as Full Access is granted, until turned off. A new Full Access feature is a privacy change that must update PRIVACY.md, the website policy and the app's Full Access screen together.
- The keyboard makes no network requests, with or without Full Access. The hidden web view used by in-keyboard dictation loads only its bundled page, whose content policy refuses every network load; keep it that way.
- `tabforge://` links and words files are untrusted input. Links choose a screen or carry a request number or a bounded diagnostics report, never typed text. Diagnostics hold numbers and fixed words only.
- Keep snippet drafts in a separate local buffer. Editing or cancelling a snippet must not modify the host document; inserting a saved snippet is a separate user action.
- Do not add analytics, advertising, remote configuration, cloud spelling, or a cloud speech fallback. User-initiated external links and Apple system features must remain clearly identified.
- Keep speech recording explicitly initiated by the user, with on-device recognition required and cleanup on cancellation, interruption, backgrounding, and dismissal. Without Full Access the keyboard offers no Dictate at all (`CodingKeyboardView.offersDictate`): no toolbar key, bar button, gear menu entry or pull-down shortcut, and the last row of the gear menu says why. Never draw a Dictate control that can do nothing. With Full Access, the key records inside the keyboard (behind its switch, which starts on, and a memory check), shows the listening strip while the microphone is in use, and must fall back to the companion app handoff on any failure, saying why. A recording must never end without a reason on screen. Only loudness numbers reach the strip.
- Credit adapted code where it lives and in THIRD_PARTY_NOTICES.md and the app's Built with list. Re-implement an idea from closed-source software from its public behavior only; never copy its code, data or assets.
- Review both code and bundled data licenses before adding a dependency. Preserve notices and verify compatibility with the repository's MIT license. A research candidate is not a shipped dependency.
- Use synthetic text in tests, screenshots, benchmarks, issue reports, and logs. Do not commit private account records, signing material, device inventories, personal documents, or build/upload artifacts.

## Performance and accessibility

Keep ordinary key presses cheap. Bound context reads, avoid copying a whole document per character, reuse the key grid, and release gesture traces, spelling resources, modifier state, timers, and tasks when no longer needed. Measure a suspected regression with the same workload and configuration before claiming an improvement. iOS may terminate a keyboard extension at any time; no change can promise immunity from eviction.

Preserve VoiceOver names and keyboard traits, selected modifier state, Caps Lock actions, usable hit targets, Bold Text, Dynamic Type in settings, contrast, and predictable focus order. Use public UIKit behavior; do not claim access to Apple's private keyboard touch classifier, QuickPath decoder, or prediction engine.

Keep documentation aligned with what ships. Describe limitations directly, and separate automated evidence from physical-device or third-party-host validation still required.
