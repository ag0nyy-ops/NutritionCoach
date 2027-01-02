"""Build the Jimmy John's chain JSON from raw/jimmyjohns_calc.txt, a line dump of the calculator data
(menu-latest.json.gz) that Jimmy John's nutrition page loads (restaurant.nutritionix.com/jimmy-johns).
Line kinds:
  M|id|name|isActive|unit|servingWeight g|unit qty|cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|added sugar|protein
      one ingredient; nutrients are for servingWeight grams (or for the unit qty for fl oz drinks)
  G|id|name|display name|multiple|portions|id:multiplier,...   one option group; multiplier x servingWeight = grams of a REG portion
  T|id|name|groupId x count,...                                   the groups a sandwich size offers
  I|id|category|name|templateId|unit|id:qty:servings:grams,...|calculated cal...protein (11 values)
Item nutrients = sum of default ingredients at their grams, which matches the calculator's own totals."""
import json, sys, re
RAW, META, OUT = sys.argv[1:4]
TABLE = sys.argv[4] if len(sys.argv) > 4 else None
K = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
KI = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
def num(v, d=2):
    v = round(float(v), d)
    return int(v) if v.is_integer() else v
def name(s):
    return s.replace('{f1}', 'ñ').replace('(R)', '®').replace('^TM', '™')
M, G, T, I = {}, {}, {}, []
for l in open(RAW):
    f = l.rstrip('\n').split('|')
    if f[0] == 'M':
        M[f[1]] = dict(name=name(f[2]), unit=f[4], w=float(f[5]), q=float(f[6]), n=dict(zip(K, map(float, f[7:18]))))
    elif f[0] == 'G':
        G[f[1]] = dict(name=f[2], disp=f[3], multi=f[4] == '1', portions=f[5], mods=[(a, float(b)) for a, b in (x.split(':') for x in f[6].split(',') if x)])
    elif f[0] == 'T':
        T[f[1]] = dict(name=f[2], groups=[(a, int(b)) for a, b in (x.split('x') for x in f[3].split(','))])
    elif f[0] == 'I':
        I.append(dict(id=f[1], cat=f[2], name=name(f[3]), tpl=f[4], unit=f[5],
                      d=[x.split(':') for x in f[6].split(',') if x], calc=dict(zip(KI, map(float, f[7:18])))))
DRINK_GROUPS = {'53455': 'bottle', '53456': 'Regular', '53457': 'Large'}
SECT = [('53450', 'Bread'), ('53451', 'Bread'), ('53467', 'Bread'), ('79765', 'Bread'), ('79764', 'Bread'), ('74073', 'Bread'),
        ('62275', 'Bread'), ('53452', 'Add-Ons'), ('53785', 'Add-Ons'), ('53787', 'Add-Ons'), ('62277', 'Add-Ons'), ('62278', 'Add-Ons'),
        ('53453', 'Freebies'), ('53786', 'Freebies'), ('53788', 'Freebies'), ('62274', 'Limited-Time Ingredients'),
        ('78820', 'Other Ingredients'), ('79725', 'Other Ingredients')]
section = {}
for g, s in SECT:
    for m, _ in G[g]['mods']:
        section.setdefault(m, s)
SIZE_OF = {'53450': '8"', '79765': '8"', '53452': '8"', '62277': '8"', '53453': '8"',
           '53451': '16"', '79764': '16"', '53785': '16"', '62278': '16"', '53786': '16"',
           '53467': '6.5"', '53787': '6.5"', '53788': '6.5"', '74073': 'wrap'}
rows, comps = [], {}
for mid, s in section.items():
    m = M[mid]
    if m['unit'] == 'grams':
        serving, sg = f"{num(m['w'])} g", num(m['w'])
    else:
        serving, sg = f"{num(m['q'])} {m['unit'].lower()} ({num(m['w'])} g)", num(m['w'])
    portions = {}
    for g, grp in G.items():
        if g in SIZE_OF and m['unit'] == 'grams':
            for a, mult in grp['mods']:
                if a == mid:
                    portions[SIZE_OF[g]] = num(mult * m['w'])
    c = {'section': s, 'name': m['name'], 'kind': 'component', 'serving': serving, 'serving_g': sg,
         'nutrients': {k: num(v) for k, v in m['n'].items()}, 'component_id': int(mid)}
    if portions:
        c['regular_portion_g'] = portions
    comps[mid] = c
