"""Checks ingredients.json (a NutritionCore resource) against docs/ingredients-schema.md.

Run from the repo root:  python3 -m unittest tools/data/test_ingredients.py
"""
import json
import re
import unittest
from collections import Counter
from pathlib import Path

DATA = Path(__file__).parents[2] / "Packages/NutritionCore/Sources/NutritionCore/Resources/ingredients.json"

FLAGS = {"fine", "watch", "limit", "avoid"}
EVIDENCE = {"strong", "moderate", "limited", "disputed"}
MATTERS_FOR = {
    "kids", "pregnancy", "pku", "diabetes", "heart_disease", "high_blood_pressure",
    "kidney_disease", "ibs", "celiac", "lactose_intolerance", "sulfite_sensitive", "asthma",
    "caffeine_sensitive", "vegan", "vegetarian",
    "allergy_milk", "allergy_egg", "allergy_peanut", "allergy_tree_nut", "allergy_soy",
    "allergy_wheat", "allergy_fish", "allergy_shellfish", "allergy_sesame",
}
CONCERN = {"strong", "mixed", "weak", "none"}
REQUIRED = {"id", "name", "category", "flag", "evidence", "concern", "why", "aliases", "mattersFor", "sources"}
OPTIONAL = {"eNumber", "status", "byAmount"}
# Words that read as scare copy rather than explanation.
BANNED = re.compile(r"\b(toxic|toxin|toxins|poison|poisonous|deadly|chemicals?|cancerous|nasty)\b", re.I)
E_NUMBER = re.compile(r"^E\d{3,4}[a-z]?$")
ID = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
MIN_ENTRIES = 200
MAX_WHY = 320


def normalize(label):
    """The same normalization the app should use before matching OCR text."""
    s = label.lower().replace("’", "'")
    s = re.sub(r"[^a-z0-9&#'.\-/ ]+", " ", s)
    s = re.sub(r"\be[\s\-]+(\d{3,4}[a-z]?)\b", r"e\1", s)
    return re.sub(r"\s+", " ", s).strip()


def sentences(text):
    return [p for p in re.split(r"(?<=[.!?])\s+(?=[A-Z])", text.strip()) if p]


class IngredientDataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.doc = json.loads(DATA.read_text(encoding="utf-8"))
        cls.items = cls.doc["ingredients"]

    def test_top_level(self):
        self.assertEqual(self.doc["version"], 1)
        for key in ("updated", "notes", "sources", "categories", "ingredients"):
            self.assertIn(key, self.doc)

    def test_concern(self):
        by_id = {i["id"]: i for i in self.items}
        self.assertTrue(all(i["concern"] in CONCERN for i in self.items))
        self.assertEqual(by_id["pho"]["concern"], "strong")
        self.assertEqual(by_id["citric-acid"]["concern"], "none")       # never flagged for sounding technical
        for i in self.items:
            if i["category"] == "fortificant": self.assertEqual(i["concern"], "none", i["id"])
        self.assertTrue(by_id["salt"]["byAmount"] and by_id["sugar"]["byAmount"])

    def test_enough_entries(self):
        self.assertGreaterEqual(len(self.items), MIN_ENTRIES)

    def test_fields(self):
        for item in self.items:
            with self.subTest(item=item.get("id")):
                keys = set(item)
                self.assertTrue(REQUIRED <= keys, f"missing {REQUIRED - keys}")
                self.assertFalse(keys - REQUIRED - OPTIONAL, f"unknown {keys - REQUIRED - OPTIONAL}")
                self.assertRegex(item["id"], ID)
                self.assertIn(item["flag"], FLAGS)
                self.assertIn(item["evidence"], EVIDENCE)
                self.assertTrue(set(item["mattersFor"]) <= MATTERS_FOR, item["mattersFor"])
                self.assertEqual(len(item["mattersFor"]), len(set(item["mattersFor"])))
                if "eNumber" in item:
                    self.assertRegex(item["eNumber"], E_NUMBER)
                if "status" in item:
                    self.assertTrue(item["status"].strip())

    def test_ids_unique(self):
        dupes = [k for k, n in Counter(i["id"] for i in self.items).items() if n > 1]
        self.assertEqual(dupes, [])

    def test_categories(self):
        cats = {c["id"] for c in self.doc["categories"]}
        used = {i["category"] for i in self.items}
        self.assertEqual(used - cats, set(), "entries use undefined categories")
        self.assertEqual(cats - used, set(), "categories with no entries")

    def test_aliases(self):
        owner = {}
        for item in self.items:
            self.assertTrue(item["aliases"], item["id"])
            for alias in item["aliases"]:
                with self.subTest(alias=alias):
                    self.assertEqual(alias, normalize(alias), "store aliases already normalized")
                    self.assertGreaterEqual(len(alias), 2)
                    self.assertNotIn(alias, owner, f"{alias!r} in both {owner.get(alias)} and {item['id']}")
                    owner[alias] = item["id"]

    def test_e_number_is_matchable(self):
        aliases = {a for i in self.items for a in i["aliases"]}
        for item in self.items:
            if "eNumber" in item:
                self.assertTrue(item["eNumber"].lower() in aliases, f"{item['id']}: {item['eNumber']} has no alias")

    def test_why_text(self):
        for item in self.items:
            with self.subTest(item=item["id"]):
                why = item["why"]
                self.assertLessEqual(len(why), MAX_WHY)
                self.assertLessEqual(len(sentences(why)), 2, why)
                self.assertTrue(why.endswith((".", "?")), why)
                self.assertNotRegex(why, BANNED)
                self.assertNotIn("—", why)

    def test_sources(self):
        sources = self.doc["sources"]
        used = set()
        for item in self.items:
            with self.subTest(item=item["id"]):
                self.assertTrue(item["sources"])
                for sid in item["sources"]:
                    self.assertIn(sid, sources)
                    used.add(sid)
        self.assertEqual(set(sources) - used, set(), "unused sources")
        for sid, src in sources.items():
            with self.subTest(source=sid):
                self.assertTrue(src["org"] and src["title"])
                self.assertTrue(src["url"].startswith("https://"), src["url"])

    def test_flag_and_evidence_make_sense(self):
        for item in self.items:
            with self.subTest(item=item["id"]):
                if item["flag"] == "avoid":
                    self.assertIn("status", item, "avoid needs a regulatory status line")

    def test_normalize_matches_label_text(self):
        self.assertEqual(normalize("Red No. 40"), "red no. 40")
        self.assertEqual(normalize("E 102"), "e102")
        self.assertEqual(normalize("E-951"), "e951")
        self.assertEqual(normalize("  Mono- and   Diglycerides "), "mono- and diglycerides")


if __name__ == "__main__":
    unittest.main()
