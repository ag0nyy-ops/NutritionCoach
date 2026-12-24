"""Starbucks US: parse raw/starbucks.txt into csv/starbucks.csv. Each line is one product's official nutrition page on
starbucks.com/menu/product/<id>/<form>/nutrition, read as the page opens (drinks on their default size, usually Grande
16 fl oz): 'menu category # product id/form # name | size shown # cal # cal from fat # fat # sat fat # trans fat #
cholesterol # sodium # carbs # fiber # sugars # protein # caffeine'."""
import csv, re, sys
COLS = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'caffeine_mg']
SECTION = {'hot-coffee-espresso': 'Hot Coffee & Espresso', 'cold-coffee-espresso': 'Cold Coffee & Espresso', 'protein-beverages': 'Protein Beverages',
           'chai': 'Chai', 'matcha': 'Matcha', 'hot-tea': 'Hot Tea', 'iced-tea': 'Iced Tea', 'refreshers': 'Refreshers',
           'energy-refreshers': 'Energy Refreshers', 'coffee-frappuccino': 'Coffee Frappuccino', 'creme-frappuccino': 'Creme Frappuccino',
           'hot-chocolate-lemonade-more': 'Hot Chocolate, Lemonade & More', 'bottled-beverages': 'Bottled Beverages', 'breakfast': 'Breakfast',
           'bakery': 'Bakery', 'treats': 'Treats', 'lunch': 'Lunch', 'snacks': 'Snacks'}
def main(src, out):
    rows, seen, skipped = [], set(), []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        p = [x.strip() for x in l.split('#')]
        cat, path, head, vals = p[0], p[1], p[2], p[3:]
        assert len(vals) == 12, l
        name, size = [x.strip() for x in head.split('|', 1)]
        if not vals[0]:
            skipped.append(name); continue
        key = (name, size, tuple(vals))
        if key in seen: continue
        seen.add(key)
        serving, grams = size, ''
        m = re.match(r'1 (Serving|Piece) ([\d.]+) g$', size)
        if m: serving, grams = '1 ' + m.group(1).lower(), m.group(2)
        note = 'caffeine is approximate (per Starbucks)' if vals[11] not in ('', '0') else ''
        rows.append(dict(section=SECTION[cat], name=name, serving=serving, serving_g=grams, kind='item', note=note, **dict(zip(COLS, vals))))
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows; skipped (no panel):', skipped)
if __name__ == '__main__': main(*sys.argv[1:])
