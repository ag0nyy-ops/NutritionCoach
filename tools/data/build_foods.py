#!/usr/bin/env python3
"""Builds the food data file (tools/data/foods.bin).

Inputs are bulk downloads kept OUTSIDE the repo (pass the folder that holds them):
  USDA FoodData Central JSON zips from https://fdc.nal.usda.gov/download-datasets (public domain, CC0):
    FoodData_Central_foundation_food_json_*.zip, ..._sr_legacy_food_json_*.zip, ..._survey_food_json_*.zip, ..._branded_food_json_*.zip
  optional: menustat.csv (NYC Open Data qgc5-ecnb), only with --menustat

Output: raw-deflate JSON (NSData.decompressed(using: .zlib) reads it). No Open Food Facts data is ever bundled (ODbL share-alike).
usage: build_foods.py <downloads folder> [--menustat <menustat.csv>] [--chains data/chains]
       build_foods.py --clean-existing   |   build_foods.py --chains-existing data/chains
--chains adds the chains' own published menus (data/chains/*.json, see data/chains/COVERAGE.md) and drops the older MenuStat rows
for every chain those files cover. --chains-existing does the same to the data file already here (no downloads needed).
"""
import sys, os, json, zlib, zipfile, io, glob, re, csv, datetime, collections, html

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "tools/data/foods.bin")   # then: (cd Packages/NutritionCore && BUILD_INDEX=1 swift test --filter test_buildBundledIndex) makes App/Resources/foods.sqlite
CORE = [1008, 1003, 1005, 1004, 1079, 2000, 1093, 1258, 1253]          # kcal protein carbs fat fiber sugar sodium(mg) satfat chol(mg)
MICROS = [("fiber", 1079, "g"), ("sugar", 2000, "g"), ("addedSugar", 1235, "g"), ("saturatedFat", 1258, "g"), ("monounsaturatedFat", 1292, "g"),
          ("polyunsaturatedFat", 1293, "g"), ("transFat", 1257, "g"), ("cholesterol", 1253, "mg"), ("sodium", 1093, "mg"), ("potassium", 1092, "mg"),
          ("calcium", 1087, "mg"), ("iron", 1089, "mg"), ("magnesium", 1090, "mg"), ("zinc", 1095, "mg"), ("phosphorus", 1091, "mg"),
          ("selenium", 1103, "mcg"), ("copper", 1098, "mg"), ("manganese", 1101, "mg"), ("vitaminA", 1106, "mcg"), ("vitaminC", 1162, "mg"),
          ("vitaminD", 1114, "mcg"), ("vitaminE", 1109, "mg"), ("vitaminK", 1185, "mcg"), ("thiamin", 1165, "mg"), ("riboflavin", 1166, "mg"),
          ("niacin", 1167, "mg"), ("vitaminB6", 1175, "mg"), ("folate", 1190, "mcg"), ("vitaminB12", 1178, "mcg"), ("pantothenicAcid", 1170, "mg"),
          ("caffeine", 1057, "mg")]
GRAMS = {"g": 1.0, "mg": 1e-3, "mcg": 1e-6, "µg": 1e-6, "ug": 1e-6}

def r3(v):
    if v is None: return None
    v = float(v)
    if v == 0: return 0
    a = abs(v)
    v = round(v, 0 if a >= 100 else 1 if a >= 10 else 2 if a >= 1 else 3)
    return int(v) if v == int(v) else v

def load_zip(folder, pattern, key):
    path = sorted(glob.glob(os.path.join(folder, pattern)))[-1]
    z = zipfile.ZipFile(path)
    return os.path.basename(path), json.load(io.TextIOWrapper(z.open(z.infolist()[0]), encoding="utf8"))[key]

def nutrients(food):
    by, unit = {}, {}
    for n in food.get("foodNutrients", []):
        nu = n.get("nutrient") or {}
        if nu.get("id") is not None and n.get("amount") is not None:
            by[nu["id"]] = n["amount"]; unit[nu["id"]] = (nu.get("unitName") or "g").lower()
    return by, unit

def core_and_micros(food):
    by, unit = nutrients(food)
    p, c, f = by.get(1003), by.get(1005), by.get(1004)
    kcal = by.get(1008, by.get(2047, by.get(2048)))                        # Foundation foods report energy under the Atwater ids
    if kcal is None:
        if p is None and c is None and f is None: return None, None
        kcal = 4 * (p or 0) + 4 * max(c or 0, 0) + 9 * (f or 0)
    sugar = by.get(2000, by.get(1063))
    core = [kcal, p or 0, max(c or 0, 0), f or 0, by.get(1079) or 0, sugar or 0, by.get(1093) or 0, by.get(1258) or 0, by.get(1253) or 0]
    micros = []
    for name, nid, u in MICROS:
        v = by.get(nid)
        if nid == 2000 and v is None: v = by.get(1063)
        micros.append(None if v is None or v < 0 else r3(v * GRAMS.get(unit.get(nid, u), GRAMS[u]) / GRAMS[u]))
    while micros and micros[-1] is None: micros.pop()
    return [r3(max(x, 0)) for x in core], micros

