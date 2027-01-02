"""Dave's Hot Chicken US: raw/daveshotchicken.txt -> csv/daveshotchicken.csv. raw is two official PDFs on the chain's own site:
(1) the food chart https://store.daveshotchicken.com/wp-content/uploads/2026/06/DHC-Nutrition-Chart_FOODS.pdf ('Revised 3/16/26'),
which is where 'Allergens & Nutrition' on daveshotchicken.com (https://store.daveshotchicken.com/nutrition-information/) lands;
(2) the drinks chart https://store.daveshotchicken.com/wp-content/uploads/2026/03/DHC26_Nutrition-Information-Sheet_Drinks.pdf
('Revised 3/12/26', same site), after the '## DRINKS PDF' line. Rows were rebuilt from the PDF text layer by column position:
'name|serving|cal|fat_cal|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein' (blank = not printed; the Hot Mozz page prints
no serving size or trans fat). '# ' lines are the charts' headings. '{df}' in the drinks serving column is a text-layer glyph
for 'fl'."""
import csv, re, sys
VAL = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def section(name, head, drinks):
    if drinks: return head
    if name.startswith("Dave's Hot Mozz") or name.startswith('Spice - '): return 'Hot Mozz'
    if re.match(r"(Dave's Bites|10 Saucy Bites|Not Chicken Bites)", name): return 'Bites'
    if name.startswith('Top-Loaded'): return 'Top-Loaded'
    if re.search(r'Sauce|Ranch|Ketchup', name) and not name.startswith('Cheese Sauce') and 'Saucy' not in name: return 'Sauces'
    if name.startswith('Single '): return 'Singles (no sides)'
    return head
def main(src, out):
    rows, seen, head, drinks = [], set(), '', False
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## DRINKS'): drinks = True; continue
        if line.startswith('# '): head = line[2:].rstrip(':').rstrip('*').strip(); continue
        c = line.split('|'); assert len(c) == 13, line
        name, serving = c[0].strip(), c[1].strip().replace('{df}', 'fl')
        name = name.replace('{d5}', "'")
        nut = dict(zip(VAL, [x.strip() for x in c[2:]]))
        nut = {k: v.replace('< 1', '<1') for k, v in nut.items()}
        sec = section(name, head, drinks)
        grams = ''
        if re.fullmatch(r'[\d.]+g', serving): grams, serving = serving[:-1], ''
        note, kind, used = [], 'item', ''
        m = re.match(r'(.*) \((Small|Regular|Large)\)$', name)
        if m: name, size = m.group(1), m.group(2).lower(); serving = f'{size} ({serving})' if serving else size
        m = re.match(r'(.*), (Small|Regular|Large)$', name)
        if m: name, size = m.group(1), m.group(2).lower(); serving = f'{size} ({serving})' if serving else size
        m = re.match(r'(.*) - ([\d.]+ oz)$', name)
        if m: name, serving = m.group(1), m.group(2).replace('.80', '0.80')
        if sec == 'Sides':
            kind, used = 'component', 'combo side or add-on'
        elif sec == 'Sauces':
            kind, used = 'component', 'dipping sauce'
        elif name.startswith('Spice - '):
            kind, used = 'component', 'Hot Mozz spice level (per piece)'
        elif name.startswith('Milkshake Inclusion'):
            kind, used = 'component', 'milkshake mix-in'
        if name in ('Cheese Slice', 'Cheese Sauce'): used = 'add-on'
        if 'select locations' in head.lower() and drinks: note.append('select locations')
        if name == 'Beer, Light USDA data' and nut['cal'] == '200':
            name = 'Beer, Light USDA data (second row)'; note.append("printed as a second 'Beer, Light' row with different values")
        if head.startswith('Soft Drinks'): note.append('cup filled to 100% without ice')
        r = dict(section=sec.replace(' (select locations)', ''), name=name, serving=serving, serving_g=grams, kind=kind, used_in=used, note='; '.join(note), **nut)
        key = tuple(r.values())
        if key in seen: continue
        seen.add(key); rows.append(r)
    hd = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + VAL
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, hd); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
