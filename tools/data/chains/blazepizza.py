"""Blaze Pizza US: raw/blazepizza.txt -> csv/blazepizza.csv. raw is a line dump of the data inside Blaze's official
Nutrition Calculator (nutritionix.com/blaze-pizza/nutrition-calculator/premium, linked as 'Nutrition Calculator' from
blazepizza.com; 'Last Updated: 12/11/2026'). Line kinds:
  N|id|name|unit qty|unit|serving g|cal|cal from fat|fat|sat|trans|chol|sodium|carb|fiber|sugars|added sugars|protein
      one ingredient; nutrients are for 'serving g' grams
  C|category id|name|item ids          a menu category (order as in the calculator's dropdown, D line)
  I|id|category id|name|template id|unit qty|unit|serving g|12 own nutrients (all 0)|defaults id:qty:serving_size:grams,...
  G|group id|name|multi-select|portions flag|Light/Reg/Extra multipliers|ingredient id:group multiplier,...
  T|template id|name|group id:template multiplier,...
  D|dropdown order of category ids
The calculator adds, for every ingredient on an item: ingredient nutrients x qty x serving_size x group multiplier x
template multiplier (checked against its own label for Meat Eater, 1 of 6 slices: 190 cal, 9 g fat, 510 mg sodium).
Items are each menu item's default build; components are each choice in the build-your-own groups at its regular
portion, per whole pizza for build-your-own pizzas (the calculator's per-slice portion x 6 or 8 slices). Every value is computed, then rounded with US label rounding rules (nix.fda).
The 'Test (Preview Only)' category is hidden in the calculator and is not used."""
import csv, html, os, re, sys
sys.path.insert(0, os.path.dirname(__file__))
from nix import fda
K = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'added_sugar_g']
def rnd(k, x):
    return fda('cal' if k == 'cal_from_fat' else k, x)
def nm(s):
    return html.unescape(s).replace('{e9}', 'é').replace('(R)', '®').strip()