def portions(food):
    out = []
    for q in food.get("foodPortions", []):
        g = q.get("gramWeight")
        if not g or g <= 0: continue
        unit = (q.get("measureUnit") or {}).get("name")
        mod = q.get("modifier")
        if mod is not None and str(mod).isdigit(): mod = None               # FNDDS numeric codes
        out.append([q.get("amount"), None if unit in (None, "undetermined") else unit, mod, q.get("portionDescription"), r3(g), q.get("sequenceNumber") or 0])
    return out

SMALL = {"and", "or", "of", "with", "in", "the", "a", "an", "for", "to", "n", "w/"}
def title(s):
    s = re.sub(r"\s+", " ", html.unescape(s or "")).strip()
    if s != s.upper(): return s
    words = s.lower().split(" ")
    out = []
    for i, w in enumerate(words):
        if i and w in SMALL: out.append(w); continue
        out.append(re.sub(r"(^|[\s\-/(&])([a-z])", lambda m: m.group(1) + m.group(2).upper(), w))
    return " ".join(out)

# SR Legacy lists chain items as "McDONALD'S, BIG MAC": an upper-case chain, then the item.
CHAIN_FIX = {"McDONALD'S": "McDonald's", "KFC": "KFC", "CHICK-FIL-A": "Chick-fil-A", "IHOP": "IHOP", "T.G.I. FRIDAY'S": "TGI Friday's", "CRACKER BARREL": "Cracker Barrel",
             "ON THE BORDER": "On the Border", "CARRABBA'S ITALIAN GRILL": "Carrabba's Italian Grill", "PAPA JOHN'S": "Papa John's", "DOMINO'S": "Domino's",
             "LITTLE CAESARS": "Little Caesars", "POPEYES": "Popeyes", "WEND'YS": "Wendy's", "DIGIORNO Pizza": None}
def chain_item(desc, category):
    if category not in ("Fast Foods", "Restaurant Foods"): return None
    head, _, rest = desc.partition(",")
    letters = [ch for ch in head if ch.isalpha()]
    if not rest or not letters or sum(ch.isupper() for ch in letters) < len(letters) - 1: return None
    brand = CHAIN_FIX.get(head.strip(), title(head.strip().upper()))
    # "BIG MAC" / "QUARTER POUNDER with Cheese": trademark capitals become ordinary title case
    item = " ".join(w.capitalize() if len(w) > 2 and w.isupper() else w for w in rest.strip().split(" "))
    return (brand, item[:1].upper() + item[1:]) if brand else None

