"""MOD Pizza US: raw/modpizza.txt -> csv/modpizza.csv. raw is the HTML nutrition table at modpizza.com/nutrition/
('Nutrition Information', updated August 2026, linked as 'Nutrition' / 'Nutrition Facts' from modpizza.com and
modpizza.com/menu/), copied row by row: '# Section(serving note)' lines, then 'name|calories|allergens contained|MAYn'
where MAYn counts open-circle allergen cells (processed on shared equipment with tree nuts or peanuts).
MOD publishes calories only (no fat, carbs, protein or sodium); every other nutrient column stays blank.
Beverage calories are 'x / y' for 16 fl oz / 24 fl oz and become two rows. '{bc}' in the raw is the 1/4 sign."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
BUILD = {'Crust': 'build-your-own pizza (crust)', 'Sauce': 'build-your-own pizza (sauce, per 1 tbsp)',
         'Cheese': 'build-your-own pizza or salad (cheese, per 1/4 cup)', 'Meat': 'build-your-own pizza or salad (meat, per 1/4 cup)',
         'Veggies & Good Stuff': 'build-your-own pizza or salad (veggies and extras, per 1/4 cup)',
         'Salad Dressing': 'build-your-own salad (dressing, per 1 tbsp)'}
SERV = {'Sauce': '1 tbsp', 'Cheese': '1/4 cup', 'Meat': '1/4 cup', 'Veggies & Good Stuff': '1/4 cup', 'Salad Dressing': '1 tbsp'}
CRUST = {'small (thin 6-inch)': ('Thin Crust', 'small 6-inch'), 'regular (thin 11-inch)': ('Thin Crust', 'regular 11-inch'),
         'thick crust (11-inch)': ('Thick Crust', '11-inch'), 'cauliflower crust': ('Cauliflower Crust', ''),
         'gluten-friendly*': ('Gluten-Friendly Crust', '')}
DESSERT_TOPPINGS = {'sea salt caramel sauce', 'cinnamon', 'vanilla icing', 'sugar'}
def main(src, out):
    rows, seen, sec = [], set(), ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            sec = re.sub(r'\(.*$', '', line[2:]).strip(); continue
        c = line.split('|'); assert len(c) in (3, 4), line
        name, cal, alg = c[0].strip(), c[1].strip(), c[2].strip()
        note = []
        if alg: note.append('contains ' + alg.lower().replace('milk dairy', 'milk').replace('wheat gluten', 'wheat/gluten').replace(',', ', '))
        if len(c) == 4: note.append('may contain tree nuts or peanuts (shared equipment)')
        m = re.match(r'(.*) \((limited locations|limited edition)\)$', name)
        if m: name = m.group(1); note.insert(0, m.group(2))
        kind, used, serving = 'item', '', SERV.get(sec, '')
        if sec in BUILD: kind, used = 'component', BUILD[sec]
        if sec == 'Crust':
            name, serving = CRUST[name]
            if 'Gluten' in name: note.append('not recommended for those with a gluten sensitivity (shared serving line)')
        if sec == 'Pizza': note.insert(0, 'signature pizza; the page does not state its size or crust')
        if sec == 'Salad': note.insert(0, 'dressing included')
        if sec == 'Desserts' and name in DESSERT_TOPPINGS: kind, used = 'component', 'dessert topping'
        name = name[0].upper() + name[1:]
        cals = [(serving, cal)]
        if sec == 'Beverage':
            name = re.sub(r' \(16 fl oz / 24 fl oz\)$', '', name)
            m = re.match(r'(\d+) / (\d+)', cal); assert m, line
            cals = [('16 fl oz', m.group(1)), ('24 fl oz', m.group(2))]
        for sv, cv in cals:
            assert re.fullmatch(r'<?\d+', cv), line
            key = (sec, name.lower(), sv)
            if key in seen: continue
            seen.add(key)
            r = dict(section=sec, name=name, serving=sv, kind=kind, used_in=used, note='; '.join(note), **{k: '' for k in NUT})
            r['cal'] = cv; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
