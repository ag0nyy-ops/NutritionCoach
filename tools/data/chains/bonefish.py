"""Bonefish Grill US: raw/bonefish.txt -> csv/bonefish.csv. raw is the official nutrition PDF
(BonefishGrillNutritionNovember2026.pdf, 'Created: November 2026', linked as 'Bonefish Grill Nutrition' from
bonefishgrill.com/nutrition-information), copied row by row: '# Section' lines, then
'name|qty measure|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. '--' is left blank.
The PDF runs dinner, then LUNCH, then Catering Menu, then Airport; rows after each of those headings carry it in brackets."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIXNAME = {'Paper Plane Cocktai': 'Paper Plane Cocktail', 'Sparking Wine, Glass, 6 ounce': 'Sparkling Wine, Glass, 6 ounce',
           'Sparking Wine, Bottle, 750 ml': 'Sparkling Wine, Bottle, 750 ml', 'Fried Unicorn Sandwich Serve 5': 'Fried Unicorn Fish Sandwich Serves 5',
           'Steak Tacos Serve 5': 'Steak Tacos Serves 5', 'House Salad: Entrée Salad with Shrimp and Citrus Herb': 'House Entrée Salad with Shrimp and Citrus Herb Vinaigrette',
           'Vinaigrette Caesar Salad with Wood Grilled Chicken and Dressing': 'Caesar Salad with Wood Grilled Chicken and Dressing'}
SAUCES = {'Lemon Butter', 'Pan Asian Sauce', 'Mango Salsa', 'Chimichurri Sauce', 'Lemon Caper Butter Sauce', 'Marsala Sauce', 'Bourbon Glaze'}
def main(src, out):
    rows, sec, menu, seen, names = [], None, '', set(), set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            s = line[2:].replace('{e9}', 'é')
            if s == 'LUNCH': menu = 'lunch'; continue
            if s == 'Catering Menu': menu = 'catering'; continue
            if s == 'Airport': menu = 'airport'; continue
            if s == 'Serves 5': continue
            sec = s.title() if s.isupper() else s; continue
        c = line.split('|'); assert len(c) == 13, line
        name = c[0].replace('{e9}', 'é').strip(); name = FIXNAME.get(name, name)
        serving, v = c[1].strip().lower(), ['' if x == '--' else x for x in c[2:]]
        kind, used, low = 'item', '', name.lower()
        if sec in ('Signature Sides', 'Premium Sides', 'Pick Your Sides'): kind, used = 'component', 'side for an entrée (also sold on its own)'
        elif name in SAUCES and menu != 'catering': kind, used = 'component', 'sauce or topping for a grilled fish or meat'
        elif sec == 'Add to Any Entrée' or re.match(r'add[- ]?on', low):
            kind, used = 'component', 'add to any entrée or salad'; name = re.sub(r'^Add[- ]?On:? ', '', name)
        elif low.startswith('kids side'): kind, used = 'component', 'kids meal side'
        if sec.startswith("Minnow") and not low.startswith('kids'): name = 'Kids ' + name
        if menu and menu not in low: name += f' ({menu})'
        if sec == 'Social Hour': name += ' (social hour)'
        key = (name.lower(), serving, tuple(v))
        if key in seen: continue
        seen.add(key)
        if name.lower() in names: name += ' (second listing)'
        names.add(name.lower())
        rows.append(dict(section=(f'{menu.title()}: ' if menu else '') + sec, name=name, serving=serving, kind=kind, used_in=used, note='', **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