BRANDS = """CHEERIOS;OREO;CHOBANI;QUEST;FAIRLIFE;KIND;COCA-COLA;DORITOS;KELLOGG'S;GENERAL MILLS;LAY'S;HERSHEY'S;SKIPPY;JIF;BARILLA;DAVE'S KILLER BREAD;PREMIER PROTEIN;
HALO TOP;BEN & JERRY'S;GATORADE;RXBAR;CLIF;CLIF BAR;NATURE VALLEY;KIRKLAND SIGNATURE;GREAT VALUE;TRADER JOE'S;FAGE;OIKOS;SIGGI'S;STARBUCKS;TYSON;PERDUE;HORMEL;OSCAR MAYER;
HEINZ;KRAFT;QUAKER;PEPSI;RED BULL;MONSTER;CELSIUS;BODYARMOR;MUSCLE MILK;PURE PROTEIN;ONE;THINK!;BUILT;LENNY & LARRY'S;SMUCKER'S;DANNON;YOPLAIT;ACTIVIA;LIGHT & FIT;
TWO GOOD;STONYFIELD;HORIZON ORGANIC;ORGANIC VALLEY;SILK;OATLY;ALMOND BREEZE;CHEEZ-IT;GOLDFISH;PEPPERIDGE FARM;RITZ;TRISCUIT;WHEAT THINS;PRINGLES;CHEETOS;TOSTITOS;FRITOS;
RUFFLES;SUNCHIPS;SMARTFOOD;SKINNYPOP;POPCORNERS;TAKIS;NABISCO;CHIPS AHOY!;BELVITA;NUTTER BUTTER;POP-TARTS;EGGO;SPECIAL K;FROSTED FLAKES;RAISIN BRAN;KASHI;POST;
HONEY BUNCHES OF OATS;LUCKY CHARMS;CINNAMON TOAST CRUNCH;NATURE'S PATH;BOB'S RED MILL;MCCANN'S;BEAR NAKED;KODIAK CAKES;KODIAK;BIRCH BENDERS;PILLSBURY;BETTY CROCKER;
DUNCAN HINES;KING ARTHUR;THOMAS';SARA LEE;NATURE'S OWN;ARNOLD;OROWEAT;WONDER;MISSION;OLD EL PASO;LA BANDERITA;TUMARO'S;EZEKIEL 4:9;FOOD FOR LIFE;KING'S HAWAIIAN;
BIMBO;ENTENMANN'S;LITTLE DEBBIE;HOSTESS;DREYER'S;EDY'S;HAAGEN-DAZS;BREYERS;TALENTI;BLUE BUNNY;KLONDIKE;MAGNUM;YASSO;ENLIGHTENED;OUTSHINE;POPSICLE;
SNICKERS;M&M'S;REESE'S;KIT KAT;TWIX;MILKY WAY;3 MUSKETEERS;BUTTERFINGER;SKITTLES;STARBURST;HARIBO;SOUR PATCH KIDS;SWEDISH FISH;TRIDENT;LINDT;GHIRARDELLI;
DOVE;CADBURY;TOBLERONE;FERRERO ROCHER;NUTELLA;KINDER;JELLY BELLY;TWIZZLERS;JOLLY RANCHER;PLANTERS;BLUE DIAMOND;WONDERFUL;EMERALD;JUSTIN'S;PETER PAN;SMUCKER'S;
BONNE MAMAN;WELCH'S;OCEAN SPRAY;DOLE;DEL MONTE;CHIQUITA;SUN-MAID;MOTT'S;GOGO SQUEEZ;TROPICANA;SIMPLY;MINUTE MAID;NAKED;BOLTHOUSE FARMS;V8;CAMPBELL'S;PROGRESSO;
AMY'S;ANNIE'S;ANNIE'S HOMEGROWN;RAO'S;RAO'S HOMEMADE;PREGO;RAGU;CLASSICO;HUNT'S;BUSH'S;BUSH'S BEST;GOYA;ROTEL;PACE;TOSTITOS;SABRA;WHOLLY GUACAMOLE;
HIDDEN VALLEY;KEN'S;WISH-BONE;NEWMAN'S OWN;PRIMAL KITCHEN;HELLMANN'S;BEST FOODS;DUKE'S;FRENCH'S;GREY POUPON;SWEET BABY RAY'S;FRANK'S REDHOT;TABASCO;SRIRACHA;
KIKKOMAN;BRAGG;LAND O LAKES;LAND O'LAKES;KERRYGOLD;CHALLENGE;COUNTRY CROCK;I CAN'T BELIEVE IT'S NOT BUTTER!;PHILADELPHIA;SARGENTO;TILLAMOOK;CABOT;BABYBEL;
THE LAUGHING COW;BELGIOIOSO;GALBANI;POLLY-O;VELVEETA;KRAFT SINGLES;BORDEN;DAISY;BREAKSTONE'S;GOOD CULTURE;EGGLAND'S BEST;EGG BEATERS;VITAL FARMS;JIMMY DEAN;
JOHNSONVILLE;HILLSHIRE FARM;BALL PARK;HEBREW NATIONAL;NATHAN'S;APPLEGATE;APPLEGATE NATURALS;BOAR'S HEAD;BUTTERBALL;JENNIE-O;FOSTER FARMS;BANQUET;STOUFFER'S;
LEAN CUISINE;HEALTHY CHOICE;MARIE CALLENDER'S;HUNGRY-MAN;SMART ONES;EVOL;REAL GOOD;REALGOOD;BIRDS EYE;GREEN GIANT;ORE-IDA;ALEXIA;MCCAIN;DIGIORNO;RED BARON;
TOTINO'S;TOMBSTONE;CALIFORNIA PIZZA KITCHEN;NEWMAN'S OWN;HOT POCKETS;EL MONTEREY;JOSE OLE;TGI FRIDAYS;P.F. CHANG'S;P.F. CHANG'S HOME MENU;INNOVASIAN;TAI PEI;
MORNINGSTAR FARMS;BOCA;GARDEIN;BEYOND MEAT;IMPOSSIBLE;LIGHTLIFE;TOFURKY;NASOYA;HOUSE FOODS;STARKIST;BUMBLE BEE;CHICKEN OF THE SEA;WILD PLANET;SAFE CATCH;
SPAM;SLIM JIM;JACK LINK'S;OLD TRAPPER;CHOMPS;EPIC;UNCLE BEN'S;BEN'S ORIGINAL;MINUTE;MAHATMA;LUNDBERG;RICE-A-RONI;KNORR;NEAR EAST;SEEDS OF CHANGE;TASTY BITE;
RONZONI;DE CECCO;BANZA;MUELLER'S;KRAFT MACARONI & CHEESE;NISSIN;MARUCHAN;NONGSHIM;IDAHOAN;BETTY CROCKER;HAMBURGER HELPER;NESTLE;NESQUIK;CARNATION;COFFEE MATE;
COFFEE-MATE;INTERNATIONAL DELIGHT;CHOBANI;CALIFIA FARMS;NUTPODS;DUNKIN';DUNKIN' DONUTS;FOLGERS;MAXWELL HOUSE;LIPTON;ARIZONA;SNAPPLE;PURE LEAF;GOLD PEAK;
HONEST;VITAMINWATER;POWERADE;PRIME;LIQUID I.V.;PROPEL;SPRITE;FANTA;DR PEPPER;MOUNTAIN DEW;MTN DEW;7UP;A&W;CANADA DRY;SCHWEPPES;LACROIX;BUBLY;SPINDRIFT;
OLIPOP;POPPI;ZEVIA;BANG;REIGN;ROCKSTAR;GHOST;C4;ALANI NU;5-HOUR ENERGY;ENSURE;BOOST;ORGAIN;VEGA;GARDEN OF LIFE;OPTIMUM NUTRITION;ISOPURE;DYMATIZE;BSN;
MUSCLETECH;CORE POWER;ICONIC;OWYN;RIPPLE;SLIMFAST;ATKINS;ZONEPERFECT;LUNA;LARABAR;GOMACRO;PERFECT BAR;BAREBELLS;NUGO;POWERBAR;POWER CRUNCH;MET-RX;
FIBER ONE;NUTRI-GRAIN;SPECIAL K;BELVITA;KASHI;NATURE'S BAKERY;MADEGOOD;THAT'S IT.;STRETCH ISLAND;ANNIE'S;HORIZON;STONYFIELD ORGANIC;GERBER;HAPPY BABY;
GOOD & GATHER;MARKET PANTRY;365 WHOLE FOODS MARKET;365 EVERYDAY VALUE;WHOLE FOODS MARKET;KROGER;SIMPLE TRUTH;SIMPLE TRUTH ORGANIC;PRIVATE SELECTION;
SIGNATURE SELECT;O ORGANICS;PUBLIX;H-E-B;MEMBER'S MARK;ALDI;SIMPLY NATURE;MILLVILLE;FRIENDLY FARMS;WEGMANS;MEIJER;MARKETSIDE;SAM'S CHOICE;EQUATE;
UP & UP;UP&UP;FAVORITE DAY;ARCHER FARMS;BOWL & BASKET;COSTCO;TARGET;BETTERGOODS""".replace("\n", "")
BRAND_SET = {b.strip() for b in BRANDS.split(";") if b.strip()}
STORE_CAP = {"GREAT VALUE", "GOOD & GATHER", "MARKET PANTRY", "365 WHOLE FOODS MARKET", "WHOLE FOODS MARKET", "KROGER", "SIGNATURE SELECT", "O ORGANICS", "PUBLIX", "H-E-B",
             "WEGMANS", "MEIJER", "MARKETSIDE", "FAVORITE DAY", "ARCHER FARMS", "SIMPLE TRUTH", "SIMPLE TRUTH ORGANIC", "PRIVATE SELECTION", "TRADER JOE'S", "KIRKLAND SIGNATURE"}

