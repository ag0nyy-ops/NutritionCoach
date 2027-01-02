import contextlib, csv, gzip, io, json, os, sqlite3, sys, tempfile, unittest, zipfile
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from fooddb import gtin, text, nutrients, sources, merge, writer
import build_grocery, trim

def usda_food(fdc, upc, desc, brand, kcal, p, c, f, extra=None, date="10/1/2026", serving=(30, "g", "1 cup"), ingredients="", discontinued=None):
    n = {1008: kcal, 1003: p, 1005: c, 1004: f, 1093: 100, 1079: 1, 2000: 2, 1258: 0.5}
    n.update(extra or {})
    units = {1093: "mg", 1057: "mg", 1253: "mg", 1008: "kcal"}
    d = {"foodClass": "Branded", "fdcId": fdc, "gtinUpc": upc, "description": desc, "brandName": brand, "brandedFoodCategory": "Snacks",
         "servingSize": serving[0], "servingSizeUnit": serving[1], "householdServingFullText": serving[2], "ingredients": ingredients,
         "modifiedDate": date, "marketCountry": "United States",
         "foodNutrients": [{"nutrient": {"id": k, "unitName": units.get(k, "g")}, "amount": v} for k, v in n.items()]}
    if discontinued: d["discontinuedDate"] = discontinued
    return d

def usda_zip(path, foods, layout="lines"):
    if layout == "lines": body = '{"BrandedFoods": [\n' + ",\n".join(json.dumps(x, separators=(",", ":")) for x in foods) + "\n]}\n"
    elif layout == "one line": body = json.dumps({"BrandedFoods": foods})
    else: body = json.dumps({"BrandedFoods": foods}, indent=2)
    with zipfile.ZipFile(path, "w") as z: z.writestr("brandedDownload.json", body)

OFF_COLS = ["code", "product_name", "brands", "countries_en", "serving_size", "serving_quantity", "ingredients_text", "categories_en",
            "energy-kcal_100g", "proteins_100g", "carbohydrates_100g", "fat_100g", "fiber_100g", "sugars_100g", "sodium_100g",
            "saturated-fat_100g", "cholesterol_100g", "caffeine_100g", "vitamin-c_100g", "unique_scans_n", "last_modified_t",
            "additives_tags", "nova_group"]

def off_csv(path, rows):
    with gzip.open(path, "wt", encoding="utf8", newline="") as f:
        f.write("\t".join(OFF_COLS) + "\n")
        for r in rows: f.write("\t".join(str(r.get(c, "")) for c in OFF_COLS) + "\n")

class GTIN(unittest.TestCase):
    def test_check_digit(self):
        self.assertTrue(gtin.valid("036000291452"))          # the GS1 example UPC-A
        self.assertFalse(gtin.valid("036000291453"))
        self.assertTrue(gtin.valid("4006381333931"))         # EAN-13
    def test_upce(self):
        self.assertEqual(gtin.upce_to_upca("04252614"), "042100005264")
        self.assertIn("42100005264", gtin.keys("04252614"))
    def test_canonical(self):
        self.assertEqual(gtin.canonical("0036000291452"), "36000291452")
        self.assertEqual(gtin.canonical("00036000291452"), gtin.canonical("036000291452"))

class Text(unittest.TestCase):
    def test_normalize_matches_app(self):
        self.assertEqual(text.normalize("Ben & Jerry's 2% Milk"), "ben and jerrys 2 % milk")
        self.assertEqual(text.normalize("Crème Brûlée"), "creme brulee")
        self.assertEqual(text.normalize("Six Pack"), "6 pack")
    def test_words_stem(self):
        self.assertEqual(text.words("berries peaches glass chips"), ["berry", "peach", "glass", "chip"])

class Quality(unittest.TestCase):
    def test_problems(self):
        self.assertEqual(nutrients.problems([100, 5, 15, 2, 1, 3, 100, 1, 0], []), [])
        self.assertIn("calories and macros disagree", nutrients.problems([500, 5, 15, 2, 1, 3, 100, 1, 0], []))
        self.assertIn("sugar over carbs", nutrients.problems([100, 5, 10, 2, 1, 20, 100, 1, 0], []))
        self.assertIn("macros over 100 g per 100 g", nutrients.problems([600, 50, 50, 10, 1, 3, 100, 1, 0], []))
    def test_agree(self):
        self.assertTrue(nutrients.agree([100, 5, 15, 2], [104, 5.4, 15, 2]))
        self.assertFalse(nutrients.agree([100, 5, 15, 2], [200, 5, 15, 12]))
    def test_off_columns_cover_every_micro(self):
        self.assertEqual(set(nutrients.OFF_MICROS), set(nutrients.MICRO_NAMES))

