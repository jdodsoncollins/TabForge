# TabForge: Code Keyboard

An MIT-licensed iOS keyboard for programming, scripting, terminals and remote desktops. Native UIKit input, a SwiftUI companion app, and an inspectable local editing engine.

[Website](https://www.jeremycollins.net/tabforge) · [Source](https://github.com/jdodsoncollins/TabForge) · [Support](docs/SUPPORT.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Design](DESIGN.md) · [Contributing](CONTRIBUTING.md)

![TabForge overview showing Tab and Outdent, brackets, shortcuts, and Delete line on iPhone, iPhone Duo, and iPad, including Duo opening into laptop mode](docs/images/tabforge-overview.gif)

[Watch the 15-second video](https://www.jeremycollins.net/tabforge#overview). Native Simulator footage with synthetic code.

Support: [jeremy@jeremycollins.net](mailto:jeremy@jeremycollins.net). Use [private security reporting](SECURITY.md) for vulnerabilities, and synthetic examples for public bug reports.

## Privacy and transparency

A keyboard handles sensitive text. TabForge has no backend, analytics, advertising, account service or automatic diagnostic uploader. The optional companion Tip Jar uses Apple’s StoreKit service for purchases. The extension does not record a keystroke history or transmit typing, and it makes no network requests. From version 2.0 it asks for Full Access as an option: everything except a few clearly marked extras works without it.

The keyboard saves its preferences and custom snippets in its own local container. Manage them from the keyboard's gear menu in any app, or from the companion Playground: the app writes its changes to a shared App Group file that the keyboard reads, and only reads, the next time it opens. The companion app **does save its playground draft locally**; the draft is never shared. Voice input requires on-device recognition; it has no cloud fallback. User-triggered sharing, host apps, Apple system features and device backups have their own data handling. Read [PRIVACY.md](PRIVACY.md) for the complete boundaries, migration limits, and storage details.

Four extras need Full Access because iOS allows them only with it: haptic feedback, a Paste key, saving words added in the keyboard to the app, and the Dictate key, which records inside the keyboard. Each has its own switch in the keyboard. Dictation inside the keyboard is on as soon as Full Access is allowed; the other three stay off until turned on. While Full Access is off the keyboard shows no Dictate key, and the end of its gear menu says why. The app explains what each one uses under Settings → Full Access and Settings → What TabForge can see.

The app's Settings screen links directly to this repository, its privacy documentation and its security policy. Licenses & notices displays the bundled MIT license and third-party notices offline. Public source makes review possible; it is not a claim of an independent security audit or proof that a distributed binary matches a particular commit.

The bottom of Settings includes framework and palette credits, creator details, and an Other Apps page for Codable, Taktung and Paper & Grain. Their icons are bundled; external pages open only when selected.

The published October 27 [privacy policy](https://www.jeremycollins.net/tabforge/privacy) and [product page](https://www.jeremycollins.net/tabforge) describe optional Apple-operated tips while all features remain free, and credit the bundled word lists, word frequencies, and theme colors. The policy opens with a summary of what stays on the device and which features are optional, and covers the fixed English/programming vocabularies, nearby-word ranking, optional on-device tap learning (version 1.1.0), Apple's payment handling, bounded in-memory transaction deduplication and the absence of a TabForge backend, upload or purchase history. Keyboard settings remain local and companion previews stay temporary, with no Full Access or App Group sharing. The App Store's published Data Not Collected label was freshly verified. Read [PRIVACY.md](PRIVACY.md) for the implementation boundaries.

## See the keyboard

TabForge running in Apple's Simulator, with real device frames and synthetic code. These captures show the companion playground; keyboard space and control-sequence support depend on the host app.

| iPhone | iPad |
| --- | --- |
| <img src="docs/images/keyboard-iphone.webp" width="260" alt="TabForge on an iPhone, with programming punctuation above the letter keys"> | <img src="docs/images/keyboard-ipad.webp" width="360" alt="TabForge on an iPad, with an expanded keyboard including number and symbol rows"> |

| Duo closed | Duo open | Duo partially opened |
| --- | --- | --- |
| <img src="docs/images/keyboard-duo-closed.webp" width="240" alt="Closed iPhone Duo showing the wider phone keyboard layout"> | <img src="docs/images/keyboard-duo-open.webp" width="340" alt="Open iPhone Duo showing the expanded keyboard layout"> | <img src="docs/images/keyboard-duo-tabletop.webp" width="280" alt="Partially opened iPhone Duo with the editor above the hinge and the keyboard on the lower display"> |

The Duo tabletop capture shows the keyboard using the lower display in the playground. It does not establish that every third-party app permits the same layout. [Capture and artwork provenance](docs/design-assets.md) distinguishes these Simulator images from physical-device validation.

## Keyboard features

- Accessible braces, brackets, angle brackets and full ASCII punctuation; Tab, indent/outdent, Delete Line, arrows, Ctrl, Option, Command and Escape.
- One short-press gear menu for editing actions, code suggestions or swipe alternatives, quick preferences, complete keyboard settings, and snippet creation, editing, deletion, and insertion. The companion Playground's gear configures the installed keyboard too.
- Width-based phone, wide-phone, expanded and iPad/Studio layouts. Guarded Duo fold/camera geometry supports open and tabletop layouts.
- Four compact rows for landscape phones and short windows, with an Fn editing layer at the same height. Automatic, Compact and Full height preferences.
- A globe key wherever iOS asks for one and on every layout wider than a portrait phone, including each Duo pose. Hold it to choose from all keyboards. Next keyboard, the gear menu's first item, and an optional toolbar globe also switch.
- iOS Standard follows system Light/Dark; Darcula, Dracula and Nord provide code palettes. Light, Dark and Tinted app icons are included.
- Code editor, Terminal · ANSI and literal Remote desktop profiles. Host/client support determines which control sequences work.
- Optional conservative English prose autocorrect using Apple's public spelling service and supplementary lexicon. It defaults off, respects eligible host fields and skips code-like input. Space commits, as does sentence punctuation in the Everyday style; once typing pauses, the space bar says what it is about to change the word to, and the suggestion bar shows the same with the word as typed beside it to keep; immediate Delete restores the original spelling. Contractions typed without the apostrophe get it.
- Opt-in experimental swipe recognition over a bundled English and programming vocabulary, and companion voice-to-code with transcript review.
- An Everyday style on Apple's rows for messages and notes, with a suggestion bar, long-press accents, an optional number row, and a space bar that works as a trackpad after a still hold. The Code style can show the same bar.
- Suggestions and corrections that weigh the previous word using a bundled word-pair table, repair a missed space, and never touch words on your list. A built-in list of programming terms keeps names such as GitHub and kubectl intact.
- Pull down on a letter to run a shortcut you choose (in Terminal, Control with that letter); arithmetic typed before the cursor is answered in the bar in decimal, hex and binary; case conversion; snippets with tab stops.
- With Full Access, a Dictate key in the Code toolbar beside the gear and on the Everyday bar. It records on device inside the keyboard, or opens the app to record and returns the reviewed text to the keyboard once. Without Full Access the key is hidden. Words files in the open `.hexwords` format from the Hex project can be imported after review and exported.
- Labs, off until turned on: emoji shortcodes, larger touch areas for likely letters, and matching the style to the field.
- Diagnostics in the gear menu that report memory and settings access as numbers and fixed words only, for checks that need a real device.
- Opt-in English autocorrect that weighs where each key was tapped and how common each word is, with optional on-device tap learning that stores only per-key offsets.
- Native playground selection, undo, syntax highlighting, line numbers and system Writing Tools where supported.
- Keyboard accessibility labels/state, overlapping key handling, Bold Text and Dynamic Type in settings. Physical assistive-technology and touch coverage has limits documented below.

## Optional Tip Jar (version 1.0.1)

The companion app's submitted update has a Tip Jar with **Kind, Thoughtful, Wonderful, Incredible, and Extraordinary Tips** at US base prices of **$0.99, $1.99, $2.99, $3.99, and $4.99**. Actual prices come from StoreKit in the customer's storefront currency. Tips are voluntary, repeatable consumable purchases; they unlock no features and are not subscriptions. The app and keyboard remain free to use.

The live version 1.0 (12) does not include tips. Version 1.0.1 (15) and all five tips were submitted on October 21, 2026 and are awaiting App Review; the version and review submission read WAITING_FOR_REVIEW, with release after approval configured. Build 15 is VALID and available to the existing internal TestFlight group. It adds scene-aware Apple purchase presentation and Paper & Grain beside Codable and Taktung in Other Apps. All 22 focused checks across Duo, phone and iPad and all 24 archive/export checks passed. A completed physical TestFlight sandbox purchase remains unverified. See [setup, privacy boundaries, and test instructions](docs/tip-jar.md).

## Build and enable

The app requires **Xcode 27.1 or later**, Swift 6 and **iOS/iPadOS 27.0+**. Duo-specific geometry is availability-guarded for 27.1. `KeyboardCore` is a standalone Swift package with a macOS 15 minimum.

Clone the repository, open `ScriptKeyboard.xcodeproj`, and choose the `ScriptKeyboard` scheme and an installed iOS simulator. The checked-in configuration uses generic `org.example.TabForge` identifiers and no signing team. The playground works before enabling the system extension. For a command-line Simulator build, pass `CODE_SIGNING_ALLOWED=NO`.

For a physical device or your own distribution, create a private configuration:

```sh
cp .env.example .env
# Edit .env with your Apple Developer team and unique app bundle ID.
python3 Scripts/configure-build.py
```

The two settings are `TABFORGE_DEVELOPMENT_TEAM` and `TABFORGE_BUNDLE_IDENTIFIER`. Register your app identifier and its `.Keyboard` extension identifier with your Apple Developer account. Test bundle IDs are derived with `.Tests` and `.UITests` suffixes. Xcode uses automatic signing with your local team. The app and extension share the App Group `group.` plus your app identifier (`TABFORGE_APP_GROUP` in `Configuration/Build.xcconfig`); register it for your team. The keyboard does not request Full Access. Unsigned Simulator builds have no App Group, so the companion's settings then stay in memory.

The script treats `.env` as data, validates identifiers, and writes `Configuration/Signing.local.xcconfig` with owner-only permissions. It does not run shell commands, fetch credentials, change the checked-in project, or print your values. Both files are ignored by Git. Run it again after changing `.env`; use `--check` to validate without writing. The public `Configuration/Build.xcconfig` optionally includes this local file, so XcodeGen regeneration keeps the public project generic. Remove the local file to return to the unsigned Simulator defaults.

No source edit is needed. Changing a distribution's identifiers creates different containers; this setup does not migrate existing drafts or snippets.

In iOS Settings, choose **General → Keyboard → Keyboards → Add New Keyboard → TabForge**, then use the globe to switch keyboards. Keyboard preferences and snippets stay in the keyboard's own local storage. Change them from its gear menu, or in the companion app, whose changes the keyboard picks up the next time it opens.

Internal targets retain the `ScriptKeyboard` name. Keep private signing overrides, credentials and provisioning profiles out of version control.

`project.yml` is the XcodeGen source of truth. The generated project is checked in. If you change the spec, regenerate with:

```sh
xcodegen generate
```

There are no external Swift package or runtime SDK dependencies. Apple system frameworks and palette/asset provenance are described in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Test

```sh
swift test
python3 -m unittest discover -s Scripts/tests
xcodebuild -project ScriptKeyboard.xcodeproj -scheme ScriptKeyboard \
  -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' \
  CODE_SIGNING_ALLOWED=NO test
```

Choose an installed simulator with `xcrun simctl list devices available`. Core tests run in GitHub Actions; hosted UIKit/UI tests require the matching Xcode and simulator runtime. [Verification](docs/verification.md) distinguishes automated evidence from device checks. [AGENTS.md](AGENTS.md) provides contributor and coding-agent guidance.

## Platform limits

`UITextDocumentProxy` inserts text and exposes partial, nullable context; it cannot synthesize arbitrary hardware events. ANSI/control sequences work only when the terminal or remote client forwards them. Line edits decline when boundaries or cursor movement cannot be verified. Secure/password and phone fields use Apple's keyboard, and apps can decline custom keyboards.

Without Full Access a keyboard cannot use the microphone, and iOS may ignore a keyboard's request to open its app without saying so, so the Dictate key is shown only while Full Access is on; without it, the last row of the gear menu explains this, and iOS's own dictation key and the app's Voice to code remain. With Full Access, Dictate records inside the keyboard, with a live listening strip, an X to cancel and a check to insert; that relies on behavior Apple does not document, has not been proven on every device, and falls back to recording in the companion app if it fails, if its switch is off, or if memory is short, in which case the keyboard says why. The text then comes back when you return. iOS documents no way for a keyboard to open its app; where a host blocks it, open TabForge yourself. iOS controls system dictation availability. Dictation and voice to code require explicit microphone/Speech permissions and downloaded on-device English support. System Writing Tools and Dictation follow Apple's own availability and privacy rules.

Swipe is experimental. Its offline dictionary includes 38,604 English word forms plus programming terms, ranked by bundled word frequencies and the word before, and it can also produce names already used near the cursor. On 16,830 held-out real swipes of dictionary words from FUTO's public dataset, its first guess is right 90% of the time and the word is in its top three 97% of the time ([swipe accuracy](docs/swipe-accuracy.md)); other identifiers and other languages may need tap typing. Apple's QuickPath decoder is not a public dependency. [Research](docs/swipe-engine-research-2026-10-17.md) covers possible replacements and their separate code, data and model licenses; none of those engines is integrated. [Dictionary provenance and reproduction](docs/swipe-lexicon.md), [frequency provenance](docs/word-frequency.md), [word-pair provenance](docs/word-pairs.md) and [emoji shortcode provenance](docs/emoji-shortcodes.md) document the bundled data, and [words files](docs/words-file.md) describes the shared word-list format.

UIKit controls preserve cancellation, release-inside behavior, expanded hit regions, overlapping presses with rollover, and modifier snapshots. Apple's private keyboard touch classifier is unavailable. Physical palm/edge rejection, full assistive-technology typing, floating/Split View keyboards, terminal forwarding and sustained extension memory pressure require device checks. iOS can terminate any keyboard extension.

## License

TabForge's original code, documentation and included project assets are offered under the [MIT license](LICENSE), subject to the provenance and retained third-party notices in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Apple platform components and third-party names retain their applicable terms.
