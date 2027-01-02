#!/usr/bin/env python3
"""How many common US grocery barcodes a built grocery.sqlite answers.

The sample: the N products sold in the US that Open Food Facts users scanned most (unique_scans_n), whether or not Open Food Facts
has their nutrition. That leans toward what people actually scan, and toward products Open Food Facts knows, so the "with Open Food
Facts" number is an upper bound; the USDA-only number (--usda-only-db, a build made with just --usda) is the fair one to compare.

  python3 tools/fooddb/coverage.py --off fooddata/en.openfoodfacts.org.products.csv.gz --db App/Resources/grocery.sqlite \
      [--usda-only-db /tmp/usda.sqlite] [--app-db /tmp/grocery-app.sqlite --bundled App/Resources/foods.sqlite] [--sample 1000] [--out tools/fooddb/coverage.json]"""
import argparse, csv, gzip, heapq, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fooddb import gtin, writer

def sample(off_path, n):
    csv.field_size_limit(1 << 30)
    opener = gzip.open if off_path.endswith(".gz") else open
    top = []
    with opener(off_path, "rt", encoding="utf8", newline="") as f:
        for r in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            countries = (r.get("countries_en") or "").lower()
            code = gtin.digits(r.get("code"))
            if "united states" not in countries or not gtin.valid(code): continue
            try: scans = int(float(r.get("unique_scans_n") or 0))
            except ValueError: continue
            item = (scans, code, (r.get("product_name") or "")[:60], (r.get("brands") or "")[:30])
            if len(top) < n: heapq.heappush(top, item)
            elif item > top[0]: heapq.heapreplace(top, item)
    return sorted(top, reverse=True)

def bundled_codes(path):
    """The barcodes of the branded foods the app bundles in foods.sqlite, as lookup keys."""
    import sqlite3
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try: return {gtin.canonical(b) for (b,) in db.execute("SELECT barcode FROM food WHERE barcode != ''")}
    finally: db.close()

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--off", required=True); ap.add_argument("--db", required=True); ap.add_argument("--usda-only-db"); ap.add_argument("--app-db", help="the trimmed database that ships in the app")
    ap.add_argument("--bundled", help="the app's foods.sqlite: with --app-db, also reports what the phone finds offline with both")
    ap.add_argument("--sample", type=int, default=1000); ap.add_argument("--out")
    a = ap.parse_args(argv)
    items = sample(a.off, a.sample)
    result = {"sample": len(items)}
    for label, path in (("found", a.db), ("found in app", a.app_db), ("found usda only", a.usda_only_db)):
        if not path: continue
        misses = [i for i in items if writer.lookup(path, i[1]) is None]
        result[label] = len(items) - len(misses)
        result[label + " %"] = round(100 * (len(items) - len(misses)) / max(1, len(items)), 1)
        if label in ("found", "found in app"): result[("first misses" if label == "found" else "first app misses")] = [{"barcode": c, "name": n, "brand": b} for _, c, n, b in misses[:25]]
    if a.app_db and a.bundled:
        have = bundled_codes(a.bundled)
        found = sum(1 for i in items if writer.lookup(a.app_db, i[1]) is not None or any(k in have for k in gtin.keys(i[1])))
        result["found on the phone"] = found
        result["found on the phone %"] = round(100 * found / max(1, len(items)), 1)
    print(json.dumps(result, indent=1))
    if a.out:
        with open(a.out, "w") as f: json.dump(result, f, indent=1)

if __name__ == "__main__":
    main()
