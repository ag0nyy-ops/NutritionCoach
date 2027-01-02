"""Readers for the two bulk downloads. Both stream: neither file fits comfortably in memory."""
import csv, glob, gzip, io, json, os, re, sys, zipfile, datetime
from . import gtin, text, nutrients
from .nutrients import MICRO_NAMES, MICROS, OFF_MICROS, UNIT_FROM_GRAMS, r3
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data"))
from build_foods import core_and_micros  # noqa: E402

class Record:
    """One product as one source describes it."""
    __slots__ = ("source", "id", "code", "name", "brand", "category", "core", "micros", "serving", "ingredients", "additives", "nova", "date", "popularity")
    def __init__(self, **kw):
        for k in self.__slots__: setattr(self, k, kw.get(k))

def json_array_items(f, chunk=1 << 22):
    """The objects of the first JSON array in a text stream, one at a time, whatever the layout (one object per line, everything
    on one line, or pretty-printed). Only one object plus one chunk is held in memory."""
    dec = json.JSONDecoder()
    buf, pos, started = "", 0, False
    while True:
        if not started:
            i = buf.find("[", pos)
            if i >= 0: started, pos = True, i + 1
        if started:
            while True:
                while pos < len(buf) and buf[pos] in " \t\r\n,": pos += 1
                if pos < len(buf) and buf[pos] == "]": return
                if pos >= len(buf): break
                try: obj, end = dec.raw_decode(buf, pos)
                except ValueError: break                                    # object cut off at the chunk's end: read more
                yield obj; pos = end
        more = f.read(chunk)
        if not more:
            if started and buf[pos:].strip(): raise ValueError("unfinished JSON at the end of the file")
            return
        buf, pos = buf[pos:] + more, 0

def usda_branded(path):
    """USDA FoodData Central Branded Foods JSON (the zip as downloaded). Yields one Record per product; discontinued products are skipped."""
    z = zipfile.ZipFile(path)
    member = max(z.infolist(), key=lambda i: i.file_size)
    f = io.TextIOWrapper(z.open(member), encoding="utf8")
    for d in json_array_items(f):
        if not isinstance(d, dict) or d.get("foodClass", "Branded") != "Branded": continue
        if d.get("discontinuedDate"): continue
        code = gtin.canonical(d.get("gtinUpc"))
        if not code: continue
        core, micros = core_and_micros(d)
        if core is None: continue
        if (d.get("marketCountry") or "United States") != "United States": continue
        size, unit = d.get("servingSize"), (d.get("servingSizeUnit") or "").lower()
        serving = [r3(size), unit, (d.get("householdServingFullText") or "").strip()] if size and size > 0 else None
        try: date = datetime.datetime.strptime(d.get("modifiedDate") or d.get("publicationDate") or "1/1/2000", "%m/%d/%Y")
        except ValueError: date = datetime.datetime(2000, 1, 1)
        yield Record(source="usda", id=str(d["fdcId"]), code=code, name=text.title(d.get("description") or ""),
                     brand=text.title((d.get("brandName") or d.get("brandOwner") or "").strip()), category=d.get("brandedFoodCategory") or "",
                     core=core, micros=micros, serving=serving, ingredients=(d.get("ingredients") or "").strip(), date=date, popularity=0)

def _num(v):
    try:
        x = float(v)
        return x if x == x else None
    except (TypeError, ValueError):
        return None

OFF_SERVING = re.compile(r"^\s*([\d.,/ ]+[^()]*?)\s*\(\s*([\d.,]+)\s*(g|ml)\s*\)\s*$", re.I)

def off_products(path, us_only=True):
    """Open Food Facts CSV export (en.openfoodfacts.org.products.csv[.gz], tab separated). Products sold in the US, with energy and macros."""
    csv.field_size_limit(1 << 30)
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf8", newline="") as f:
        rows = csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE)
        for r in rows:
            code = gtin.canonical(r.get("code"))
            if not code or len(code) < 6: continue
            countries = (r.get("countries_en") or r.get("countries_tags") or "").lower()
            if us_only and "united states" not in countries and "en:united-states" not in countries: continue
            name = (r.get("product_name") or r.get("product_name_en") or "").strip()
            if not name: continue
            kcal = _num(r.get("energy-kcal_100g"))
            if kcal is None:
                kj = _num(r.get("energy_100g"))
                kcal = kj / 4.184 if kj is not None else None
            p, c, fat = _num(r.get("proteins_100g")), _num(r.get("carbohydrates_100g")), _num(r.get("fat_100g"))
            if kcal is None or p is None or c is None or fat is None: continue
            micros = []
            for mname, _, unit in MICROS:
                v = _num(r.get(OFF_MICROS[mname]))
                micros.append(None if v is None or v < 0 else r3(v * UNIT_FROM_GRAMS[unit]))
            def m(n): return micros[nutrients.MICRO_INDEX[n]] or 0
            core = [r3(max(x, 0)) for x in (kcal, p, c, fat, m("fiber"), m("sugar"), m("sodium"), m("saturatedFat"), m("cholesterol"))]
            serving = None
            q = _num(r.get("serving_quantity"))
            label = (r.get("serving_size") or "").strip()
            if q and q > 0:
                unit = "ml" if re.search(r"\bml\b", label, re.I) else "g"
                house = OFF_SERVING.match(label)
                serving = [r3(q), unit, house.group(1).strip() if house else ""]
            brand = (r.get("brands") or "").split(",")[0].strip()
            cats = [c.strip() for c in (r.get("categories_en") or "").split(",") if c.strip()]
            t = _num(r.get("last_modified_t")) or 0
            # "en:e322i,en:e500" -> "e322i,e500". nova_group: 1 unprocessed ... 4 ultra-processed
            additives = ",".join(a.strip().split(":")[-1].lower() for a in (r.get("additives_tags") or "").split(",") if a.strip())
            nova = int(_num(r.get("nova_group")) or 0)
            yield Record(source="off", id=code, code=code, name=name[:120], brand=brand, category=cats[-1] if cats else "",
                         core=core, micros=nutrients.trim(micros), serving=serving, ingredients=(r.get("ingredients_text") or r.get("ingredients_text_en") or "").strip(),
                         additives=additives or None, nova=nova if 1 <= nova <= 4 else None,
                         date=datetime.datetime.fromtimestamp(t, datetime.timezone.utc).replace(tzinfo=None) if t else datetime.datetime(2000, 1, 1),
                         popularity=int(_num(r.get("unique_scans_n")) or 0))

def latest(pattern_folder, pattern):
    files = sorted(glob.glob(os.path.join(pattern_folder, pattern)))
    return files[-1] if files else None
