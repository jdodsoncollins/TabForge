# Privacy and data handling

Questions can be sent to [jeremy@jeremycollins.net](mailto:jeremy@jeremycollins.net). The App Store policy address is [jeremycollins.net/tabforge/privacy](https://www.jeremycollins.net/tabforge/privacy).

TabForge's app and keyboard contain no analytics, advertising, account system, or TabForge-operated networking service. The optional companion Tip Jar uses Apple's StoreKit service as described below. The keyboard does not send keystrokes, surrounding text, snippets, swipe gestures, or spelling requests to a TabForge server. The code is available for inspection under the repository's [MIT license](LICENSE).

This document describes TabForge's implementation. It does not describe the data practices of the app you type into, your terminal or remote-desktop service, Apple system features, GitHub, or your device backup provider.

The Tip Jar section below describes version 1.0.1 (15), which App Store Connect reported as Ready for Sale on October 27, 2026. Touch-aware correction, word-frequency ranking, nearby-word swipe matches, and the optional **Learn my tap positions** setting are new in version 1.1.0. The October 27 [website policy](https://www.jeremycollins.net/tabforge/privacy) covers both versions, with a version note, and lists the bundled third-party resources; its production deployment from website commit `36a7165` is READY on the canonical domains. The [product page](https://www.jeremycollins.net/tabforge) lists the same credits. Learned tap offsets stay on the device, so the App Store's Data Not Collected label still applies. The [release copy](release-prep/copy/privacy-policy-en-US.md) preserves the policy text.

Sharing keyboard settings from the companion app through a read-only App Group, described below, is new in version 1.2.0. The November 10, 2026 website policy and its [release copy](release-prep/copy/privacy-policy-en-US.md) describe it, with a version note for 1.1.1 and earlier. The shared file stays on the device, so the Data Not Collected label still applies.

Version 2.0.0 adds an optional Full Access request, a suggestion bar that uses bundled word pairs, a personal word list, a Dictate key that hands off to the companion app, a Paste key, optional dictation inside the keyboard, and on-device diagnostics. All are described below. Nothing in 2.0.0 sends typing, speech, or any other data off the device, and the keyboard still makes no network requests, so the Data Not Collected label still applies. The December 3, 2026 [website policy](https://www.jeremycollins.net/tabforge/privacy) and its [release copy](release-prep/copy/privacy-policy-en-US.md) describe them, with version notes for 1.2.0 and earlier.

## What stays in memory

The extension receives text and field information that iOS and the host app expose through `UITextDocumentProxy`. It uses this context for local editing, indentation, completions, cursor movement, and optional spelling correction. The host can limit or withhold context. TabForge does not build a keystroke history or save the host document.

The optional swipe recognizer, autocorrect, and English suggestions use included English and programming vocabularies with word frequencies. Those are fixed, bundled resources; the keyboard does not download words or add typed words to them. To rank corrections, suggestions, and swipe matches, the keyboard also reads names and words from the text the host exposes around the cursor. That list is rebuilt when needed, kept only in memory, and never saved. Gesture traces, tap points, and alternatives are transient; they are not uploaded or used to train a model. Swipe is experimental and off by default.

The suggestion bar above the keys shows words, corrections and results worked out on the device from that same context. It can use a bundled table of English word pairs to weigh the word before the cursor and to offer a next word; the table is a fixed resource built from published counts, and the keyboard does not learn pairs from what is typed. The bar also offers the result of arithmetic typed before the cursor, the next stop of a snippet, a way to take back a correction, and, when emoji shortcodes are turned on in Labs, emoji matching a typed name. With autocorrect on, it also shows the change Space is about to make to the word being typed, beside the word as typed; that is worked out the same way as the correction itself, and the keyboard learns nothing from a word that is still being typed. None of this is saved. The optional Labs feature that enlarges the touch area of likely next letters uses the same bundled lists.

Optional English prose correction uses Apple's `UITextChecker` on the device to decide which words are misspelled. Replacements are chosen on the device from the bundled vocabulary and nearby document words, weighing where each key was tapped. Tap points for the word being typed are held in memory until Space and then discarded. When enabled, the extension can request Apple's supplementary keyboard lexicon, which may include names and text-shortcut entries. TabForge keeps a bounded set in memory to avoid correcting those words; it does not save or log that lexicon. Spelling resources, correction state, swipe traces, repeat tasks, and held-key state are released when the keyboard is dismissed or receives a memory warning. Ordinary operating-system memory management still applies; this is not a secure-memory-erasure guarantee.

**Learn my tap positions** is a separate keyboard option, off by default and available only with autocorrect. When turned on, the keyboard keeps a running average of how far your taps land from the center of each letter key, plus a capped count of taps per key, and uses it to judge future taps. It records only from words already in its vocabulary that you typed and kept. It stores no letters in order, words, text, or timestamps. The averages are saved in the keyboard extension's local `UserDefaults` and never leave the device. Turning the option off erases them, including when it is turned off in the companion app while the keyboard is closed (the keyboard erases them the next time it opens), and **Forget what it learned** erases them while leaving learning on. The keyboard's gear menu (Editing preferences → Tap learning) shows what learning holds: whether it can learn in the current field, how many letters have enough taps of their own, and the overall direction of the offsets, all worked out from the stored averages. It also shows how many words it has learned from since the keyboard last opened; that count is kept only in memory and is never saved.

## What is saved on the device

| Data | Purpose | Storage |
| --- | --- | --- |
| Keyboard preferences | Restore layout, profile, theme, and editing choices | The keyboard extension's local `UserDefaults` |
| Custom snippets | Insert text the user intentionally saves | Stored with the keyboard extension's preferences |
| Settings and snippets changed in the companion app | Let the app configure the keyboard | One file in the App Group container shared by the app and keyboard. Only the app writes it; the keyboard reads it |
| Your word list and dictation replacements | Words the keyboard never corrects, and text to write when dictation hears certain words | Part of the settings above, so in the keyboard's `UserDefaults` and in the shared file when edited in the app |
| Words added from the keyboard's suggestion bar | Keep a word the person chose to add | The keyboard extension's local `UserDefaults`. Copied to the App Group only with Full Access and the **Save added words to the app** switch |
| A pending dictation request | Match dictated text to the keyboard that asked for it | A random number, the time, and the host's document identifier, in the keyboard extension's local `UserDefaults`. Never any text. Removed when the text is used, discarded, or five minutes pass |
| Dictated text waiting for the keyboard | Carry text the person approved from the app to the keyboard | One file in the App Group container, written by the app. See "Dictation" below |
| Learned tap offsets (optional, off by default) | Per-letter-key average tap offset and capped sample count, to improve autocorrect | The keyboard extension's local `UserDefaults`; erased when the option is turned off or with **Forget what it learned** |
| Companion playground draft | Restore the playground between launches | The app's local `UserDefaults` |

Only words the person explicitly adds are stored: by tapping the bar's **+** suggestion for a word, by typing them in the app, or by importing a words file they chose. The keyboard never adds words by itself. The app also remembers whether **Convert spoken symbols to code** is on for dictation.

The extension's typing context is separate from the companion playground draft. Text entered or inserted into the playground is deliberately saved, including a voice transcript after the user inserts it. Do not put secrets in drafts or snippets.

The companion's Playground keyboard, Layouts and Themes edit the same settings and snippets as the installed keyboard. The app saves them, with the time each setting or snippet changed, in the shared file described below. The playground draft is saved separately and is never shared with the keyboard.

These records use the iOS application sandbox, including the App Group container, and the device's normal storage protections. TabForge adds no separate encryption or password protection to preferences, snippets, or drafts. Device backups and operating-system retention rules may apply.

Resetting keyboard preferences in the keyboard clears its current settings, custom snippets and the words added in the keyboard, and turns tap learning off, which erases learned offsets; it does not clear the companion playground draft. Resetting from the companion app's Playground keyboard resets the shared copy, and the keyboard adopts that reset the next time it opens, except for changes made in the keyboard after the reset. Delete or replace the playground text separately. Removing the app and keyboard removes their installed containers subject to iOS behavior; backups may retain prior data.

## Full Access and the shared container

From version 2.0.0 the keyboard asks iOS for Full Access as an **option**. It is off unless the person turns it on in the Settings app, and typing, the suggestion bar, autocorrect, swipe, snippets, shortcuts, themes, key click sounds and shared settings all work without it. iOS shows every keyboard that asks for Full Access the same warning, that the developer could transmit what is typed. TabForge's keyboard makes no network requests with or without Full Access, contains no analytics, and does not store or send typing.

Each feature that uses Full Access has its own switch in the keyboard's gear menu, and that choice is never taken from the shared file. Dictation inside the keyboard is on as soon as Full Access is allowed, until it is turned off there; every other feature stays off until it is turned on:

| Feature | What it uses, and when |
| --- | --- |
| Haptic feedback | The Taptic Engine. iOS lets a keyboard vibrate only with Full Access; key click sounds work without it |
| Paste key | Reads the clipboard's text at the moment the Paste key is pressed and inserts it. The clipboard is not read at any other time, and nothing from it is kept |
| Save added words to the app | Writes the words added from the keyboard's suggestion bar to one file in the App Group, so the app can list them. The app merges the file into its word list the next time it opens and deletes it |
| Dictate inside the keyboard (on with Full Access) | The microphone and Apple's on-device speech recognizer, only from a press of Dictate until the person inserts or cancels, while the keyboard shows a listening strip. See "Dictation" below |

The companion app and the keyboard share an App Group container on the device. The app writes two files there: the keyboard settings, snippets and word lists changed in the app, with the time each changed, and, when the person dictates through the app, the text they approved. Without Full Access, iOS lets a keyboard read its containing app's shared container but not write to it. The keyboard reads the settings file when it appears and adopts each setting or snippet the app changed more recently than the keyboard did, then saves the result in its own container. A missing, unreadable or unusually large file is ignored.

The keyboard changes the shared container in only two ways, both only with Full Access: it writes the added-words file described above when that switch is on, and it deletes dictated text it has already used. It never writes settings back, so changes made with the keyboard's own gear menu stay in the keyboard's container and the app can show a setting the keyboard has since changed. The shared files never contain host text, typing context, learned tap offsets, or which keyboard tips were shown. They are not sent anywhere.

The keyboard can open the companion app: when the person presses Dictate, or chooses a link in the gear menu such as the word list, the Full Access explanation, or sending a diagnostics report. A link carries the screen to show, a random request number, or the measurements described under "Diagnostics and reports". It never carries typed text. iOS documents no way for a keyboard to open its app, and recent versions of iOS may allow it only with Full Access, so this may not work everywhere; the keyboard then says so and nothing else happens, and the person can still dictate in the app and copy the text.

Snippet names and text are edited in the keyboard's own settings interface. An unfinished snippet edit stays in memory until saved or cancelled; editing a snippet does not type its draft into the host app. The keyboard inserts a saved snippet into the host only when the user selects it for insertion.

The update retains an existing keyboard-local settings record when one is present, and merges the app's shared file into it field by field, so an update never replaces the keyboard's settings wholesale. It does not read, import, or erase the shared records of builds before 11, which used a different format, or the companion app's old keyboard preferences. Settings or snippets that existed only in those old locations are not automatically transferred. Those legacy records may remain under iOS storage and backup rules.

## Dictation, voice to code, and Writing Tools

Without Full Access, iOS does not let a keyboard use the microphone. The keyboard's **Dictate** key therefore opens the companion app, which records only after that request, asks for microphone and Speech Recognition permission the first time, and requires on-device English recognition. The Speech Recognition permission message is written by iOS and says that speech data may be sent to Apple; TabForge sets the on-device requirement on every request, so that does not happen through TabForge. If that capability or language support is unavailable, TabForge does not fall back to cloud recognition. Audio buffers are passed to Apple's on-device Speech service; the app does not write recordings to a file. Recording is cancelled on dismissal, backgrounding, or relevant audio interruption.

The person reviews the text, which has their dictation replacements applied, and chooses **Send to the keyboard** or **Copy instead**. Sending writes the text to one file in the App Group container, protected by iOS while the device is locked. The keyboard inserts it once, in the field that asked; if the cursor is somewhere else it asks first. The keyboard accepts the text only within five minutes of the request. After that the text is ignored, and the app deletes the file the next time it opens. With Full Access the keyboard deletes the file itself as soon as it has used the text. The text can therefore remain in that file, on the device, until one of those happens; **Remove the text** in the app deletes it at once. Copying places the text on the device clipboard, marked local to the device, with a five-minute expiry.

**Dictate inside the keyboard** works when Full Access is allowed, unless its switch in the gear menu is turned off. It also needs microphone and Speech Recognition permission already granted in the app, and enough free memory; otherwise the Dictate key opens the app as described above. Recording starts only when the person presses Dictate. While it lasts, a strip in place of the suggestion bar shows a line that moves with how loud the speech is, an X that cancels and a check that inserts; the line is drawn from one loudness number per short slice of sound, which is not kept. iOS does not let a keyboard record through its audio engine even with Full Access, so the keyboard reaches the microphone through a small page in a hidden web view. The page is built into the keyboard, has a content policy that refuses every network request, and the web view keeps no website data. Audio samples are passed to Apple's on-device speech recognizer; if this device cannot recognize on device, nothing is recorded. The recognized text gets the person's dictation replacements and is inserted at the cursor. Neither audio nor text is stored, and the session ends after 60 seconds, on cancel, on dismissal, or on a memory warning. This relies on behavior Apple does not document and has not been proven on every device; if it fails, the Dictate key opens the app instead.

The companion playground's **Voice to code** feature works the same way as dictation through the app, and its transcript remains in the voice view until the user dismisses it or inserts it into the saved playground draft.

System Dictation and Writing Tools are controlled by Apple and the user's system settings. Their data handling is outside TabForge's on-device voice implementation. Review Apple's disclosures before invoking those features with sensitive material.

## Optional tips through Apple (version 1.0.1)

The companion app's Tip Jar uses Apple's StoreKit service to load products and process an optional, one-time tip. These operations use Apple's network, account, and payment infrastructure. Tips do not unlock features or start a subscription. The keyboard extension contains no purchase flow and makes no network requests, with or without Full Access.

Apple presents the purchase confirmation and handles payment information. The app receives StoreKit product and transaction results to display a localized price, handle cancellation or pending approval, verify a completed tip, and finish that transaction. It does not send typing, snippets, playground text, or speech to StoreKit. It does not create a TabForge account or send transaction details to a TabForge server, analytics service, or payment provider. There is no app-maintained receipt, tip total, or transaction history in `UserDefaults` or another app file; this does not delete the transaction records maintained by Apple. Apple's handling of account, payment, and purchase information is described in [App Store & Privacy](https://www.apple.com/legal/privacy/data/en/app-store/).

The release review supports retaining the developer-side **Data Not Collected** declaration for this implementation. Apple's [App Privacy guidance](https://developer.apple.com/app-store/app-privacy-details/) excludes payment details entered outside the app and inaccessible to its developer, and distinguishes on-device processing from collection. TabForge processes transaction results locally and keeps only a bounded set of recent transaction identifiers in memory to prevent duplicate acknowledgements. It adds no purchase backend, upload, transaction analytics, or app-maintained purchase history. Apple maintains its own App Store records. A future change that sends or retains customer purchase data outside these boundaries requires a new disclosure review.

## Text sent to other apps and external links

When used as an extension, TabForge inserts text into the selected host app. That app may store or transmit it, including to a remote terminal or desktop. TabForge cannot control the recipient's processing. iOS substitutes the system keyboard in secure/password and phone fields, and apps may reject third-party keyboards.

The playground's **Share code** action sends the current draft to the system share sheet only when the user chooses it. The selected destination then receives that text and handles it under its own policies. Review the draft and recipient before sharing.

Opening a repository or other external link is a user-initiated action handled by the system/browser. The destination receives an ordinary web request under its own privacy policy. TabForge does not attach typing context to these links.

Configure the keyboard from its gear menu, in another app or in the companion Playground, or from the companion app's Settings; changes made in the companion app reach the keyboard the next time it opens. The companion app also contains setup and compatibility information, an explanation of Full Access and of what the keyboard can see, source/privacy links, credits, and licenses. Licenses & notices reads bundled documents locally.

Importing a words file reads a file the person picked, on the device, and adds only what they confirm after a review. The file is not kept, and nothing in it is run or fetched. Exporting writes the word list and replacements to a place the person chooses.

## Diagnostics and reports

TabForge contains no typed-text logging or automatic diagnostic uploader.

The keyboard keeps a short list of fixed steps it took, such as "loaded", "word list skipped" or "memory warning", with its memory use at each, in memory only. Its gear menu can show a report made from that list: the app version, the iOS version, whether Full Access is on, whether the shared settings could be read, memory figures, and the key click setting. A report holds numbers and fixed words only, never typed text or the name of the app being typed into. It leaves the keyboard only when the person chooses to send it to the companion app, which displays it and does not save it, or to type it into the current field. Apple may provide crash reports, TestFlight feedback, and device diagnostics according to the user's system and testing choices. The project does not intentionally add document text to those reports.

Use synthetic examples when filing bugs and check screenshots and logs before sharing. For a suspected leak or vulnerability, follow [SECURITY.md](SECURITY.md) and avoid a public issue containing private text.

Changes to permissions, storage, dependencies, or data flow must update this document alongside the implementation.
