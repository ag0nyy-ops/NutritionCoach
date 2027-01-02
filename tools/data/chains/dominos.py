"""Domino's: raw/dominos.txt -> csv/dominos.csv.
raw/dominos.txt is Domino's official US Nutrition Guide PDF (November 2025, includes the Specialty Pizza update)
read glyph by glyph. Lines: 'page|y|H|x:col|...' column headers, 'page|y|T|x:text' text, 'page|y|S|text' white
section bars, 'page|y|R|x:name[ ~ x:serving]|extra|weight_g|cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|added|protein'.
The last 12 fields of an R line are always the 12 printed columns. Page 17 (a duplicate of 16) and the allergen
pages are not in the raw file."""
import csv, re, sys
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','added_sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
SELECT = 'only available in select markets'
# pizza build pages: page -> (size label, crust label, slice fraction)
PIZZA = {1: ('8" Extra Small', 'Hand Tossed', '1/2'), 2: ('10" Small', 'Hand Tossed', '1/3'),
         3: ('10" Small', 'Crunchy Thin', '1/4'), 4: ('10" Small', 'Gluten Free', '1/3'),
         5: ('12" Medium', 'Hand Tossed', '1/8'), 6: ('12" Medium', 'New York Style', '1/6'),
         7: ('12" Medium', 'Crunchy Thin', '1/4'), 8: ('12" Medium', 'Pan', '1/8'),
         9: ('12" Medium', 'Parmesan Stuffed Crust', '1/8'), 10: ('14" Large', 'Hand Tossed or Crunchy Thin', '1/8'),
         11: ('14" Large', 'New York Style', '1/6'), 12: ('16" Extra Large', 'Hand Tossed', '1/8'),
         13: ('16" Extra Large', 'New York Style', '1/6')}
PIZZA_SEC = {'CRUST': 'Pizza Crust', 'SAUCE': 'Pizza Sauce', 'CHEESE ONLY PIZZA': 'Pizza Cheese (cheese-only pizza)',
             'CHEESE ONLY PIZZAS': 'Pizza Cheese (cheese-only pizza)',
             'CHEESE PIZZA ALONG WITH OTHER TOPPINGS': 'Pizza Cheese (pizza with other toppings)',
             '1 TOPPING PIZZA (additional toppings will change nutrition values)': 'Pizza Toppings'}
SIDE_SEC = {'BREADS': 'Breads', 'CHICKEN': 'Chicken', 'DESSERTS': 'Desserts', 'DIPPING CUPS': 'Dipping Cups',
            'LOADED TOTS': 'Loaded Tots', 'OVEN{9}BAKED SANDWICHES': 'Oven-Baked Sandwiches', 'PENNE PASTA': 'Pasta',
            'SALADS': 'Salads', 'SALAD DRESSINGS': 'Salad Dressings'}

rows = []
def add(vals, **k):
    d = dict.fromkeys(COLS, ''); d.update(k)
    d['serving_g'] = vals[0]
    for n, v in zip(NUT, vals[1:]): d[n] = v
    rows.append(d)

def parse(path):
    out = []
    for line in open(path, encoding='utf-8'):
        f = line.rstrip('\n').split('|')
        pg, y, t = int(f[0]), f[1], f[2]
        if y == 'H': continue
        y = float(y)
        if t == 'R':
            segs = [s.split(':', 1) for s in f[3].split(' ~ ')]
            name = serving = ''
            for x, s in segs:
                if int(x) < 150: name = s
                else: serving = s
            out.append(dict(pg=pg, y=y, t='R', name=name.strip(), serving=serving.strip(), vals=f[-12:]))
        else:
            out.append(dict(pg=pg, y=y, t=t, text=f[3].split(':', 1)[1] if t == 'T' else f[3]))
    return out

def clean(n):
    star = n.endswith('*')
    return n.rstrip('*').strip(), star

def title(s):
    return ' '.join(w if w in ('&',) else w.capitalize() for w in s.lower().split())

