# TabForge Privacy Policy

Last updated December 8, 2026. Questions about this policy can be sent to [jeremy@jeremycollins.net](mailto:jeremy@jeremycollins.net).

TabForge: Code Keyboard is a keyboard extension and companion app for programming, scripting, terminals, remote desktops, and everyday typing on iPhone and iPad. This policy explains the information TabForge uses while you type, what it stores locally, and how its optional features work.

TabForge's app and keyboard contain no analytics, advertising, account system, TabForge-operated networking service, or automatic diagnostic uploader. The optional companion Tip Jar uses Apple's StoreKit service as described below. The keyboard does not transmit keystrokes, surrounding text, snippets, swipe gestures, speech, or spelling requests to a TabForge server or anyone else. The code is available for inspection under the repository's [MIT license](https://github.com/jdodsoncollins/TabForge/blob/main/LICENSE).

This policy covers the app and keyboard extension. It does not describe this website, the apps you type into, terminal or remote-desktop services, Apple system features, external websites, or device backup providers, which have their own data practices.

Version 2.0.0 adds an optional Full Access request with a separate switch for each feature that uses it, a suggestion bar, a personal word list, a Paste key, a Dictate key that is shown only while Full Access is on and records inside the keyboard or through the companion app, and an on-device diagnostics report. Each is described below, with a note where earlier versions differ. Nothing in 2.0.0 sends typing, speech, or any other data off the device.

## At a Glance

- **Nothing is collected.** TabForge has no servers, analytics, advertising, or accounts, and never sends your typing, snippets, drafts, speech, or usage information to the developer or third parties. Text leaves only through the apps and shares you choose. Its App Store privacy label is Data Not Collected.
- **Full Access is optional.** From version 2.0.0 the keyboard asks iOS for Full Access as an option. Typing, the suggestion bar, autocorrect, swipe, snippets, shortcuts, and themes all work without it. Each feature that uses it has its own switch. Dictation inside the keyboard is on once you allow Full Access, until you turn it off; the others stay off until you turn them on. The keyboard shows its Dictate key only while Full Access is on. The keyboard makes no network requests either way.
- **What is saved stays on your device.** Keyboard preferences, custom snippets, your word list, the playground draft, and, only if you turn on Learn my tap positions, average tap offsets for each letter key. Each stays on the device, in the keyboard's or app's own storage or in a container the two share there, and is never uploaded. Device backups you set up may include it.
- **Typing context is temporary.** Text around the cursor, the tap points of the word you are typing, swipe traces, and what the suggestion bar shows are used in memory on the device and never saved.
- **Speech is recognized on the device.** Dictation and Voice to code require Apple's on-device recognition and never fall back to a cloud service. Recordings are not saved.
- **No network service of its own.** The keyboard makes no network requests. The companion app uses Apple's StoreKit for the optional Tip Jar, and opens links or shares only when you choose.

## Typing Context and Information Held in Memory

iOS and the host app may expose limited text and field information to the keyboard through Apple's UITextDocumentProxy interface. TabForge uses that context on the device for editing, indentation, completions, suggestions, cursor movement, and optional spelling correction. Host apps can limit or withhold context. TabForge does not build a keystroke history or save the host document.

The optional swipe recognizer, autocorrect, and English suggestions use fixed English and programming word lists, with word frequencies, that are bundled in the app. TabForge does not download words or add your typing to these lists. To rank corrections, suggestions, and swipe matches, the keyboard also reads names and words from the text the host app exposes around the cursor. That list is kept only in memory and never saved. Gesture traces, tap points, and alternatives are temporary; they are not uploaded or used to train a model. Swipe recognition is experimental and off by default.

The suggestion bar above the keys shows words, corrections, and results worked out on the device from that same context. It can use a bundled table of English word pairs to weigh the word before the cursor and to offer a next word; the table is a fixed resource built from published counts, and the keyboard does not learn pairs from what you type. The bar also offers the result of arithmetic typed before the cursor, the next stop of a snippet, a way to take back a correction, and, when emoji shortcodes are turned on in Labs, emoji matching a typed name. With autocorrect on, it also shows the change Space is about to make to the word being typed, beside the word as typed; that is worked out the same way as the correction itself, and the keyboard learns nothing from a word that is still being typed. None of this is saved. The optional Labs feature that enlarges the touch area of likely next letters uses the same bundled lists.

