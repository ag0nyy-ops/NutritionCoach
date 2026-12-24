"""Caribou Coffee US: parse raw/caribou.txt into csv/caribou.csv. Each line is one preparation from Caribou's official
ordering site (order.cariboucoffee.com, menu 'catalog-lodge'), copied from the nutrition the item page shows for every
size: 'menu category # name # prep # size:serving g,cal,fat,sat fat,trans fat,cholesterol,protein,carbs,sodium,sugars,
fiber,caffeine;...' with sizes S, M, L, X (extra large) or 1 (one size)."""
import csv, re, sys
COLS = ['serving_g', 'cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'protein_g', 'carb_g', 'sodium_mg', 'sugar_g', 'fiber_g', 'caffeine_mg']
SIZE = {'S': 'Small', 'M': 'Medium', 'L': 'Large', 'X': 'Extra Large', '1': '1 serving'}
def clean(v):
    v = re.sub(r'\s+', '', v)
    if v in ('N/A', 'NA', ''): return ''
    if re.fullmatch(r'0\d+', v): v = v.lstrip('0')
    if v.startswith('.'): v = '0' + v
    return v
def main(src, out):
    rows, seen, fixes = [], {}, []
    lines = open(src, encoding='utf-8').read().rstrip('\n').split('\n')
    lines = [l for l in lines if not l.startswith('Everyday Value')] + [l for l in lines if l.startswith('Everyday Value')]
    for l in lines:
        cat, name, prep, sizes = [x.strip() for x in l.split(' # ')]
        name = re.sub(r'\s+', ' ', re.sub(r' - (Toast|Lodge|Value)\b', '', name)).strip()
        for s in sizes.split(';'):
            k, vals = s.split(':', 1)
            v = [clean(x) for x in vals.split(',')]
            assert len(v) == 12, l
            note = ''
            if v[9] and v[1] and float(v[9]) * 4 > float(v[1]) * 2 + 40:
                fixes.append(f'{name} {SIZE[k]} sugar {v[9]}'); v[9] = ''
                note = 'sugar left empty: the site lists an impossible value'
            if v[11] not in ('', '0') and not note: note = 'caffeine is approximate (per Caribou)'
            key = (name, k)
            if key in seen:
                if seen[key] == v: continue
                name2 = f'{name} ({prep})'
                key = (name2, k)
                if key in seen: continue
                rname = name2
            else: rname = name
            seen[key] = v
            rows.append(dict(section=cat, name=rname, serving=SIZE[k], kind='item', note=note, **dict(zip(COLS, v))))
    head = ['section', 'name', 'serving', 'kind', 'note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows,', len({r['name'] for r in rows}), 'products; fixes:', fixes)
if __name__ == '__main__': main(*sys.argv[1:])
