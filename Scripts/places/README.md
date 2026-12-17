# Hong Kong shops

From the repository root, with Python 3 and internet access, run

```sh
cd Scripts/places
python3 -m venv .venv && .venv/bin/pip install duckdb
source .venv/bin/activate
./build_hk_places.py --release 2026-12-16.0
```

DuckDB installs its `httpfs` and `spatial` extensions and reads public Overture
Places on S3. No AWS credentials are needed. The script rebuilds
`Centre/Resources/HKPlaces.sqlite`, updates the release in its licence file and
regenerates the category dictionary in `Centre/Location/OverturePlaces.swift`.

Edit `categories.json` to change the mapping, then rerun the script. Unlisted
categories are excluded. If the file exceeds 10,000,000 bytes, the builder
first omits translations identical to the primary name, then raises the
confidence threshold from 0.5 to 0.6. An oversized build leaves the previous
database intact.

For a new release, check [Overture attribution](https://docs.overturemaps.org/attribution/)
and source notices, review the category list, and run the app tests before shipping.
