"""The Cheesecake Factory US: raw/cheesecakefactory.txt -> csv/cheesecakefactory.csv. raw is the Nutritional Guide
(Summer 2026, 'TCF Nutritional Guide Summer 2026.indd', printed '(c)2026 TCF Co. LLC'), served at
thecheesecakefactory.com/nutrition, read row by row from its text layer:
'name|cal|cal_from_fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein|cal_per_serving'. The last column is only
printed for shareable plates ('Serves 2-4'). A handful of rows came out of the text layer with the name and the first
numbers interleaved; FIX holds those rows rebuilt by hand from the same characters, in order.
Region codes in names are kept as printed (HI = Hawaii, PR = Puerto Rico, UT = Utah, NC = North Carolina,
ABQ = Albuquerque, TX & OK = Texas and Oklahoma, Queens/Philly; SUB and MDR are printed without a key)."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIX = {
    'Buffalo (R) -B': 'Buffalo Blasts(R) - Serves 2-4|1670|840|93|25|1.5|190|7080|129|10|11|78|420',
    'Buffalo Chicken S trips': 'Buffalo Chicken Strips - Serves 2-4|1090|430|48|11|0|135|4950|87|7|12|76|270',
    '# Spicy Crispy Chicken San dwich': 'Spicy Crispy Chicken Sandwich - Spicy Buffalo Sauce|1090|590|66|24|0.5|245|2710|62|2|8|62|',
    '# Giant Belgian Waffle with Strawbe': 'Giant Belgian Waffle with Strawberries, Pecans and Chantilly Cream|950|500|56|27|1.5|135|750|108|5|76|8|',
    'Fried Chicken & Waffles Benedict 1670': 'Fried Chicken & Waffles Benedict|1670|1150|128|71|3.5|425|1440|96|3|48|33|',
    'White Chocolate R aspberry': 'White Chocolate Raspberry Truffle(R)|1220|800|89|57|3|365|550|92|1|78|13|',
    'Chocolate Tower Truffle Cake^TM|1770|10001': 'Chocolate Tower Truffle Cake^TM|1770|1000|111|60|2.5|375|970|192|11|143|20|',
    'Certified Organic B lack': 'Certified Organic Black and Herb Teas|0|0|0|0|0|0|10|0|0|0|0|',
    'Baked Brie With Truffle-Honey Butt6e1r0': 'Baked Brie With Truffle-Honey Butter|610|370|41|19|1|65|860|47|1|13|14|',
    'Lunch Miso Salmon|990|4310': 'Lunch Miso Salmon|990||48|24|1.5|195|1260|94|2|25|45|',
}
SPACES = {'Mu shrooms': 'Mushrooms', 'Belg ian': 'Belgian', 'Chicke n': 'Chicken', 'Br ewed': 'Brewed', 'ParmesanTruffle': 'Parmesan Truffle',
          'Non- Alcoholic': 'Non-Alcoholic', 'PIneapple': 'Pineapple', '(Queens/ Philly)': '(Queens/Philly)'}
OMELETTE_ADDS = {'Bacon', 'Ham', 'Cheddar Cheese', 'Jack Cheese', 'Swiss Cheese', 'Fontina Cheese', 'Avocado', 'Roasted Peppers', 'Fresh Mushrooms',
                 'Asparagus', 'Spinach', 'Bell Peppers', 'Fresh Tomato', 'Red Onions', 'Green Onions'}
COMBO_PARTS = {'One-Half Fresh Turkey Sandwich', 'One-Half Chicken-Almond Salad Sandwich', 'Small Green Salad', 'Small Caesar Salad'}
def clean(s):
    s = s.replace('(R)', '').replace('^TM', '').replace('*', '').replace('{e9}', 'é').replace('{f1}', 'ñ')
    for a, b in SPACES.items(): s = s.replace(a, b)
    return re.sub(r'\s+', ' ', s).strip()
def main(src, out):
    raw, sec, sub = [], None, None
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        for k, v in FIX.items():
            if l.startswith(k): l = v
        if l.startswith('## '): continue
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1)
            if fs != '5.3': continue
            h = clean(h)
            if h.startswith('Cup of Soup'): continue
            if re.sub(r'\(.*?\)', '', h).isupper() or h.startswith(('GLAMBURGERS', 'SKINNYLICIOUS', 'GLUTEN FREE', "KIDS'")): sec, sub = h, None
            else: sub = h
            continue
        c = l.split('|'); assert len(c) == 13, l
        nm = clean(c[0]); nm = nm + ' Flatbread' if nm == 'Fresh Basil, Tomato and Cheese' else nm
        raw.append((sec, sub, nm, [x.strip() for x in c[1:]]))
    regular = {(n, tuple(v[:11])) for s, _, n, v in raw if not s.startswith(('LUNCH', 'GLUTEN FREE LUNCH'))}
    rows, seen, at = [], set(), {}
    for s, sub, name, v in raw:
        lunch = s.startswith(('LUNCH', 'GLUTEN FREE LUNCH')) and name not in COMBO_PARTS
        gf = s.startswith('GLUTEN FREE')
        base = re.sub(r'^Lunch ', '', name) if s == 'GLUTEN FREE LUNCH SPECIALS' else name
        kind, used, note, serving = 'item', '', '', '1 serving'
        vals, per = v[:11], v[11]
        m = re.match(r'^(.*?) - Serves (2-4|2)$', base)
        if m:
            base, serving = m.group(1), f'whole plate (serves {m.group(2)})'
            if per: note = f'{per} cal per serving as printed'
        if lunch and (name, tuple(vals)) in regular: continue
        tags = []
        if lunch: tags.append('lunch')
        if gf: tags.append('gluten-free')
        if s in ('GLAMBURGERS', 'GLUTEN FREE GLAMBURGERS') and base in ('French Fries', 'Green Salad', 'Sweet Potato Fries'):
            kind, used = 'component', 'Glamburger side'
        elif s == 'ADDITIONS': kind, used = 'component', 'salad addition'
        elif s.startswith('SALAD DRESSINGS'): kind, used, serving = 'component', 'salad dressing or condiment', '1 tbsp'
        elif s == 'FACTORY CREATE AN OMELETTE' and base in OMELETTE_ADDS: kind, used = 'component', 'Create an Omelette add-in (add to Plain Omelette)'
        elif base in COMBO_PARTS: kind, used = 'component', "Renee's Special, lunch soup and salad or lunch flatbread combo part"
        elif base in ('A La Mode', 'Hot Fudge') and s.startswith('CHEESECAKES'): kind, used = 'component', 'cheesecake topping'
        elif s == 'SELECTED WELL DRINKS' and not base.startswith('Well '): kind, used = 'component', 'well drink mixer'
        if tags and not (gf and (base, tuple(vals)) in seen):
            if gf and (base, tuple(vals)) in {(n, tuple(x[:11])) for ss, _, n, x in raw if not ss.startswith('GLUTEN FREE')}:
                note = (note + '; ' if note else '') + 'also listed as gluten-free'
                tags = [t for t in tags if t != 'gluten-free']
        if gf and (base, tuple(vals)) in seen:
            r0 = at.get((base, tuple(vals)))
            if r0 is not None and 'gluten-free menu' not in r0['note']:
                r0['note'] = (r0['note'] + '; ' if r0['note'] else '') + 'also on the gluten-free menu'
            continue
        nm = base + (f' ({", ".join(tags)})' if tags else '')
        if (nm, tuple(vals)) in seen or (base, tuple(vals)) in seen: continue
        seen.add((nm, tuple(vals))); seen.add((base, tuple(vals)))
        f = lambda i: float(vals[i]) if vals[i] else None
        if f(9) is not None and f(7) is not None and f(9) > f(7): note = (note + '; ' if note else '') + 'sugars printed above carbohydrates; kept as printed'
        if base == 'Lava Flow Punch': note = 'prints the same values as The Well-Mannered Dirty Martini; kept as printed'
        if name == 'Lunch Miso Salmon': note = 'calories from fat printed garbled (4310); left blank'
        S = s
        if S.startswith('GLUTEN FREE '): S = S[len('GLUTEN FREE '):]
        if S.startswith('LUNCH') or S == 'SANDWICHES' and base in COMBO_PARTS: S = 'LUNCH'
        secname = {'GLAMBURGERS': 'Glamburgers', 'SPECIALS CARD': 'Specials: ' + (sub or ''), 'SKINNYLICIOUS COCKTAILS': 'SkinnyLicious Cocktails',
                   'SALAD DRESSINGS & CONDIMENTS (Per Tbl.)': 'Salad Dressings & Condiments', "KIDS' MENU": "Kids' Menu",
                   'FACTORY CREATE AN OMELETTE': 'Create an Omelette', 'LUNCH': 'Lunch'}.get(S)
        if not secname:
            secname = S.title().replace("'S", "'s").replace('Skinnylicious', 'SkinnyLicious').replace(' And ', ' and ').replace('(Hi)', '(HI)')
        at.setdefault((base, tuple(vals)), None)
        rows.append(dict(section=secname, name=nm, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, vals))))
        if at[(base, tuple(vals))] is None: at[(base, tuple(vals))] = rows[-1]
    with open(out, 'w', newline='') as fh:
        w = csv.DictWriter(fh, ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
