"""Culver's: raw/culvers.txt -> csv/culvers.csv.
raw/culvers.txt is the Culver's nutrition table (nutritionix.com/culvers/menu/premium, linked from
culvers.com/nutrition-and-allergen-guide, 'Last Updated: 12/11/2026') copied row by row:
'# SECTION' lines, then 'name|cal|fat|sat|trans|chol|sodium|carb|fiber|total sugars|protein'."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
SECT = {'BUTTERBURGERS(R)': 'ButterBurgers', 'FRESH FROZEN CUSTARD': 'Fresh Frozen Custard', 'CHICKEN': 'Chicken',
        'SEAFOOD': 'Seafood', 'SANDWICHES': 'Sandwiches & Dinners', 'SALADS': 'Salads', 'SIDES': 'Sides',
        'DRINKS': 'Drinks', 'LEMON ICE': 'Lemon Ice', "KIDS' MEALS": "Kids' Meals",
        'SAUCES, DRESSINGS & CONDIMENTS': 'Sauces, Dressings & Condiments',
        'TEST AND LTOS (PREVIEW ONLY)': 'Test and Limited-Time Items'}
SIZE = {'Single': 'Single (1 patty)', 'Double': 'Double (2 patties)', 'Triple': 'Triple (3 patties)',
        'Small': 'Small', 'Medium': 'Medium', 'Large': 'Large', 'Mini': 'Mini', 'Family': 'Family size',
        'Pint': '1 pint'}
rows, sec = [], None
for line in open('raw/culvers.txt').read().rstrip('\n').split('\n'):
    if line.startswith('# '): sec = SECT[line[2:]]; continue
    c = line.split('|'); assert len(c) == 11, line
    name, vals = c[0], [v.replace(',', '') for v in c[1:]]
    notes = []
    if '&reg' in name: name = name.replace('&reg', '(R)'); notes.append("the table prints this name with a stray '&reg'")
    serving = '1 order'
    m = re.match(r'^(.*), (Single|Double|Triple|Small|Medium|Large|Mini|Family|Pint)$', name)
    if m: name, serving = m.group(1), SIZE[m.group(2)]
    m = re.match(r'^(.*), (\d) Scoop$', name)
    if m: name, serving = m.group(1), f"{m.group(2)} scoop" + ('s' if m.group(2) != '1' else '')
    m = re.match(r'^(.*), (\d+) Piece$', name)
    if m: name, serving = m.group(1), f"{m.group(2)} piece" + ('s' if m.group(2) != '1' else '')
    kind, used = 'item', ''
    if sec == 'Sauces, Dressings & Condiments':
        kind = 'component'; used = 'dipping sauce, dressing or condiment added to an order'; serving = '1 cup or packet'
    if sec == "Kids' Meals": notes.append("kids' meal entree; the table repeats the regular item's values")
    if sec == 'Test and Limited-Time Items': notes.append("listed under 'Test and LTOs (preview only)': test, regional or limited-time item")
    if sec == 'Test and Limited-Time Items' and 'Pub Burger' in name and float(vals[7]) < 10:
        notes.append('printed carbs are under 10 g, so these values look like they exclude the bun; copied as printed')
    if name == 'Wisconsin Big Cheese Pub Burger' and serving.startswith('Triple'):
        notes.append('printed values are far above the Single and Double; copied as printed')
    if name == 'Northwoods Walleye Dinner': notes.append('the table prints identical values for 1, 2 and 3 pieces; copied as printed')
    if name.startswith('Fry Sauce'): name = 'Fry Sauce'; notes.append('only at select restaurants')
    rows.append(dict(zip(COLS, [sec, name, serving, '', kind, used, '; '.join(notes)] + vals)))
keys = [(r['section'], r['name'], r['serving']) for r in rows]
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
w = csv.DictWriter(open('csv/culvers.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'component' for r in rows))
