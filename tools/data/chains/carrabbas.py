"""Carrabba's Italian Grill US: raw/carrabbas.txt -> csv/carrabbas.csv. raw is the official nutrition PDF
(CIG_Nutrition_September_2026.pdf, 'Created: September 2026', linked as 'View nutritional menu PDF' from
carrabbas.com/nutrition), copied row by row: '# Section' lines, then
'name|qty measure|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
A few long names wrap onto a second line in the PDF; the text layer put that second line after the row, so it shows
up as a '# ...' line (or, once, glued to the next row's name). JOIN puts them back."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
# row name start -> its wrapped tail, and the '# ...' line that holds it
JOIN = {'Classic Combo (Regional)with calamari, mozzarella &': ('zucchini', 'Classic Combo (Regional) with Calamari, Mozzarella & Zucchini'),
        'Classic Combo Appetizer with Calamari, Brushette': ('Caprese & Mozz Marinara', 'Classic Combo Appetizer with Calamari, Bruschette Caprese & Mozzarella Marinara'),
        'Classic Combo Appetizer, w calamari, mozzarella,': ('mushrooms', 'Classic Combo Appetizer with Calamari, Mozzarella & Mushrooms'),
        'Linguine Positano with Grilled Chicken and Gluten-Free': ('Pasta', 'Linguine Positano with Grilled Chicken and Gluten-Free Pasta'),
        'Calabrian Wings with Gorgonzola Cheese or Ranch': (None, 'Calabrian Wings with Gorgonzola Cheese or Ranch Sauce')}
SUFFIX = {'Lunch': 'lunch', 'Soups & Salads': 'lunch', 'Pizza Combos': 'lunch', 'Wings & Specialty Combos': 'lunch',
          'Pasta Combos': 'lunch combo', 'Half Sandwich & Salad Combos': 'lunch', 'Happy Hour': 'happy hour',
          'Catering: Individually Packaged': 'catering', 'Catering: Perfect Bundles & Party Pans (Small Serves 5 & Large Serves 10)': 'catering',
          'Catering: Drinks': 'catering', 'Dulles Airport': 'Dulles Airport', 'Bistro Sandwich Bundles/ Sandwich Trays (Serves 5)': 'sandwich tray, serves 5',
          'Bistro Boxed Lunches (Serves 1)': 'boxed lunch', 'Delta Catering': 'Delta catering'}
FIXNAME = {'Pasta Salald (Small)': 'Pasta Salad (Small)', 'Sirloin Marsala (Largel)': 'Sirloin Marsala (Large)',
           'Penne Carrabba with Chicken (Small': 'Penne Carrabba with Chicken (Small)', 'Penne Carrabba with Chicken (Large': 'Penne Carrabba with Chicken (Large)',
           'Bruschette Chicken Sandwhich (Small)': 'Bruschette Chicken Sandwich (Small)', 'Bruschette Chicken Sandwhich (Large)': 'Bruschette Chicken Sandwich (Large)',
           'Kids Cheese Ravoli': 'Kids Cheese Ravioli', 'Sparking Wine, Bottle, 750 ml': 'Sparkling Wine, Bottle, 750 ml',
           'Sparking Wine, Glass, 6 ounce': 'Sparkling Wine, Glass, 6 ounce', 'Almalfi Cooler': 'Amalfi Cooler', 'Salmon Capperi (Small)': 'Salmon Caperi (Small)',
           'Salmon Capperi (Large)': 'Salmon Caperi (Large)'}
def main(src, out):
    lines = open(src, encoding='utf-8').read().rstrip('\n').split('\n')
    rows, sec, seen, names, lunch = [], None, set(), set(), False
    skip_next_hash = None
    for line in lines:
        if line.startswith('# '):
            s = line[2:].replace('{e9}', 'é')
            if skip_next_hash and s == skip_next_hash: skip_next_hash = None; continue
            if s == 'Lunch': lunch = True
            elif s in ('Beverages', 'Happy Hour'): lunch = False
            if s.startswith('Catering') or s in ('Happy Hour', 'Dulles Airport', 'Delta Catering'): lunch = False
            sec = s; continue
        c = line.split('|'); assert len(c) == 13, line
        name, meas, v = c[0].strip(), c[1].strip(), c[2:]
        if name.startswith('Sauce Rosemary Garlic'): name = name[len('Sauce '):]
        for start, (tail, full) in JOIN.items():
            if name == start: name = full; skip_next_hash = tail
        name = FIXNAME.get(name, name)
        serving = meas.lower()
        kind, used, low = 'item', '', name.lower()
        if sec == 'Steaks & Chops & Toppings' and low.endswith('topping'): kind, used = 'component', 'steak or chop topping'
        elif sec == 'Pasta Combos' and (low.startswith('add ') or low in ('grilled chicken 4oz', 'grilled shrimp')):
            kind, used = 'component', 'protein add-on for a lunch pasta combo'; name = re.sub(r'^Add ', '', name)
        elif sec == 'Soups & Salads' and low in ('grilled chicken 4oz', 'chicken tenders', 'grilled shrimp'):
            kind, used = 'component', 'protein add-on for a lunch salad'
        if sec == 'Sides' and not lunch: kind, used = 'component', 'side for an entrée (also sold on its own)'
        sub = SUFFIX.get(sec) if (lunch or sec in SUFFIX and sec not in ('Lunch',)) else None
        if lunch and sec == 'Sides': sub = 'lunch side'
        if sub and sub.lower() not in low: name += f' ({sub})'
        if sec == "Kid's" and not low.startswith('kids'): name += ' (kids)'
        note = 'regional' if 'regional' in low else ''
        key = (name.lower(), serving, tuple(v))
        if key in seen: continue
        seen.add(key)
        if name.lower() in names: name += ' (second listing)'
        names.add(name.lower())
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
