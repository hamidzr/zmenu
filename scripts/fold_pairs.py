#!/usr/bin/env python3
"""Print the letter/base pairs of src/search/fold.zig (`pairs`).

Rule: decompose, drop U+0300-036F marks, keep the case of Latin letters and
lowercase Greek and Cyrillic ones (matching is only case-insensitive for ASCII).
"""

import unicodedata

# (first, last, is_latin)
BLOCKS = [(0x180, 0x24F, True), (0x370, 0x52F, False), (0x1E00, 0x1EFF, True), (0x1F00, 0x1FFF, False)]


def base(char: str, is_latin: bool) -> str | None:
    if not unicodedata.category(char).startswith("L"):
        return None
    text = "".join(c for c in unicodedata.normalize("NFD", char) if not 0x300 <= ord(c) <= 0x36F)
    if not is_latin:
        text = text.lower().replace("\u03c2", "\u03c3")
    if text == char or len(text) != 1 or (is_latin and not text.isascii()):
        return None
    return text


def main() -> None:
    for first, last, is_latin in BLOCKS:
        pairs = [c + b for c in map(chr, range(first, last + 1)) if (b := base(c, is_latin))]
        for i in range(0, len(pairs), 24):
            print(f'    "{"".join(pairs[i : i + 24])}" ++')


if __name__ == "__main__":
    main()
