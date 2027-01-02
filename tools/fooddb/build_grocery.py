#!/usr/bin/env python3
"""Builds grocery.sqlite, Nutrition's packaged-food and barcode database, from two free public datasets:

  USDA FoodData Central, Branded Foods (public domain)      --usda  FoodData_Central_branded_food_json_*.zip
  Open Food Facts, products sold in the US (ODbL 1.0)      --off   en.openfoodfacts.org.products.csv.gz

  python3 tools/fooddb/build_grocery.py --usda data/FoodData_Central_branded_food_json_2026-10-29.zip \
      --off data/en.openfoodfacts.org.products.csv.gz --out App/Resources/grocery.sqlite --report tools/fooddb/report.json

fetch.py downloads both files. Nothing here talks to the network. See README.md."""
import argparse, collections, datetime, json, os, re, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fooddb import sources, merge, writer, nutrients

def source_list(usda_path, off_path, off_used):
    out = []
    if usda_path:
        m = re.search(r"(\d{4}-\d{2}-\d{2})", os.path.basename(usda_path))
        out.append({"name": "USDA FoodData Central", "detail": f"Branded Foods ({m.group(1) if m else 'unknown date'}), every product with a barcode",
                    "license": "Public domain (CC0 1.0)", "url": "https://fdc.nal.usda.gov"})
    if off_path and off_used:
        out.append({"name": "Open Food Facts", "detail": "Products sold in the United States. Modified: values checked against USDA's where both have a product, "
                    "units converted, one record kept per barcode. Database rebuilt by tools/fooddb/build_grocery.py, which is how to make it again.",
                    "license": "Open Database License (ODbL) 1.0; product contents under the Database Contents License 1.0",
                    "url": "https://world.openfoodfacts.org"})
    return out

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--usda", help="USDA Branded Foods JSON zip")
    ap.add_argument("--off", help="Open Food Facts CSV export (.csv or .csv.gz)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--report", help="write counts and sizes here (JSON)")
    ap.add_argument("--version", type=int, default=int(time.time()), help="data version stored in the file (default: now)")
    a = ap.parse_args(argv)
    if not a.usda and not a.off: ap.error("give --usda, --off or both")
    stats = collections.Counter()
    t0 = time.time()
    usda = merge.newest(sources.usda_branded(a.usda)) if a.usda else {}
    stats["usda products"] = len(usda)
    off = merge.newest(sources.off_products(a.off)) if a.off else {}
    stats["off products (US)"] = len(off)
    merged = merge.merge(usda, off, stats)
    rows, aliases = merge.group(merged)
    masks = collections.Counter(m.mask for m in merged.values())
    stats["barcodes"] = len(merged); stats["search rows"] = len(rows); stats["aliases"] = len(aliases)
    stats["from usda only"] = masks[merge.USDA]; stats["usda filled from off"] = masks[merge.USDA | merge.OFF]; stats["off only"] = masks[merge.OFF]
    stats["with ingredients"] = sum(1 for m in merged.values() if m.rec.ingredients)
    stats["with additives"] = sum(1 for m in merged.values() if m.rec.additives)
    stats["with nova group"] = sum(1 for m in merged.values() if m.rec.nova)
    stats["with caffeine"] = sum(1 for m in merged.values() if nutrients.micro(m.rec.micros, "caffeine") is not None)
    off_used = masks[merge.OFF] + masks[merge.USDA | merge.OFF] > 0
    writer.write(a.out, rows, aliases, a.version, source_list(a.usda, a.off, off_used))
    report = {"built": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"), "seconds": round(time.time() - t0),
              "bytes": os.path.getsize(a.out), **dict(stats)}
    print(json.dumps(report, indent=1))
    if a.report:
        with open(a.report, "w") as f: json.dump(report, f, indent=1)
    return 0

if __name__ == "__main__":
    sys.exit(main())
