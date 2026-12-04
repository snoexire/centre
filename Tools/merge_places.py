#!/usr/bin/env python3
"""Merge "New places for Centre" emails into one table.

Save each email (Mail: File > Save As, or drag it to Finder) into a folder,
then run:

    python3 Tools/merge_places.py ~/Downloads/centre-places

It reads every file in the folder, finds the block between
"--- centre-places v1 ---" and "--- end ---", and writes
centre-places-merged.csv next to the emails: one row per shop and place,
with how many emails agreed. Vending machine spots are listed separately.
"""

import csv
import json
import re
import sys
from collections import Counter
from pathlib import Path

BLOCK = re.compile(r"--- centre-places v1 ---\s*(\{.*?\})\s*--- end ---", re.S)


def reports(folder):
    for path in sorted(folder.iterdir()):
        if not path.is_file():
            continue
        text = path.read_text(errors="ignore")
        # Mail may save quoted-printable text; undo the common soft breaks.
        text = text.replace("=\n", "").replace("=3D", "=")
        for match in BLOCK.finditer(text):
            try:
                yield path.name, json.loads(match.group(1))
            except json.JSONDecodeError:
                print(f"Skipped unreadable block in {path.name}")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = Path(sys.argv[1]).expanduser()
    merchants = Counter()
    machines = []
    emails = 0

    for name, report in reports(folder):
        emails += 1
        for item in report.get("merchants", []):
            merchants[(item["merchant"], item["college"], item["type"])] += 1
        for item in report.get("vendingMachines", []):
            machines.append((item["college"], item["latitude"], item["longitude"], name))

    out = folder / "centre-places-merged.csv"
    with out.open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["Merchant", "College", "Type", "Emails agreeing", "Other answers for this merchant"])
        for (merchant, college, kind), count in sorted(merchants.items()):
            others = [
                f"{c} {t} ({n})"
                for (m, c, t), n in merchants.items()
                if m == merchant and (c, t) != (college, kind)
            ]
            writer.writerow([merchant, college, kind, count, "; ".join(others)])
        writer.writerow([])
        writer.writerow(["Vending machine college", "Latitude", "Longitude", "From email"])
        writer.writerows(machines)

    print(f"Read {emails} emails: {len(merchants)} shop answers, {len(machines)} vending machines.")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