def branded(folder):
    """Well-known national brands and the big store brands from USDA Branded (public domain). One row per brand + description, the newest."""
    path = sorted(glob.glob(os.path.join(folder, "FoodData_Central_branded_food_json_*.zip")))[-1]
    z = zipfile.ZipFile(path)
    f = io.TextIOWrapper(z.open(z.infolist()[0]), encoding="utf8")
    ids = dict(zip(CORE, range(9)))
    best = {}
    for line in f:
        line = line.strip().rstrip(",")
        if not line.startswith('{"foodClass"'): continue
        m = re.search(r'"brandName":"((?:[^"\\]|\\.)*)"', line)
        if not m or json.loads('"' + m.group(1) + '"').strip().upper() not in BRAND_SET: continue
        d = json.loads(line)
        if d.get("discontinuedDate"): continue
        brand = d["brandName"].strip()
        core = [None] * 9
        for x in d.get("foodNutrients", []):
            i = ids.get((x.get("nutrient") or {}).get("id"))
            if i is not None and x.get("amount") is not None: core[i] = x["amount"]
        if core[0] is None or core[1] is None or core[2] is None or core[3] is None: continue
        desc = title(d.get("description") or "")
        if not desc or len(desc) > 90: continue
        key = (brand.upper(), re.sub(r"[^a-z0-9]+", " ", desc.lower()).strip())
        date = datetime.datetime.strptime(d.get("publicationDate") or "1/1/2000", "%m/%d/%Y")
        row = [4, str(d["fdcId"]), desc, title(brand), d.get("brandedFoodCategory") or "", [r3(max(v or 0, 0)) for v in core],
               [d.get("servingSize"), d.get("servingSizeUnit"), d.get("householdServingFullText")], None, d.get("gtinUpc") or ""]
        if key not in best or best[key][0] < date: best[key] = (date, row)
    per = collections.defaultdict(list)
    for (b, _), (date, row) in best.items(): per[b].append((date, row))
    rows = []
    for b, items in per.items():
        items.sort(key=lambda t: t[0], reverse=True)
        rows += [r for _, r in items[: 250 if b in STORE_CAP else 400]]
    return os.path.basename(path), rows

