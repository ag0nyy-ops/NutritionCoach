"""Bahama Breeze US: raw/bahamabreeze.txt -> csv/bahamabreeze.csv. raw is the official nutrition guide
(media.bahamabreeze.com/images/site/ext/nutrition/Bahama_Breeze_Nutrition_Guide.pdf, 'Effective: May 4, 2026', linked as
'Nutrition Guide PDF' from bahamabreeze.com/nutrition), copied row by row: '# Heading' lines (lower-case ones are notes),
then 'name|cal|fat|sat|trans|sodium|carbs|protein|fiber|cal from fat|chol|sugars' (the PDF's own column order).
A few names contain ' | Vegetarian', so the last 11 cells are the values."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'sodium_mg', 'carb_g', 'protein_g', 'fiber_g', 'cal_from_fat', 'chol_mg', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
CHEESE = {'American', 'Cheddar', 'Swiss', 'Pepper-Jack', 'Goat Cheese'}
def val(x):
    x = x.strip(); m = re.match(r'less than (\d+)', x)
    return '<' + m.group(1) if m else x
def main(src, out):
    rows, seen, sec, secnote = [], {}, '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:].replace('{c9}', 'É')
            if h[0].islower(): secnote = h[0].upper() + h[1:]; continue
            sec = h.title().replace("'S", "'s").replace('(Gs)', '').replace('  ', ' ').replace('Entr\u00c9Es', 'Entrées').replace('Non-Alc', 'Non-Alcoholic').strip() if h.isupper() else h
            secnote = ''; continue
        c = line.split('|'); raw, vals = '|'.join(c[:-11]).strip(), c[-11:]
        nut = dict(zip(PDF, [val(x) for x in vals]))
        name, serving, note, kind, used = raw, '', secnote, 'item', ''
        if ' | Vegetarian' in name: name, note = name.replace(' | Vegetarian', ''), (note + '; ' if note else '') + 'vegetarian'
        gs = name.startswith('GS ')
        if gs: name = name[3:]
        m = re.match(r'(.*) \((Cup|Bowl|Light|Full)\)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*) - (\d+ oz\.|Bottle)$', name)
        if m: name, serving = m.group(1), m.group(2).lower().replace(' oz.', ' oz')
        m = re.match(r'(.*?) \((?:example: [^)]*|[^/]*/example: [^)]*|White Claw)\)$', name)
        if m: name = m.group(1)
        if name.startswith('Regular Beer'): name = 'Regular Beer (under 6% ABV)'
        if name.startswith('High Alcohol Beer'): name = 'High Alcohol Beer (6% ABV and up)'
        if name in CHEESE: kind, used, name = 'component', 'cheese for the Grilled Burger', name + ' (burger cheese)'
        elif sec in ('Sides Choices for Handhelds', 'Side Choices for Combos'): kind, used = 'component', 'side choice for a handheld or combo'
        elif sec == "Kid's Side & Beverage Choices": kind, used = 'component', 'kids meal side or drink'
        elif name == 'Oyster Crackers': kind, used = 'component', 'served with soup'
        elif sec == 'Create A Combo': kind, used, name = 'component', 'Create a Combo piece (side choice not included)', name + ' (combo)'
        if kind == 'component' and note == secnote: note = ''
        if sec == 'Seaside' and name == 'Coconut Shrimp': name = 'Coconut Shrimp (entrée)'
        if gs: name += ' (gluten sensitive)'
        if sec in ('Sides Choices for Handhelds', 'Side Choices for Combos'): sec_out = 'Side Choices'
        else: sec_out = sec
        r = dict(section=sec_out, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        key = (name.lower(), serving)
        if key in seen:
            if all(seen[key][k] == r[k] for k in NUT): continue
            r['name'] += ' (second listing)'
        seen[(r['name'].lower(), serving)] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
