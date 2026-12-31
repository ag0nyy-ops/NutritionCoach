"""Golden Corral US: raw/goldencorral.txt -> csv/goldencorral.csv. raw is the nutrition table on goldencorral.com/nutrition,
one row per line: 'category|name|serving|gram weight|cal|fat|sat fat|trans fat|cholesterol|sodium|carbs|fiber|sugars|protein',
values with their printed units. Rows the page repeats are kept once."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def main(src, out):
    rows, seen = [], set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = [x.strip() for x in line.split('|')]; assert len(c) == 14, line
        sec, name, serving, grams = c[0], re.sub(r'\s+', ' ', c[1]), c[2], re.sub(r' ?g$', '', c[3])
        vals = [re.sub(r' ?(mg|g)$', '', v) for v in c[4:]]
        if not vals[0]: continue
        key = (sec, name.lower(), serving.lower())
        if key in seen: continue
        seen.add(key)
        kind = 'component' if re.search(r'Sauce|Dressing|Topping|Condiment', sec) else 'item'
        rows.append(dict(section=sec, name=name, serving=serving, serving_g=grams if re.match(r'^\d+(\.\d+)?$', grams) else '', kind=kind, **dict(zip(NUT, vals))))
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'serving_g', 'kind'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