# drinks as items
for g, size in DRINK_GROUPS.items():
    for mid, _ in G[g]['mods']:
        m = M[mid]
        nm = re.sub(r', (Regular|Large)$', '', m['name'])
        nm = re.sub(r' Bottle$', '', nm) if size == 'bottle' else nm
        serving = f"{num(m['q'])} fl oz bottle" if size == 'bottle' else f"{size} ({num(m['q'])} fl oz)"
        rows.append({'section': 'Drinks', 'name': nm, 'kind': 'item', 'serving': serving,
                     'nutrients': {k: num(v) for k, v in m['n'].items()}, 'component_id': int(mid)})
SIZE_LABEL = [(r'\s*\(Little John - 6\.5"\)$', '6.5-inch Little John'), (r'\s*\(16"\)$', '16-inch Giant'), (r'\s*\(8"\)$', '8-inch'), (r'\(16"\)$', '16-inch Giant')]
CAT = {'Preview (preview)': 'Preview', 'Sides & Sauces': 'Sides & Sauces'}
bad, skipped = [], []
for it in I:
    if it['cat'] == 'Drinks':
        skipped.append(it['name']); continue
    tot = dict.fromkeys(K, 0.0)
    recipe, grams = [], 0.0
    for mid, qty, sv, gr in it['d']:
        m = M[mid]; gr, qty = float(gr), float(qty)
        base = m['w'] or 100
        for k in K:
            tot[k] += m['n'][k] * gr / base * qty
        recipe.append({'component_id': int(mid), 'grams': num(gr), 'qty': num(qty)})
        grams += gr * qty
    if any(abs(tot[k] - it['calc'][k]) > 0.05 for k in K):
        bad.append(it['name'])
    nm, serving = it['name'], None
    for pat, lab in SIZE_LABEL:
        if re.search(pat, nm):
            nm, serving = re.sub(pat, '', nm).strip(), lab + ' sandwich'; break
    if serving is None:
        u = it['unit'].lower()
        serving = {'wrap': '1 wrap', 'side': '1 side', 'bag': '1 bag', 'each': '1 each', 'loaf': '1 loaf', 'sandwich': '1 sandwich'}.get(u, '1 ' + u)
    row = {'section': CAT.get(it['cat'], it['cat']), 'name': nm, 'kind': 'item', 'serving': serving, 'serving_g': num(grams),
           'nutrients': {k: num(tot[k]) for k in K}, 'item_id': int(it['id'])}
    tpl = T[it['tpl']]
    if len(it['d']) > 1 or it['unit'] in ('Sandwich', 'Wrap'):
        row['recipe'] = {'default': recipe}
        opts = []
        for g, cnt in tpl['groups']:
            grp = G[g]
            if not grp['portions']:
                if grp['disp'] in ('Bread & LTO', 'Sandwiches'):
                    continue
            opts.append({'group': grp['disp'], 'multiple': grp['multi'], 'portions': grp['portions'] or None,
                         'choices': [{'component_id': int(a), 'regular_g': num(mult * M[a]['w'] * cnt)} for a, mult in grp['mods'] if a in comps]})
        row['recipe']['options'] = [o for o in opts if o['choices']]
    if it['cat'] == 'Preview (preview)':
        row['note'] = 'listed by the calculator as a preview item; may not be on every menu'
    rows.append(row)
if TABLE:
    for l in open(TABLE):
        if l.startswith('#') or not l.strip():
            continue
        f = l.rstrip('\n').split('|')
        nm, serving = f[0], '1 serving'
        for pat, lab in SIZE_LABEL:
            if re.search(pat, nm):
                nm, serving = re.sub(pat, '', nm).strip(), lab + ' sandwich'; break
        m = re.match(r'(.*), (Regular|Large)$', nm)
        if m:
            nm, serving = m.group(1), m.group(2)
        vals = [v.replace(',', '') for v in f[1:12]]
        rows.append({'section': 'Preview', 'name': nm, 'kind': 'item', 'serving': serving,
                     'nutrients': {k: (num(v) if re.fullmatch(r'[\d.]+', v) else v) for k, v in zip(K, vals)},
                     'note': 'preview item from the printed table (updated 12/11/2026), rounded as printed; not in the calculator yet, so no ingredient breakdown'})
keys = [(r['section'], r['name'], r['serving']) for r in rows]
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
meta = json.load(open(META))
meta['rows'] = rows + sorted(comps.values(), key=lambda c: (c['section'], c['component_id']))
nitems = sum(1 for r in rows)
meta['counts'] = {'items': nitems, 'components': len(comps)}
json.dump(meta, open(OUT, 'w'), indent=1, ensure_ascii=False)
print(OUT, meta['counts'], 'mismatch:', bad, 'skipped:', skipped)