Optional English prose correction, off by default, uses Apple's UITextChecker on the device to decide which words are misspelled. Replacements are chosen on the device from the bundled word list and nearby document words, weighing where each key was tapped. Tap points for the word being typed are held in memory until you finish the word and are then discarded. When enabled, correction can request Apple's supplementary keyboard lexicon, which may include names and text shortcuts. A bounded set is held in memory to avoid correcting those words; TabForge does not save or log the lexicon.

Correction state, spelling resources, swipe traces, repeat tasks, and held-key state are released when the keyboard is dismissed or receives a memory warning. Normal operating-system memory management still applies; this is not a guarantee of secure memory erasure.

Version note: the suggestion bar and the word-pair table are new in version 2.0.0.

## Optional Tap Learning

**Learn my tap positions** is a keyboard option that is off by default and available only when autocorrect is on. When you turn it on, the keyboard keeps a running average of how far your taps land from the center of each letter key, plus a capped count of taps per key, and uses it to judge future taps. It learns only from words already in its word list that you typed and kept.

It stores no letters in order, words, text, or timestamps. The averages are saved in the keyboard extension's local UserDefaults, are never uploaded or shared with the companion app, and are erased when you turn the option off or reset keyboard preferences.

Version note: tap-aware correction, word-frequency ranking, and Learn my tap positions are new in version 1.1.0. Version 1.0.1 and earlier do not use tap points for correction or save tap offsets.

## Information Saved on Your Device

TabForge deliberately saves the following information on the device:

- **Keyboard preferences:** layout, style, profile, theme, and editing choices in the keyboard extension's local UserDefaults.
- **Custom snippets:** text you choose to save for insertion later, stored with the keyboard extension's preferences.
- **Settings and snippets changed in the companion app:** one file in an App Group container shared by the app and the keyboard, so the app can configure the keyboard. Only the app writes it; the keyboard reads it.
- **Your word list and dictation replacements:** words the keyboard never corrects, and text to write when dictation hears certain words. They are part of the settings above, so they are kept in the keyboard's UserDefaults and, when edited in the app, in the shared file.
- **Words added from the suggestion bar:** words you chose to add, in the keyboard extension's local UserDefaults. They are copied to the shared container only if you allow Full Access and turn on Save added words to the app.
- **A pending dictation request:** a random number, the time, and the host's document identifier, in the keyboard extension's local UserDefaults, so dictated text reaches the field that asked for it. It never contains text, and it is removed when the text is used or discarded, or after five minutes.
- **Dictated text waiting for the keyboard:** one file in the shared container, written by the app only when you send dictated text to the keyboard. See Dictation below.
- **Learned tap offsets (optional, off by default):** the average tap offset and a capped tap count for each letter key, in the keyboard extension's local UserDefaults, only while Learn my tap positions is on.
- **Playground draft:** the companion app's editor content in the app's separate local UserDefaults, so it can be restored between launches.

Only words you explicitly add are stored: by tapping the bar's add suggestion for a word, by typing them in the app, or by importing a words file you chose. The keyboard never adds words by itself. The app also remembers whether Convert spoken symbols to code is on for dictation.

The saved playground draft is separate from the keyboard's temporary typing context. Text entered or inserted into the playground is saved, including a voice transcript after you choose to insert it.

The companion app's Playground keyboard, Layouts, and Themes edit the same settings and snippets as the installed keyboard. The app saves them, with the time each setting or snippet changed, in the shared file described below. The playground draft is saved separately and is never shared with the keyboard.

Do not put secrets in drafts or snippets.

These records use the iOS application sandbox, including the App Group container, and the device's normal storage protections. TabForge does not add separate encryption or password protection to drafts, snippets, word lists, or preferences. Device backups and operating-system retention rules may apply.

## Managing and Deleting Local Data

Resetting keyboard preferences in the keyboard clears its current settings, custom snippets, and the words added in the keyboard, and turns Learn my tap positions off, which erases learned tap offsets. It does not clear the playground draft; delete or replace the playground text separately. Resetting from the companion app's Playground keyboard resets the shared copy, and the keyboard adopts that reset the next time it opens, except for changes made in the keyboard after the reset.

