# Bundled English word pairs

`Sources/KeyboardCore/Resources/english-pairs.bin` records how likely one English word is
to follow another: 228,338 pairs over 16,323 words. The keyboard uses it to rank
corrections and suggestions by the word before the cursor, to offer a next word, and to
repair a missed space such as "ofthe". It adds no new words: both words of every pair are
already in the [bundled vocabulary](swipe-lexicon.md), apart from the one-letter words "a"
and "i".

No user typing, gesture traces, or other user data were used to produce it. The keyboard
does not download or update it, and does not learn pairs from what is typed.

## Format

A little-endian binary table read by `Sources/KeyboardCore/WordPairs.swift`:

| Part | Size | Meaning |
| --- | --- | --- |
| `TFWP` | 4 bytes | Magic |
| Version | 1 byte, then 3 reserved zero bytes | 1 |
| W | u32 | Number of words |
| P | u32 | Number of pairs |
| Word offsets | u32 × (W + 1) | Offsets into the word bytes |
| First pairs | u32 × (W + 1) | Index of each word's first pair |
| Pairs | P × 3 bytes | u16 following word, u8 cost |
| Word bytes | remainder | Lowercase ASCII, sorted, no separators |

A cost is minus the base-10 logarithm of the chance that the second word follows the
first, multiplied by 10 and rounded, so 0 is certain and 30 is one time in a thousand.
The chance is the pair's count divided by the count of every listed pair that starts
with the same word, plus a fixed allowance of 140,000,000 for the rarer pairs the
upstream list leaves out, so a word with one listed pair is not treated as always
followed by it.

The file is memory-mapped. Only the pages a lookup touches are loaded, the header and
section sizes are checked before use, and every read is bounds-checked, so a damaged
file cannot make a lookup read outside the buffer. The table is skipped when iOS
reports little free memory for the keyboard.

## Provenance and reproduction

- Upstream list: `frequency_bigramdictionary_en_243_342.txt` from [SymSpell](https://github.com/wolfgarbe/SymSpell)
  by Wolf Garbe, as packaged in [symspellpy](https://github.com/mammothb/symspellpy) 6.9.0 (MIT).
  SymSpell credits the counts to the [Google Books Ngram](https://books.google.com/ngrams) data
  under [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/).
- Wheel: `symspellpy-6.9.0-py3-none-any.whl` from PyPI, SHA-256
  `b6dba96275fdbedc240491854160bbe596dda930f2d58567ad55faf82a4e4b43`. It is the same pinned
  wheel as the [word frequencies](word-frequency.md).
- Pair list member SHA-256: `fd892a160184101dd7ae807ac5a302d01fcea1c47304181a8ed7ed9c94545bcd`.
- Generated file: 938,071 bytes, SHA-256
  `450bc6b92f548afe7783bdcb6390fd721f1ec4c15f8061c2cf0b00585ed64027`.
- Importer: [Scripts/import-word-pairs.py](../Scripts/import-word-pairs.py).

```sh
python3 Scripts/import-word-pairs.py
python3 Scripts/import-word-pairs.py --check
```

The importer downloads and verifies the pinned wheel (or uses `--wheel PATH`), reads
only the pair list from it, and runs no code from the package. These are contributor
commands, not app behavior. The notices are in
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
