"""Build the Jersey Mike's chain JSON from three raw files read out of jerseymikes.com's own nutrition page:
ing.txt     id|name|type letter|allergens (space separated)
comps.txt   cid|ingredient id|size|cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|protein  (one portion of one ingredient on one size of one sub)
recipes.txt productId|sizeId|product|size|category|D:cids;A:cids;R:cids  (D = on it by default, A = can be added, R = can be swapped in)
Item totals are the sum of the default (D) portions, which is how the site's own Totals line adds up."""
import json, sys, re
RAW, META, OUT = sys.argv[1:4]
TYPES = {'B': 'Bread', 'C': 'Cheese', 'F': 'Flavors', 'M': 'Meat', 'T': 'Toppings', 'X': 'Add-Ons', 'P': 'Packaging'}
KEYS = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
clean = lambda s: re.sub(r'\s+', ' ', s).strip()
num = lambda v: int(v) if float(v).is_integer() else float(v)
ing = {}
for l in open(f'{RAW}/ing.txt'):
    i, name, t, al = (l.rstrip('\n').split('|') + [''])[:4]
    ing[i] = (clean(name), TYPES.get(t, t), al.split())
comps = {}
for l in open(f'{RAW}/comps.txt'):
    f = l.strip().split('|')
    name, sect, al = ing[f[1]]
    comps[f[0]] = {'section': sect, 'name': name, 'kind': 'component', 'serving': f'portion on a {f[2]}' if f[2] in ('Mini','Regular','Giant','Wrap','Bowl','Kids') else f[2],
                   'size': f[2], 'nutrients': {k: num(v) for k, v in zip(KEYS, f[3:])}, 'allergens': al, 'component_id': int(f[0]), 'ingredient_id': int(f[1])}
rows, skipped = [], []
for l in open(f'{RAW}/recipes.txt'):
    pid, sid, prod, size, cat, lists = l.rstrip('\n').split('|', 5)
    parts = dict(p.split(':', 1) for p in lists.split(';'))
    ids = {k: [int(x) for x in v.split(',') if x] for k, v in parts.items()}
    if not ids['D'] and not ids['R']:
        skipped.append(f'{clean(prod)} ({size})'); continue
    tot = {k: round(sum(comps[str(c)]['nutrients'][k] for c in ids['D']), 2) for k in KEYS}
    rows.append({'section': cat, 'name': clean(prod), 'kind': 'item', 'serving': size, 'nutrients': {k: num(v) for k, v in tot.items()},
                 'recipe': {'default': ids['D'], 'add': ids['A'], 'swap': ids['R']}, 'product_id': int(pid), 'size_id': int(sid)})
meta = json.load(open(META))
meta['extraction_note'] += f" Left out because the site returns no data for them: {', '.join(skipped)}."
meta['rows'] = rows + sorted(comps.values(), key=lambda c: c['component_id'])
meta['counts'] = {'items': len(rows), 'components': len(comps)}
json.dump(meta, open(OUT, 'w'), indent=1, ensure_ascii=False)
print(OUT, meta['counts'], len(skipped), 'skipped')
