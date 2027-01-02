"""McDonald's US: merge raw/mcdonalds_items.txt (one line per menu item, read from the official Nutrition Calculator
with only that item included) into csv/mcdonalds.csv. Ingredient component rows already in the CSV are kept;
item rows are replaced by the calculator readings.
Line: 'category # item name # cal # protein # carb # fat # caffeine # sat fat # trans fat # cholesterol # fiber #
sugars # added sugars # vitamin D # calcium # iron # potassium # sodium # size choices shown'."""
import csv, re, sys
SECTION = {'Breakfast': 'breakfast', 'Burgers': 'burgers', 'Chicken & Fish Sandwiches': 'chicken & fish',
           'McNuggets® & McCrispy® Strips': 'mcnuggets & strips', 'Snack Wrap®': 'snack wraps', 'Fries & Sides': 'fries & sides',
           'Sweets & Treats': 'sweets & treats', 'McCafé®': 'mccafe', 'Drinks': 'drinks'}
ORDER = ['cal', 'protein_g', 'carb_g', 'fat_g', 'caffeine_mg', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'fiber_g', 'sugar_g',
         'added_sugar_g', 'vit_d_mcg', 'calcium_mg', 'iron_mg', 'potassium_mg', 'sodium_mg']
def num(v):
    v = v.strip()
    return re.sub(r'(mg|mcg|g)$', '', v)
def main(src, csv_path):
    old = list(csv.DictReader(open(csv_path)))
    head = list(old[0].keys())
    if 'note' not in head: head.append('note')
    comps = [r for r in old if r['kind'] == 'component']
    items, seen, dropped = [], set(), []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        p = l.split(' # ')
        cat, name, vals, sizes = p[0], p[1], p[2:18], p[18]
        assert len(vals) == 16, l
        if not vals[0].strip():
            dropped.append(name); continue  # the calculator showed no values when this item was read
        key = (re.sub(r'[®™*^]+', '', name), tuple(vals))
        if key in seen: continue  # McCafé and Drinks list the same drinks
        seen.add(key)
        name = re.sub(r'[®™*^]+', '', name).replace(': The Classic McDonald\'s Burger', '').strip()
        d = {k: '' for k in head}
        d.update(section=SECTION[cat], name=name, kind='item', used_in='')
        d.update({k: num(v) for k, v in zip(ORDER, vals)})
        d['serving'] = '1 serving'
        if sizes:
            d['note'] = 'the calculator offers sizes ' + sizes + '; values are for the size it opens on, which the page does not name'
        elif cat in ('McCafé®', 'Drinks') or re.search(r'Shake|McFlurry|Fries', name) and not name.startswith('Small'):
            d['note'] = 'comes in more than one size; values are for the size the calculator opens on, which it does not name'
        items.append(d)
    with open(csv_path, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(items + comps)
    print(len(items), 'items,', len(comps), 'components; dropped (no values shown):', dropped)
if __name__ == '__main__': main(*sys.argv[1:])
