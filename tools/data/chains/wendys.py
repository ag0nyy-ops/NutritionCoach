"""Wendy's US: parse raw/wendys.txt (each item page's 'Nutritional Value' panel on order.wendys.com, national menu)
into csv/wendys.csv. Line: 'category/slug # item name as the page heads it # panel text'."""
import csv, re, sys
SECTION = {'hamburgers': 'Hamburgers', 'chicken-nuggets-more': 'Chicken, Nuggets & More', 'tenders': 'Tenders',
           'fries-sides': 'Fries & Sides', 'fresh-made-salads': 'Fresh-Made Salads', 'coffee': 'Coffee',
           'beverages': 'Beverages', 'frosty': 'Frosty', 'bakery': 'Bakery', 'wendys-kids-meal': "Kids' Meal",
           'croissants': 'Breakfast', 'biscuits': 'Breakfast', 'classics': 'Breakfast', 'breakfast-burrito': 'Breakfast',
           'sides-and-sweets': 'Breakfast Sides & Sweets'}
LABELS = [('cal', 'Calories', ''), ('fat_g', 'Total fat', 'g'), ('sat_fat_g', 'Saturated fat', 'g'), ('trans_fat_g', 'Trans fat', 'g'),
          ('chol_mg', 'Cholesterol', 'mg'), ('sodium_mg', 'Sodium', 'mg'), ('carb_g', 'Total Carbohydrate', 'g'),
          ('fiber_g', 'Dietary Fiber', 'g'), ('sugar_g', 'Total Sugars', 'g'), ('protein_g', 'Protein', 'g'),
          ('calcium_dv', 'Calcium', '% DV'), ('iron_dv', 'Iron', '% DV'), ('potassium_dv', 'Potassium', '% DV')]
COLS = [k for k, _, _ in LABELS]
# Salad panels have two columns (entree, dressing per packet) run together in the dump; calories split as printed on
# the page (Cobb checked on the page itself: 410 and 250).
SALAD_CAL = {'parmesan-caesar-salad': ('270', '240'), 'cobb-salad': ('410', '250'), 'apple-pecan-salad': ('420', '90'), 'taco-salad': ('470', '150')}
def fields(text, two=False):
    vals = {}
    for i, (k, lab, unit) in enumerate(LABELS):
        nxt = LABELS[i + 1][1] if i + 1 < len(LABELS) else None
        m = re.search(re.escape(lab) + r' ?(.*?)' + (re.escape(nxt) if nxt else r'$'), text)
        assert m, (lab, text)
        v = m.group(1).strip()
        if two:
            if k == 'cal': vals[k] = None
            else:
                parts = re.findall(r'[\d.]+' + re.escape(unit.strip()), v.replace(' ', '')) if unit != '% DV' else re.findall(r'[\d.]+% DV', v)
                assert len(parts) == 2, (lab, v)
                vals[k] = tuple(p.replace(unit.replace(' ', ''), '').replace('% DV', '') for p in parts)
            continue
        vals[k] = v.replace(unit, '').strip() if unit else v
    return vals
def main(src, out):
    rows, seen, missing = [], {}, []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        path, name, panel = l.split(' # ', 2)
        cat, slug = path.split('/')
        if panel == 'MISSING':
            missing.append(name); continue
        sec = SECTION[cat]
        if slug in SALAD_CAL:
            v = fields(panel.split('(Per Pkt.)', 1)[1], two=True)
            ent = {k: (SALAD_CAL[slug][0] if k == 'cal' else v[k][0]) for k in COLS}
            dre = {k: (SALAD_CAL[slug][1] if k == 'cal' else v[k][1]) for k in COLS}
            rows.append(dict(section=sec, name=name, serving='1 salad, without dressing', kind='item', note='', **ent))
            rows.append(dict(section='Salad Dressings', name=name + ' dressing', serving='1 packet', kind='component', note='the dressing packet that comes with the ' + name, **dre))
            continue
        v = fields(panel)
        key = (name, tuple(v.values()))
        if key in seen: continue  # same item listed in more than one category
        seen[key] = 1
        note = ''
        if cat in ('beverages', 'coffee', 'frosty', 'fries-sides', 'sides-and-sweets') and not re.match(r'(Small|Jr\.|Medium|Large) ', name):
            note = 'size not stated on the page; values are for the size the item page opens on'
        rows.append(dict(section=sec, name=name, serving='', kind='item', note=note, **v))
    head = ['section', 'name', 'serving', 'kind', 'note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows; missing panels:', missing)
if __name__ == '__main__': main(*sys.argv[1:])
