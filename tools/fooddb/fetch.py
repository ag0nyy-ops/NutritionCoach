#!/usr/bin/env python3
"""Downloads the two source files build_grocery.py reads, into a folder of their own (default ./fooddata).
USDA publishes Branded Foods about every six months; Open Food Facts exports every night. The USDA file name carries its date,
so the link is read from the download page."""
import datetime, os, re, sys, urllib.parse, urllib.request
FDC_PAGE = "https://fdc.nal.usda.gov/download-datasets"
OFF_CSV = "https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz"

def get(url, path):
    print("->", path, flush=True)
    req = urllib.request.Request(url, headers={"User-Agent": "nutrition-food-database-build/1.0"})
    with urllib.request.urlopen(req) as r, open(path + ".part", "wb") as f:
        while chunk := r.read(1 << 20): f.write(chunk)
    os.replace(path + ".part", path)

NAME = re.compile(r"FoodData_Central_branded_food_json_(\d{4}-\d{2}-\d{2})\.zip")
BASE = "https://fdc.nal.usda.gov/fdc-datasets/"

def read(url):
    req = urllib.request.Request(url, headers={"User-Agent": "nutrition-food-database-build/1.0"})
    with urllib.request.urlopen(req, timeout=60) as r: return r.read().decode("utf8", "replace")

def exists(url):
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "nutrition-food-database-build/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r: return r.status == 200
    except Exception: return False

def branded_url():
    """The newest Branded Foods JSON zip: $FDC_BRANDED_URL, else a link on the download page or in its scripts (the page is built by
    JavaScript), else the newest dated file name that exists, tried day by day back about 18 months."""
    if os.environ.get("FDC_BRANDED_URL"): return os.environ["FDC_BRANDED_URL"]
    dates = set()
    try:
        page = read(FDC_PAGE)
        dates |= set(NAME.findall(page))
        for src in re.findall(r"<script[^>]+src=[\"']([^\"']+)", page)[:20]:
            try: dates |= set(NAME.findall(read(urllib.parse.urljoin(FDC_PAGE, src))))
            except Exception: pass
    except Exception as e: print("download page:", e, flush=True)
    for d in sorted(dates, reverse=True):
        if exists(BASE + f"FoodData_Central_branded_food_json_{d}.zip"): return BASE + f"FoodData_Central_branded_food_json_{d}.zip"
    day = datetime.date.today()
    for _ in range(550):
        url = BASE + f"FoodData_Central_branded_food_json_{day.isoformat()}.zip"
        if exists(url): return url
        day -= datetime.timedelta(days=1)
    sys.exit("no Branded Foods JSON zip found; set FDC_BRANDED_URL to it")

def main(folder="fooddata"):
    os.makedirs(folder, exist_ok=True)
    url = branded_url()
    get(url, os.path.join(folder, url.rsplit("/", 1)[1]))
    get(OFF_CSV, os.path.join(folder, OFF_CSV.rsplit("/", 1)[1]))

if __name__ == "__main__":
    main(*sys.argv[1:])