MS_CHAIN = {"Dominos": "Domino's", "Chick-Fil-A": "Chick-fil-A", "7 Eleven": "7-Eleven", "Checker's Drive-In/Rallys": "Checkers / Rally's", "Ci Ci's Pizza": "Cicis Pizza",
            "Steak 'N Shake": "Steak 'n Shake", "PF Chang's": "P.F. Chang's"}
MS_NOUN = {"Burgers": "burger", "Sandwiches": "sandwich", "Beverages": "drink", "Salads": "salad", "Pizza": "serving", "Soup": "serving"}
def menustat(path):
    """MenuStat 2018 (the last public year): chain menu items. Nutrition is per item as the chain published it; most items have no weight."""
    def num(s):
        try: return float(s)
        except (TypeError, ValueError): return None
    rows = [r for r in csv.DictReader(open(path, newline="", encoding="utf-8-sig")) if r["Year"] == "2018" and num(r["Calories"]) is not None]
    groups = collections.Counter()
    def split(r):
        name = re.sub(r"\s+", " ", r["Item_Name"]).strip()
        base, sep, tail = name.rpartition(", ")
        return (base, tail) if sep and not tail.lower().startswith("for ") and len(tail) <= 22 else (name, "")
    for r in rows: groups[(r["restaurant"], split(r)[0])] += 1
    out = []
    for r in rows:
        macros = [num(r["Protein"]), num(r["Carbohydrates"]), num(r["Total_Fat"])]
        if sum(m is None for m in macros) > 1: continue
        kcal = num(r["Calories"])
        item = [kcal, macros[0] or 0, macros[1] or 0, macros[2] or 0, num(r["Dietary_Fiber"]) or 0, num(r["Sugar"]) or 0, num(r["Sodium"]) or 0,
                num(r["Saturated_Fat"]) or 0, num(r["Cholesterol"]) or 0]
        base, variant = split(r)
        if groups[(r["restaurant"], base)] < 2: base, variant = re.sub(r"\s+", " ", r["Item_Name"]).strip(), ""
        size, unit, cat = num(r["Serving_Size"]), r["Serving_Size_Unit"].strip().lower(), r["Food_Category"]
        grams = 0.0
        if size and size > 0:
            if unit == "g": grams = size
            elif unit == "oz" and cat != "Beverages": grams = size * 28.349523125
        if grams < 5: grams = 0.0
        house = r["Serving_Size_household"].split(";")[0].strip().lower()
        if house and not re.match(r"[\d½¼¾]", house): house = "1 " + house
        if not house and size and unit in ("fl oz", "ml") or (not house and size and unit == "oz" and cat == "Beverages"):
            house = "%s %s" % (r3(size), "fl oz" if unit == "oz" else unit)
        if not house: house = "1 meal" if re.search(r"\bMeal\b", r["Item_Name"]) else "1 " + MS_NOUN.get(cat, "serving")
        per100 = [r3(v * 100 / grams) for v in item] if grams else [r3(v) for v in item]
        out.append([3, "ms" + r["Menu_Item_ID"], base + (", " + variant if variant else ""), MS_CHAIN.get(r["restaurant"], r["restaurant"]), cat, per100,
                    [[None, None, None, house, r3(grams) if grams else 0, 0]], None, [base, variant, 1 if r["Kids_Meal"] == "1" else 0]])
    return out

# MenuStat's names for chains that data/chains spells differently
CHAIN_ALIAS = {"church's chicken": "church's texas chicken", "dunkin' donuts": "dunkin'", "jamba juice": "jamba", "potbelly sandwich shop": "potbelly",
               "sonic": "sonic drive-in", "papa john's": "papa johns", "freddy's": "freddy's frozen custard & steakburgers"}
