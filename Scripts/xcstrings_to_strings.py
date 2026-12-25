#!/usr/bin/env python3
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
"""Compiles a String Catalog (.xcstrings) into <lang>.lproj/<Table>.strings files.

Xcode's xcstringstool is not part of the Command Line Tools, so the build uses this instead.
Usage: xcstrings_to_strings.py <catalog.xcstrings> <output Resources dir> <table name>
Every language of the catalog must have every text; otherwise the build stops.
"""
import json
import os
import sys


def escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\t", "\\t")


def main() -> int:
    catalog_path, out_dir, table = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(catalog_path, encoding="utf-8") as f:
        strings = json.load(f)["strings"]
    missing = []
    for lang in sorted({lang for entry in strings.values() for lang in entry["localizations"]}):
        lines = []
        for key in sorted(strings):
            value = strings[key]["localizations"].get(lang, {}).get("stringUnit", {}).get("value")
            if not value:
                missing.append("%s: %s" % (lang, key))
                continue
            lines.append('"%s" = "%s";' % (escape(key), escape(value)))
        lproj = os.path.join(out_dir, lang + ".lproj")
        os.makedirs(lproj, exist_ok=True)
        with open(os.path.join(lproj, table + ".strings"), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    for line in missing:
        print("error: no translation: " + line, file=sys.stderr)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
