"""The nutrient layout every row uses (the same as tools/data/build_foods.py and the app's bundle lines):
core = kcal, protein, carbs, fat, fiber, sugar, sodium (mg), saturated fat, cholesterol (mg), all per 100 g;
micros = values in MICROS order and units, None where the source did not list it."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data"))
from build_foods import MICROS, r3  # noqa: E402  (one list of nutrients for both builds)

MICRO_NAMES = [m[0] for m in MICROS]
MICRO_INDEX = {m[0]: i for i, m in enumerate(MICROS)}
UNIT_FROM_GRAMS = {"g": 1.0, "mg": 1e3, "mcg": 1e6}

# Open Food Facts CSV columns (every *_100g value is in grams, energy in kcal) -> our micro names.
OFF_MICROS = {"fiber": "fiber_100g", "sugar": "sugars_100g", "addedSugar": "added-sugars_100g", "saturatedFat": "saturated-fat_100g",
              "monounsaturatedFat": "monounsaturated-fat_100g", "polyunsaturatedFat": "polyunsaturated-fat_100g", "transFat": "trans-fat_100g",
              "cholesterol": "cholesterol_100g", "sodium": "sodium_100g", "potassium": "potassium_100g", "calcium": "calcium_100g", "iron": "iron_100g",
              "magnesium": "magnesium_100g", "zinc": "zinc_100g", "phosphorus": "phosphorus_100g", "selenium": "selenium_100g", "copper": "copper_100g",
              "manganese": "manganese_100g", "vitaminA": "vitamin-a_100g", "vitaminC": "vitamin-c_100g", "vitaminD": "vitamin-d_100g",
              "vitaminE": "vitamin-e_100g", "vitaminK": "vitamin-k_100g", "thiamin": "vitamin-b1_100g", "riboflavin": "vitamin-b2_100g",
              "niacin": "vitamin-pp_100g", "vitaminB6": "vitamin-b6_100g", "folate": "vitamin-b9_100g", "vitaminB12": "vitamin-b12_100g",
              "pantothenicAcid": "pantothenic-acid_100g", "caffeine": "caffeine_100g"}

def trim(micros):
    m = list(micros)
    while m and m[-1] is None: m.pop()
    return m

def micro(micros, name):
    i = MICRO_INDEX[name]
    return micros[i] if i < len(micros) else None

def atwater_gap(core):
    """How far kcal is from 4P + 4C + 9F, as a share of the larger (0 = agrees). Fiber and sugar alcohols make labels read a bit low."""
    kcal, p, c, f = core[0], core[1], core[2], core[3]
    calc = 4 * p + 4 * c + 9 * f
    return abs(kcal - calc) / max(kcal, calc, 40)

def problems(core, micros):
    """Reasons a row's numbers can't be right (any one drops the row)."""
    kcal, p, c, f, fiber, sugar, sodium, sat, chol = core
    out = []
    if min(core) < 0: out.append("negative value")
    if kcal > 902: out.append("over 902 kcal per 100 g")
    if p + c + f > 101: out.append("macros over 100 g per 100 g")
    if sugar > c + 1: out.append("sugar over carbs")
    if sat > f + 1: out.append("saturated over total fat")
    if sodium > 40000: out.append("sodium over 40 g per 100 g")
    if chol > 3000: out.append("cholesterol over 3 g per 100 g")
    if kcal == 0 and p + c + f > 5: out.append("no calories with macros")
    if atwater_gap(core) > 0.5 and kcal > 40: out.append("calories and macros disagree")
    caffeine = micro(micros, "caffeine")
    if caffeine is not None and caffeine > 1500: out.append("caffeine over 1.5 g per 100 g")
    return out

def quality(core, micros, has_serving, has_ingredients, source):
    """0...1, higher = more complete and more plausible. Ties between two records of one barcode go to USDA (labels the brand submitted)."""
    s = 0.35
    listed = sum(1 for v in micros if v is not None)
    s += 0.15 * min(1, listed / 8)
    if has_serving: s += 0.15
    if has_ingredients: s += 0.1
    gap = atwater_gap(core)
    s -= min(0.3, max(0, gap - 0.15) * 0.9)
    if core[4] > core[2] + 1: s -= 0.1                       # fiber over carbs: a net-carb label
    if source == "usda": s += 0.1
    return max(0.0, min(1.0, s))

def agree(a, b):
    """Two records of one product describe the same food (so one may fill the other's gaps)."""
    if abs(a[0] - b[0]) > max(8, 0.1 * max(a[0], b[0])): return False
    return all(abs(a[i] - b[i]) <= max(2, 0.15 * max(a[i], b[i])) for i in (1, 2, 3))
