#!/usr/bin/env python3
"""Build Centre's offline Hong Kong shop database from a public Overture release."""

import argparse
import json
import re
import sqlite3
import tempfile
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

import duckdb

HERE = Path(__file__).resolve().parent
APP = HERE.parents[1] / "Centre"
DATABASE = APP / "Resources/HKPlaces.sqlite"
MAX_BYTES = 10_000_000


def shop_rows(release, categories):
    path = f"s3://overturemaps-us-west-2/release/{release}/theme=places/type=place/*"
    with duckdb.connect() as con:
        con.execute("INSTALL httpfs; LOAD httpfs; INSTALL spatial; LOAD spatial")
        con.execute("SET s3_region = 'us-west-2'")
        return con.execute("""
            SELECT id, names."primary" AS name, names.common['en'],
                   coalesce(names.common['zh-Hant'], names.common['zh'], names.common['zh-HK']),
                   basic_category, ST_Y(geometry) AS lat, ST_X(geometry) AS lng, confidence
            FROM read_parquet(?)
            WHERE bbox.xmin BETWEEN 113.83 AND 114.44
              AND bbox.ymin BETWEEN 22.15 AND 22.57
              AND confidence >= 0.5
              AND (operating_status IS NULL OR operating_status = 'open')
              AND trim(names."primary") <> ''
              AND len(sources) > 0
              AND list_bool_and(list_transform(sources, lambda s: coalesce(
                  s.license IN ('CDLA-Permissive-2.0', 'Apache-2.0', 'CC0-1.0'), false)))
              AND basic_category IN (SELECT unnest(?))
            ORDER BY lat, lng, id
        """, [path, list(categories)]).fetchall()


def write_database(path, release, rows, floor, deduplicate):
    def places():
        for key, name, en, zh, category, lat, lng, confidence in rows:
            if confidence >= floor:
                if deduplicate:
                    en = None if en == name else en
                    zh = None if zh == name else zh
                yield key, name, en, zh, category, lat, lng

    with closing(sqlite3.connect(path)) as db:
        db.execute("""CREATE TABLE places(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, name_en TEXT, name_zh TEXT,
            category TEXT NOT NULL, lat REAL NOT NULL, lng REAL NOT NULL)""")
        count = db.executemany("INSERT INTO places VALUES (?,?,?,?,?,?,?)", places()).rowcount
        if not count:
            raise ValueError("No shops matched. Check the release and category table.")
        db.execute("CREATE INDEX places_lat ON places(lat)")
        db.execute("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)")
        db.executemany("INSERT INTO meta VALUES (?,?)", [
            ("release", release),
            ("built_at", datetime.now(timezone.utc).isoformat(timespec="seconds")),
            ("count", str(count)),
        ])
        db.commit()
        db.execute("VACUUM")
    size = path.stat().st_size
    print(f"confidence >= {floor}, deduplicate={deduplicate}: {count:,} shops, {size:,} bytes")
    return size


def update_resources(release, categories):
    reader = APP / "Location/OverturePlaces.swift"
    start = "    // Begin generated categories (Scripts/places/categories.json)\n"
    end = "    // End generated categories"
    before, rest = reader.read_text().split(start)
    _, after = rest.split(end)
    entries = "".join(f'        "{key}": "{value}",\n' for key, value in sorted(categories.items()))
    reader.write_text(before + start + entries + end + after)

    licence = DATABASE.with_name("HKPlaces-LICENSE.txt")
    licence.write_text(re.sub(r"(?m)^Release: .+$", f"Release: {release}", licence.read_text()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", required=True, help="Overture release, e.g. 2026-12-16.0")
    release = parser.parse_args().release
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}\.\d+", release):
        parser.error("Expected a release like 2026-12-16.0")

    groups = json.loads((HERE / "categories.json").read_text())
    categories = {key: group for group, keys in groups.items() for key in keys}
    if len(categories) != sum(map(len, groups.values())):
        parser.error("Duplicate Overture category in categories.json")
    rows = shop_rows(release, categories)
    # Only replace the bundled file once a complete build meets the size budget.
    with tempfile.TemporaryDirectory(dir=DATABASE.parent) as tmp:
        path = Path(tmp) / DATABASE.name
        for floor, deduplicate in [(0.5, False), (0.5, True), (0.6, True)]:
            if write_database(path, release, rows, floor, deduplicate) <= MAX_BYTES:
                update_resources(release, categories)
                path.replace(DATABASE)
                return
            path.unlink()
        raise SystemExit("Still above 10 MB at confidence 0.6. Kept the previous database.")


if __name__ == "__main__":
    main()
