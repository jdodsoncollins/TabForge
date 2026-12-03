# Bundled emoji shortcodes

`Sources/KeyboardCore/Resources/emoji-shortcodes.txt` maps 1,913 shortcode names to
emoji, so typing `:rocket` can offer 🚀 in the suggestion bar. Emoji shortcodes are a
Labs feature, off until turned on, and the list is loaded only then and only when iOS
reports enough free memory for the keyboard.

No user data was used to produce the list. The keyboard does not download or update it.

## Format

Each line is `alias<TAB>emoji`, sorted by alias. Lines starting with `#` are comments.
Aliases use lowercase letters, digits, `_`, `+` and `-`. The emoji are Unicode
characters; the system font draws them, and no images are bundled.

## Provenance and reproduction

- Upstream: `db/emoji.json` from GitHub's [gemoji](https://github.com/github/gemoji) 4.1.0,
  MIT License, Copyright (c) 2019 GitHub, Inc.
- Source SHA-256: `b174ae2aeb321b52f64adb9ff412f966a7f338839d780784dd15dcad702c2dd6`.
- Generated file: 34,906 bytes, SHA-256
  `bc94eac686fa0d39c50ffb3ba0e841da9d8acb896353247a8fb7fc7b66cced7d`.
- Importer: [Scripts/import-emoji-shortcodes.py](../Scripts/import-emoji-shortcodes.py).

```sh
python3 Scripts/import-emoji-shortcodes.py
python3 Scripts/import-emoji-shortcodes.py --check
```

The importer downloads and verifies the pinned file (or uses `--source PATH`), keeps
only each emoji and its aliases, and runs no upstream code. These are contributor
commands, not app behavior. The notice is in
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
