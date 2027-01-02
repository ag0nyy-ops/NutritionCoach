"""Picks one record per barcode and folds duplicate products (one product, several package sizes) under one search row."""
from . import gtin, text, nutrients

def newest(records):
    """The latest record per barcode within one source (a brand resubmits a product when its label changes)."""
    best = {}
    for r in records:
        old = best.get(r.code)
        if old is None or (r.date, r.popularity) > (old.date, old.popularity): best[r.code] = r
    return best

class Merged:
    __slots__ = ("rec", "mask", "quality", "filled")
    def __init__(self, rec, mask, quality, filled=0):
        self.rec, self.mask, self.quality, self.filled = rec, mask, quality, filled

USDA, OFF = 1, 2

def fill(base, extra):
    """Copies the values one record lacks from another record of the same product. Returns how many values were filled."""
    n = 0
    micros = list(base.micros) + [None] * (len(extra.micros) - len(base.micros))
    for i, v in enumerate(extra.micros):
        if micros[i] is None and v is not None: micros[i] = v; n += 1
    base.micros = nutrients.trim(micros)
    if not base.ingredients and extra.ingredients: base.ingredients = extra.ingredients; n += 1
    if not base.additives and extra.additives: base.additives = extra.additives; n += 1
    if not base.nova and extra.nova: base.nova = extra.nova; n += 1
    if not base.serving and extra.serving: base.serving = extra.serving; n += 1
    return n

def score(r):
    return nutrients.quality(r.core, r.micros, bool(r.serving), bool(r.ingredients), r.source)

def merge(usda, off, stats):
    """usda, off: {code: Record}. Returns {code: Merged}. USDA wins a barcode both have, unless its numbers are broken;
    Open Food Facts only fills USDA's gaps when both describe the same food."""
    out = {}
    for code in set(usda) | set(off):
        u, o = usda.get(code), off.get(code)
        ub = nutrients.problems(u.core, u.micros) if u else ["missing"]
        ob = nutrients.problems(o.core, o.micros) if o else ["missing"]
        if u and not ub:
            m = Merged(u, USDA, 0)
            if o: u.popularity = max(u.popularity, o.popularity)   # USDA has no scan counts; keep Open Food Facts' so the app trim keeps it
            if o and not ob and nutrients.agree(u.core, o.core):
                m.filled = fill(u, o)
                if m.filled: m.mask |= OFF
            elif o and not ob: stats["off disagrees with usda"] += 1
        elif o and not ob:
            m = Merged(o, OFF, 0)
            if u: stats["usda rejected, off kept"] += 1
        else:
            for r, why in ((u, ub), (o, ob)):
                if r: stats["dropped: " + why[0]] += 1
            continue
        m.quality = score(m.rec)
        out[code] = m
    return out

def group(merged):
    """Products that are the same food in several sizes (same brand, name and numbers) share one search row; the other barcodes
    become aliases of it. Returns (rows, aliases) where aliases maps a barcode to the barcode of its row."""
    by = {}
    for code, m in merged.items():
        r = m.rec
        k = (text.normalize(r.brand), text.normalize(r.name), tuple(round(x) for x in r.core[:4]))
        by.setdefault(k, []).append(code)
    rows, aliases = {}, {}
    for codes in by.values():
        codes.sort(key=lambda c: (-merged[c].quality, -merged[c].rec.popularity, c))
        keep = codes[0]
        rows[keep] = merged[keep]
        merged[keep].rec.popularity = sum(merged[c].rec.popularity for c in codes)   # every size's scans count for the row
        for c in codes[1:]: aliases[c] = keep
    return rows, aliases