def build(folder, quiet=True):
    """Makes the two small source files and builds grocery.sqlite from them. The Swift tests use the same file (make_fixture.py)."""
    usda = os.path.join(folder, "FoodData_Central_branded_food_json_2026-10-29.zip")
    off = os.path.join(folder, "off.csv.gz")
    out = os.path.join(folder, "grocery.sqlite")
    usda_zip(usda, [
        usda_food(1, "036000291452", "CORN FLAKES", "KELLOGG'S", 357, 7.5, 84, 0.4, ingredients="MILLED CORN, SUGAR, SALT"),
        usda_food(2, "036000291452", "CORN FLAKES OLD", "KELLOGG'S", 357, 7.5, 84, 0.4, date="1/1/2020"),     # older submission, same barcode
        usda_food(3, "012345678905", "COLA", "FIZZ", 42, 0, 10.6, 0, extra={1057: 10, 2000: 10.6}, serving=(355, "ml", "1 can")),
        usda_food(4, "042100005264", "BROKEN BAR", "ACME", 900, 1, 1, 1),                                     # numbers can't be right
        usda_food(5, "0099999999999", "GONE", "ACME", 100, 5, 15, 2, discontinued="1/1/2025"),
        usda_food(6, "078742000014", "CORN FLAKES", "KELLOGG'S", 357, 7.5, 84, 0.4),                          # same food, bigger box
    ])
    off_csv(off, [
        {"code": "036000291452", "product_name": "Corn Flakes", "brands": "Kellogg's", "countries_en": "United States", "energy-kcal_100g": 357,
         "proteins_100g": 7.5, "carbohydrates_100g": 84, "fat_100g": 0.4, "vitamin-c_100g": 0.0214, "unique_scans_n": 900, "last_modified_t": 1760000000},
        {"code": "042100005264", "product_name": "Granola Bar", "brands": "Acme", "countries_en": "United States", "energy-kcal_100g": 450,
         "proteins_100g": 8, "carbohydrates_100g": 64, "fat_100g": 18, "sodium_100g": 0.2, "ingredients_text": "oats, sugar, palm oil",
         "additives_tags": "en:e322,en:e500ii", "nova_group": "4",
         "serving_size": "1 bar (40 g)", "serving_quantity": 40, "unique_scans_n": 50, "last_modified_t": 1760000000},
        {"code": "5000000000000", "product_name": "Biscuits", "brands": "UK Only", "countries_en": "United Kingdom", "energy-kcal_100g": 480,
         "proteins_100g": 6, "carbohydrates_100g": 65, "fat_100g": 22},
        {"code": "0011111111116", "product_name": "Energy Drink", "brands": "Zap", "countries_en": "United States,Canada", "energy-kcal_100g": 45,
         "proteins_100g": 0, "carbohydrates_100g": 11, "fat_100g": 0, "sugars_100g": 11, "caffeine_100g": 0.032, "unique_scans_n": 300},
    ])
    with contextlib.redirect_stdout(io.StringIO() if quiet else sys.stdout):
        build_grocery.main(["--usda", usda, "--off", off, "--out", out, "--version", "7"])
    return out

class Build(unittest.TestCase):
    def setUp(self):
        self.out = build(tempfile.mkdtemp())
        self.db = sqlite3.connect(self.out)

    def rows(self):
        return {r[0]: r for r in self.db.execute("SELECT barcode, key, kind, name, brand, kcal, payload FROM food")}

    def test_one_row_per_product(self):
        rows = self.rows()
        self.assertEqual(rows["36000291452"][1], "usda:1")                  # newest USDA record, not the 2020 one
        self.assertNotIn("99999999999", rows)                               # discontinued
        self.assertNotIn("5000000000000", rows)                             # not sold in the US
        self.assertEqual(self.db.execute("SELECT target FROM alias WHERE barcode = '78742000014'").fetchone()[0], "36000291452")

    def test_off_fills_gaps_and_replaces_broken(self):
        rows = self.rows()
        flakes = json.loads(rows["36000291452"][6])
        vit_c = flakes[7][nutrients.MICRO_INDEX["vitaminC"]]
        self.assertAlmostEqual(vit_c, 21.4)                                 # from Open Food Facts, in mg
        self.assertEqual(flakes[9], merge.USDA | merge.OFF)
        bar = rows["42100005264"]
        self.assertEqual((bar[1], bar[2], bar[5]), ("off:42100005264", 5, 450))   # USDA's 900 kcal record was rejected
        self.assertEqual(json.loads(bar[6])[6], [40, "g", "1 bar"])

    def test_caffeine_kept(self):
        rows = self.rows()
        cola = json.loads(rows["12345678905"][6]); zap = json.loads(rows["11111111116"][6])
        i = nutrients.MICRO_INDEX["caffeine"]
        self.assertEqual(cola[7][i], 10); self.assertAlmostEqual(zap[7][i], 32)

    def test_app_reads_it(self):
        meta = dict(self.db.execute("SELECT k, v FROM meta"))
        self.assertEqual(meta["bundle"], "7")
        self.assertEqual(meta["micros"].split(","), nutrients.MICRO_NAMES)
        names = [s["name"] for s in json.loads(meta["sources"])]
        self.assertEqual(names, ["USDA FoodData Central", "Open Food Facts"])
        hit = self.db.execute("SELECT food.key FROM fts JOIN food ON food.id = fts.rowid WHERE fts MATCH 'corn flake'").fetchall()
        self.assertEqual(hit, [("usda:1",)])
        ingredients = self.db.execute("SELECT ingredients FROM detail JOIN food USING(id) WHERE key = 'usda:1'").fetchone()[0]
        self.assertEqual(writer.inflate(ingredients), "MILLED CORN, SUGAR, SALT")
        bar = self.db.execute("SELECT ingredients, additives, nova FROM detail JOIN food USING(id) WHERE key = 'off:42100005264'").fetchone()
        self.assertEqual((writer.inflate(bar[0]), bar[1], bar[2]), ("oats, sugar, palm oil", "e322,e500ii", 4))

    def test_lookup(self):
        self.assertEqual(writer.lookup(self.out, "0036000291452")[0], "usda:1")
        self.assertEqual(writer.lookup(self.out, "078742000014")[0], "usda:1")    # alias
        self.assertEqual(writer.lookup(self.out, "04252614")[0], "off:42100005264")  # UPC-E on the package
        self.assertIsNone(writer.lookup(self.out, "5000000000000"))

