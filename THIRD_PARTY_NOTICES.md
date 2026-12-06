# Third-party notices and asset provenance

TabForge's original code and documentation are available under the [MIT license](LICENSE). The upstream notices below apply to the identified palette, dictionary, word-frequency, word-pair, emoji-name and adapted-code material and must be retained when redistributing it. TabForge's license does not replace Apple's platform terms or grant rights in third-party names and trademarks.

The app has no third-party package dependency. Its Swift package dependency is the local `KeyboardCore` target. The app uses Apple's system frameworks, including Speech and WebKit, rather than bundling their implementations. Two source files are adapted from the Hex project and credited below.

## Nord palette

The Nord option in `Sources/KeyboardUI/KeyboardPalette.swift` adapts colors from [Nord](https://github.com/nordtheme/nord), with TabForge-specific assignments to keyboard surfaces and text. No Nord theme engine is included. The [upstream license](https://github.com/nordtheme/nord/blob/develop/license), verified October 17, 2026, is reproduced below.

```text
MIT License (MIT)

Copyright (c) 2016-present Sven Greb <development@svengreb.de> (https://www.svengreb.de)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Dracula palette

The Dracula option in `Sources/KeyboardUI/KeyboardPalette.swift` adapts colors from the [Dracula open-source palette](https://github.com/dracula/dracula-theme), with TabForge-specific key and secondary-text colors. No Dracula theme engine is included. The [upstream license](https://github.com/dracula/dracula-theme/blob/main/LICENSE), verified October 17, 2026, is reproduced below.

```text
The MIT License (MIT)

Copyright (c) 2023 Dracula Theme

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Darcula inspiration

The Darcula option is an independently implemented keyboard palette inspired by JetBrains' Darcula appearance. It does not include JetBrains source code, theme files, icons, or fonts. The name identifies the visual inspiration; JetBrains does not sponsor or endorse TabForge.

## Apple system symbols, fonts, and frameworks

The interface requests SF Symbols through SwiftUI and UIKit system-image APIs and uses system fonts. No SF Symbols artwork files, Apple font files, or Apple framework binaries are redistributed in this source repository. Their use in an app remains subject to Apple's applicable licenses and platform agreements; the TabForge MIT license does not relicense them. See [Apple's SF Symbols information](https://developer.apple.com/sf-symbols/).

## App icons

The Light, Dark, and Tinted PNGs in `App/Assets.xcassets/AppIcon.appiconset/` were created and revised with an AI image-generation tool for this project. They were not copied from another keyboard's icon. Their prompts, revisions, and export steps are documented in [the icon design notes](docs/icon-design.md). They are included with the project under its MIT license to the extent the project can grant rights in the generated artwork. No exclusive rights in generic keyboard shapes or platform symbols are claimed.

## Other Apps artwork

The companion app’s Other Apps page includes bundled promotional icons for Jeremy Collins’s [Codable](https://apps.apple.com/us/app/codable/id1324741659) and [Taktung](https://apps.apple.com/us/app/taktung-deployment-status/id6805738660). `CodableMark.imageset` and `TaktungMark.imageset` were supplied from the developer’s existing app resources. The icons are static resources; displaying them makes no network request and adds no third-party runtime dependency.

The product names and icons identify Jeremy Collins’s apps and remain the developer’s marks and artwork. The TabForge MIT license grants no trademark rights or permission to imply endorsement of another product. The App Store links open only when the user chooses them.

## English swipe vocabulary

`Sources/KeyboardCore/Resources/swipe-english.txt` includes 38,604 generated word forms from Kevin Atkinson's English Speller Database (ESDB), formerly SCOWL. This data has the permission notice below; TabForge's MIT license does not replace it. The pinned source, checksum, filtering, and reproducible importer are documented in [the vocabulary provenance](docs/swipe-lexicon.md). The keyboard uses this bundled resource offline; it does not download dictionaries or add typed words to it.

```text
Copyright 2000-2026 by Kevin Atkinson
Permission to use, copy, modify, distribute, and sell any part of the English
Speller Database (ESDB, previously known as SCOWLv2), or word lists
created from it, is hereby granted without fee, provided that the above
copyright notice appears in all copies and that both the above copyright
notice and this notice appear in supporting documentation.  Kevin Atkinson
makes no representations about the suitability of this database for any
purpose.  It is provided "as is" without express or implied warranty.
ESDB is derived from many sources, most of which are in the Public Domain.
Data from the Corpus of Contemporary American English (COCA) was also used.

All data from COCA comes from 3-gram data that is not freely available;
however, the usage is within the rights given by the NDA that was signed when
purchasing the data.  More information on COCA is available at
https://www.english-corpora.org/coca/.
The primary source of words for ESDB comes from 12dicts and ENABLE2K.  Both
are in the Public Domain, but Alan Beale <biljir@pobox.com> deserves special
credit as he is the author of 12dicts and a major contributor to ENABLE2K.  In
addition, he gave me an incredible amount of feedback and created a number of
special lists in order to help improve the overall quality of ESDB.
```

## English word frequencies

`Sources/KeyboardCore/Resources/english-frequency.txt` assigns rounded Zipf frequencies to 35,129 of the bundled ESDB words. The values come from `frequency_dictionary_en_82_765.txt` in [SymSpell](https://github.com/wolfgarbe/SymSpell), as packaged in [symspellpy](https://github.com/mammothb/symspellpy) 6.9.0, which is distributed under the MIT license below. SymSpell credits the underlying counts to the [Google Books Ngram](https://books.google.com/ngrams) data under [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/); TabForge reduced them to rounded Zipf values. Google does not sponsor or endorse TabForge. The pinned source, checksums, and reproducible importer are documented in [the frequency provenance](docs/word-frequency.md). No package code is bundled.

```text
MIT License

Copyright (c) 2025 mmb L (Python port https://github.com/mammothb/symspellpy)
Copyright (c) 2021 Wolf Garbe (Original C# implementation https://github.com/wolfgarbe/SymSpell)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## English word pairs

`Sources/KeyboardCore/Resources/english-pairs.bin` lists 228,338 pairs of consecutive English words over 16,323 of the bundled ESDB words, each with a rounded cost. Autocorrect, suggestions and missed-space repair use it to weigh the word before the cursor. The pairs come from `frequency_bigramdictionary_en_243_342.txt` in [SymSpell](https://github.com/wolfgarbe/SymSpell), as packaged in [symspellpy](https://github.com/mammothb/symspellpy) 6.9.0, under the same MIT license reproduced above, and SymSpell credits the underlying counts to the [Google Books Ngram](https://books.google.com/ngrams) data under [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/). TabForge kept only pairs whose two words are already in its vocabulary and reduced the counts to rounded costs in its own binary layout. The pinned source, checksums, and reproducible importer are documented in [the word-pair provenance](docs/word-pairs.md). No package code is bundled.

## Emoji shortcodes

`Sources/KeyboardCore/Resources/emoji-shortcodes.txt` maps 1,913 shortcode names, such as `rocket`, to emoji. The names come from `db/emoji.json` in GitHub's [gemoji](https://github.com/github/gemoji) 4.1.0, under the license below. No gemoji code or images are bundled; the emoji themselves are Unicode characters drawn by the system font. GitHub does not sponsor or endorse TabForge. The pinned source, checksum, and reproducible importer are documented in [the shortcode provenance](docs/emoji-shortcodes.md).

```text
Copyright (c) 2019 GitHub, Inc.

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.
```

## Hex

[Hex](https://github.com/anomalyco/hex) is an open-source dictation app and keyboard. TabForge was studied against Hex revision `97b645b` (December 1, 2026) and uses the following from it, under the MIT license below. Hex's authors do not sponsor or endorse TabForge.

- **The `hex.words` file format.** TabForge reads and writes words files in the format Hex publishes in `docs/specs/hex-words.md`, so one list can serve both apps. `Sources/KeyboardCore/WordsFile.swift` is TabForge's own implementation of that description; no Hex reader or writer code is included. See [the words file notes](docs/words-file.md). The app declares Hex's `anomaly.hex.words` file type as an imported type, which is how iOS expects an app to refer to a type another app owns.
- **Opening the containing app from the keyboard.** `KeyboardExtension/ContainingAppOpener.swift` is adapted from Hex's `ios/HEXKeyboard/ContainingAppOpener.swift`.
- **Microphone capture through a hidden web view.** The capture approach in `KeyboardExtension/KeyboardDictation.swift` (a hidden `WKWebView`, `getUserMedia`, and a script processor that posts PCM samples) is adapted from Hex's `ios/HEXKeyboard/KeyboardWebCapture.swift`. Recognition in TabForge uses Apple's on-device speech recognizer; no Hex speech model or model code is included.
- **The listening strip's layout.** Showing a waveform above the keys while dictating, with a button to cancel and one to insert, follows how Hex's keyboard looks. `Sources/KeyboardUI/DictationStrip.swift` and `Sources/KeyboardCore/DictationWaveform.swift` are TabForge's own code; no Hex view code is included.

Each adapted file carries the same credit in its header.

```text
MIT License

Copyright (c) 2026 Christopher Langton

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Starter programming terms

The built-in list of programming terms in `Sources/KeyboardCore/UserVocabulary.swift` was written for TabForge. It is a list of names, such as GitHub, TypeScript and kubectl, so the keyboard leaves them alone and restores their capitals. The names belong to their owners; listing them implies no endorsement.

## Studied but not included

EFKey is a closed-source keyboard that was studied only from its public description. No EFKey code, data, or assets are included. Ideas that are common to keyboards, such as a suggestion bar or pull-down gestures on keys, are implemented independently.

Hex's downloadable speech models (Parakeet and others) and its model runtime are not included, and TabForge does not download a model.

## FUTO swipe dataset

TabForge's swipe decoder weights were tuned, and are tested, on real people's swipes from FUTO's public [swipe.futo.org dataset](https://huggingface.co/datasets/futo-org/swipe.futo.org) (`swipe-1`, test split), described in "FUTO Swipe: Layout-Agnostic Neural Swipe Decoding" (arXiv 2606.25247). None of it is in the app. `Tests/KeyboardCoreTests/Fixtures/futo-swipes-300.tsv` keeps 300 of those swipes for the package tests: only each target word, the word before it and the path, plus the dataset's QWERTY key centers. [Swipe accuracy](docs/swipe-accuracy.md) describes the method. The dataset's license, verified December 3, 2026, is reproduced below.

```text
MIT License

Copyright (c) 2025 FUTO

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Researched swipe alternatives

The [swipe-engine research](docs/swipe-engine-research-2026-10-17.md) discusses Ortholinear, FUTO Swipe, KeyboardKit, and other candidates. None of those engines, models, or SDKs is integrated or redistributed; the FUTO swipe data above is used only to tune and test TabForge's own decoder. Their separate licenses must be reviewed before any future integration.
