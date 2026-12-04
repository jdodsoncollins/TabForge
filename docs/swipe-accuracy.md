# Swipe accuracy on real swipes

Until December 2026 the swipe decoder was checked only against synthetic paths drawn
through key centers. This page records how it was measured and tuned on real people's
swipes, what changed, and what the numbers do and do not show.

## Data

[FUTO's swipe.futo.org dataset](https://huggingface.co/datasets/futo-org/swipe.futo.org)
(MIT, © 2025 FUTO; paper: "FUTO Swipe: Layout-Agnostic Neural Swipe Decoding", arXiv
2606.25247) holds about a million English swipes that volunteers drew on their phones'
browsers while copying Wikipedia sentences. Each row has the target word, the sentence
and the word's position in it, the canvas size (about 400 × 170 points) and the path as
fractions of the canvas. The QWERTY key centers come from the dataset's
`swipe-5/layouts/qwerty.json`. The keyboard is staggered like iOS: half a key in the
middle row and one and a half in the bottom row, with keys about 40 points wide and
57 tall.

Only `test.jsonl` of config `swipe-1` (49,970 rows, SHA-256
`d4e42e34ced1cae925a5ec94672bdaf48b4532598a1e39d72884f9c7b588721e`) was used. Its first
40,000 rows whose word is plain ASCII letters were taken in order, and rows the dataset
marks invalid (a `distance` of 100,000 or more, or `potentially_invalid_sentence`) were
dropped, leaving 38,913 swipes. The word before each target, when only a space separates
them in the sentence, stands in for the text before the cursor.

- **Tuning:** the first 14,000 of those rows.
- **Held out:** rows 20,000 to 38,912, never looked at while tuning. Of these 18,913
  swipes, 16,830 have a target word in the bundled lexicon; the rest are mostly names.
  The figures below count only those 16,830, because no decoder setting can produce a
  word the lexicon lacks.

None of this data is in the app. 300 of the held-out swipes are kept in
`Tests/KeyboardCoreTests/Fixtures/futo-swipes-300.tsv` (target word, word before, path)
so `swift test` can check real accuracy; see THIRD_PARTY_NOTICES.md.

## Results (held out, 16,830 swipes)

| Decoder | First guess right | Right word in the top three |
| --- | --- | --- |
| 2.0 (build 23) | 76.8% | 87.1% |
| New, without the word before | 89.1% | 96.2% |
| New, with the word before | 90.3% | 96.6% |

In other words, wrong first guesses fell from about one swipe in four to about one in
ten.

The 300-swipe fixture is representative: 2.0 found 231 first and 256 in its top three;
the new decoder finds 268 and 291 alone and 270 and 291 with the word before.

## What changed and why

Errors in 2.0 came mostly from three things, each measured separately on the tuning rows:

1. **Word frequency barely counted.** 2.0 added 0.02 key pitches per Zipf step, so a
   rare word with a slightly closer shape beat a common one: "the" became "three",
   "is" became "its", "at" became "art", "for" became "foot". Raising the weight to
   about 0.12 to 0.15 was worth 7 points of first-guess accuracy on its own.
2. **Correct words were filtered out before scoring.** 2.0 considered only words whose
   first and last keys lay within 1.15 key pitches of the swipe's ends, with an average
   shape distance under 0.85, and rescored 48. Real swipes often start or end farther
   away. Widening to 1.6 pitches and 1.3, and ranking the first pass with the same costs
   as the second, raised top-three accuracy by 4 points; 64 rescored words are as good
   as 400.
3. **Start and end were overweighted, and treated alike.** People start on the key far
   more reliably than they end on it. Weights of 0.3 per pitch for the start and 0.1
   for the end replaced 0.7 for both.

Then:

- **The word before.** The bundled [word pairs](word-pairs.md), already used for
  suggestions and tap correction, now rank swipes too, with the same rule as tap
  correction: a word's chance of following the previous word replaces its overall
  frequency when that helps it. This adds about 1 point and settles pairs such as
  "then/than" and "in/on". It follows the existing **Use the previous word** setting and
  is skipped when memory is short.
- **Elastic distance.** The rescoring step compares squared distances after alignment
  and takes the root of their mean. Squared distances fit real swipes slightly better
  than plain distances; the root keeps a careful swipe through every key decisive, so the
  synthetic exact-path suite still passes. With plain squared distances, perfect paths
  for "there", "hello" and "coffee" lost to "the", "help" and "code".

Tried and not adopted, because they did not help on the tuning rows: 48 or 64 resampled
points instead of 32, and extra penalties for keys the swipe never
approached or for the largest deviation between path and word.

## Keyboard behavior that the data cannot measure

These changes in `CodingKeyboardView` were found by reading the gesture code:

- **Shift at finger-down.** The letter press that starts a swipe used a one-shot or
  automatic Shift at finger-down, so the swiped word came out in lowercase at the start
  of a sentence. The swipe now uses the Shift state from finger-down, and Caps Lock
  gives a word in capitals. Alternatives keep the swiped word's capitals.
- **A slight slide is still a tap.** A tap whose finger moved far enough to start the
  swipe recognizer, but never left its key, used to be dropped or reported as "No swipe
  match". It now types that key, with the Shift and modifiers it had at finger-down.
- **Delete after a swipe removes the word,** as on the system keyboard, when the cursor
  is still right after it. Otherwise Delete removes one character as before.
- **A letter pressed with a latched modifier** is a shortcut, so it no longer starts a
  swipe.

## Limits

- The data was drawn in phone browsers on FUTO's canvas, not in TabForge, and mostly by
  people copying Wikipedia sentences. Informal writing, code words and contractions are
  under-represented; words with apostrophes were left out entirely, and TabForge cannot
  yet swipe "don't" or "I'm".
- Weights were tuned for the population, not for one person. Nothing here learns from
  the person's own swipes.
- Decoding time was measured only on a development Mac: a median of about 2 ms and a
  95th percentile of about 8 ms per swipe. On a phone the wider candidate set costs
  roughly twice 2.0's work per swipe; it is bounded by the endpoint buckets, an early
  exit in the shape check, and the fixed shortlist.

## Reproducing

[Scripts/evaluate-swipe-futo.swift](../Scripts/evaluate-swipe-futo.swift) runs the Swift
decoder over a downloaded `test.jsonl` and `qwerty.json` and prints the table's "new"
rows and the decoding time; its header has the build commands. Run it with
`--skip 20000 --limit 16830` for the held-out set above; without `--limit` it goes on
past row 38,912 to the end of the file (19,589 dictionary words, with nearly the same
results). The 2.0 row and the tuning came from a Python port of both decoders, which is
not part of the repository. On the held-out set the port's "new" figures were within 0.1
point of the Swift decoder's, which the table reports.