An update retains an existing keyboard-local settings record when one is present, and merges the app's shared file into it setting by setting, so it never replaces the keyboard's settings wholesale. It does not read, import, or erase the shared records of builds before 11, which used a different format, or the companion app's old keyboard preferences. Settings or snippets that existed only in those old locations are not automatically transferred.

Those legacy records may remain under iOS storage and backup rules. Removing the app and keyboard removes their installed containers, including the shared one, subject to iOS behavior; backups may retain earlier data.

## Full Access and the Shared Container

From version 2.0.0 the keyboard asks iOS for Full Access as an option. It stays off unless you turn it on in the Settings app, and typing, the suggestion bar, autocorrect, swipe, snippets, shortcuts, themes, key click sounds, and shared settings all work without it. iOS shows every keyboard that asks for Full Access the same warning, that the developer could transmit what you type. TabForge's keyboard makes no network requests with or without Full Access, contains no analytics, and does not store or send your typing.

Each feature that uses Full Access has its own switch in the keyboard's gear menu, and that choice is never taken from the shared file. Dictation inside the keyboard is on as soon as you allow Full Access, until you turn it off there; every other feature stays off until you turn it on:

- **Haptic feedback:** uses the Taptic Engine. iOS lets a keyboard vibrate only with Full Access; key click sounds work without it.
- **Paste key:** reads the clipboard's text at the moment you press the Paste key and inserts it. The clipboard is not read at any other time, and nothing from it is kept.
- **Save added words to the app:** writes the words you added from the suggestion bar to one file in the shared container, so the app can list them. The app merges the file into its word list the next time it opens and deletes it.
- **Dictate inside the keyboard (on with Full Access):** uses the microphone and Apple's on-device speech recognizer, only while the keyboard shows it is listening. See Dictation below.

The companion app and the keyboard share an App Group container on the device. The app writes two files there: the keyboard settings, snippets, and word lists changed in the app, with the time each changed, and, when you dictate through the app, the text you approved. Without Full Access, iOS lets a keyboard read its containing app's shared container but not write to it. The keyboard reads the settings file when it appears and adopts each setting or snippet the app changed more recently than the keyboard did, then saves the result in its own container. A missing, unreadable, or unusually large file is ignored.

The keyboard changes the shared container in only two ways, both only with Full Access: it writes the added-words file described above when that switch is on, and it deletes dictated text it has already used. It never writes settings back, so changes made with the keyboard's own gear menu stay in the keyboard's container and the app can show a setting the keyboard has since changed. The shared files never contain host text, typing context, learned tap offsets, or which keyboard tips were shown. They are not sent anywhere.

Snippet names and text are edited in the keyboard's own settings interface. An unfinished snippet edit stays in memory until saved or cancelled; editing a snippet does not type its draft into the host app. The keyboard inserts a saved snippet into the host only when you select it for insertion.

Version note: version 1.2.0 and earlier do not request Full Access, and their keyboard never writes to the shared container. Sharing settings from the companion app is new in version 1.2.0. In version 1.1.1 and earlier, the companion's keyboard and layout previews keep their settings in memory, the app does not configure the installed keyboard, and no App Group is used.

## Opening the Companion App from the Keyboard

From version 2.0.0 the keyboard can open the companion app when you press Dictate and it does not record inside the keyboard, or when you choose a link in the gear menu, such as your word list, the Full Access explanation, or sending a diagnostics report. A link carries only the screen to show, a random request number, or the measurements described under Diagnostics and Reports. It never carries typed text, and the app treats every link as untrusted.

iOS documents no way for a keyboard to open its app, and recent versions of iOS may allow it only when Full Access is on, so this may not work everywhere. That is one reason the Dictate key is shown only with Full Access. When a link does not open the app, nothing else happens, and the keyboard says so where iOS reports the failure; you can still open the app yourself, dictate there and copy the text. Version 1.2.0 and earlier do not open the companion app from the keyboard.

## Dictation, Voice to Code, and Writing Tools

Without Full Access, iOS does not let a keyboard use the microphone, and it may not let a keyboard open its app. The keyboard therefore shows its **Dictate** key only while Full Access is on. While it is off, the last row of the keyboard's gear menu says so and how to turn it on, and iOS's own dictation key remains wherever the app you are typing in shows it.

