"""Baskin-Robbins US: raw/baskinrobbins.txt -> csv/baskinrobbins.csv. raw is `pdftotext -raw` of the Nutrition Guide PDF
served at baskinrobbins.com/en/nutrition (printed 11-17-2026). A row is the item name, its serving (both wrapped over
several lines) and then 16 values; section titles are lines of their own."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g',
       'sugar_alcohol_g', 'protein_g', 'vitamin_d_mcg', 'calcium_mg', 'iron_mg', 'potassium_mg']
V = r'(?:-|<?\d+(?:,\d{3})*(?:\.\d+)?)'
ROW = re.compile(r'^(.*?)((?:(?:^| )%s){16})$' % V)
SECTIONS = ['Limited Time Products', 'LTO Pre-Packed Quarts', 'Permanent Pre-Packed Quarts', 'Seasonal Flavors', 'Permanent Flavors',
            'Flavors', 'Boxed Novelty Bars', 'Handmade Novelties', 'Cake in a Box Desserts', 'Cake in a Box', 'Polar Pizza Ice Cream Treats',
            'Creature Creations', 'Layered Sundaes', 'Sundaes', 'Cones', 'Milkshakes', 'Customizable Beverages -', 'Customizable Beverages',
            'Other Frozen Beverages', 'Bottled Beverages', 'Bakery Treats']
NOISE = re.compile(r'^(Serving Size|Calories|Total |Saturated|Trans |Cholesterol|Sodium|Dietary|Added|Sugar Alcohol|Protein \(|Vitamin|Calcium|Iron|Potassium|file:|\d+/\d+/\d+,)|^\d+/\d+$')
SERVING = re.compile(r'(?:^| )((?:1 - )?(?:\d+(?:\.\d+)?(?:/\d+)?) ?(?:fl ?oz|oz|Bar|Cake|cups?|Cups?|Scoop|Sandwich|Piece|Cone|Bottle|Each|Sundae|Slice|Pizza|Serving|Cookie|Donut|Waffle|Brownie|Banana Pop|Pie)\b.*)$', re.I)
def main(src, out):
    rows, buf, sec, seen = [], [], None, set()
    for line in open(src, encoding='utf-8').read().split('\n'):
        t = re.sub(r'\s+', ' ', line.replace('\f', '').replace('®', '').replace('™', '')).strip()
        if not t: continue
        m = ROW.match(t)
        if not m:
            if t in SECTIONS and not (buf and t in ('Cake in a Box', 'Flavors', 'Sundaes', 'Cones', 'Milkshakes')): sec, buf = t.rstrip(' -'), []
            elif NOISE.match(t) and not re.match(r'^(1|2|3)/(2|3|4|8|10)$', t): buf = []
            else: buf.append(t)
            continue
        text = ' '.join(buf + [m.group(1).strip()]).strip(); buf = []
        sv = SERVING.search(text)
        if not sv or not sec:
            if sec: print('skipped:', text[:90])
            continue
        name, serving = text[:sv.start()].strip(' -'), re.sub(r'^1 - (?=\d)', '', sv.group(1))
        serving = serving.replace('grams)', 'g)').replace('gram)', 'g)')
        g = re.search(r'\((\d+(?:\.\d+)?) ?g\)', serving)
        if g and float(g.group(1)) > 800: g = None          # the guide prints 895 g for one ice cream bar (a typo); left empty
        vals = ['' if v == '-' else v.replace(',', '') for v in m.group(2).split()]
        assert name, line
        key = (sec, name, serving)
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=sec, name=name, serving=re.sub(r' ?\(\d+(?:\.\d+)? ?g\)', '', serving), serving_g=g.group(1) if g else '', kind='item', **dict(zip(NUT, vals))))
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'serving_g', 'kind'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
