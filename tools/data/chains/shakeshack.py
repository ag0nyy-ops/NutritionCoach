"""Shake Shack: raw/shakeshack.txt -> csv/shakeshack.csv.
raw/shakeshack.txt is Shake Shack's 'Nutrition & Allergen Information' PDF (shakeshack.com/nutritionandallergeninfo
-> shakeshack.widen.net/view/pdf/f0ckdbaukl, 'Revised 11.23.26'), read row by row from the PDF's text layer:
headings and notes as plain lines, table rows as
'name|cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|protein'. A name that wrapped sits on the line before its values."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g','caffeine_mg']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
HEAD = {'Burgers': 'Burgers', 'Chicken': 'Chicken', 'Breakfast*': 'Breakfast', 'Extras': 'Breakfast Extras',
        'Flat -Top Dogs': 'Flat-Top Dogs', 'Fries & Sides': 'Fries & Sides', 'Sauces': 'Sauces', 'Shakes': 'Shakes',
        'Floats': 'Floats', 'Cups & Sundaes': 'Cups & Sundaes', 'Drinks': 'Drinks', 'Combo Meals': 'Combo Meals',
        'Limited Time Offerings': 'Limited Time Offerings', 'Lifestyle Offerings': 'Lifestyle Offerings',
        'Beer, Wines, Cocktails & Non-Alcoholic Drinks': 'Beer, Wine & Cocktails', 'Regional Beers': 'Regional Beers'}
BURGER_PARTS = ['Potato Roll', 'Gluten Free Bun', 'Lettuce Wrap', 'Burger Patty', 'Veggie Patty , Soy', 'American Cheese',
                'Avocado', 'Lettuce', 'Tomato', 'Pickle', 'Onion', 'Bacon (2 Slices)', 'Cherry Peppers', 'Pickled Jalapenos*',
                'Crispy Onions']
PATTY = {'Single': 'single (1 patty)', 'Double': 'double (2 patties)', 'Triple': 'triple (3 patties)'}
STAR = 'marked * in the guide: not available at all Shacks'
rows, sec, pend, beer = [], None, None, None
lines = open('raw/shakeshack.txt').read().rstrip('\n').split('\n')
for i, line in enumerate(lines):
    if line.startswith('# page') or line.startswith('Calories per serving'): continue
    if line in HEAD: sec = HEAD[line]; continue
    if sec == 'Regional Beers':
        if line.startswith('Ale, IPA'): beer = 'Regional Draft Beer, Ales & IPAs'
        if line.startswith('Breweries: Lagers'): beer = 'Regional Draft Beer, Lagers & Pilsners'
    if '|' not in line: pend = line; continue
    name, vals = line.split('|', 1)
    vals = vals.split('|'); assert len(vals) == 10, line
    if name == '': name = pend
    pend = None
    notes, kind, used, serving, extra = [], 'item', '', '1 serving', {}
    raw = name
    if name.endswith('*') or '(Dbl Egg*)' in name:
        name = name.replace('(Dbl Egg*)', '(Dbl Egg)').rstrip('*').strip(); notes.append(STAR)
    elif sec == 'Breakfast': notes.append('breakfast items are marked * in the guide: not available at all Shacks')
    s = sec
    # sizes
    m = re.match(r'^(Single|Double|Triple) (.*)$', name)
    if m and s in ('Burgers', 'Cups & Sundaes'): name, serving = m.group(2), (PATTY[m.group(1)] if s == 'Burgers' else m.group(1).lower())
    m = re.match(r'^(.*?), (Single|Double|Triple)( Lettuce Wrap)?(\(R\)|\^TM)?$', name)
    if m:
        name = m.group(1) + (m.group(3) or '') + (m.group(4) or '')
        serving = PATTY[m.group(2)]
    if s == 'Burgers' and raw in BURGER_PARTS:
        s, kind, used = 'Burger Components', 'component', 'burgers and sandwiches'
        if name == 'Veggie Patty , Soy': name = 'Veggie Patty (soy)'
        if name == 'Bacon (2 Slices)': name, serving = 'Bacon', '2 slices'
        if name == 'Burger Patty': notes.append('about 4 oz before cooking, per the guide')
    if s == 'Burgers' and serving.startswith('single') and name in ('Big Shack',): pass
    if name.startswith('Chicken Bites (') and 'Catering' not in name:
        m = re.match(r'^Chicken Bites \((\d+) piece\)(.*)$', name); name = 'Chicken Bites' + m.group(2); serving = f"{m.group(1)} pieces"
    if 'Catering Box' in name:
        m = re.match(r'^(.*) \(Catering Box, (\d+) servings\)$', name); name = m.group(1)
        serving = f"1 serving of a catering box ({m.group(2)} servings)"
    if name == 'Buttermilk Chicken Breast': kind, used = 'component', 'chicken sandwiches'
    if s == 'Breakfast Extras': kind, used = 'component', 'breakfast sandwiches'
    if name.startswith('Add '): name, kind, used = name[4:], 'component', 'added to an order'
    if s == 'Sauces': kind, used = 'component', 'sauce added to an order'
    if s == 'Shakes' and name in ('Whipped Cream', 'Malt', 'Oreo Cookie Crumbs'): kind, used = 'component', 'shake topping or mix-in'
    if s == 'Cups & Sundaes' and name == 'Whipped Cream': kind, used = 'component', 'cup topping'
    if name == 'Coffee Shake':
        assert lines[i + 1].startswith('Caffeine per serving: 211.1 mg'); extra['caffeine_mg'] = '211.1'
    if s in ('Drinks', 'Limited Time Offerings'):
        m = re.match(r'^(.*) (Small|Large)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'^(.*) \(Gallon\)$', name)
        if m:
            name, serving = m.group(1), '1 gallon'
            if name.endswith('Iced'): notes.append(f"printed as '{name} (Gallon)'"); name += ' Tea'
    if s == 'Combo Meals': notes.append('combo with a side and a drink; ranges cover the choices, as printed')
    if s == 'Lifestyle Offerings': name = name.replace(', Single', '')
    if s == 'Regional Beers':
        name, serving = beer, name.replace('oz', ' oz'); notes.append('calories only, as a range across the breweries listed')
    if 'Bottle*' in raw or '750ml Bottle' in name:
        pass
    if '/' in vals[0] and '5 fl.oz & 750ml Bottle' in name:
        base = name.replace(', 5 fl.oz & 750ml Bottle', '')
        a = [v.split('/')[0] for v in vals]; b = [v.split('/')[-1] for v in vals]
        rows.append(dict(zip(COLS, [s, base, '5 fl oz', '', kind, used, '; '.join(notes)] + a + [''])))
        rows.append(dict(zip(COLS, [s, base, '750 ml bottle', '', kind, used, '; '.join(notes + ['printed 450 g carbs for the bottle; copied as printed'])] + b + [''])))
        continue
    if re.search(r'Single[-/ ]+Double Shot|Single/Double Shot', name):
        name = re.sub(r',? Single[-/ ]+ ?Double Shot$', '', name).replace(' Single- Double Shot', ''); serving = 'single or double shot'
        if '/' in vals[0]: notes.append('printed as single/double'); 
        else: notes.append('calorie range covers a single to a double shot')
    if name == 'Espresso Martini': notes.append('trans fat is blank in the guide')
    if 'Cr{e8}me' in name or 'Ros{e9}' in name: name = name.replace('{e8}', 'è').replace('{e9}', 'é')
    rows.append(dict(zip(COLS, [s, name, serving, '', kind, used, '; '.join(notes)] + vals + [extra.get('caffeine_mg', '')])))
keys = [(r['section'], r['name'], r['serving']) for r in rows]
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
w = csv.DictWriter(open('csv/shakeshack.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'component' for r in rows))