**Dictate inside the keyboard** works when you allow Full Access, unless you turn its switch off in the gear menu. It also needs microphone and Speech Recognition permission already granted in the app, and enough free memory; otherwise the Dictate key says why, where it can, and opens the app as described below. iOS does not let a keyboard record through its audio engine even with Full Access, so the keyboard reaches the microphone through a small page in a hidden web view. The page is built into the keyboard, has a content policy that refuses every network request, and the web view keeps no website data. Audio samples are passed to Apple's on-device speech recognizer; if the device cannot recognize speech on the device, nothing is recorded. Neither audio nor text is stored, and the session ends after 60 seconds, on dismissal, or on a memory warning, which inserts what was recognized so far and says why it stopped. This feature has not been proven on every device.

When the Dictate key opens the companion app, the app records only after that request, asks for microphone and Speech Recognition permission the first time, and requires on-device English recognition. The Speech Recognition permission message is written by iOS and says that speech data may be sent to Apple; TabForge requires on-device recognition on every request, so that does not happen through TabForge. If on-device recognition or language support is unavailable, TabForge does not fall back to cloud recognition. Audio buffers are passed to Apple's on-device Speech service; the app does not write recordings to a file. Recording is cancelled when the view is dismissed, the app enters the background, or a relevant audio interruption occurs.

You review the text, which has your dictation replacements applied, and choose **Send to the keyboard** or **Copy instead**. Sending writes the text to one file in the shared container, protected by iOS while the device is locked. The keyboard inserts it once, in the field that asked; if the cursor is somewhere else, it asks first. The keyboard accepts the text only within five minutes of the request. After that the text is ignored, and the app deletes the file the next time it opens. With Full Access, the keyboard deletes the file itself as soon as it has used the text. The text can therefore remain in that file, on the device, until one of those happens; **Remove the text** in the app deletes it at once. Copying places the text on the device clipboard, marked local to the device, with a five-minute expiry.

The companion playground's **Voice to code** feature works the same way as dictation through the app. Its transcript remains in the voice view until you dismiss it or insert it into the saved playground draft.

Apple controls system Dictation and Writing Tools. Their availability and data handling depend on Apple's services and your system settings, rather than TabForge's on-device voice implementation. Review Apple's disclosures before invoking those features with sensitive material.

Version note: the Dictate key, sending dictated text to the keyboard, and dictation inside the keyboard are new in version 2.0.0. In version 1.2.0 and earlier, the keyboard extension does not record audio, and voice input is available only in the companion app's Voice to code.

## Optional Tips through Apple

The companion app's Tip Jar uses Apple's StoreKit service to load products and process optional, one-time tips. Tips do not unlock features or start a subscription. All app and keyboard features remain free to use. The keyboard extension has no purchase flow and shares no typing context with the companion app.

Apple presents the purchase confirmation and handles payment information through its own network, account, and payment infrastructure. TabForge receives product and transaction results locally to display prices, handle cancellation or pending approval, verify completed tips, and finish transactions. It holds a bounded set of recent transaction identifiers in memory to avoid duplicate acknowledgements. It does not keep receipts, a tip total, or a purchase history in app preferences or files.

