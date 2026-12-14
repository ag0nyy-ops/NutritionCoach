#!/usr/bin/env python3
"""Downloads the two source files build_grocery.py reads, into a folder of their own (default ./fooddata).
USDA publishes Branded Foods about every six months; Open Food Facts exports every night. The USDA file name carries its date,
so the link is read from the download page."""
import os, re, sys, urllib.request
FDC_PAGE = "https://fdc.nal.usda.gov/download-datasets"
OFF_CSV = "https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz"

def get(url, path):
    print("->", path, flush=True)
    req = urllib.request.Request(url, headers={"User-Agent": "nutrition-food-database-build/1.0"})
    with urllib.request.urlopen(req) as r, open(path + ".part", "wb") as f:
        while chunk := r.read(1 << 20): f.write(chunk)
    os.replace(path + ".part", path)

def main(folder="fooddata"):
    os.makedirs(folder, exist_ok=True)
    page = urllib.request.urlopen(urllib.request.Request(FDC_PAGE, headers={"User-Agent": "nutrition-food-database-build/1.0"})).read().decode("utf8", "replace")
    links = sorted(set(re.findall(r"https?://[^\"']*FoodData_Central_branded_food_json_[\d-]+\.zip", page)))
    if not links: sys.exit("no Branded Foods JSON link on " + FDC_PAGE + "; download it by hand into " + folder)
    get(links[-1], os.path.join(folder, links[-1].rsplit("/", 1)[1]))
    get(OFF_CSV, os.path.join(folder, OFF_CSV.rsplit("/", 1)[1]))

if __name__ == "__main__":
    main(*sys.argv[1:])
