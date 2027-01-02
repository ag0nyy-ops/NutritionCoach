"""Uno Pizzeria & Grill: chain CSV from raw/uno.txt (pdftotext -enc UTF-8 -table of the official nutrition PDF, July 2021).
Rows are a name and eleven values; other lines are section headers. Pizza values are per slice."""
import csv, re, sys

COLS = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
N = r'(?:\d+(?:\.\d+)?g?|‐)'
ROW = re.compile(r'^(.*?) ((?:%s ){10}%s)$' % (N, N))
SECTIONS = ('Appetizers', 'Soups & Side Salads', 'Signature Salads', 'Salad Dressings', 'Deep Dish Pizzas', 'Chicago Thin Crust',
            'Gluten Sensitive Pizzas', 'Pasta', 'STEAK, SEAFOOD', 'BURGERS &', 'Vegan', 'Desserts', 'KIDS MENU', 'SIDES',
            'NON-ALCOHOLIC', 'Pick & Choose')

def main(src, out):
    rows, sec, serving = [], None, '1 serving'
    for line in open(src, encoding='utf-8'):
        t = re.sub(r'\s+', ' ', line).strip()
        m = ROW.match(t)
        if not m:
            if t.startswith(SECTIONS):
                sec = t.replace('Includes Dressing Unless Otherwise Noted', '').strip()
                serving = '1 serving'
                if 'Per Slice' in sec:
                    sec = sec.split(' Per Slice')[0]; serving = '1 slice'
                if sec.isupper(): sec = sec.title()
                if sec == 'Pick & Choose': sec = 'Cocktails'
            continue
        vals = ['' if v == '‐' else v.rstrip('g') for v in m.group(2).split()]
        name = m.group(1).title().replace("'S", "'s").replace('‐', '-').replace('Gluten Sensitive', 'gluten sensitive')
        comp = sec == 'Salad Dressings'
        note = 'sides not included' if sec in ('Steak, Seafood & Chicken', 'Burgers & Sandwiches') and 'includes' not in name.lower() else ''
        rows.append([sec, name, serving, 'component' if comp else 'item', 'salads and sides' if comp else '', note] + vals)
    with open(out, 'w', encoding='utf-8', newline='') as f:
        w = csv.writer(f); w.writerow(['section', 'name', 'serving', 'kind', 'used_in', 'note'] + COLS); w.writerows(rows)
    print(len(rows), 'rows')

if __name__ == '__main__': main(*sys.argv[1:])
