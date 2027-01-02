"""Writes grocery.sqlite: the same tables the app's LocalFoodIndex reads (meta, food, fts, word), so the app opens it like the bundled
foods.sqlite, plus two of its own: alias (more barcodes for a row) and detail (the ingredients list, raw-deflate, plus Open Food Facts' additive codes and NOVA group, for the ingredient explainer)."""
import json, os, sqlite3, zlib
from collections import Counter
from . import text, gtin
from .nutrients import MICRO_NAMES

SCHEMA = """
CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE food(id INTEGER PRIMARY KEY, key TEXT UNIQUE, kind INT, name TEXT, brand TEXT, category TEXT, barcode TEXT,
    kcal REAL, p REAL, c REAL, f REAL, serving INT, micros INT, prior REAL, grp TEXT, variant TEXT, bundled INT, format INT, payload TEXT, fetched REAL);
CREATE INDEX food_barcode ON food(barcode) WHERE barcode != '';
CREATE INDEX food_chain ON food(brand, category) WHERE kind = 3;
CREATE VIRTUAL TABLE fts USING fts5(name, brand, tokenize='porter unicode61 remove_diacritics 2');
CREATE TABLE word(term TEXT PRIMARY KEY, docs INT) WITHOUT ROWID;
CREATE TABLE alias(barcode TEXT PRIMARY KEY, target TEXT) WITHOUT ROWID;
CREATE TABLE detail(id INTEGER PRIMARY KEY, ingredients BLOB, additives TEXT, nova INT);
"""
BRANDED, OFF_KIND = 4, 5

def deflate(s):
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(s.encode("utf8")) + c.flush()

def inflate(b):
    return zlib.decompress(b, -15).decode("utf8")

def line(m):
    """The bundle line the app's BundledFoods reads: [kind, id, name, brand, category, core9, serving, micros, barcode, sources]."""
    r = m.rec
    kind = BRANDED if r.source == "usda" else OFF_KIND
    ident = r.id if r.source == "usda" else "off" + r.code
    return kind, ident, [kind, ident, r.name, r.brand, r.category, r.core, r.serving or [], r.micros, r.code, m.mask]

def write(path, rows, aliases, version, sources, extra_meta=None):
    if os.path.exists(path): os.remove(path)
    db = sqlite3.connect(path)
    db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;" + SCHEMA)
    words = Counter()
    for code in sorted(rows, key=lambda c: (-rows[c].rec.popularity, c)):   # popular products get low ids
        m = rows[code]; r = m.rec
        kind, ident, payload = line(m)
        key = ("usda:" if kind == BRANDED else "off:") + (ident if kind == BRANDED else r.code)
        prior = round(0.45 + 0.1 * m.quality, 3)   # branded rows sit at 0.5 in the app's ranker; quality nudges within that
        cur = db.execute("INSERT INTO food(key, kind, name, brand, category, barcode, kcal, p, c, f, serving, micros, prior, grp, variant, bundled, format, payload, fetched)"
                         " VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,'','',1,0,?,0)",
                         (key, kind, r.name, r.brand, r.category, r.code, r.core[0], r.core[1], r.core[2], r.core[3],
                          1 if r.serving and r.serving[0] else 0, 1 if sum(v is not None for v in r.micros) > 6 else 0, prior,
                          json.dumps(payload, separators=(",", ":"), ensure_ascii=False)))
        rid = cur.lastrowid
        name, brand = text.normalize(r.name), text.normalize(r.brand)
        db.execute("INSERT INTO fts(rowid, name, brand) VALUES (?,?,?)", (rid, name, brand))
        for w in set(text.words(name) + text.words(brand)):
            if len(w) >= 3: words[w] += 1
        if r.ingredients or r.additives or r.nova:
            db.execute("INSERT INTO detail(id, ingredients, additives, nova) VALUES (?,?,?,?)", (rid, deflate(r.ingredients) if r.ingredients else None, r.additives, r.nova))
    db.executemany("INSERT INTO word(term, docs) VALUES (?,?)", sorted(words.items()))
    db.executemany("INSERT OR IGNORE INTO alias(barcode, target) VALUES (?,?)", sorted(aliases.items()))
    meta = {"bundle": str(version), "micros": ",".join(MICRO_NAMES), "sources": json.dumps(sources, separators=(",", ":")),
            "layer": "grocery", "barcodes": "canonical"}
    meta.update(extra_meta or {})
    db.executemany("INSERT INTO meta(k, v) VALUES (?,?)", sorted(meta.items()))
    db.commit()
    db.execute("INSERT INTO fts(fts) VALUES('optimize')")
    db.commit()
    db.execute("VACUUM")
    db.close()

def lookup(path, code):
    """What the app does for a scan (for tests and the coverage report): the row for a barcode, via its alias if it has one."""
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        for k in gtin.keys(code):
            row = db.execute("SELECT key, name, brand, kcal FROM food WHERE barcode = ? AND barcode != ''", (k,)).fetchone()
            if row: return row
            a = db.execute("SELECT target FROM alias WHERE barcode = ?", (k,)).fetchone()
            if a:
                row = db.execute("SELECT key, name, brand, kcal FROM food WHERE barcode = ? AND barcode != ''", (a[0],)).fetchone()
                if row: return row
        return None
    finally:
        db.close()
