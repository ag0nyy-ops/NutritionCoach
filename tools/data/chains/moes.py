"""Moe's Southwest Grill: raw/moes.txt -> csv/moes.csv.
raw/moes.txt is the official 2026 Nutrition Chart PDF (MOES_1906368_Nutrition_Chart_2026_R4) read glyph by glyph:
'page|T|y|text', 'page|H|...' (column header), 'page|R|y|name|10 cells'. Cells: cal, fat, sat fat, trans fat,
chol, sodium, carbs, fiber, sugars, protein. A name that wraps continues on the next T line about 8 pt lower."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','note'] + NUT
ENTRIES, sec, last = [], None, None
for line in open('raw/moes.txt').read().rstrip('\n').split('\n'):
    c = line.split('|')
    if c[1] == 'H': continue
    y = float(c[2])
    if c[1] == 'T':
        t = c[3]
        if last is not None and last['page'] == c[0] and 7 < last['y'] - y < 9.5:
            last['name'] += ' ' + t; last['y'] = y; continue
        if t.isupper() and len(t) < 40: sec = t.title(); last = None
        continue
    name, cells = c[3], c[4:]
    if not name or name.startswith('PROTEINS S') or cells[0].startswith('('): continue
    last = dict(page=c[0], y=y, sec=sec, name=name, cells=cells); ENTRIES.append(last)
PORTION = {'Small': 'Small (tacos, kids meal)', 'Medium': 'Medium (burrito, bowl, salad, nachos, quesadilla, stack)',
           'Double': 'Double (double protein items)', 'Large': 'Large'}
rows = []
for e in ENTRIES:
    sec, n = e['sec'], e['name'].replace('  ', ' ')
    sec = {'Fresh Ingredients': 'Fresh Ingredients', 'Guac': 'Guac', 'Queso': 'Queso'}.get(sec, sec)
    notes, name, serving, kind = [], n, '', 'component'
    m = re.match(r'^(Pinto Beans|Black Beans) Jr\. Ingredient portion/taco fresh free modifier$', n)
    if m: name, serving = m.group(1), 'Jr. ingredient portion (taco, fresh free modifier)'
    elif re.match(r'^(Pinto Beans|Black Beans), Ingredient (portion )?for Burrito,', n):
        name = n.split(',')[0]; serving = 'Ingredient portion (burrito, bowl, nacho, quesadilla, stack)'
    elif ', ' in n and sec not in ('Fresh Ingredients',):
        name, serving = n.split(', ', 1)
        if sec == 'Proteins':
            serving = PORTION[serving.split(' ')[0]]
            if n.startswith('Tofu, Large'): notes.append('the chart labels the third tofu size Large where other proteins say Double')
    if sec == 'Fresh Ingredients' and n in ('Chocolate Chunk Cookie',): kind = 'item'
    if sec == 'Drinks': kind = 'item'; serving = serving + ' cup'; notes.append('fountain cup size; ounces not printed')
    if sec == 'Fresh Ingredients' and kind == 'component':
        notes.append('one ingredient portion as added to an entree; the chart prints no weight')
    if sec in ('Tortilla Chips', 'Queso', 'Guac') or (sec in ('Pinto Beans','Black Beans') and serving in ('Cup','Bowl')):
        if serving in ('Side', 'Cup', 'Bowl'): kind = 'item'
    d = dict.fromkeys(COLS, ''); d.update(section=sec, name=name, serving=serving, kind=kind, note='; '.join(notes))
    d.update(zip(NUT, e['cells'][:10])); rows.append(d)
w = csv.DictWriter(open('csv/moes.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows))
