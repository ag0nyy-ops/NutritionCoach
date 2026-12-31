"""Dickey's Barbecue Pit US: raw/dickeys.txt -> csv/dickeys.csv. raw is a line dump of the data in Dickey's official
Nutrition Calculator (dickeys.com/static/nutriCalculator/nutracalc.html, 'NutraCalc 3.4', linked from the
'Nutritional & Allergen Info' page dickeys.com/company/nutritional), as the page builds it (nutracalc.items):
  V|id|name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein
      one ingredient or choice at the portion one item uses (values to 3 decimals; identical rows share an id)
  I|category|item name (serving)|serving|default ingredient ids|choice ids
The calculator adds an item's default ingredients (all ticked) and any choices the guest ticks (none by default), then
shows every value under 10 to one decimal and every other value as a whole number (checked against its label for
Classic Sandwich: 241 cal, 8.1 g fat, 366 mg sodium, 35 g carbs; Pit Dip Sandwich: 39 g fat, 8.3 g sugars; Pork and
Tangler Baker: 9.3 g fiber; Party Pack, 12 servings). Items are the default build; each choice is a component row ('Meat Choice',
'Side Choice', 'Beverage Choice', 'Sauce Choice'...) at its portion, kept once per distinct portion with the items
that offer it. Lists that have no default ingredients and are not 'Choose ...' meals (meats by the pound, sauces,
sides for plates) have each choice as an item."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
ONE_DEC = {'fat_g', 'sat_fat_g', 'trans_fat_g'}
def rnd(k, x):
    if x < 9.95:
        v = round(x + 1e-9, 1)
        return str(int(v)) if v == int(v) else str(v)
    return str(int(round(x + 1e-9)))
def nm(s):
    return s.replace('{e9}', 'é').replace('(R)', '®').strip()
PREFIX = re.compile(r'^(Meat Choice|Side Choice|Beverage Choice|Sauce Choice|Rub Choice|Wing Sauce Choice|Wing Rub Choice|Dipping Sauce Choice|Chip Choice|Topping Choice|Bag of) (.*)$')
def group(sn):
    m = PREFIX.match(sn)
    if m: return ('Chip Choice' if m.group(1) == 'Bag of' else m.group(1)), m.group(2)
    if 'Sauce' in sn: return 'Sauce Choice', sn
    if 'Burnt Ends' in sn: return 'Meat Choice', sn
    if sn in ('Cajun Spiced', 'Hot', 'Seasoned'): return 'Seasoning Choice', sn
    if sn == 'Add Cheese': return 'Add-on', 'Cheese'
    return 'Choice', sn
def main(src, out):
    V, items = {}, []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        f = l.split('|')
        if f[0] == 'V': V[f[1]] = (nm(f[2]), [float(x) for x in f[3:14]])
        else: items.append(dict(cat=f[1], name=nm(f[2]), serving=f[3], base=[x for x in f[4].split(',') if x], subs=[x for x in f[5].split(',') if x]))
    rows, seen = [], set()
    def add(sec, name, serving, vals, kind='item', used='', note=''):
        key = (sec, name, serving)
        assert key not in seen, key
        seen.add(key)
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note)
        r.update({k: rnd(k, v) for k, v in zip(NUT, vals)}); rows.append(r)
    def split(it):
        m = re.match(r'^(.*) \(([^()]*)\)$', it['name'])
        name, serving = (m.group(1), m.group(2)) if m else (it['name'], it['serving'])
        assert serving == it['serving'], it
        m = re.match(r'^(.*), (Individual|Medium|Large|Extra Large|Regular|Small)$', name)
        if m: name, serving = m.group(1), f'{m.group(2).lower()}, {serving}'
        return name, serving
    label_of = lambda n, sv: n if sv in ('1 serving', '1 sandwich') else f'{n} ({sv})'
    comps = {}   # (group, name, vector id) -> list of item names
    order = []
    for it in items:
        name, serving = split(it)
        if not it['base']:
            if 'Choose' in name:
                for s in it['subs']:
                    g, n = group(V[s][0])
                    k = (g, n, s); comps.setdefault(k, []).append(label_of(name, serving))
                    if k not in order: order.append(k)
                continue
            for s in it['subs']:   # a list of products: each choice is an item
                sn = V[s][0]; m = PREFIX.match(sn); n = m.group(2) if m else sn
                sec = it['cat'] if name in ('Sides for Meat Plates', 'Extra Large Sides') else it['cat']
                label = {'Sides for Meat Plates': 'side for a meat plate', 'Extra Large Sides': 'extra large side'}.get(name, serving)
                if name.startswith('Meats, '): label = name.replace('Meats, ', '') + (f' ({serving})' if serving != '1 serving' else '')
                if name.startswith('Barbecue Sauces'): label = serving
                add(sec, n, label, V[s][1])
            continue
        tot = [sum(V[b][1][i] for b in it['base']) for i in range(11)]
        groups = []
        for s in it['subs']:
            g, n = group(V[s][0])
            k = (g, n, s); comps.setdefault(k, []).append(label_of(name, serving))
            if k not in order: order.append(k)
            if g not in groups: groups.append(g)
        note = ''
        if groups: note = 'default build without choices; add the chosen ' + ', '.join(g.lower() for g in groups) + ' rows'
        add(it['cat'], name, serving, tot, note=note)
    for g, n, s in order:
        used = comps[(g, n, s)]
        add(g, n, 'portion as on ' + used[0], V[s][1], kind='component', used='; '.join(dict.fromkeys(used)))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