def main(src, out):
    N, C, I, G, T, order = {}, {}, {}, {}, {}, []
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        f = l.split('|')
        if f[0] == 'N':
            N[f[1]] = dict(name=nm(f[2]), q=f[3], unit=f[4], w=float(f[5]), n=dict(zip(K, map(float, f[6:18]))))
        elif f[0] == 'C':
            C[f[1]] = dict(name=f[2], items=f[3].split(','))
        elif f[0] == 'I':
            assert all(float(x) == 0 for x in f[8:20]), l
            I[f[1]] = dict(cat=f[2], name=nm(f[3]), tpl=f[4], unit=f[6],
                           d=[x.split(':') for x in f[20].split(',') if x])
        elif f[0] == 'G':
            G[f[1]] = dict(name=f[2], mods=[(a, float(b or 1)) for a, b in (x.split(':') for x in f[6].split(',') if x)])
        elif f[0] == 'T':
            T[f[1]] = dict(name=f[2], groups=[(a, float(b)) for a, b in (x.split(':') for x in f[3].split(','))])
        elif f[0] == 'D':
            order = [x.split(':')[0] for x in f[1].split(',')]
    rows, seen = [], set()
    def add(sec, name, serving, grams, tot, kind='item', used='', note=''):
        key = (sec, name, serving)
        assert key not in seen, key
        seen.add(key)
        r = dict(section=sec, name=name, serving=serving, serving_g=str(int(round(grams))) if grams else '', kind=kind, used_in=used, note=note)
        r.update({k: rnd(k, tot[k]) for k in K}); rows.append(r)
    def factor(tpl, mid, qty, ss, grams):
        """group x template multiplier the calculator applies to this ingredient on this template."""
        cands = []
        for gid, tm in T[tpl]['groups']:
            for a, gm in G[gid]['mods']:
                if a == mid: cands.append(gm * tm)
        w = N[mid]['w']
        if w:
            want = grams / (w * qty * ss)
            best = min(cands, key=lambda c: abs(c - want)) if cands else want
            assert abs(best - want) <= 0.002 * max(want, 1e-9) + 1e-4, (tpl, mid, cands, want)
            return want
        assert len(set(cands)) == 1, (tpl, mid, cands)
        return cands[0]
    SIZE = [(r' \(1 of 6 [Ss]lices\)$', '11-inch, 1 of 6 slices'), (r' \(1 of 8 slices\)$', 'large, 1 of 8 slices'),
            (r' \(Half Pizza\)$', 'half 11-inch pizza'), (r' \(Side\)$', 'side'), (r' \(Entrée\)$', 'entrée')]
    skipped = []
    for cid in order:
        if cid == '2079': continue  # hidden preview category
        cat = C[cid]
        for iid in cat['items']:
            it = I[iid]
            if not it['d'] or (len(it['d']) == 1 and it['d'][0][0] == '21812'):
                skipped.append(it['name']); continue   # build-your-own / 1-2 topping: crust only, see components
            tot, grams = dict.fromkeys(K, 0.0), 0.0
            for mid, qty, ss, gr in it['d']:
                qty, ss, gr = float(qty), float(ss), float(gr)
                fct = qty * ss * factor(it['tpl'], mid, qty, ss, gr)
                for k in K: tot[k] += N[mid]['n'][k] * fct
                grams += gr
            name, serving = it['name'], '1 ' + it['unit'].lower()
            for pat, lab in SIZE:
                if re.search(pat, name): name, serving = re.sub(pat, '', name), lab; break
            note = ''
            if cid == '2545': note = 'Take Two: half 11-inch pizza; the side is chosen separately (Take Two Side rows)'
            if it['name'] in ('Cheesy Bread', 'Cheesy Pesto Garlic Bread'): serving, note = '1 order', 'whole order (the calculator calls it 8 servings)'
            if it['name'] == 'Spicy Cheesy Bread': serving = '1 order'
            add(cat['name'], name, serving, grams, tot, note=note)
    # drinks: each drink at the group's portion
    for gid, size in (('7420', 'regular (16 oz cup)'), ('2340', 'large (24 oz cup)'), ('2339', ''), ('7421', '')):
        for mid, gm in G[gid]['mods']:
            m = N[mid]; tot = {k: m['n'][k] * gm for k in K}
            serving = size or f"{m['q']} {m['unit']}".replace('.0 ', ' ')
            sec = {'2339': 'Beer & Wine', '7421': 'Drinks'}.get(gid, 'Drinks')
            oz = float(m['q']) * gm if m['unit'] == 'oz' else None
            add(sec, m['name'], serving, m['w'] * gm, tot,
                note=f'the calculator counts {oz:.0f} fl oz of drink in this cup' if size and oz else '')
    # build-your-own components: (template, section, serving, used_in, group ids)
    BYO = [('1206', 'Build Your Own Pizza - 11 Inch', 'whole 11-inch pizza (6 slices)', 'build-your-own 11-inch pizza, whole pizza',
            ['2319', '2320', '2316', '2318', '2317', '2334']),
           ('4896', 'Build Your Own Pizza - Large', 'whole large pizza (8 slices)', 'build-your-own large pizza, whole pizza',
            ['8387', '8388', '8389', '8391', '8392', '8390']),
           ('3732', 'Build Your Own Salad - Entrée', 'entrée salad portion', 'build-your-own entrée salad', ['6622', '6625', '6624', '6623', '6678']),
           ('3733', 'Build Your Own Salad - Side', 'side salad portion', 'build-your-own side salad', ['6621', '6626', '6627', '6628', '6679']),
           ('19622', "Kid's Pizza Toppings", "kid's pizza portion", "kid's pizza add-on", ['31125', '31126']),
           ('14257', 'Spicy Cheesy Bread Toppings', 'portion on Spicy Cheesy Bread', 'Spicy Cheesy Bread topping', ['21691']),
           ('4312', 'Take Two Side', '1 salad', 'Take Two side choice', ['7627'])]
    SLICES = {'1206': 6, '4896': 8}   # the calculator's per-slice portion x slices = the whole pizza
    GROUPNAME = {'Signature Meats': 'Meats', 'Signature Veggies': 'Veggies'}
    for tpl, sec0, serving, used, gids in BYO:
        tm = dict(T[tpl]['groups'])
        for gid in gids:
            g = G[gid]; gname = GROUPNAME.get(g['name'], g['name'])
            for mid, gm in g['mods']:
                m = N[mid]; fct = gm * tm[gid] * SLICES.get(tpl, 1)
                tot = {k: m['n'][k] * fct for k in K}
                sec = sec0 if tpl == '4312' else f'{sec0}: {gname}'
                name = re.sub(r' \(Side\)$', '', m['name']) if tpl == '4312' else m['name']
                add(sec, name, serving, m['w'] * fct, tot, kind='component', used=used + ('' if tpl == '4312' else f' ({gname.lower()})'))
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items; skipped (crust only):', skipped)
if __name__ == '__main__': main(*sys.argv[1:])