def main(raw, out):
    L = parse(raw)
    pages = {}
    for l in L: pages.setdefault(l['pg'], []).append(l)
    for pg, (size, crust, frac) in PIZZA.items():
        sec = None
        pizza = f'{size} {crust} pizza'
        for l in pages[pg]:
            if l['t'] == 'S': sec = PIZZA_SEC[l['text']]; continue
            if l['t'] != 'R': continue
            name, star = clean(l['name'])
            note = []
            if star or pg == 1: note.append(SELECT)
            if sec == 'Pizza Crust':
                m = re.match(r'(.*?) \(Serving Size is (1/\d+) of Pizza\)$', name)
                if m:
                    name = re.sub(r' Pizza$', '', m.group(1)); assert m.group(2) == frac, (pg, name)
                    serving = f'1/{frac.split("/")[1]} of a {size} {name} pizza (crust only)'
                    used = f'{size} {name} pizza'
                    note.append('the crust alone; add sauce, cheese and toppings rows for the same size and crust')
                else:
                    c = crust
                    if 'Hand Tossed Only' in name: name = name.replace(' (Hand Tossed Only)', ''); c = 'Hand Tossed'; note.append('Hand Tossed crust only')
                    serving = f'on 1/{frac.split("/")[1]} of a {size} {c} pizza'
                    used = f'{size} {c} pizza'
            else:
                serving = f'on 1/{frac.split("/")[1]} of a {size} {crust} pizza'
                used = pizza
                if sec == 'Pizza Cheese (cheese-only pizza)':
                    note.append('cheese amount on a pizza with no other toppings')
                elif sec == 'Pizza Cheese (pizza with other toppings)':
                    note.append('cheese amount when the pizza also has toppings')
                elif sec == 'Pizza Toppings':
                    note.append('amount of this topping when it is the only topping; the guide says more toppings change the values')
            add(l['vals'], section=sec, name=name, serving=serving, kind='component', used_in=used, note='; '.join(note))
    # specialty pizzas (page 14): nameless rows take the nearest pizza name line
    names = [l for l in pages[14] if l['t'] == 'T' and l['text'] != 'Specialty Pizzas']
    for l in pages[14]:
        if l['t'] != 'R': continue
        nm = min(names, key=lambda n: abs(n['y'] - l['y']))
        assert abs(nm['y'] - l['y']) <= 20
        size = {'S': '10" Small', 'M': '12" Medium', 'L': '14" Large', 'XL': '16" Extra Large'}[l['serving'].split()[0]]
        frac = re.search(r'\((1/\d) pizza\)', l['serving']).group(1)
        add(l['vals'], section='Specialty Pizzas', name=nm['text'], serving=f'{frac} of a {size} Hand Tossed pizza',
            kind='item', note='values are for Hand Tossed crust')
    # breakfast pizzas (page 15)
    size = build = item = None
    for l in pages[15]:
        if l['t'] == 'T':
            m = re.match(r'\*(\d+) (MEDIUM|LARGE) HAND TOSSED - BREAKFAST PIZZA', l['text'])
            if m: size = f'{m.group(1)}" {m.group(2).capitalize()}'; build = False
            elif l['text'] == 'BUILD YOUR OWN': build = True
            continue
        if l['t'] != 'R': continue
        if not build:
            item = title(l['name'])
            add(l['vals'], section='Breakfast Pizzas', name=item, serving=f'1/8 of a {size} Hand Tossed breakfast pizza', kind='item')
        else:
            add(l['vals'], section=f'Breakfast Pizza Build ({item})', name=l['name'],
                serving=f'on 1/8 of a {size} Hand Tossed breakfast pizza', kind='component',
                used_in=f'{size} {item}', note='build-your-own breakfast pizza: the base plus each topping')
    # breads, chicken, sides (page 16)
    sec = None
    pasta = [l for l in pages[16] if l['t'] == 'T' and l['y'] < 150]
    for l in pages[16]:
        if l['t'] == 'S':
            if l['text'] in SIDE_SEC: sec = SIDE_SEC[l['text']]
            continue
        if l['t'] != 'R': continue
        name = l['name']
        if not name:
            nm = min(pasta, key=lambda n: abs(n['y'] - l['y'])); name = nm['text']
        kind, used = 'item', ''
        if sec == 'Salad Dressings': kind, used = 'component', 'salads'
        add(l['vals'], section=sec, name=name, serving=l['serving'], kind=kind, used_in=used)
    # hoagies (page 18)
    sec = sub = None
    for l in pages[18]:
        if l['t'] == 'S':
            sec = re.sub(r'\{\d+\}', '', l['text']); sub = None; continue
        if l['t'] == 'T':
            if l['text'] in ('One (1) Sauce', 'Two (2) Sauces', '1 - 3 Toppings', '4 - 5 Toppings'): sub = l['text']
            continue
        if l['t'] != 'R': continue
        if sec == 'STANDARD BUILDS':
            add(l['vals'], section='Hoagies', name=l['name'], serving='1/2 hoagie', kind='item'); continue
        s = {'BUILD YOUR OWN HOAGIE': ('Hoagie Build: Base', ''),
             'SAUCE (Up to 2 on Top Bread)': ('Hoagie Build: Sauce', 'up to 2 sauces, on the top bread'),
             'CHEESE': ('Hoagie Build: Cheese', ''), 'GARLIC OIL BLEND': ('Hoagie Build: Garlic Oil', ''),
             'TOPPINGS ON BOTTOM BREAD (5 max)': ('Hoagie Build: Toppings', 'on the bottom bread, 5 max')}[sec]
        serving = '1/2 hoagie'
        if sub == 'One (1) Sauce': serving = 'on 1/2 hoagie, when it is the only sauce'
        elif sub == 'Two (2) Sauces': serving = 'on 1/2 hoagie, each of two sauces'
        elif sub == '1 - 3 Toppings': serving = 'on 1/2 hoagie, with 1 to 3 toppings'
        elif sub == '4 - 5 Toppings': serving = 'on 1/2 hoagie, with 4 or 5 toppings'
        elif s[0] != 'Hoagie Build: Base': serving = 'on 1/2 hoagie'
        add(l['vals'], section=s[0], name=l['name'], serving=serving, kind='component', used_in='build-your-own hoagie', note=s[1])
    keys = [(r['section'], r['name'], r['serving']) for r in rows]
    dup = {k for k in keys if keys.count(k) > 1}
    assert not dup, dup
    with open(out, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, COLS); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
