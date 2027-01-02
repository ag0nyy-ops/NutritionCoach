"""Einstein Bros. Bagels US: raw/einsteinbros.txt -> csv/einsteinbros.csv. raw is `pdftotext -table` of the Nutrition
Guide PDF linked from einsteinbros.com (EBB-Nutrition-Guide-Master-MN-2026-Holiday.pdf). A row is name, serving,
[weight in grams,] 12 values. A drink's name is printed once beside its sizes, so sizes are grouped while they grow."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g', 'caffeine_mg']
V = r'<?\d+(?:\.\d+)?'
ROW = re.compile(r'^(.*?)(?:^| )(\d+(?:\.\d+)? (?:fl oz|oz|Bagel|Thin|Egg|Roll|Ciabatta|Tortilla|Pieces|Slices|Patty))(?: (\d+))? ((?:%s ){11}%s)(?: (\D.*))?$' % (V, V))
HEAD = re.compile(r'^(Limited Time Offerings Starting [\d.]+|Gourmet Bagels|Bagels and Bread|Classic Bagels|Signature Bagels|Thintastic Bagels|Gourmet|'
                  r'Cream Cheese and Spreads|Egg|Cheese|Meat|Sauces and Produce|Einstein Bros\.? (?:Company|License).*(?:Sandwiches|Burrito)|'
                  r'Einstein Bros\. License: Signature Egg Sandwiches|Sides|Avocado Toast|Sweets|Doggie Bagels|Classic Coffee Drinks|Signature Coffee Drinks|'
                  r'Iced Coffee|Cold Brew|Cold Brew Frozen Shakes|Refreshers|Hot Chocolate|Drip Coffee|Tea \(Hot and Iced\) Lemonade|Smoothies)'
                  r'(?: [\^*(].*)?$', re.I)
def main(src, out):
    entries, sec = [], 'Limited Time Offerings'
    for line in open(src, encoding='utf-8').read().split('\n'):
        t = re.sub(r'\s+', ' ', line.replace('\f', '').replace('®', '').replace('™', '')).strip()
        t = re.sub(r'( X+\d?)+$', '', t)
        if not t or re.fullmatch(r'[X\d ]+', t) or t.startswith('Serving Size'): continue
        m = ROW.match(t)
        if m:
            entries.append(dict(name=m.group(1).strip(), serving=m.group(2), grams=m.group(3) or '', vals=m.group(4).split(), sec=sec))
            continue
        h = HEAD.match(t)
        if h:
            sec = re.sub(r' \*Items.*| \*NW.*| \^.*|:.*', '', h.group(1)) if not t.startswith('Einstein') else t.split(' *')[0].split(' ^')[0].replace('Einstein Bros. ', '').replace('Einstein Bros ', '').strip()
            sec = re.sub(r'^Limited Time Offerings.*', 'Limited Time Offerings', re.sub(r'\s+', ' ', sec))
        elif len(t) < 50: entries.append(dict(name=t, serving=None, sec=sec))
    groups, cur, last = [], [], 0
    for i, e in enumerate(entries):
        if not e['serving']: continue
        size = float(e['serving'].split()[0]); drink = 'fl oz' in e['serving']
        if cur and drink and 'fl oz' in entries[cur[-1]]['serving'] and size > last and e['sec'] == entries[cur[-1]]['sec']: cur.append(i)
        else:
            if cur: groups.append(cur)
            cur = [i]
        last = size
    groups.append(cur)
    rows, used = [], {}
    for g in groups:
        named = [entries[i]['name'] for i in g if entries[i]['name']]
        if not named:
            near = [e['name'] for e in entries[g[0]:g[-1] + 1] if not e['serving']] or \
                   [entries[j]['name'] for j in (g[0] - 1, g[-1] + 1) if 0 <= j < len(entries) and not entries[j]['serving']]
            if not near: print('no name:', entries[g[0]]); continue
            named = near[:1]
        if 'Coffee' in named and len(named) > 1:            # 'Breakfast Blend Medium Roast Drip' / 'Coffee' wraps onto the next size
            named = [named[0] + ' Coffee']
            for i in g: entries[i]['name'] = ''
        for i in g:
            e = entries[i]
            name = (e['name'] or named[0]).strip(' ^').replace(' ^', '').strip()
            name = re.sub(r' \*( |$)|\*$', r'\1', name).strip()
            kind = 'component' if e['sec'] in ('Cream Cheese and Spreads', 'Egg', 'Cheese', 'Meat', 'Sauces and Produce') else 'item'
            row = dict(section=e['sec'], name=name, serving=e['serving'], serving_g=e['grams'], kind=kind, **dict(zip(NUT, e['vals'])))
            key = (row['section'], name, e['serving'])
            if key in used:
                if used[key][-1] == e['vals']: continue
                used[key].append(e['vals']); row['name'] += ' (%d)' % len(used[key])
            else: used[key] = [e['vals']]
            rows.append(row)
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'serving_g', 'kind'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
