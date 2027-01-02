"""BJ's Restaurant & Brewhouse US: raw/bjs.txt -> csv/bjs.csv. raw is BJ's Nutritional Guide dated June 2026
(services1.bjsrestaurants.com/BJSS/images/BJsNutritionInfo.pdf, footer code 0626_BJS_NUTRI), pages 1-15, read row by row
from the text layer: 'name|cal|cal_from_fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. Names that wrap over
two or three lines in the PDF were joined. The allergen menu (pages 16-31) is not nutrition and was left out.
'# ... @14' lines are section headings, '# ... @10' lines are the guide's serving notes for that section."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def clean(s):
    s = s.replace(' with Dip Choice ', ' with ').replace(', Wing Rub Choice ', ' and ').replace(', Wing Sauce Choice ', ' and ')
    s = s.replace(' with Wing Sauce Choice ', ' with ').replace(' with Salad Choice ', ' with ').replace('Slow- Roasted', 'Slow-Roasted')
    s = s.replace('Pizookie , Catering', 'Pizookie, Catering')
    return re.sub(r'\s+', ' ', s).strip()
def main(src, out):
    rows, seen, sec, note10 = [], set(), None, ''
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if l.startswith('## '): continue
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1)
            if fs == '14':
                if h == 'COMBO': continue
                h = h.replace(' cont.', '')
                if h != sec: note10 = ''
                sec = h
            elif fs == '10': note10 = h
            continue
        c = l.split('|'); assert len(c) == 12, l
        name, v = clean(c[0]), [x.strip() for x in c[1:]]
        kind, used, note, serving = 'item', '', '', '1 serving'
        S = sec
        if S == 'SIGNATURE DRY RUBS AND SAUCES':
            kind, used, serving = 'component', 'wing sauce or dry rub', '3 fl oz'
            name = re.sub(r'^Wing (Sauce|Seasoning) Choice ', '', name)
        elif S in ('STEAK TOPPERS', 'ADD-ONS', 'BURGER ADD-ONS'):
            kind = 'component'; used = {'STEAK TOPPERS': 'steak topper', 'ADD-ONS': 'protein add-on', 'BURGER ADD-ONS': 'burger add-on'}[S]
            name = re.sub(r', Add On$', '', re.sub(r'^Cheese Choice ', '', name))
        elif S == 'SIGNATURE DRESSINGS': kind, used = 'component', 'salad dressing (one side portion; the guide gives no size)'
        elif S == 'BUILD YOUR OWN DEEP DISH PIZZAS':
            m = re.match(r'^(Personal|Shareable|Large) Topping with (.+)$', name)
            kind, used, serving = 'component', f'topping, {m.group(1).lower()} deep dish pizza', '1 slice'
            name = f'{m.group(2)} topping ({m.group(1)} deep dish)'
        elif S == 'GLUTEN-FREE THIN-CRUST PIZZAS' and name.startswith('Add '):
            kind, used, serving, name = 'component', 'topping, gluten-free thin-crust pizza', '1 slice', name[4:] + ' topping (gluten-free thin crust)'
        elif S == 'TAVERN-CUT PIZZAS' and name.startswith('Add '):
            kind, used, serving, name = 'component', 'topping, tavern-cut pizza', '1 square', name[4:] + ' topping (tavern-cut)'
        elif S == 'CATERING GARDEN FRESH SALADS' and name.startswith('Add '):
            kind, used, name = 'component', 'catering salad add-on', re.sub(r', Catering$', '', name[4:]) + ' add-on (catering salad)'
        elif S == 'KIDS MENU ITEMS' and name.startswith('Kids Pasta, '):
            kind, used = 'component', "Kids' pasta build: pick a pasta, a sauce and an optional add"
        if name.startswith('Kids '): name = "Kids' " + name[5:]
        if S == 'KIDS MENU ITEMS' and kind == 'item' and not re.search(r'Juice|Milk|Pepper|Pepsi|Dew|Starry|Lemonade|Root Beer|Fries|Potatoes|Broccoli|Fruit|Sundae', name):
            note = 'entree only; the guide lists it without the side'
        if note10.startswith('Values listed are per slice') and kind == 'item': serving = '1 slice'
        if note10.startswith('Values listed are per square') and kind == 'item': serving = '1 square'
        m = re.search(r' \(per slice\)$', name, re.I)
        if m: name, serving = name[:m.start()], '1 slice'
        m = re.search(r' \((\d+) oz\)$', name)
        if m: name, serving = name[:m.start()], f'{m.group(1)} fl oz'
        if S == "BJ'S SIGNATURE HANDCRAFTED BEERS":
            if note10.startswith('22 fluid'): serving, name = '22 fl oz', name + ' (22 oz)'
            elif serving == '1 serving': serving = '16 fl oz'
        if S == 'CATERING BEVERAGES': serving = '64 fl oz growler'
        m = re.search(r' \((\d+ (?:scoops?|pieces|cookies?|servings))\)$', name)
        if m: name, serving = name[:m.start()], m.group(1).replace('servings', 'servings (whole tray)')
        fl = lambda i: float(v[i]) if v[i] else 0
        if fl(3) > fl(2): note = (note + '; ' if note else '') + 'saturated fat printed above total fat; kept as printed'
        if fl(9) > fl(7): note = (note + '; ' if note else '') + 'sugars printed above carbohydrates; kept as printed'
        if (name, serving, tuple(v)) in seen: continue
        seen.add((name, serving, tuple(v)))
        secname = {'BJ\'S HANDCRAFTED SODAS & FLOATS': "BJ's Handcrafted Sodas & Floats", "BJ'S SIGNATURE COCKTAILS & MOCKTAILS": "BJ's Signature Cocktails & Mocktails",
                   "BJ'S SIGNATURE HANDCRAFTED BEERS": "BJ's Handcrafted Beers", 'KIDS MENU ITEMS': "Kids' Menu",
                   'PIZOOKIE MEAL DEAL - MINI DEEP DISH PIZZA & HOUSE SALAD': 'Pizookie Meal Deal', 'SIGNATURE DRY RUBS AND SAUCES': 'Wing Sauces & Dry Rubs'}.get(S)
        if not secname: secname = S.title().replace(' - ', ': ').replace(' And ', ' and ').replace("'S", "'s")
        rows.append(dict(section=secname, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    with open(out, 'w', newline='') as fh:
        w = csv.DictWriter(fh, ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