class Trim(unittest.TestCase):
    """The copy that ships in the app: the most-scanned products the app doesn't already bundle."""
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.full = build(self.folder)
        self.bundled = os.path.join(self.folder, "foods.sqlite")
        b = sqlite3.connect(self.bundled)
        b.executescript("CREATE TABLE food(id INTEGER PRIMARY KEY, kind INT, barcode TEXT);"
                        "INSERT INTO food(kind, barcode) VALUES (4, '012345678905'), (1, '');")   # the cola, which nobody scanned
        b.commit(); b.close()

    def test_popular_first(self):
        db = sqlite3.connect(self.full)
        order = [k for (k,) in db.execute("SELECT key FROM food ORDER BY id")]
        self.assertEqual(order[:3], ["usda:1", "off:11111111116", "off:42100005264"])   # USDA's corn flakes keep Open Food Facts' scans

    def test_leaves_out_bundled(self):
        full = sqlite3.connect(self.full)
        out = os.path.join(self.folder, "app.sqlite")
        skip = trim.bundled_ids(full, self.bundled)
        self.assertEqual([k for (k,) in full.execute(f"SELECT key FROM food WHERE id IN ({','.join(map(str, skip))})")], ["usda:3"])
        rows, barcodes = trim.write(full, out, {1})
        self.assertEqual((rows, barcodes), (1, 2))                          # corn flakes and its bigger box
        self.assertEqual(writer.lookup(out, "078742000014")[0], "usda:1")    # the alias came along
        self.assertIsNone(writer.lookup(out, "0011111111116"))               # cut, so the app looks it up online
        db = sqlite3.connect(out)
        meta = dict(db.execute("SELECT k, v FROM meta"))
        self.assertEqual((meta["trimmed"], meta["products-in-full"], meta["layer"]), ("1", "4", "grocery"))
        self.assertEqual(db.execute("SELECT food.key FROM fts JOIN food ON food.id = fts.rowid WHERE fts MATCH 'corn flake'").fetchall(), [("usda:1",)])
        self.assertTrue(db.execute("SELECT ingredients FROM detail").fetchone())

    def test_budget(self):
        out = os.path.join(self.folder, "app.sqlite")
        r = trim.trim(self.full, out, 10, self.bundled, log=lambda *_: None)
        self.assertEqual((r["rows"], r["left out (already bundled)"], r["rows in full"]), (3, 1, 4))   # all but the bundled cola fits
        self.assertLessEqual(os.path.getsize(out), 10e6)

if __name__ == "__main__":
    unittest.main()

class USDALayout(unittest.TestCase):
    """FoodData Central has shipped the Branded file one product per line and as one long line; both must read the same."""
    def test_every_layout(self):
        foods = [usda_food(10 + i, f"0001234500{i}", f"Thing {i}", "Acme", 100 + i, 1, 2, 3) for i in range(5)]
        foods.append({"foodClass": "Survey", "fdcId": 99})
        got = {}
        for layout in ("lines", "one line", "pretty"):
            d = tempfile.mkdtemp()
            usda_zip(os.path.join(d, "b.zip"), foods, layout)
            got[layout] = [r.id for r in sources.usda_branded(os.path.join(d, "b.zip"))]
        self.assertEqual(got["lines"], ["10", "11", "12", "13", "14"])
        self.assertEqual(got["one line"], got["lines"]); self.assertEqual(got["pretty"], got["lines"])

    def test_objects_split_across_chunks(self):
        body = json.dumps({"BrandedFoods": [{"a": i, "s": "x" * 50} for i in range(200)]})
        items = list(sources.json_array_items(io.StringIO(body), chunk=37))
        self.assertEqual([x["a"] for x in items], list(range(200)))
