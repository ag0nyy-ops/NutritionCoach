"""Rubio's Coastal Grill US: raw/rubios.txt -> csv/rubios.csv. raw is the 'Nutrition Guide' HTML table on
https://rubios.com/nutrition-allergen/ (linked as 'Nutrition & Allergens' from rubios.com; page modified 2026-08-06), copied
cell by cell: 'Menu Item|Serving Size|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Rows with one cell are section headings (an upper-case title, sometimes followed by a note) or drink-size headings.
'~' marks a line break inside a cell. Fixes: 'Add French Fries 1 Serving' had its serving in the name cell; the two
alcohol rows print 'Calories: ...' text (a range is shown as its highest value with the range in the note);
Norwegian Lobster has no values and is skipped."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def clean(s):
    return re.sub(r'\s+', ' ', s.replace('~', ' ').replace('(R)', '').replace('{2120}', '').replace('{f1}', 'ñ')).strip()
def main(src, out):
    rows, index, sec, secnote, drink = [], {}, '', '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|')
        if c[0] == 'Menu Item': continue
        if len(c) == 1:
            h = clean(c[0])
            m = re.match(r'^(Regular|Large|Kids) \((\d+) oz\) No Ice$', h)
            if m: drink = f'{m.group(1).lower()}, {m.group(2)} fl oz, no ice'; continue
            if h == 'Alcoholic Beverages': sec, secnote, drink = 'Alcoholic Beverages', '', ''; continue
            m = re.match(r"^([A-Z0-9&,' ]+?)(?: ([A-Z][a-z].*))?$", h)
            sec = m.group(1).strip().title().replace("'S", "'s").replace('&', '&'); secnote = m.group(2) or ''
            drink = ''
            continue
        assert len(c) == 13, line
        name, serving = clean(c[0]), c[1].strip()
        v = [x.strip() for x in c[2:]]
        note = []
        if name == 'Add French Fries 1 Serving': name, serving = 'Add French Fries', '1 Serving'
        if not any(v): continue
        m = re.match(r'^Calories: ([\d-]+)(?: kcal)?$', v[0])
        if m:
            if '-' in m.group(1): note.append('calories printed as a range: ' + m.group(1)); v[0] = m.group(1).split('-')[-1]
            else: v[0] = m.group(1)
        for pat in (r' (Served on a flour tortilla)$', r' (Includes sides of chips, sour cream and salsa fresca)$', r' (topped with melted cheese)$'):
            mm = re.search(pat, name)
            if mm: name = name[:mm.start()]; note.append(mm.group(1)[0].lower() + mm.group(1)[1:])
        mm = re.match(r'^Family Taco Kit (Lowest|Highest) calorie choices \((.*)\)$', name)
        if mm: name = f'Family Taco Kit ({mm.group(1).lower()} calorie choices)'; note.append(mm.group(2))
        size = ''
        mm = re.match(r'^(.*?)(?: - |, )(Regular|Large|regular|large)(.*)$', name)
        if mm: name, size = (mm.group(1) + mm.group(3)).strip(), mm.group(2).lower()
        mm = re.match(r'^Fish and Chips (\d) piece$', name)
        if mm: name, size = 'Fish and Chips', mm.group(1) + ' piece'
        mm = re.search(r' \((6\.75|8) oz\)$', name)
        own = bool(mm)
        if mm: name = name[:mm.start()]
        name = name.replace('Grilled FIsh', 'Grilled Fish').replace('Beer -Battered', 'Beer-Battered').replace('Pomegrante', 'Pomegranate')
        if re.fullmatch(r'[\d.]+', serving): serving = serving + ' oz'
        serving = serving.replace('1 Serving', '1 serving')
        if drink: serving = (serving.replace(' oz', ' fl oz') + ', kids drink') if own else drink
        if size: serving = size + (', ' + serving if serving else '')
        kind, used = 'item', ''
        if name.endswith('Base, no protein'): kind, used = 'component', 'base: add a protein row'
        elif name.startswith('Add ') and sec in ('Salads & Bowls', 'Shareables'): kind, used = 'component', 'added protein or topping'
        elif name.startswith('Add '): kind, used = 'component', "kids side (add two to a kids meal)"
        elif sec == 'Sauces, Dressings & Salsas': kind, used = 'component', 'sauce, dressing or salsa'
        elif sec == 'Sides' and name in ('Guacamole', 'Sour Cream'): kind, used = 'component', 'side or topping'
        if sec in ('Kids Meals', 'Kids Build Your Own Tacos') and kind == 'item':
            name = ('Kids ' if sec == 'Kids Meals' else 'Kids Build Your Own Tacos: ') + name
            note.append('entree only: add two kids sides; excludes drinks')
        if sec == 'Salads & Bowls' and kind == 'component' and 'Base' in name: note.append('includes dressings and sauces')
        if sec == 'Tacos' and 'flour tortilla' not in ' '.join(note): note.append('on a stone-ground corn tortilla')
        nut = dict(zip(NUT, v))
        key = (name.lower(), serving, tuple(v))
        if key in index:
            continue
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **nut)
        index[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
