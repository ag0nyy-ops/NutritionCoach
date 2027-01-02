"""Sbarro US: raw/sbarro.txt -> csv/sbarro.csv. raw is Sbarro's 'USA Nutritional Guide and allergen statement'
(sbarro.com/wp-content/uploads/2022/10/Sbarro-Nutrition-and-Allergen-Info-10.12.22.pdf, dated (10/12/22), linked as
'Ingredients and Allergy Sheet - USA' from sbarro.com/us-nutritional-information/), copied row by row:
'# Heading' lines, then 'name|portion|weight g|cal|fat cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'
(allergen and ingredient columns left out). The first nine lines are the rotated column headers read as fragments and the
last line is the guide's contact note; both are skipped. Whole pizzas and strombolis are printed per full pizza / full log
only (no per-slice figures)."""
import csv, re, sys
PDF = ['serving_g', 'cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIDES = ('Roasted Potatoes', 'Roasted Carrots', 'Vegetable Rice', 'Yellow Rice', 'Mixed Vegetables', 'Garden Salad', 'Caesar Salad',
         'Tomato Cucumber Salad', 'Pasta Primavera Salad', 'Greek Salad', 'Fruit Salad', 'Mushroom & Three Pepper Salad')
def main(src, out):
    rows, seen, sec = [], {}, ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '): sec = line[2:].title(); continue
        c = line.split('|')
        if len(c) != 14 or not c[0].startswith('SBARRO '): continue
        name = c[0].replace('{e9}', 'e').replace('Entree', 'Entree').strip()
        name = re.sub(r'^SBARRO (STROMBOLI|DESSERTS|BREADSTICKS|STEAM Service|STEAM) ', '', name)
        name = re.sub(r'^SBARRO ', '', name).replace('Spaghetti With Meatballs', 'Spaghetti with Meatballs')
        portion = c[1].strip(); vals = dict(zip(PDF, [v.strip() for v in c[2:]]))
        serving, kind, used, note = portion.lower(), 'item', '', []
        m = re.match(r'(\d+)in (NY .*?)( Pizza)?$', name)
        if m: name, serving = m.group(2) + ' Pizza', m.group(1) + ' in, full pizza'
        elif sec == 'Pizza':
            if not name.endswith('Pizza'): name += ' Pizza'
            serving = 'full pizza'
        if sec == 'Stromboli': name, serving = 'Stromboli ' + name, 'full log (4 pieces)'
        m = re.match(r'(.*?) (\d+)oz( Side| Large)?$', name)
        if m: name, serving = m.group(1), m.group(2) + ' oz'
        m = re.match(r'(.*?) (\d+ fl oz)$', name)
        if m: name, serving = m.group(1), m.group(2)
        m = re.match(r'(.*?) (Large|Reg) Side$', name)
        if m: name, serving = m.group(1), {'Large': 'large side', 'Reg': 'regular side'}[m.group(2)]
        m = re.match(r'(.*?) (Side|Entree)$', name)
        if m and sec in ('Steam', 'Salads'): name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*?) (Side|Entree) (With .*)$', name)
        if m: name, serving = m.group(1) + ' ' + m.group(3).replace('With', 'with'), m.group(2).lower()
        if name == 'Pasta Sauce': kind, used = 'component', 'pasta sauce (side or add-on)'
        elif name == 'Meatballs': kind, used = 'component', 'add to pasta'
        elif name.startswith(SIDES) and serving not in ('entree',): kind, used = 'component', 'side (also sold on its own)'
        if name == 'Mixed Vegetables': note.append('printed as 1 serving at 2703 g (likely a full pan)')
        if name == 'Sausage and Peppers': serving = '1 full tray'
        if name == 'Chicken Parmesan A la Carte': name = 'Chicken Parmesan (a la carte)'
        r = dict(section=sec, name=name, serving=serving, serving_g=vals['serving_g'], kind=kind, used_in=used, note='; '.join(note), **{k: vals[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