# chains whose file lists one size per item (the default size only): the app keeps MenuStat's rows, which have every size, until a fuller pass
CHAIN_KEEP_MENUSTAT = {"McDonald's", "Starbucks", "Wendy's"}
SIZE_WORD = r"(?:Cup|Bowl|Bread Bowl|Half|Whole|Kids?'?|Junior|Jr\.?|Mini|Snack|Small|Regular|Medium|Large|Extra Large|X-?Large|Giant|Short|Tall|Grande|Venti|Trenta|Single|Double|Triple|" \
            r"\d+(?:\.\d+)? ?(?:fl\.? ?oz|oz|pc|piece|count|ct)\.?)"
NAME_SIZE = [re.compile(r"^(?P<base>.+?)\s*(?:-|,|–)\s*(?P<size>%s)$" % SIZE_WORD, re.I), re.compile(r"^(?P<base>.+?)\s*\((?P<size>%s)\)$" % SIZE_WORD, re.I),
             re.compile(r"^(?P<size>%s)\s+(?P<base>.+)$" % SIZE_WORD, re.I)]
CHAIN_CORE = ["cal", "protein_g", "carb_g", "fat_g", "fiber_g", "sugar_g", "sodium_mg", "sat_fat_g", "chol_mg"]

def _chain_num(v):
    """A published value as a number: '<1' counts as 0.5, a range ('88-95') as its middle, anything else unreadable as missing."""
    if v is None or isinstance(v, (int, float)): return v
    t = str(v).strip().lstrip("~").replace(",", "")
    if t.startswith("<"):
        try: return float(t[1:]) / 2
        except ValueError: return None
    m = re.match(r"^(\d+(?:\.\d+)?)\s*[-/]\s*(\d+(?:\.\d+)?)$", t)
    if m: return (float(m.group(1)) + float(m.group(2))) / 2
    try: return float(t)
    except ValueError: return None

def _chain_title(s):
    if not (s.isupper() or s.islower()): return s
    def word(w):
        if w.lower() in ("and", "or", "of", "with", "&"): return w.lower()
        if s.isupper() and len(w) <= 2 and w.isalpha() and w.lower() not in ("on", "in", "to", "a", "an", "at", "by"): return w   # DQ, BK
        return re.sub(r"^(\W*)(\w)", lambda m: m.group(1) + m.group(2).upper(), w.lower())
    return " ".join(word(w) for w in s.split())

def chains(folder):
    """Every row of every data/chains/*.json as a menu item (kind 3). Rows that share a name in one section are sizes of one item
    (group = the name, variant = the size), so the app lists 'Snickers Blizzard' once with Mini, Small, Medium and Large under it.
    Nutrition is per item; when the chain published a weight, it is scaled to per 100 g and the weight kept as the serving."""
    out, covered = [], set()
    for path in sorted(glob.glob(os.path.join(folder, "*.json"))):
        d = json.load(open(path, encoding="utf-8"))
        brand, key0 = d["chain"], os.path.splitext(os.path.basename(path))[0]
        brand_out = {v: k for k, v in CHAIN_ALIAS.items()}.get(brand.lower())          # keep the name the app already uses for this chain
        brand_out = next((b for b in ("Church's Chicken", "Dunkin' Donuts", "Jamba Juice", "Potbelly Sandwich Shop", "Sonic", "Papa John's") if brand_out and b.lower() == brand_out), brand)
        if brand in CHAIN_KEEP_MENUSTAT: continue
        rows = d["rows"]
        if not all(r.get("estimate") for r in rows): covered.add(brand.lower())        # estimates never replace MenuStat's published rows
        def size_of(r): return (r.get("size") or r.get("serving") or "").strip()
        # a size written into the name ("Glazed Coffee Chiller - Large", "Medium Coke") is moved out of it when two or more sizes of that name exist
        split = {}
        for r in rows:
            for rx in NAME_SIZE:
                m = rx.match(r["name"].strip())
                if m: split[id(r)] = (m.group("base").strip(), m.group("size").strip()); break
        bases = collections.defaultdict(set)
        for r in rows:
            if id(r) in split: bases[(r.get("section") or "", split[id(r)][0].lower())].add(split[id(r)][1].lower())
        sizes = collections.defaultdict(set)
        names = {}
        for r in rows:
            sec = r.get("section") or ""
            if id(r) in split and len(bases[(sec, split[id(r)][0].lower())]) > 1: names[id(r)] = (split[id(r)][0], split[id(r)][1])
            else: names[id(r)] = (r["name"].strip(), None)
            sizes[(sec, names[id(r)][0].lower())].add(names[id(r)][1] or size_of(r))
        for i, r in enumerate(rows):
            n = r["nutrients"]
            vals = [_chain_num(n.get(k)) for k in CHAIN_CORE]
            if vals[0] is None or vals[0] < 0 or sum(v is None for v in vals[1:4]) > 1: continue      # negative: a substitution delta, not a food
            vals = [v or 0 for v in vals]
            section = r.get("section") or ""
            name, size = names[id(r)]
            size = size or size_of(r)
            variant = size if len(sizes[(section, name.lower())]) > 1 else ""
            label = r.get("serving") or ""
            label = label if re.match(r"^[\d½¼¾]", label) else ("1 " + label.lower() if label else "1 serving")
            grams = _chain_num(r.get("serving_g")) or 0
            if grams and grams < 5: grams = 0
            core = [r3(v * 100 / grams) for v in vals] if grams else [r3(v) for v in vals]
            kids = 1 if re.search(r"\bkids?'?\b|\bjr\.?\b|\bjunior\b", (section + " " + name).lower()) else 0
            out.append([3, "ch-%s%s-%d" % ("est-" if r.get("estimate") else "", key0, i),   # the app labels "ch-est-" rows as estimates
                         name + (", " + variant if variant else ""), brand_out, _chain_title(section) or "Menu", core,
                        [[None, None, None, label, r3(grams) if grams else 0, 0]], None, [name, variant, kids]])
    return out, covered

