"""Crumbl US: parse raw/crumbl.txt into csv/crumbl.csv. Each line is one flavor's official profile page
(crumblcookies.com/profiles/<slug>), from the nutrition the page publishes in its product data: 'slug # name # cal #
fat # sat fat # cholesterol # sodium # carbs # fiber # sugars # protein # store per-serving cal # store total cal'
(the last two from the Arden Hills, MN store menu that week, only for flavors on it)."""
import csv, re, sys
COLS = ['cal', 'fat_g', 'sat_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def main(src, out):
    rows = []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        p = [x.strip() for x in l.split('#')]
        slug, name, vals, store = p[0], p[1].rstrip('*'), p[2:11], p[11:13]
        assert len(vals) == 9, l
        base = name.split(' ft.')[0].strip()
        sec = 'Cakes, Pies & Brownies' if re.search(r'\b(Cake|Pie|Cheesecake|Brownie)$', base) or base.startswith('Frosty Cocoa Cake') else 'Cookies'
        note = 'whole dessert'
        if store[0] and store[0] == store[1]: note += '; the store menu lists it as one serving'
        rows.append(dict(section=sec, name=name, serving='1 whole dessert', kind='item', note=note, **dict(zip(COLS, vals))))
    head = ['section', 'name', 'serving', 'kind', 'note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sorted({(r['section']) for r in rows}), [r['name'] for r in rows if r['section'] != 'Cookies'])
if __name__ == '__main__': main(*sys.argv[1:])
