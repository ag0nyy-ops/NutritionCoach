"""In-N-Out: raw/innout.txt -> csv/innout.csv.
raw/innout.txt flattens the official data that In-N-Out's nutrition calculator
(in-n-out.com/menu/nutrition-calculator) loads from in-n-out.com/customapi/nutrition-data.
Each line: section|parent|name|size|serving|unit|fl oz|c<default count>[ hidden][ disabled]|
cal|fat cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|protein (amounts, units stripped)."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
SECT = {'burgers': 'Burgers', 'drinks': 'Drinks', 'beverages': 'Hot Drinks & Milk', 'shakes': 'Shakes',
        'ingredients': 'Burger Ingredients', 'extras': 'Extras', 'sides': 'Fries', 'condiments': 'Condiments',
        'addOns': 'Add-Ons', 'cookout': 'Cookout Menu'}
VARIANT = {'With mustard & ketchup instead of spread': 'with mustard & ketchup instead of spread',
           'Protein Style(R) (bun replaced with lettuce)': 'Protein Style(R) (bun replaced with lettuce)'}
BUILD = 'burger builds (Double-Double(R), Cheeseburger, Hamburger)'
def num(v):
    if v == '' or v.startswith('<'): return v
    f = float(v); r = round(f, 4)
    return str(int(r)) if r == int(r) else repr(r)
rows, calc = [], {}
for line in open('raw/innout.txt').read().rstrip('\n').split('\n'):
    if line.startswith('#'): continue
    c = line.split('|'); assert len(c) == 19, line
    sec, parent, name, size, sv, unit, oz, cnt = c[:8]
    vals = [c[8]] + c[10:]
    assert c[9] == '', line   # fat calories are empty throughout
    if sec == 'calculatorBeverages': calc[(name, sv)] = vals; continue
    flags = cnt.split()[1:]; dflt = cnt.split()[0][1:] if cnt else ''
    notes, kind, used, sg = [], 'item', '', ''
    if sec == 'burgers':
        if parent: name = f"{parent}, {VARIANT[name]}"
        serving, sg = '1 burger', sv
    elif sec in ('drinks', 'shakes'):
        serving = f"{size} ({sv} fl oz)"
    elif sec == 'beverages':
        if size == 'Hot Cocoa w/ Marshmallows': name, size = size, 'small'
        serving = f"{size} ({sv} fl oz)"
    elif sec == 'ingredients':
        kind, used = 'component', BUILD
        serving = size.lower()
        if size == 'REGULAR' and sv: sg = sv
        elif sv: notes.append(f"the calculator scales the regular portion ({sv} g) for {size.lower()}; grams for this size not given")
        if dflt and dflt != '0': notes.append(f"calculator's starting build has {dflt}")
        if 'hidden' in flags: notes.append('hidden in the calculator')
        if 'disabled' in flags: notes.append('not selectable in the calculator')
        notes.append('unrounded calculator values')
    elif sec in ('extras', 'addOns'):
        kind, used, serving, sg = 'component', 'extra or add-on on a burger or fries', '1 serving', sv
        if sec == 'extras': notes.append('unrounded calculator values')
    elif sec == 'sides':
        serving, sg = '1 order', sv
        if name == 'Salt': kind, used, serving = 'component', 'salt on fries', '1 serving'; notes.append('unrounded calculator value')
    elif sec == 'condiments':
        kind, used, serving, sg = 'component', 'packet added to an order', '1 packet', sv
    elif sec == 'cookout':
        serving, sg = '1 bag', sv; notes.append('cookout trailer and event menu only')
    if name.endswith('*'): name = name[:-1]; notes.append('marked with * in the official data; the footnote text is not in it')
    if sg == '' and unit == 'g' and sv and sec not in ('ingredients',): sg = sv
    rows.append(dict(zip(COLS, [SECT[sec], name, serving, sg, kind, used, '; '.join(notes)] + [num(v) for v in vals])))
# calculatorBeverages must match beverages
for (n, s), v in calc.items():
    m = [r for r in rows if r['section'] == 'Hot Drinks & Milk' and r['name'] == n]
    assert m and [num(x) for x in v] == [m[0][k] for k in NUT], (n, v)
keys = [(r['section'], r['name'], r['serving']) for r in rows]
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
w = csv.DictWriter(open('csv/innout.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'component' for r in rows))
