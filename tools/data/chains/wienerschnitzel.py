"""Wienerschnitzel US: raw/wienerschnitzel.txt -> csv/wienerschnitzel.csv. raw is the official 'Wienerschnitzel Nutrition
Information, Including Tastee-Freez' guide (wienerschnitzel.com/wp-content/uploads/2026/08/Nutrition-Allergen-Guide-08_01_26.pdf,
'Updated August 1, 2026', linked as 'Download PDF' from wienerschnitzel.com/nutrition-and-allergy-info/), copied row by row:
'# Heading' lines, then 'name|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein' (allergen X columns left out).
The two closing '# Wienerschnitzel attempts... / # season of the year...' lines are the guide's disclaimer and are skipped.
Two spelling slips are evened out: 'Country Breakfast, with' -> 'Country Breakfast with' and '30 oz Coca Cola Zero' ->
'Coca-Cola Zero'. '+' values (Substitute rows) are differences to add to the base item, as the guide prints them."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NA = ' (not available at all locations)'
def main(src, out):
    rows, seen, sec, secnote = [], {}, '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            if h.startswith(('Wienerschnitzel attempts', 'season of the year')): continue
            secnote = 'not available at all locations' if NA in h else ''
            sec = h.replace(NA, '').title().replace('Fan Favs', 'Fan Favs').replace('(1/4 Lb Before Cooking)', '(1/4 lb before cooking)')
            continue
        c = line.split('|'); assert len(c) == 11, line
        name = c[0].strip(); nut = dict(zip(PDF, [x.strip() for x in c[1:]])); nut['cal_from_fat'] = ''
        note = [secnote] if secnote else []
        serving, kind, used = '', 'item', ''
        if NA in name: name = name.replace(NA, ''); note.append('not available at all locations')
        m = re.match(r'(.*) \((without ice)\)$', name)
        if m: name = m.group(1); note.append('without ice')
        m = re.match(r'(\d+ oz) (.*)$', name)
        if m: serving, name = m.group(1), m.group(2)
        m = re.match(r'(.*) \((\d+) (pak|piece)\)( without .*)?$', name)
        if m:
            name, serving = m.group(1), m.group(2) + (' pak' if m.group(3) == 'pak' else ' piece')
            if m.group(4): note.append(m.group(4).strip())
        m = re.match(r'(Fries|Chili Cheese Fries), (Small|Medium|Large|Regular)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'Shake, (Small|Regular) (.*)$', name)
        if m: name, serving = m.group(2) + ' Shake', m.group(1).lower()
        m = re.match(r'(Cone|Sundae|Float|Freezee), (.*)$', name)
        if m: name = m.group(2) + ' ' + m.group(1)
        name = name.replace('Country Breakfast, with', 'Country Breakfast with').replace('Coca Cola Zero', 'Coca-Cola Zero')
        if name == 'Burrito, Chili Cheese Fries': name = 'Chili Cheese Fries Burrito'
        if name.startswith('Dipping Sauce, '):
            name = name[len('Dipping Sauce, '):] + (' Dipping Sauce' if 'Dressing' not in name else '')
            kind, used = 'component', 'dipping sauce for tenders, poppers or corn dogs'
        elif name.startswith('Substitute '):
            m = re.match(r'Substitute (.*) \((in place of .*)\)$', name)
            name = m.group(1) + ' (substitute)'; note.append(m.group(2) + '; values are the change to add to the base hot dog')
            kind, used = 'component', 'hot dog substitution'
        elif sec == 'Fries & Chili Cheese Fries' and name == 'Fries':
            kind, used = 'component', 'side (also sold on its own)'
        elif name == "Hash Brown Po'Taters":
            kind, used = 'component', 'breakfast side (also sold on its own)'
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
