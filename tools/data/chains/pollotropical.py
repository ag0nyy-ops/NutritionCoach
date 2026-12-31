"""Pollo Tropical US: raw/pollotropical.txt -> csv/pollotropical.csv. raw is the HTML nutrition tables on
https://www.pollotropical.com/nutrition (linked as 'Nutrition' from pollotropical.com; page description says updated as of
February 1, 2026), copied cell by cell:
'Item|Serv (oz)|Cal|Fat|Sat|Trans|Chol|Sodium|Carbs|Fiber|Sugars|Protein|Allergens|Veg/Vegan' under '## <table heading>'.
Each table's own header row is skipped. Allergen letters stay in raw; V = vegetarian, V* = vegan goes to the note.
A trailing '(Regular)', '(Large)', '(Cup)', '(Family)' etc. moves to serving with the printed ounces."""
import csv, re, sys
SRC = ['oz', 'cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def title(h):
    h = h.replace('(R)', '').replace('TROPICHOP', 'TropiChop')
    return ' '.join(w if w in ('/', '-', '&') or w == 'TropiChop' else w.capitalize() if not w.startswith('(') else '(' + w[1:].capitalize() for w in h.split(' ')).replace('Bowl - TropiChop', 'Bowl: TropiChop')
def main(src, out):
    rows, sec = [], ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '): sec = title(line[3:]); continue
        c = line.split('|'); assert len(c) == 14, line
        if c[0] == 'Item': continue
        name = c[0].replace('{bc}', '1/4').replace('{bd}', '1/2').strip()
        v = [x.strip() for x in c[1:12]]
        nut = dict(zip(SRC, v)); nut['cal_from_fat'] = ''
        serving, note = '', []
        m = re.match(r'^(.*?) \((Regular|Large|Small|Cup|Bowl|Individual|Platter|Family|box)\)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        unit = 'fl oz' if sec.startswith('Drinks') else 'oz'
        serving = (serving + ', ' if serving else '') + nut['oz'] + ' ' + unit
        if c[13] == 'V*': note.append('vegan')
        elif c[13] == 'V': note.append('vegetarian')
        m = re.match(r'^(.*?) - add protein choice$', name)
        if m: name = m.group(1); note.insert(0, 'add a protein choice')
        m = re.match(r'^(.*?) - Family Add On$', name)
        if m: name = m.group(1)
        name = name.replace(' - ice', '')
        if sec == 'Drinks (With Ice)': note.insert(0, 'with ice')
        if sec == 'Drinks (No Ice)': note.insert(0, 'no ice')
        kind, used = 'item', ''
        if sec.startswith('Build Your TropiChop'): kind, used = 'component', 'TropiChop bowl: pick a base, a meat and toppings'
        elif sec == 'Salsa / Condiments': kind, used = 'component', 'salsa, sauce or condiment'
        elif sec == 'Family Meat Add Ons': kind, used = 'component', 'family meal add-on'
        elif name == 'Grilled Chicken for Caesar Salad': kind, used = 'component', 'protein for the Caesar salad'
        if sec == 'Kids Meals': name = 'Kids ' + name
        if sec == 'Kids Bowls': name = 'Kids Bowl: ' + name
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
