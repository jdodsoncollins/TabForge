# Words files

TabForge can share a person's word list as a file: the words the keyboard should never
correct, and replacements applied to dictated text. It reads and writes the open
`hex.words` format published by the [Hex](https://github.com/anomalyco/hex) project
(`docs/specs/hex-words.md` in that repository), so one list can serve both apps. It also
reads a plain text file with one word per line.

`Sources/KeyboardCore/WordsFile.swift` is TabForge's own implementation written from that
description. No Hex reader or writer code is included. The format is credited in
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) and in the app's Built with list.

## What a file holds

A version 1 file is a JSON object with `"format": "hex.words"`, a `version`, an optional
`madeBy` note, a `vocabulary` list of terms (each optionally with `soundsLike` spellings),
and a `replacements` list of `heard` and `write` pairs. TabForge writes files with the
extension `.hexwords`.

## Reading is defensive

A words file is untrusted input. The reader:

- refuses files over 8 MB, files that are not UTF-8, JSON nested more than 8 levels
  deep, objects with duplicate keys, and anything that is not a `hex.words` object;
- skips individual entries that are malformed, have hidden or control characters, have
  no letters or digits, are too long, or repeat an earlier entry, and reports each one;
- bounds the lists at 500 terms, 16 spellings per term, and 1,000 replacements;
- reads a file marked with a newer version by taking the parts it understands, and says so.

Nothing in a file is run, opened or fetched. A file's `madeBy` note is shown but never
trusted.

## Importing only adds

The app shows what a file would add before anything changes: new words, new
replacements, entries already present, entries left out because a list is full, entries
it cannot use, and replacements that differ from the person's own. The person's version
of a differing replacement stays unless they choose the file's. Nothing is removed by an
import, and the last import can be undone. The file is read on the device and is not
kept.

A term's `soundsLike` spellings become replacements that write the term, because
TabForge's recognizer is Apple's and takes no pronunciation hints.

## Checking against Hex

On December 3, 2026 the reader was run against the 59 read cases Hex publishes with its
format description (Hex revision `97b645b`) and agreed with all of them. Those cases
belong to Hex and are not copied into this repository; TabForge's own tests use
synthetic files. Re-run that comparison when either side changes the format.

## Where the lists live

The word list and replacements are part of the keyboard settings the app shares with
the keyboard on the device. Words added from the keyboard's suggestion bar stay in the
keyboard's own storage unless the person allows Full Access and turns on "Save added
words to the app"; see [PRIVACY.md](../PRIVACY.md).
