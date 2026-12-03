#!/usr/bin/env python3
"""Regenerate the bundled emoji shortcode list from a pinned gemoji release.

Development tool only. The keyboard never downloads or updates this list.
Each line of the output is `alias<TAB>emoji`, sorted by alias. The aliases
are the shortcode names GitHub uses, such as `rocket` for the rocket emoji.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


SOURCE_URL = "https://raw.githubusercontent.com/github/gemoji/v4.1.0/db/emoji.json"
SOURCE_SHA256 = "b174ae2aeb321b52f64adb9ff412f966a7f338839d780784dd15dcad702c2dd6"
EXPECTED_ALIAS_COUNT = 1_913
REQUIRED_ALIASES = {"rocket", "smile", "tada", "+1", "bug", "white_check_mark"}
HEADER = (
    "# Emoji shortcodes from gemoji 4.1.0, Copyright (c) 2019 GitHub, Inc. (MIT).\n"
    "# Source, format, and notice: docs/emoji-shortcodes.md\n"
)
ALLOWED = set("abcdefghijklmnopqrstuvwxyz0123456789_+-")


def generate(source: bytes) -> bytes:
    if hashlib.sha256(source).hexdigest() != SOURCE_SHA256:
        raise ValueError("emoji.json does not match the pinned checksum")
    rows: dict[str, str] = {}
    for entry in json.loads(source):
        for alias in entry["aliases"]:
            if not alias or set(alias) - ALLOWED:
                raise ValueError(f"Unexpected alias: {alias!r}")
            if alias in rows:
                raise ValueError(f"Duplicate alias: {alias}")
            rows[alias] = entry["emoji"]
    if len(rows) != EXPECTED_ALIAS_COUNT or not REQUIRED_ALIASES.issubset(rows):
        raise ValueError(f"Unexpected alias set: {len(rows)} aliases")
    ordered = sorted(rows.items(), key=lambda item: item[0].encode("ascii"))
    return (HEADER + "".join(f"{alias}\t{emoji}\n" for alias, emoji in ordered)).encode("utf-8")


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="Use an already downloaded emoji.json; its checksum is still verified.")
    parser.add_argument("--check", action="store_true", help="Verify that the checked-in list exactly matches regeneration.")
    args = parser.parse_args()
    output = root / "Sources/KeyboardCore/Resources/emoji-shortcodes.txt"
    if args.source:
        source = args.source.read_bytes()
    else:
        with tempfile.TemporaryDirectory(prefix="tabforge-emoji-") as temporary:
            path = Path(temporary) / "emoji.json"
            subprocess.run(
                ["curl", "--fail", "--silent", "--show-error", "--location",
                 "--proto", "=https", "--tlsv1.2", SOURCE_URL, "--output", str(path)],
                check=True,
            )
            source = path.read_bytes()
    content = generate(source)
    if args.check:
        if output.read_bytes() != content:
            raise ValueError("Bundled emoji shortcodes differ from the pinned generation")
    else:
        output.write_bytes(content)
    print(
        f"{'Verified' if args.check else 'Generated'} {EXPECTED_ALIAS_COUNT:,} shortcodes; "
        f"{len(content):,} bytes; SHA-256 {hashlib.sha256(content).hexdigest()}"
    )


if __name__ == "__main__":
    main()