TabForge does not send typing, snippets, playground text, or speech to StoreKit. It has no purchase backend, transaction upload, analytics service, or TabForge account. Apple maintains its own transaction records; not keeping app records does not remove Apple's records. Apple's handling of account, payment, and purchase information is described in [App Store & Privacy](https://www.apple.com/legal/privacy/data/en/app-store/).

## Other Apps, Sharing, Files, and External Links

When you use the keyboard extension, TabForge inserts text into the selected host app. That app may store or transmit it, including to a remote terminal or desktop. TabForge cannot control the recipient's processing. iOS uses the system keyboard in secure/password and phone fields, and apps may decline third-party keyboards.

The playground's **Share code** action sends the current draft to the system share sheet only when you choose it. The destination you select receives the text and handles it under its own policies. Review the draft and recipient before sharing.

Importing a words file reads a file you picked, on the device, and adds only what you confirm after a review. The file is not kept, and nothing in it is run or fetched. Exporting writes your word list and replacements to a place you choose.

Opening a repository or other external link is a user-initiated action handled by the system or browser. The destination receives an ordinary web request under its own privacy policy. TabForge does not attach typing context to these links. Licenses and notices are bundled and read locally.

Configure the keyboard from its gear menu in another app, in the companion Playground, or from the companion app's Settings; changes made in the companion app reach the keyboard the next time it opens. The companion app also contains setup and compatibility information, an explanation of Full Access and of what the keyboard can see, source and privacy links, credits, and licenses.

## Third-Party Resources

TabForge includes no third-party code packages, SDKs, or network services. The word lists, emoji names, and theme colors below are bundled as static data and used offline on the device, and two small source files are adapted from the open-source Hex project and credited in place. Apple's frameworks come with iOS. Nothing you type is shared with any of these projects.

- [English Speller Database](https://github.com/en-wl/wordlist) (ESDB permission notice): Kevin Atkinson’s English word list (formerly SCOWL), used for swipe, autocorrect, and suggestions.
- [SymSpell](https://github.com/wolfgarbe/SymSpell) (MIT): Wolf Garbe’s English word and word-pair frequencies, via symspellpy, used to rank corrections, suggestions, and swipe matches. Word pairs are used from version 2.0.0.
- [Google Books Ngram](https://books.google.com/ngrams) (CC BY 3.0): The word counts behind those frequencies. Google does not sponsor or endorse TabForge.
- [gemoji](https://github.com/github/gemoji) (MIT): Emoji names from GitHub’s gemoji for the optional emoji shortcodes in Labs, from version 2.0.0. GitHub does not sponsor or endorse TabForge.
- [Hex](https://github.com/anomalyco/hex) (MIT): The open .hexwords words file format, and adapted code for opening the companion app from the keyboard and for the keyboard’s optional microphone capture, from version 2.0.0. © 2026 Christopher Langton.
- [Nord](https://www.nordtheme.com) (MIT): Colors adapted for the Nord keyboard theme.
- [Dracula](https://draculatheme.com) (MIT): Colors adapted for the Dracula keyboard theme.
- [Apple frameworks](https://developer.apple.com/documentation/) (Apple platform terms): SwiftUI, UIKit, Speech, and WebKit, provided by iOS rather than bundled. WebKit is used only to reach the microphone for the optional dictation inside the keyboard and loads nothing from the internet.

The full license texts and data provenance are in TabForge's [third-party notices](https://github.com/jdodsoncollins/TabForge/blob/main/THIRD_PARTY_NOTICES.md) and in the companion app under Licenses & notices.

## Diagnostics and Reports

TabForge contains no typed-text logging or automatic diagnostic uploader.

From version 2.0.0 the keyboard keeps a short list of fixed steps it took, such as “loaded” or “memory warning,” with its memory use at each, in memory only. Its gear menu can show a report made from that list: the app version, the iOS version, whether Full Access is on, whether the shared settings could be read, memory figures, and the key click setting. A report holds numbers and fixed words only, never typed text or the name of the app you are typing into. It leaves the keyboard only when you choose to send it to the companion app, which displays it and does not save it, or to type it into the current field.

Apple may provide crash reports, TestFlight feedback, and device diagnostics according to your system and testing choices. The project does not intentionally add document text to those reports.

If you choose to submit a bug report, any screenshots, logs, or other information you include are shared by your action. Use synthetic examples and check screenshots and logs before sharing. For a suspected vulnerability, follow the [TabForge security policy](https://github.com/jdodsoncollins/TabForge/blob/main/SECURITY.md) and avoid including private typing in a public issue.

## Availability and Policy Updates

TabForge is provided as-is, without a guarantee of availability, compatibility, data recovery, or continued support.

This policy must be updated when the app changes its permissions, storage, dependencies, or data flow. Updates will appear on this page with a revised effective date. The app's [privacy and data-handling documentation](https://github.com/jdodsoncollins/TabForge/blob/main/PRIVACY.md) and [public source code](https://github.com/jdodsoncollins/TabForge) provide implementation details and license notices.

## Contact

For questions about this policy, contact [jeremy@jeremycollins.net](mailto:jeremy@jeremycollins.net).
