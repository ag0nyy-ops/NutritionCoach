"""Checkers & Rally's US: raw/checkers.txt -> csv/checkers.csv. raw is the official 'Nutritional & Allergen Information'
guide (3 pages, (c)2026, code 20260284-01-MISC), linked as 'NUTRITIONAL INFO' from checkersandrallys.com (the PDF is hosted on
media-platform.cdn4dd.com, the chain's online-ordering asset host), copied row by row: '# Heading' lines, then
'name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein' (allergen X columns left out). The first five
lines (allergen disclaimer and a column-header fragment 'Product|c|(|a|g|g|)' from the rotated header text) and the closing
trademark lines are skipped. One text-layer slip is fixed: Classic Clucker (Grilled) sat fat '1..5' -> 1.5."""
import csv, re, sys
PDF = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = PDF
def clean(n): return re.sub(r'\s+', ' ', n.replace('(R)', '').replace('^TM', '')).strip()
def main(src, out):
    rows, seen, sec = [], {}, ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            if h.isupper() or h.startswith(('DESSERTS', 'SLUSHIES')): sec = h.title().replace('& ', '& ')
            continue
        c = line.split('|')
        if c[0] == 'Product': continue
        assert len(c) == 12, line
        name = clean(c[0]); vals = [v.strip().replace(' - ', '-') for v in c[1:]]
        note, serving, kind, used = [], '', 'item', ''
        if vals[3] == '1..5': vals[3] = '1.5'; note.append("sat fat printed as '1..5', read as 1.5")
        if vals[1] == '878.11': note.append("fat calories printed as 878.11")
        if name.startswith('Flava Max 1/2lb Chicken Bites (Creamy') and vals[2] == '177': note.append('fat printed as 177 g (fat calories 1055 suggest about 117 g); kept as printed')
        m = re.match(r'(.*), (\d+) FO(?:--(.*))?$', name) or re.match(r'(.*), (1)FO--(.*)$', name)
        if m:
            name, serving = m.group(1), m.group(2) + ' fl oz'
            if m.group(3): used = m.group(3)
        m = re.match(r'(.*), 1 each PC$', name)
        if m: name, serving = m.group(1), '1 portion cup'
        m = re.match(r'(.*) (Value|Small|Medium|Large) (\d+)$', name)
        if m and sec == 'Ice Cold Drinks': name, serving = m.group(1), m.group(2).lower() + ' ' + m.group(3) + ' oz'
        m = re.match(r'(.*) FCB (\d+ oz)$', name)
        if m: name, serving = m.group(1), m.group(2)
        m = re.match(r'(.*) - (Small|Medium|Large|Fry Lover\'s XL)$', name)
        if m: name, serving = m.group(1), m.group(2) if m.group(2).startswith('Fry') else m.group(2).lower()
        m = re.match(r'(.*)-(Reg|Lg)$', name)
        if m: name, serving = m.group(1), {'Reg': 'regular', 'Lg': 'large'}[m.group(2)]
        m = re.match(r'(.*) (\d+) ?PC$', name)
        if m: name, serving = m.group(1), m.group(2) + ' piece'
        m = re.match(r'(\d+) ?(?:PC|pc) (.*)$', name)
        if m: name, serving = m.group(2), m.group(1) + ' piece'
        m = re.match(r'Milkshake - (.*)$', name)
        if m: name = m.group(1) + ' Milkshake'
        if name == 'Bacon, 2 Slices': name, serving = 'Bacon', '2 slices'
        if name == 'Apple Pie, 1': name, serving = 'Apple Pie', '1 pie'
        if name == 'Beef Tacos (2)': name, serving = 'Beef Tacos', '2 tacos'
        if name.startswith('Monsterella Stix, 6 pc.'): name, serving, note = 'Monsterella Stix with Marinara', '6 piece', note + ['with 1 portion cup marinara']
        if name == 'Kids Meal Beverage Options': note.append('range across the kids drink choices, as printed')
        if sec == 'Sauces & Dressings':
            kind = 'component'; used = used or 'dipping sauce'
        elif name in ('Bacon', 'Cheese Sauce', 'Chili', 'Grilled Onions'): kind, used = 'component', 'add-on topping'
        elif name in ('Fries', 'Value Fries'): kind, used = 'component', 'side (also sold on its own)'
        elif name in ('Fudge Sundae Topping', 'Cake Cone'): kind, used = 'component', 'soft serve add-on'
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **dict(zip(PDF, vals)))
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
