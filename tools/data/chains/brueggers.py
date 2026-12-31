"""Bruegger's Bagels US: raw/brueggers.txt -> csv/brueggers.csv. raw is the official 2026 nutrition guide
(brueggers.com/wp-content/uploads/2026/06/Breuggers-Bagels-Nutritional-Guide-2026.pdf, 11 pages, linked as 'Nutrition' in the
footer of https://www.brueggers.com/), read from the text layer by position (ingredient text and the vertical header dropped):
'name|serving oz|serving g|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|added sugars|protein|caffeine mg|allergens'.
'<page># text' lines are headings. A name too long for one line is printed above and below its value row; those rows have
an empty name and are joined from the heading lines around them. 'See label' rows have no values and are skipped.
Text-layer fix: the Cold Brew, Classic caffeine cells ran into the ingredient text ('139 Ice, Cold Brew ...')."""
import csv, re, sys
SRC = ['oz', 'g', 'cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g', 'caffeine_mg']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g', 'caffeine_mg']
CONT = {'2026', 'Summer 2026', 'Transitioning Summer 2026', 'Parmesan Transitioning Summer 2026', 'Parmesan', 'Everything', 'NORTHERN CONNECTICUT'}
SECS = {'Limited Time Offerings': 'Limited Time', 'BAGELS': 'Bagels', 'BREADS & WRAPS': 'Breads & Wraps', 'COFFEE & BLENDED & ESPRESSO': 'Coffee & Espresso',
        'Cold Brew': 'Cold Brew', 'Flavored Iced Coffee': 'Flavored Iced Coffee', 'Refreshers': 'Refreshers', 'OTHER BEVERAGES': 'Other Beverages',
        'CREAM': 'Syrups, Soy Milk & Whipped Cream', 'CREAM CHEESE': 'Cream Cheese', 'BREAKFAST SANDWICHES': 'Breakfast Sandwiches',
        'DELI SANDWICHES': 'Deli Sandwiches', 'SIGNATURE & BAGEL SANDWICHES': 'Signature & Bagel Sandwiches', 'COOKIES AND POPS': 'Cookies & Pops',
        'MUFFINS': 'Muffins', 'OTHER SIDES': 'Other Sides', 'CHEESE': 'Cheese', 'CONDIMENTS': 'Condiments', 'EGGS & EGG PATTIES': 'Eggs',
        'MEAT': 'Meat', 'VEGETABLES & FRUIT': 'Vegetables & Fruit'}
COMP = {'Syrups, Soy Milk & Whipped Cream': 'coffee add-in', 'Cream Cheese': 'bagel spread', 'Cheese': 'sandwich ingredient', 'Condiments': 'sandwich or bagel condiment',
        'Eggs': 'sandwich ingredient', 'Meat': 'sandwich ingredient', 'Vegetables & Fruit': 'sandwich ingredient'}
DRINK = ('Coffee & Espresso', 'Cold Brew', 'Flavored Iced Coffee', 'Refreshers', 'Other Beverages')
def main(src, out):
    L = open(src, encoding='utf-8').read().rstrip('\n').split('\n')
    rows, sec, lto = [], '', ''
    for i, line in enumerate(L):
        m = re.match(r'^\d+# (.*)$', line)
        if m:
            h = m.group(1)
            if h in CONT: continue
            mm = re.match(r'^Limited Time Offerings Startings ([\d.]+)$', h)
            if mm: sec, lto = 'Limited Time', 'limited time from ' + mm.group(1); continue
            key = h.split(' VALUES LISTED')[0]
            if key in SECS: sec, lto = SECS[key], ''
            continue
        c = line.split('|'); assert len(c) == 16, line
        name = c[0].strip()
        if not name:
            if not c[1].strip():   # allergen-only continuation row (Peanut Butter)
                continue
            prev = re.match(r'^\d+# (.*)$', L[i - 1]).group(1); nxt = re.match(r'^\d+# (.*)$', L[i + 1])
            name = prev + (' ' + nxt.group(1) if nxt and nxt.group(1) in CONT else '')
        if 'See label' in name: continue
        v = [x.strip() for x in c[1:15]]
        v[13] = re.sub(r'^(\d+) .*$', r'\1', v[13])
        nut = dict(zip(SRC, v)); nut['cal_from_fat'] = ''
        note = []
        if lto: note.append(lto)
        m = re.search(r'\s*Transitioning Summer 2026$', name)
        if m: name = name[:m.start()] + ' (summer 2026 recipe)'; note.append('new recipe transitioning in summer 2026')
        name = re.sub(r'^lunch ', 'Lunch ', name).replace('vanilla Cold Brew', 'Vanilla Cold Brew').replace('{e9}', 'é')
        m = re.search(r'\s*\((select markets|Select Markets)\)', name)
        if m: name = name[:m.start()] + name[m.end():]; note.append('select markets')
        m = re.match(r'^(Blueberry \(Bake N Joy\)) (BOSTON, VERMONT, NORTHERN CONNECTICUT)$', name)
        if m: name = 'Blueberry Muffin (Bake N Joy)'; note.append('Boston, Vermont and northern Connecticut')
        if name == 'Blueberry (Main Street Gourmet)': name = 'Blueberry Muffin (Main Street Gourmet)'
        if sec == 'Bagels' and not name.endswith(('Bagel', 'Bites (3)')): name += ' Bagel'
        if sec == 'Bagels': note.append('full-size bagel; skinny bagels are about 2/3 of these values')
        if sec == 'Cream Cheese': name += ' Cream Cheese'
        if sec in ('Breakfast Sandwiches', 'Deli Sandwiches', 'Signature & Bagel Sandwiches'): note.append('built with the components shown on the menu board')
        unit = 'fl oz' if sec in DRINK else 'oz'
        serving = f"{nut['oz']} {unit} ({nut['g']} g)"
        kind, used = 'item', ''
        if sec in COMP: kind, used = 'component', COMP[sec]
        if name == 'Pumpkin Cream Cheese': kind, used = 'component', 'bagel spread'
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
