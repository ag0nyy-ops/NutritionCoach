"""Waffle House: turn the positioned text of the Aug 27 2026 Nutritionals & Allergens PDF into the chain CSV.
Each line of raw/wafflehouse.txt is page|y|x:text~x:text...  Names sit left of x=330, the ten nutrient
columns to the right (Cal, Fat, Sat Fat, Trans Fat, Cholesterol, Sodium, Carbs, Fiber, Sugars, Protein),
then the allergen text. Where the PDF's text layer ran the last numbers into the allergen words
("15Egg, M8ilk") the leading digits are the next value and the digits inside the words are the one after."""
import csv, re, sys

COLS = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
HEAD = ['section', 'name', 'serving', 'kind', 'used_in', 'note', 'cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g',
        'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
# text-layer overlaps: a group label ("Includes:", "Plus your choice of:", "Toppings:", "Add-ons:", "Meat:")
# printed on top of the first name of its group
GARBLE = [(r'^IncluCdleass:sic Waffle', 'Classic Waffle', 'includes'),
          (r'^IncluLdaersg:e Hashbrowns', 'Large Hashbrowns', 'includes'),
          (r'^Includes: ?', '', 'includes'),
          (r'^Plus your cRhaoiiscien oTfo:ast', 'Raisin Toast', 'choice'),
          (r'^Plus your cGhroiitcse of:', 'Grits', 'choice'),
          (r'^Plus your cBhaociocne -o f3: Slices', 'Bacon - 3 Slices', 'choice'),
          (r"^Plus your cKhiodi'cse Boafc:on", "Kid's Bacon", 'choice'),
          (r'^ToppiCnhgoscolate Chips', 'Chocolate Chips', 'topping'),
          (r'^ToppiHnigcskory Smoked Ham', 'Hickory Smoked Ham', 'topping'),
          (r'^Waffle HRoeugsuel ar', 'Regular', ''),
          (r'^HashbrowLnasr:ge', 'Large', ''),
          (r'^Add-oAnmse:rican Cheese', 'American Cheese', 'addon'),
          (r'^MeatBsa:con', 'Bacon', 'meat')]
# names whose last letters ran into the calorie (and fat) column
MERGED = {'Country Ham & Eggs: Country Ham and 2 Eggs - Scramble3d70': ('Country Ham & Eggs: Country Ham and 2 Eggs - Scrambled', ['370']),
          'Chicken & Eggs: Grilled Chicken and 2 Eggs - Scramble3d10': ('Chicken & Eggs: Grilled Chicken and 2 Eggs - Scrambled', ['310']),
          'Cheesesteak Omelet Breakfast: 2 Egg Cheesesteak Omele4t10': ('Cheesesteak Omelet Breakfast: 2 Egg Cheesesteak Omelet', ['410']),
          "Kid's 1 Egg Breakfast with Bacon or Sausage: 1 Egg Scr9a0mble7d": ("Kid's 1 Egg Breakfast with Bacon or Sausage: 1 Egg Scrambled", ['90', '7'])}
# one row where two columns ran together: Sprite carbs 42 and fiber 0 printed as "420"
ROWFIX = {('Sprite(R)', '420'): ['42', '0']}
TOAST = ('White Toast', 'Wheat Toast', 'Raisin Toast', 'Grilled Biscuit', 'Texas Toast')
SIDE = ('Grits', 'Hashbrowns', 'Regular Hashbrowns', 'Sliced Tomatoes')
MEAT = ('Bacon', 'Sausage', 'Chicken Sausage', 'City Ham', 'Country Ham', "Kid's Bacon", "Kid's Sausage", "Kid's Chicken Sausage")
SECNAME = {'BREAKFAST ALL-STAR SPECIAL^TM': 'All-Star Special', 'BREAKFAST HASHBROWN BOWLS': 'Breakfast Hashbrown Bowls',
           'EGG BREAKFASTS': 'Egg Breakfasts', 'EGG BREAKFASTS CONTINUED': 'Egg Breakfasts', 'LUNCH/DINNER HASHBROWN BOWLS': 'Lunch & Dinner Hashbrown Bowls',
           'CLASSIC DINNERS': 'Classic Dinners', 'USDA CHOICE STEAK DINNERS': 'USDA Choice Steak Dinners',
           "REGULAR BERT'S CHILI^TM": "Bert's Chili", '100% Angus Beef Hamburgers': 'Angus Hamburgers',
           'Toddle House{a9} Omelet Breakfasts': 'Toddle House Omelet Breakfasts', 'Toddle House{a9} Omelet Breakfasts Continued': 'Toddle House Omelet Breakfasts'}
QTY = re.compile(r'^(.*?)\s*(?:-\s*|\()((?:\d[\d./]*|one)[- ]?(?:-?oz|slices?|patty|patties|orders?|breast|serving|bacon slices)\b.*?)\)?$', re.I)

def tidy(s):
    s = s.replace('{e9}', 'é').replace('^TM', '').replace('(R)', '').replace('( 1)', '(1)')
    return re.sub(r'\s+', ' ', s).strip()

def values(segs):
    out = []
    for t in segs:
        if re.fullmatch(r'\d+', t): out.append(t); continue
        m = re.match(r'^(\d+)', t)
        if m: out.append(m.group(1)); t = t[m.end():]
        d = ''.join(re.findall(r'\d', t))
        if d: out.append(d)
    return out

def parse(path):
    lines = []
    for raw in open(path, encoding='utf-8'):
        p, y, rest = raw.rstrip('\n').split('|', 2)
        segs = [(int(s.split(':', 1)[0]), s.split(':', 1)[1]) for s in rest.split('~')]
        lines.append((int(p), int(y), segs))
    return lines

def main(src, out):
    rows, sec, plate, label, pending, note_next = [], None, None, '', None, ''
    comps = {}  # (group, name) -> row index, for deduping repeated choices
    def emit(section, name, serving, kind, used, note, vals):
        rows.append(dict(section=section, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(COLS, vals))))
    def split_qty(n):
        m = QTY.match(n)
        if m and m.group(1): return m.group(1).strip(' -'), m.group(2).replace('-oz', ' oz').replace('1.5 oz', '1.5 oz').strip()
        return n, '1 serving'
    def comp(group_sec, used, name, vals, where=None):
        nm, serv = split_qty(name)
        serv = serv.lower()
        if serv.count('(') > serv.count(')'): serv += ')'
        if nm == 'Regular Hashbrowns': nm = 'Hashbrowns'
        if group_sec == 'Grilled Biscuits' and nm == 'American Cheese': nm = f'American Cheese ({serv})'
        key = (group_sec, nm)
        if key in comps:
            r = rows[comps[key]]
            if [r[c] for c in COLS] == vals:
                if used not in r['used_in'].split('; '): r['used_in'] += '; ' + used
                return
            for (gs, n2), i in comps.items():
                r = rows[i]
                if gs == group_sec and n2.startswith(nm + ' (alternate') and [r[c] for c in COLS] == vals:
                    if used not in r['used_in'].split('; '): r['used_in'] += '; ' + used
                    return
            nm = f'{nm} (alternate listing)'
            key = (group_sec, nm)
        comps[key] = len(rows)
        emit(group_sec, nm, serv, 'component', used, '', vals)
    for p, y, segs in parse(src):
        texts = [t for x, t in segs]
        if texts[0] in ('Name', '(g)') or texts[0].startswith('Updated'): continue
        if segs[0][0] >= 330 and not re.fullmatch(r'\d+', texts[0]):
            sec = SECNAME.get(texts[0], tidy(texts[0])); plate = None; label = ''; continue
        nameparts = [(x, t) for x, t in segs if x < 330 and not re.fullmatch(r'\d+', t)]
        valsegs = [t for x, t in segs if x >= 330 or re.fullmatch(r'\d+', t)]
        if not nameparts:  # values for a name wrapped onto the line above
            vals = values(valsegs)
            if pending: pending[2] = vals; pending[0] = 52; handle = pending; pending = None
            else: continue
        else:
            if pending: hdr[0] = tidy(pending[1]); pending = None
            x0 = nameparts[0][0]
            name = ' '.join(t for x, t in nameparts if t != ':')
            name = name.replace('Add- Ons:', '').strip()
            if name in ('Add-', 'Ons:'): label = 'addon'; continue
            if name == 'Plus your choice of:': continue
            g = ''
            for pat, rep, lab in GARBLE:
                if re.match(pat, name): name = re.sub(pat, rep, name).strip(); g = lab; break
            pre = []
            if name in MERGED: name, pre = MERGED[name]
            vals = pre + values(valsegs)
            for (nm, bad), good in ROWFIX.items():
                if name == nm and bad in vals: i = vals.index(bad); vals[i:i + 1] = good
            if name.startswith('Country Ham Biscuits are served'): note_next = 'served as 2 biscuits'; continue
            if not vals:
                pending = [x0, name, None, g]
                continue
            handle = [x0, name, vals, g]
        x0, name, vals, g = handle
        if len(vals) != 10: raise SystemExit(f'p{p} y{y} {name}: {len(vals)} values {vals}')
        name = tidy(name)
        if g == 'meat': label = 'meat'
        if g == 'addon': label = 'addon'
        if name.startswith('Sautéed Onions') and label == 'meat': label = 'addon'
        if x0 <= 55 and not name.startswith('Add '):
            # a dish line (main column); a plate header with no values was stored as pending and joins here
            base = name
            if hdr[0]:
                base = f'{hdr[0]}: {name}'; hdr[0] = None
            plate = base.split(':')[0]
            label = ''
            nm, serv = (base, '1 serving')
            note = note_next; note_next = ''
            if sec in ('Breakfast Sides', 'Grilled Biscuits', 'Breakfast Sandwiches and Melts', 'Texas Melts', 'Sandwiches'):
                nm, serv = split_qty(base)
                unit = 'biscuit' if 'Biscuit' in nm else 'melt' if 'Melt' in nm else 'sandwich' if 'Sandwich' in nm else ''
                if serv.count('(') > serv.count(')'): serv += ')'
                if unit and serv != '1 serving': serv = f'1 {unit} ({serv})'
                elif unit: serv = f'1 {unit}'
                m = re.match(r'^(.*Biscuits?) \((\d)\)$', nm)
                if m: nm, serv = m.group(1), f'{m.group(2)} biscuit' + ('s' if m.group(2) != '1' else '')
                if nm == 'Biscuit & Sausage Gravy': serv = '1 biscuit with 3 oz gravy'
            if sec == 'Angus Hamburgers' and base in ('Angus Patty', 'Bun'):
                comp('Angus Hamburgers', 'burger part', base, vals); continue
            if sec == 'Beverages' and 'Milk' in base: serv = 'regular' if base.startswith('Regular') else 'large'
            plates = ('All-Star Special', 'Egg Breakfasts', 'Toddle House Omelet Breakfasts', 'Kids Meals', 'Classic Dinners', 'USDA Choice Steak Dinners')
            if sec in plates:
                note = (note + '; ' if note else '') + 'the plate\'s main part only: add the toast or biscuit and the side you pick'
                if sec == 'All-Star Special':
                    nm = 'All-Star Special: 2 Eggs - Scrambled'; plate = 'All-Star Special'
                    note = 'the eggs only: add the included Classic Waffle, the toast or biscuit, the side and the meat you pick'
            if 'Hashbrown Bowl' in base or 'Grits Bowl' in base:
                note = 'whole bowl' if 'Hashbrown' in base else ''; serv = '1 bowl'
            emit(sec, nm, serv, 'item', '', note, vals)
            continue
        if name.startswith('Add '):
            comp(sec, 'add-on', name[4:], vals); continue
        if sec == 'Hashbrowns and Toppings':
            if name in ('Regular', 'Large - 2 orders', 'Triple - 3 orders'):
                nm = 'Hashbrowns - ' + name; n2, serv = split_qty(nm)
                emit(sec, n2 if serv != '1 serving' else nm, serv if serv != '1 serving' else '1 order', 'item', '', '', vals)
            else:
                comp(sec, 'hashbrown topping', name, vals)
            continue
        if sec == 'Waffles':
            comp(sec, 'waffle topping', name, vals); continue
        if sec == 'Grilled Biscuits':
            comp(sec, 'biscuit add-on', name, vals); continue
        # plate parts
        short = split_qty(name)[0]
        if g == 'includes' or (sec and 'Hashbrown Bowls' in sec):
            if g == 'includes' or sec.endswith('Bowls'):
                comp(sec, f'included in {plate} (already counted in its total)' if 'Bowl' in (plate or '') else f'included with {plate}', name, vals)
                continue
        if label in ('meat', 'addon') and sec == 'Toddle House Omelet Breakfasts':
            comp('Omelet Fillings', 'omelet meat' if label == 'meat' else 'omelet add-on', name, vals); continue
        if short in TOAST: grp = 'choice of toast or biscuit'
        elif short in SIDE: grp = 'choice of grits, hashbrowns or sliced tomatoes'
        elif short in MEAT: grp = 'choice of meat'
        else: raise SystemExit(f'unsorted part p{p} y{y} {sec} {name}')
        comp('Plate Choices', f'{grp} ({sec})', name, vals, where=sec)
    for r in rows:
        c, fat = int(r['cal']), int(r['fat_g'])
        if fat * 9 > c * 1.15 + 10:
            r['note'] = (r['note'] + '; ' if r['note'] else '') + f'total fat printed as {fat} g, which cannot fit {c} calories; left blank'
            r['fat_g'] = ''
        if int(r['sat_fat_g']) > fat: r['note'] = (r['note'] + '; ' if r['note'] else '') + 'saturated fat printed above total fat; kept as printed'
        if int(r['sugar_g']) > int(r['carb_g']): r['note'] = (r['note'] + '; ' if r['note'] else '') + 'sugars printed above carbohydrates; kept as printed'
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, HEAD); w.writeheader()
        for r in rows: w.writerow({k: r.get(k, '') for k in HEAD})
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')

hdr = [None]
if __name__ == '__main__': main(*sys.argv[1:])