def regroup_menustat(foods):
    """MenuStat rows whose size stayed in the name ("Banana Split Blizzard, Large" next to "Banana Split Blizzard Treat" in Mini, Small, Medium)
    join the item they are a size of, so the app lists one item with every size."""
    key = lambda b, c, n: (b, c, re.sub(r"\s+treat$", "", n.lower().strip()))
    groups = {}
    for f in foods:
        if f[0] == 3 and str(f[1]).startswith("ms") and isinstance(f[8], list) and f[8][1]: groups.setdefault(key(f[3], f[4], f[8][0]), f[8][0])
    loose = collections.defaultdict(list)
    for f in foods:
        if not (f[0] == 3 and str(f[1]).startswith("ms") and isinstance(f[8], list) and not f[8][1]): continue
        for rx in NAME_SIZE[:2]:
            m = rx.match(f[2])
            if m: loose[key(f[3], f[4], m.group("base"))].append((f, m.group("base").strip(), m.group("size").strip())); break
    moved = 0
    for k, items in loose.items():
        if k not in groups and len(items) < 2: continue
        base = groups.get(k, items[0][1])
        for f, _, size in items: f[8][0], f[8][1] = base, size; f[2] = base + ", " + size; moved += 1
    print("menustat: joined", moved, "sizes to their items")
    return foods

def with_chains(foods, folder):
    foods = regroup_menustat(foods)
    rows, covered = chains(folder)
    def is_covered(b):
        b = b.lower(); return b in covered or CHAIN_ALIAS.get(b) in covered
    kept = [f for f in foods if not (f[0] == 3 and str(f[1]).startswith("ms") and is_covered(f[3]))]
    print("chains: dropped", len(foods) - len(kept), "MenuStat rows for", len(covered), "chains; added", len(rows), "rows")
    return kept + rows

CHAIN_SOURCE = {"name": "Restaurant chains' own published nutrition",
                "detail": "Each chain's official nutrition guide, PDF, interactive menu or nutrition pages, one file per chain in data/chains (source URL and retrieval date in each file, list in data/chains/COVERAGE.md). Modified: sizes grouped under one item, values scaled to per 100 g where the chain gave a weight, '<1' read as 0.5. Items marked as estimates in the app are not published by the chain; the method is noted in that chain's file.",
                "license": "Facts published by each chain", "url": "https://github.com/ag0nyy-ops/NutritionCoach/tree/main/data/chains", "year": 2026}

def clean(foods):
    """Rows whose source weight is plainly wrong (a 170 g yogurt entered as 0.67 g is 22,400 kcal per 100 g). Per-serving numbers were right,
    but anything logged by weight was not. Branded: dropped. MenuStat: kept as a per-item food with no weight; drinks published in "g" too (fl oz mislabelled)."""
    out, dropped, unweighed = [], 0, 0
    fixed = 0
    for f in foods:
        # Baskin-Robbins "31° Below": the degree sign arrived as a replacement character (the source file is not UTF-8 there)
        for i in (2, 3, 4):
            if "\ufffd" in f[i]: f[i] = f[i].replace("31\ufffd", "31\u00b0").replace("\ufffd", ""); fixed += 1
        if f[0] == 3 and isinstance(f[8], list) and f[8] and isinstance(f[8][0], str) and "\ufffd" in f[8][0]: f[8][0] = f[8][0].replace("31\ufffd", "31\u00b0").replace("\ufffd", "")
        core = f[5]
        bad = core[0] > 902 or core[1] + core[2] + core[3] > 101
        if f[0] == 4 and bad: dropped += 1; continue
        if f[0] == 3 and f[1].startswith("ms") and f[6] and f[6][0][4] and (bad or f[4] == "Beverages"):
            g = f[6][0][4]
            f[5] = [r3(v * g / 100) for v in core]; f[6][0][4] = 0; unweighed += 1
        out.append(f)
    print("clean: dropped", dropped, "branded rows; made", unweighed, "menu items per-item; repaired", fixed, "names")
    return out

