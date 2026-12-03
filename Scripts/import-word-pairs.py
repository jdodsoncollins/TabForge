#!/usr/bin/env python3
"""Regenerate the bundled English word-pair table from a pinned SymSpell list.

Development tool only. The keyboard never downloads or updates this table.
A pair is kept when both of its words are in the bundled ESDB vocabulary (or
are the one-letter words "a" and "i"), so the vocabulary's filtering still
applies. Each pair stores a cost: minus the base-10 logarithm of the chance
that the second word follows the first, multiplied by 10 and rounded. The
chance is the pair's count divided by the count of every listed pair that
starts with the same word, plus a fixed allowance for the pairs SymSpell's
list leaves out.

Binary layout, little-endian (read by Sources/KeyboardCore/WordPairs.swift):

    "TFWP"  4 bytes   magic
    u8      version   1
    u8 x 3  reserved  zero
    u32     W         number of words
    u32     P         number of pairs
    u32 x (W + 1)     offsets into the word bytes
    u32 x (W + 1)     index of each word's first pair
    P x 3 bytes       pairs: u16 following word, u8 cost
    word bytes        lowercase ASCII, sorted, no separators
"""

from __future__ import annotations

import argparse
import hashlib
import io
import math
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile


WHEEL_URL = (
    "https://files.pythonhosted.org/packages/54/07/"
    "c903a3a42222a4bb6aedf620a63554f577f3020b4f56f339889718126c1c/"
    "symspellpy-6.9.0-py3-none-any.whl"
)
WHEEL_SHA256 = "b6dba96275fdbedc240491854160bbe596dda930f2d58567ad55faf82a4e4b43"
PAIRS_MEMBER = "symspellpy/frequency_bigramdictionary_en_243_342.txt"
PAIRS_SHA256 = "fd892a160184101dd7ae807ac5a302d01fcea1c47304181a8ed7ed9c94545bcd"
ONE_LETTER_WORDS = {"a", "i"}
# Stands in for the rarer pairs that the upstream list does not include, so a
# word with one listed pair is not treated as always followed by it.
UNLISTED_ALLOWANCE = 140_000_000
EXPECTED_WORD_COUNT = 16_323
EXPECTED_PAIR_COUNT = 228_338
REQUIRED_PAIRS = {("of", "the"), ("in", "the"), ("thank", "you"), ("a", "lot"), ("i", "am")}


def member(archive: zipfile.ZipFile, name: str, checksum: str) -> str:
    data = archive.read(name)
    if hashlib.sha256(data).hexdigest() != checksum:
        raise ValueError(f"{name} does not match the pinned checksum")
    return data.decode("utf-8-sig")


def generate(wheel: bytes, lexicon: Path) -> bytes:
    with zipfile.ZipFile(io.BytesIO(wheel)) as archive:
        pair_lines = member(archive, PAIRS_MEMBER, PAIRS_SHA256).splitlines()
    allowed = {
        line.strip() for line in lexicon.read_text(encoding="ascii").splitlines()
        if line.strip() and not line.startswith("#")
    } | ONE_LETTER_WORDS

    totals: dict[str, int] = {}
    pairs: dict[str, dict[str, int]] = {}
    for line in pair_lines:
        parts = line.split()
        if len(parts) != 3:
            continue
        first, second, count = parts[0], parts[1], int(parts[2])
        totals[first] = totals.get(first, 0) + count
        if first in allowed and second in allowed and first.isascii() and second.isascii() \
                and first.isalpha() and second.isalpha() and first.islower() and second.islower():
            pairs.setdefault(first, {})[second] = max(pairs.get(first, {}).get(second, 0), count)
    words = sorted({w for first, following in pairs.items() for w in (first, *following)},
                   key=lambda w: w.encode("ascii"))
    if len(words) > 65_535:
        raise ValueError("Too many words for 16-bit identifiers")
    index = {word: i for i, word in enumerate(words)}
    pair_count = sum(len(following) for following in pairs.values())
    if len(words) != EXPECTED_WORD_COUNT or pair_count != EXPECTED_PAIR_COUNT:
        raise ValueError(f"Unexpected size: {len(words)} words, {pair_count} pairs")
    if not all(second in pairs.get(first, {}) for first, second in REQUIRED_PAIRS):
        raise ValueError("Required regression pairs are missing")

    def cost(first: str, count: int) -> int:
        chance = count / (totals[first] + UNLISTED_ALLOWANCE)
        return max(0, min(255, round(-math.log10(chance) * 10)))

    word_bytes = bytearray()
    word_offsets = [0]
    for word in words:
        word_bytes += word.encode("ascii")
        word_offsets.append(len(word_bytes))
    first_pair = [0]
    body = bytearray()
    for word in words:
        for second, count in sorted(pairs.get(word, {}).items(), key=lambda item: index[item[0]]):
            body += struct.pack("<HB", index[second], cost(word, count))
        first_pair.append(len(body) // 3)
    return b"".join([
        b"TFWP", bytes([1, 0, 0, 0]), struct.pack("<II", len(words), pair_count),
        struct.pack(f"<{len(word_offsets)}I", *word_offsets),
        struct.pack(f"<{len(first_pair)}I", *first_pair), bytes(body), bytes(word_bytes),
    ])


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "--wheel", type=Path,
        help="Use an already downloaded symspellpy 6.9.0 wheel; its checksum is still verified.",
    )
    parser.add_argument(
        "--check", action="store_true",
        help="Verify that the checked-in table exactly matches regeneration.",
    )
    args = parser.parse_args()
    lexicon = root / "Sources/KeyboardCore/Resources/swipe-english.txt"
    output = root / "Sources/KeyboardCore/Resources/english-pairs.bin"
    with tempfile.TemporaryDirectory(prefix="tabforge-pairs-") as temporary:
        wheel = Path(temporary) / "symspellpy.whl"
        if args.wheel:
            shutil.copyfile(args.wheel, wheel)
        else:
            subprocess.run(
                ["curl", "--fail", "--silent", "--show-error", "--location",
                 "--proto", "=https", "--tlsv1.2", WHEEL_URL, "--output", str(wheel)],
                check=True,
            )
        data = wheel.read_bytes()
    if hashlib.sha256(data).hexdigest() != WHEEL_SHA256:
        raise ValueError("symspellpy wheel checksum does not match the pinned release")
    content = generate(data, lexicon)
    if args.check:
        if output.read_bytes() != content:
            raise ValueError("Bundled word pairs differ from the pinned generation")
    else:
        output.write_bytes(content)
    print(
        f"{'Verified' if args.check else 'Generated'} {EXPECTED_PAIR_COUNT:,} pairs over "
        f"{EXPECTED_WORD_COUNT:,} words; {len(content):,} bytes; "
        f"SHA-256 {hashlib.sha256(content).hexdigest()}"
    )


if __name__ == "__main__":
    main()
