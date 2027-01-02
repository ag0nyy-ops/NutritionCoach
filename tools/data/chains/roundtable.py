"""Round Table Pizza US: raw/roundtable.txt -> csv/roundtable.csv. raw is `pdftotext -raw -enc UTF-8` of the official
'Nutritional Information Guide, Standard - Jul 2026'. Pages are split on form feeds. Value columns: calories, calories from fat,
fat, saturated fat, trans fat, cholesterol, sodium, carbs, fiber, sugars, protein. Original crust prints one value per size as P/S/M/L/XL.
In the text layer a table's side label comes after its rows."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIZES = ['Personal', 'Small', 'Medium', 'Large', 'Extra Large']
V = r'<?\d+(?:\.\d+)?'
UNIT = r'(?: (?:Slices|slices|Slice|slice|Wing|wing|Twist|twist|piece|packet|oz\.?|Cup|Tbsp|tomato|Egg|Floret))?'
ROW = re.compile(r'^(.*?)(?:^| )(\d+(?:/\d+)?%s)((?: %s){11})$' % (UNIT, V))
CRUST = ['Original Crust', 'Pan Crust', 'Cauliflower Crust GF']
TOPPINGS = {'CREATE YOUR OWN': 'crust', 'SAUCE': 'sauce', 'CHEESE': 'cheese', 'MEAT TOPPINGS': 'meat topping', 'VEGETABLE TOPPINGS': 'vegetable topping'}
INLINE = {'BONELESS WINGS OVEN ROASTED', 'BONELESS WINGS FRIED', 'CLASSIC WINGS OVEN ROASTED', 'CLASSIC WINGS FRIED', 'SALAD GREENS',
          'SALAD TOPPINGS VEGETABLES', 'SALAD TOPPINGS PROTEINS', 'DRESSINGS', 'ADDITIONAL ITEMS'}
AFTER = {'SHAREABLES': 'Shareables', 'CONDIMENTS': 'Condiments', 'DIPPING SAUCES': 'Dipping Sauces', 'CHIPS': 'Chips', 'SANDWICHES': 'Sandwiches',
         'DESSERTS': 'Desserts', 'SALADS': 'Salads', 'BEVERAGES': 'Beverages', 'BUFFET': 'Buffet (participating locations)'}
def fix(s):
    return s.replace('\ufb02', 'fl').replace('\ufb01', 'fi').replace('Bu alo', 'Buffalo').replace('Bu et', 'Buffet')
def main(src, out):
    rows = []
    def add(sec, name, serving, vals, kind='item', used=''):
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, **dict(zip(NUT, vals))))
    for page, text in enumerate(fix(open(src, encoding='utf-8').read()).split('\f')):
        sub, group, inline, pending, buf, dp = '', None, None, [], [], 'Dr Pepper BBQ Pizza'
        lines = [l.strip() for l in text.split('\n') if l.strip()]
        for i, t in enumerate(lines):
            if page < 3 and t in TOPPINGS: group, buf = t, []; continue
            m = re.match(r'^(.*?) 6/6/8/12/16((?: \S+){11})$', t)
            if m:
                cols = []
                for f in m.group(2).split():
                    p = f.split('/')
                    if len(p) == 6 and p.count('') == 1: p.remove('')
                    cols.append(['' if x == '-' else x for x in p] if len(p) == 5 else [''] * 5)
                for k, size in enumerate(SIZES):
                    add('Pizza: Original Crust' + (', ' + TOPPINGS[group].title() if group else ''), m.group(1), '1 slice (%s)' % size,
                        [c[k] for c in cols], 'component' if group else 'item', 'pizza, per slice' if group else '')
                buf = []; continue
            m = ROW.match(t)
            if m:
                name, serving, vals = m.group(1).strip() or ' '.join(buf), m.group(2), m.group(3).split()
                buf = []
                if not name: continue
                if page < 3:
                    crust = CRUST[page]
                    add('Pizza: %s%s' % (crust, ', ' + TOPPINGS[group].title() if group else ''), name, '1 slice', vals,
                        'component' if group else 'item', 'pizza, per slice' if group else '')
                elif page == 8:
                    size = re.sub(r', (Original/Heart-Shaped|Buffet)$|, GF$', '', name)
                    crust = sub or 'Original Crust'
                    label = '1 slice (%s%s)' % ('Cauliflower GF' if name.startswith('Cauliflower') else size, ' buffet cut' if 'Buffet' in name else '')
                    add(dp, '%s, %s' % (dp, crust.title().replace('Gf', 'GF')), label, vals)
                    if name.startswith('Cauliflower'): dp = 'Margherita Pizza'; sub = ''
                else:
                    name = name.replace('\u2013', '-')
                    if serving.lower().endswith(' slices'): serving = '1 slice'            # buffet table: that column is slices per pizza
                    pending.append((inline, name, serving, vals))
                continue
            if page == 8 and t in ('ORIGINAL CRUST', 'PAN CRUST', 'CAULIFLOWER CRUST GF'): sub = t; buf = []; continue
            if t in INLINE: inline, buf = t.title(), []; continue
            label = t
            if t == 'SAUCES' and i and lines[i - 1] == 'DIPPING': label = 'DIPPING SAUCES'
            if label == 'WINGS' and page == 3:
                label = None
                for sec, n, s, v in pending: add(sec, n, s, v)
                pending, inline, buf = [], None, []; continue
            if label in AFTER:
                for sec, n, s, v in pending:
                    add(sec or AFTER[label], n, s, v)
                pending, inline, buf = [], None, []; continue
            if label == 'SALAD BAR' or t == 'CONT.':
                for sec, n, s, v in pending: add(sec or 'Salad Bar', n, s, v)
                pending, inline, buf = [], None, []; continue
            if t in ('(g)', 'Protein', 'Size', 'Serving', 'DIPPING', 'PIZZA', 'TWISTS') or t.startswith('('): buf = [] if t != '(g)' else []; 
            if t.startswith(('Lettuce Blend', 'spinach,', 'Chicken & Jalape', '(Creamy', '(Zesty', 'Maui Zaui', 'Dr Pepper BBQ Wings', 'Classic,', 'Boneless,')): buf.append(t)
            else: buf = []
        for sec, n, s, v in pending:
            add(sec or {9: 'Dr Pepper BBQ Limited Items', 10: 'Shareables'}.get(page, 'Additional Items'), n, s, v)
    for r in rows:
        if r['section'] in ('Dipping Sauces', 'Condiments', 'Dressings') or r['section'].startswith('Salad Toppings') or r['section'] == 'Salad Greens':
            r['kind'], r['used_in'] = 'component', 'salad bar' if r['section'].startswith(('Salad', 'Dress')) else 'sauce or condiment'
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'kind', 'used_in'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
