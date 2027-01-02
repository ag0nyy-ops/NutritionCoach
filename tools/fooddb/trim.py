#!/usr/bin/env python3
"""Trims a full grocery.sqlite down to the copy that ships inside the app.

The full database is too big to bundle (about 500 MB), so the app carries the products people scan most and looks the rest up
online (Open Food Facts, then USDA), caching what it finds. build_grocery.py numbers rows by Open Food Facts scan counts, popular
first, so this keeps the lowest ids until the file reaches --max-mb. Products the app already bundles in foods.sqlite (--bundled)
are left out, since the app still has them: a trimmed file (meta trimmed=1) doesn't hide the bundle's branded rows.

  python3 tools/fooddb/trim.py --db out/grocery.sqlite --bundled App/Resources/foods.sqlite --out out/grocery-app.sqlite \
      [--max-mb 40] [--report out/report-app.json]

The output has the same tables as the full file, plus meta trimmed=1 and products-in-full=<n>."""
import argparse, json, os, sqlite3, sys
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fooddb import gtin, text, writer

FOOD_COLS = "key, kind, name, brand, category, barcode, kcal, p, c, f, serving, micros, prior, grp, variant, bundled, format, payload, fetched"
BRANDED = 4

def bundled_ids(db, bundled_path):
    """The rows of the full database that the bundle's branded products already cover."""
    if not bundled_path: return set()
    src = sqlite3.connect(f"file:{bundled_path}?mode=ro", uri=True)
    codes = {gtin.canonical(b) for (b,) in src.execute("SELECT barcode FROM food WHERE kind = ? AND barcode != ''", (BRANDED,))}
    src.close()
    codes.discard("")
    # one pass over each table: a lookup per barcode can't use the partial barcode index with a bound parameter, so it scans
    by_code = {b: i for i, b in db.execute("SELECT id, barcode FROM food WHERE barcode != ''")}
    ids = {by_code[c] for c in codes if c in by_code}
    for b, t in db.execute("SELECT barcode, target FROM alias"):
        if b in codes and t in by_code: ids.add(by_code[t])
    return ids

def write(full, out, ids):
    """Copies the given rows of `full` (an open connection) into a new file at `out`, popular first."""
    if os.path.exists(out): os.remove(out)
    db = sqlite3.connect(out)
    db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;" + writer.SCHEMA)
    words, kept = Counter(), []
    for old in sorted(ids):
        row = full.execute(f"SELECT {FOOD_COLS} FROM food WHERE id = ?", (old,)).fetchone()
        if not row: continue
        rid = db.execute(f"INSERT INTO food({FOOD_COLS}) VALUES ({','.join('?' * 19)})", row).lastrowid
        name, brand = full.execute("SELECT name, brand FROM fts WHERE rowid = ?", (old,)).fetchone() or (text.normalize(row[2]), text.normalize(row[3]))
        db.execute("INSERT INTO fts(rowid, name, brand) VALUES (?,?,?)", (rid, name, brand))
        for w in set(text.words(name) + text.words(brand)):
            if len(w) >= 3: words[w] += 1
        d = full.execute("SELECT ingredients, additives, nova FROM detail WHERE id = ?", (old,)).fetchone()
        if d: db.execute("INSERT INTO detail(id, ingredients, additives, nova) VALUES (?,?,?,?)", (rid, *d))
        kept.append(row[5])
    db.executemany("INSERT INTO word(term, docs) VALUES (?,?)", sorted(words.items()))
    targets = set(kept)
    db.executemany("INSERT OR IGNORE INTO alias(barcode, target) VALUES (?,?)",
                   [(b, t) for b, t in full.execute("SELECT barcode, target FROM alias") if t in targets])
    total = full.execute("SELECT count(*) FROM food").fetchone()[0]
    meta = dict(full.execute("SELECT k, v FROM meta"))
    meta.update({"trimmed": "1", "products-in-full": str(total)})
    db.executemany("INSERT INTO meta(k, v) VALUES (?,?)", sorted(meta.items()))
    db.commit()
    db.execute("INSERT INTO fts(fts) VALUES('optimize')")
    db.commit()
    db.execute("VACUUM")
    rows = db.execute("SELECT count(*) FROM food").fetchone()[0]
    barcodes = rows + db.execute("SELECT count(*) FROM alias").fetchone()[0]
    db.close()
    return rows, barcodes

def trim(full_path, out, max_mb, bundled=None, log=print):
    full = sqlite3.connect(f"file:{full_path}?mode=ro", uri=True)
    try:
        ids_by_rank = [i for (i,) in full.execute("SELECT id FROM food ORDER BY id")]
        skip = bundled_ids(full, bundled)
        ids_by_rank = [i for i in ids_by_rank if i not in skip]
        budget = max_mb * 1e6
        per_row = os.path.getsize(full_path) / max(1, len(ids_by_rank))
        n = min(len(ids_by_rank), max(1, int(budget / per_row)))
        for _ in range(8):   # write, measure, adjust: rows differ in size, so the first guess is only a guess
            rows, barcodes = write(full, out, set(ids_by_rank[:n]))
            size = os.path.getsize(out)
            log(f"trim: {n} most-scanned -> {rows} rows, {size / 1e6:.1f} MB")
            if size <= budget and (n == len(ids_by_rank) or size > 0.95 * budget): break
            # part of the file doesn't grow with rows (schema, word list), so step by the per-row size, not the ratio
            per_row = max(1.0, size / max(1, rows))
            n = min(len(ids_by_rank), max(1, n + int((0.97 * budget - size) / per_row)))
        if size > budget:
            raise SystemExit(f"trim: could not get under {max_mb} MB")
        return {"rows": rows, "barcodes": barcodes, "left out (already bundled)": len(skip),
                "rows in full": len(ids_by_rank) + len(skip), "size MB": round(size / 1e6, 1)}
    finally:
        full.close()

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", required=True, help="the full grocery.sqlite")
    ap.add_argument("--out", required=True)
    ap.add_argument("--bundled", help="the app's foods.sqlite; its branded products are left out")
    ap.add_argument("--max-mb", type=float, default=40)
    ap.add_argument("--report")
    a = ap.parse_args(argv)
    r = trim(a.db, a.out, a.max_mb, a.bundled)
    print(json.dumps(r, indent=1))
    if a.report:
        with open(a.report, "w") as f: json.dump(r, f, indent=1)

if __name__ == "__main__":
    main()