def write(head, foods):
    head["count"] = len(foods)
    raw = "\n".join(json.dumps(x, separators=(",", ":"), ensure_ascii=False) for x in [head] + foods).encode("utf8")
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    data = c.compress(raw) + c.flush()
    open(OUT, "wb").write(data)
    print("foods", len(foods), "raw", len(raw), "compressed", len(data), "->", OUT)

def main():
    if sys.argv[1] in ("--clean-existing", "--chains-existing"):   # rework the data file already here (no downloads needed)
        lines = zlib.decompress(open(OUT, "rb").read(), -15).decode("utf8").split("\n")
        head = json.loads(lines[0]); head["version"] = int(datetime.datetime.now().timestamp())
        foods = [json.loads(l) for l in lines[1:] if l]
        if sys.argv[1] == "--chains-existing":
            foods = [f for f in foods if not str(f[1]).startswith("ch-")]          # rerunnable: the previous chain rows go first
            foods = with_chains(foods, sys.argv[2])
            head["sources"] = [s for s in head["sources"] if s.get("name") != CHAIN_SOURCE["name"]]
            head["sources"].insert(1, CHAIN_SOURCE)
        return write(head, clean(foods))
    folder = sys.argv[1]
    foods, sources = [], []
    for kind, pattern, key, label in [(0, "FoodData_Central_foundation_food_json_*.zip", "FoundationFoods", "Foundation Foods"),
                                      (1, "FoodData_Central_sr_legacy_food_json_*.zip", "SRLegacyFoods", "SR Legacy"),
                                      (2, "FoodData_Central_survey_food_json_*.zip", "SurveyFoods", "FNDDS")]:
        fname, items = load_zip(folder, pattern, key)
        sources.append("%s (%s)" % (label, re.search(r"(\d{4}-\d{2}(-\d{2})?)", fname).group(1)))
        n = 0
        for f in items:
            core, micros = core_and_micros(f)
            if core is None: continue
            cat = (f.get("foodCategory") or f.get("wweiaFoodCategory") or {})
            cat = cat.get("description") or cat.get("wweiaFoodCategoryDescription") or ""
            name, brand, k = f["description"].strip(), "", kind
            chain = chain_item(name, cat) if kind == 1 else None
            if chain: brand, name, k, cat = chain[0], chain[1], 3, "USDA Lab-Analyzed Items"      # weighed and analysed by USDA, listed apart from the chain's own menu numbers
            foods.append([k, str(f["fdcId"]), name, brand, cat, core, portions(f), micros, None]); n += 1
        print(label, n)
    fname, rows = branded(folder)
    sources.append("Branded Foods (%s), selected brands" % re.search(r"(\d{4}-\d{2}-\d{2})", fname).group(1))
    foods += rows; print("branded", len(rows))
    attribution = [{"name": "USDA FoodData Central", "detail": "; ".join(sources), "license": "Public domain (CC0 1.0)", "url": "https://fdc.nal.usda.gov"}]
    if "--menustat" in sys.argv:
        ms = menustat(sys.argv[sys.argv.index("--menustat") + 1])
        foods += ms; print("menustat", len(ms))
        attribution.append({"name": "MenuStat, NYC Department of Health and Mental Hygiene",
                            "detail": "DOHMH MenuStat (Historical), 2018 menu year, NYC Open Data dataset qgc5-ecnb. Modified: items without calories dropped, sizes grouped under one item, values scaled to per 100 g where the chain gave a weight.",
                            "license": "NYC Open Data (public data set, no license stated)", "url": "https://data.cityofnewyork.us/d/qgc5-ecnb", "year": 2018})
    if "--chains" in sys.argv:
        foods = with_chains(foods, sys.argv[sys.argv.index("--chains") + 1])
        attribution.insert(1, CHAIN_SOURCE)
    # one JSON value per line: a header, then one food per line (so the app can read a row without parsing the rest)
    head = {"version": int(datetime.datetime.now().timestamp()),   # any rebuild is a new version, so the app re-indexes
             "micros": [m[0] for m in MICROS], "sources": attribution, "count": len(foods)}
    write(head, clean(foods))

if __name__ == "__main__": main()
