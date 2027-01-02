"""Whataburger: raw/whataburger.txt -> csv/whataburger.csv.
raw/whataburger.txt is Whataburger's nutrition PDF (wbimageserver.whataburger.com/Nutrition.pdf, the only
'Nutritional Information' link on whataburger.com; 'Nutritional information as of March 29, 2021') read
glyph by glyph: 'page|column|y|name|11 values' (cal, fat cal, fat, sat, trans, chol, sodium, carbs, fiber,
sugars, protein), '# text @x' for headings and name fragments set on their own line, '? x:text ...' for
rows the reader could not split into 11 values (fixed by hand below)."""
import csv, re
NUT = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
SECTIONS = {'BURGERS': 'Burgers', 'CHICKEN': 'Chicken', 'ALL-TIME FAVORITES & SEASONAL SANDWICHES': 'All-Time Favorites & Seasonal Sandwiches',
            'JUNIOR ALL-TIME FAVORITES & SEASONAL SANDWICHES': 'Junior All-Time Favorites & Seasonal Sandwiches',
            'FOR THE KIDS': 'For the Kids', 'SALADS': 'Salads', 'SIDES': 'Sides', 'ADD-ONS': 'Add-Ons',
            'ADD-ONS (CONTINUED)': 'Add-Ons', 'CONDIMENTS': 'Condiments', 'DIPPING SAUCES & DRESSINGS': 'Dipping Sauces & Dressings',
            'BREAKFAST': 'Breakfast', 'BREAKFAST A LA CARTE': 'Breakfast a la Carte', 'ORANGE JUICE & MILK': 'Orange Juice & Milk',
            'COFFEE & TEA': 'Coffee & Tea', 'DESSERTS': 'Desserts', 'SHAKES & MALTS': 'Shakes & Malts',
            'SOFT DRINKS': 'Soft Drinks', 'SOFT DRINKS (CONTINUED)': 'Soft Drinks'}
# names whose number or trademarked word the PDF set on a separate line
FIX = {'5 Bacon & Cheese Whataburger': '#5 Bacon & Cheese Whataburger(R)',
       "10 Whatachick'n Sandwich with Whatasauce": "#10 Whatachick'n(R) Sandwich with Whatasauce^TM",
       '11 Grilled Chicken Sandwich with Whatasauce': '#11 Grilled Chicken Sandwich with Whatasauce^TM',
       "14 Whatachick'n Bites (6)": "#14 Whatachick'n(R) Bites (6)", "15 Whatachick'n Bites (9)": "#15 Whatachick'n(R) Bites (9)",
       '(R) Sandwich': 'Whatacatch(R) Sandwich', '(R) Bites (4)': "Whatachick'n(R) Bites (4)",
       "with Whatachick'n(R)": "Cobb Salad with Whatachick'n(R)",
       'Buffalo Ranch Chicken Salad with Grilled Chicken': 'Buffalo Ranch Chicken Salad{2020} with Grilled Chicken',
       "Garden Salad with Whatachick'n": "Garden Salad with Whatachick'n(R)",
       '23 Pancake Platter with Bacon': '#23 Pancake Platter with Bacon', '24 Breakfast Platter with Bacon': '#24 Breakfast Platter with Bacon',
       '26 Jalape{f1}o Cheddar Biscuit & Gravy': '#26 Jalape{f1}o Cheddar Biscuit & Gravy'}
HAND = {540: ("#13 Whatachick'n(R) Strips (3)", '460|240|27|4|0|60|1020|30|1|1|24'),
        210: ("Buffalo Ranch Chicken Salad{2020} with Whatachick'n(R)", '480|240|27|15|0|115|2000|23|2|3|38'),
        42: ('Jalape{f1}os (whole or sliced - about 5-8 slices)', '0|0|0|0|0|0|90-140|1|0|0|0')}
COMPONENT = {'Add-Ons': 'added to a burger, sandwich or salad', 'Condiments': 'side cup with any order',
             'Dipping Sauces & Dressings': 'dip cup or dressing with any order'}
rows, sec = [], None
for line in open('raw/whataburger.txt').read().rstrip('\n').split('\n'):
    p, col, y, rest = line.split('|', 3); p, col, y = int(p), int(col), int(y)
    if rest.startswith('# '):
        t = re.sub(r' @\d+$', '', rest[2:])
        if t in SECTIONS: sec = SECTIONS[t]
        continue
    if rest.startswith('? '):
        if p == 0 and col == 0 and y == 208: continue  # second half of the y=210 row
        name, vals = HAND[y]
    else:
        name, vals = rest.split('|', 1)
    name = FIX.get(name, name); vals = vals.split('|'); assert len(vals) == 11, line
    notes = []
    if name.endswith('*'): name = name[:-1]; notes.append('limited market only')
    if '{2020}' in name: name = name.replace('{2020}', ''); notes.append('limited time only')
    name = name.replace('{f1}', 'ñ').replace(' (single)', '')
    serving, kind, used = '1 order', 'item', ''
    m = re.match(r"^(Kid's|Small|Medium|Large) (.*) \(([\d.]+ fl oz)\)$", name)
    if m: name, serving = m.group(2), f'{m.group(1)} ({m.group(3)})'
    m = re.match(r'^(.*) \(([\d.]+ fl oz)\)$', name)
    if m: name, serving = m.group(1), m.group(2)
    m = re.match(r'^(Small|Medium|Large) (French Fries|Onion Rings)$', name)
    if m: name, serving = m.group(2), m.group(1)
    m = re.match(r'^(Small|Large) American Cheese \(per slice\)$', name)
    if m: name, serving = 'American Cheese', f'1 {m.group(1).lower()} slice'
    if name == 'Bacon (per slice)': name, serving = 'Bacon', '1 slice'
    m = re.match(r'^(.*) \(per portion cup\)$', name)
    if m: name, serving = m.group(1), '1 portion cup'
    m = re.match(r"^(.*) \((\d+)\)$", name)
    if m and 'Whatachick' in name: name, serving = m.group(1), f'{m.group(2)} pieces'
    if name.startswith('Jalapeños ('): name, serving = 'Jalapeños', 'about 5-8 slices (whole or sliced)'
    if name.startswith('Note: #13-15 Meals come with Texas Toast'):
        name, kind, used = 'Texas Toast', 'component', "comes with the #13-#15 Whatachick'n strips and bites meals"
        notes.append('the guide lists it as what Texas Toast adds to those meals')
    if name == 'Cinnamon Roll': serving = '1 roll (single)'
    if sec in COMPONENT: kind, used = 'component', COMPONENT[sec]
    if sec in COMPONENT and serving == '1 order': serving = '1 portion'
    if vals[6] == '90-140': notes.append('sodium printed as a range, 90-140 mg')
    rows.append(dict(zip(COLS, [sec, name, serving, '', kind, used, '; '.join(notes)] + vals)))
keys = [(r['section'], r['name'], r['serving']) for r in rows]
assert len(keys) == len(set(keys)), [k for k in keys if keys.count(k) > 1]
w = csv.DictWriter(open('csv/whataburger.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'component' for r in rows))
for r in rows[:3] + [r for r in rows if r['name'].startswith(('#13', 'Whatacatch', 'Cobb Salad with W', 'Buffalo Ranch Chicken Salad', 'Texas', 'Jalapeños', 'Hard'))]:
    print(r['section'], '|', r['name'], '|', r['serving'], '|', r['note'], '|', r['cal'], r['sodium_mg'])
