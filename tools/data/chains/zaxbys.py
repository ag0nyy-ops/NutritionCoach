"""Zaxby's: parse the saved text of the Nutrition & Allergen Guide PDF (revised November 2025) into the build CSV.
Rows are name|calories|fat|sat fat|trans fat|cholesterol|sodium|carbs|fiber|sugars|protein; there is no serving column.
Section labels are printed rotated down the left edge; their letters leak into the start of some rows as short
segments ('D|', 'I|U|', '2(' ...), which are dropped. Sections are set here from the order of the rows, matched to
the label positions on the page. Drinks print the drink name with its first size, then one row per further size."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
NUM = re.compile(r'^\d[\d.]*t?$')
SIZES = ('Kidz', 'Small', 'Medium', 'Large', 'Gallon')
def fix(s): return (s.replace('{92}', "'").replace('{99}', '™').replace('(R)', '®').replace('{1f}', 'fi')
                     .replace('UnsweetenedTea', 'Unsweetened Tea').replace('Platter- ', 'Platter - ').strip())
# (first row name, section, serving, kind, note) in page order
START = [
    ('The Grilled House Zalad', 'Zalads', '', 'item', ''),
    ("Kickin' Chicken Sandwich Only", 'Sandwiches', '', 'item', ''),
    ('Add Cheese (1 Slice)', 'Sandwich add-ons', '', 'component', ''),
    ('Chicken Finger Plate (4)', 'Most popular (plates and meals)', '', 'item', 'drink not included (guide footnote 3)'),
    ('WING1', 'Boneless wings, 1 piece', '1 piece', 'item', 'Ranch not included (guide footnote 1)'),
    ('WING5', 'Boneless wings, 5 pieces', '5 pieces', 'item', 'Ranch not included (guide footnote 1)'),
    ('TRAD1', 'Traditional wings, 1 piece', '1 piece', 'item', 'Ranch not included (guide footnote 1)'),
    ('TRAD5', 'Traditional wings, 5 pieces', '5 pieces', 'item', 'Ranch not included (guide footnote 1)'),
    ('FING1', 'Chicken fingers, 1 piece', '1 piece', 'item', 'Zax Sauce not included (guide footnote 2)'),
    ('FING5', 'Chicken fingers, 5 pieces', '5 pieces', 'item', 'Zax Sauce not included (guide footnote 2)'),
    ('Chocolate Chip Cookie', 'Treats', '', 'item', ''),
    ('Honey Mustard', 'Sauces (dip cups)', 'dip cup', 'component', ''),
    ('Tongue Torch®', 'Sauces (2 oz portion)', '2 oz by volume', 'component', ''),
    ('Ranch', 'Sauces (8 oz portion)', '8 oz by volume', 'component', ''),
    ('Lemon Pepper Dry Rub Seasoning', 'Dry rubs (0.7 oz portion)', '0.7 oz by volume', 'component', ''),
    ('Blue Cheese', 'Dressings (1 oz packet)', '1 oz packet', 'component', ''),
    ('Chicken Bacon Ranch Loaded Fries', 'Sides (sauces not included)', '', 'item', ''),
    ('Kiddie Finger® with Zax Sauce', 'Kids meals', '', 'item', ''),
    ('Milk 8 oz', 'Kids drinks', '', 'item', ''),
    ('Sweet Tea Kidz', 'Drinks', '', 'item', 'cup sizes are not given in ounces'),
    ('BOTTLED', 'Bottled sauce', 'entire container', 'item', ''),
    ('House - Garden', 'Catering', '', 'item', 'catering'),
]
def main(raw, out):
    lines = [l for l in open(raw).read().split('\n') if l.strip()]
    rows = []; cur = None; drink = None; wing_n = 0; si = -1; seen_honey = False
    for l in lines:
        if l.startswith(('## page', 'NUTRITION')) or l == 'CATERING': continue
        p = l.split('|')
        if len(p) < 11 or not all(NUM.match(v) for v in p[-10:]): continue  # stray rotated letters / footnote marks
        vals = p[-10:]; head = [h for h in p[:-10]]
        bottled = head[0].startswith('BOTTLED')
        name = fix(head[-1])
        # pick the section
        key = 'BOTTLED' if bottled else name
        if name.startswith(('Boneless Wings (No Sauce)', 'Traditional Wings (No Sauce)', 'Chicken Finger (No Sauce)')):
            key = ['WING1', 'WING5', 'TRAD1', 'TRAD5', 'FING1', 'FING5'][wing_n]; wing_n += 1
        if key == 'Honey Mustard' and seen_honey: key = None
        for i, s in enumerate(START):
            if i > si and s[0] == key: si = i; cur = s; seen_honey |= key == 'Honey Mustard'; break
        sec, serving, kind, note = cur[1], cur[2], cur[3], cur[4]
        notes = [note] if note else []
        size = None
        if sec == 'Drinks':
            m = re.fullmatch(r'(.*?) (Kidz|Small)', name)
            if name in SIZES: size = name; name = drink
            elif m: drink, size = m[1], m[2]; name = drink
            serving = size
        m = re.fullmatch(r'(.*?) (\d+) ?oz', name)
        if sec == 'Kids drinks' and m: name, serving = m[1], f'{m[2]} oz'
        if sec.startswith(('Boneless', 'Traditional')) and 'No Sauce' in name: notes.append('protein only')
        if name.startswith('Kiddie'): notes.append('entree only; side, drink and treat not included (guide footnote 6)')
        if sec == 'Most popular (plates and meals)' and name.startswith('Buffalo'): notes.append('Buffalo sauce is Tongue Torch by default (guide footnote 4)')
        for j, v in enumerate(vals):
            if v.endswith('t'):
                vals[j] = v[:-1]; notes.append(f"{['calories','fat','sat fat','trans fat','cholesterol','sodium','carbs','fiber','sugars','protein'][j]} printed with a 't' footnote mark the guide doesn't explain")
        if name == 'Add Bacon (2 Slices)': notes.append('the PDF prints 38 g fat for 60 calories, which cannot both be right; kept as printed')
        if float(vals[8]) > float(vals[6]): notes.append('the PDF prints more sugar than carbs; kept as printed')
        if bottled: name = 'Zax Sauce® bottle'
        if sec == 'Catering':
            name = re.sub(r'^(House|Cobb) - ', r'\1 Zalad Platter - ', name)
        rows.append([sec, name, serving or '', '', kind, '', '; '.join(notes), vals[0], ''] + vals[1:])
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows); print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
