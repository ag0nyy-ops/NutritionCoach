"""Huey Magoo's US: raw/hueymagoos.txt -> csv/hueymagoos.csv. raw is the 'Nutrition' tab of the chain's own page
https://hueymagoos.com/nutritional-allergen-information/ (HTML tables, linked as 'Nutritional & Allergen Information' in the
site's footer), copied row by row. Lines starting with '#' are section headings or footnotes; table header rows start with
'Product Description' or a sub-group label ('Hand-Breaded Tenders', 'Salads With Grilled Tenders', ...) or 'Serving Size'.
Data rows: 'name|serving|cal|fat|sat|chol|sodium|carbs|fiber|sugar|protein'; a 10-column row is another size of the item above.
The page has no trans fat or calories-from-fat column."""
import csv, re, sys
VAL = ['cal', 'fat_g', 'sat_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def main(src, out):
    rows, seen, sec, sub, last = [], set(), '', '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('#'):
            if not line.startswith('#*'): sec, sub = line[1:].strip().title().replace("(2 Oz)", '').strip(), ''
            continue
        c = line.split('|')
        if 'Serving Size' in c:
            sub = c[0] if c[0] not in ('Product Description', 'Serving Size') else ''
            continue
        if len(c) == 11: last, serving, v = c[0], c[1], c[2:]
        else: assert len(c) == 10, line; serving, v = c[0], c[1:]
        name = last; note = []; kind, used = 'item', ''
        if name.startswith('*'):
            name = name[1:]
            note.append('catering orders only' if sec == 'Sides' else 'not offered as a dip, but a common guest request')
        if sec in ('Hand-Breaded Tenders', 'Hand-Breaded Tender Bites', 'Grilled Tenders', 'Grilled Tender Bites'):
            name = f'{name} {sec[:-1]}'; kind, used = 'component', 'tender and tender bite meals (per piece)'
        elif sec in ('Sandwiches', 'Wraps'):
            name = f'{name} with {sub}'
        elif sec == 'Salads':
            name = f'{name} ({sub[len("Salads With "):]})'
        elif sec == 'Sides':
            serving = serving.lower() if serving[0].isupper() else serving
            if name == 'Baked Beans': kind = 'item'
            elif name == 'Cheese Dip': kind, used = 'component', 'side dip'
            else: kind, used = 'component', 'meal side'
            if name == 'Side Salad w/ no dressing': name = 'Side Salad, no dressing'
        elif sec in ('Signature Dips', 'Dressings'):
            kind, used = 'component', 'dipping sauce' if sec == 'Signature Dips' else 'salad dressing'
        elif sec == 'Sweets':
            m = re.match(r'(Regular|Large) (Banana Pudding)$', name)
            if m: name, serving = m.group(2), m.group(1).lower()
        elif sec == 'Craft Drinks':
            name = re.sub(r'^Regular ', '', name)
        nut = dict(zip(VAL, v)); nut['cal_from_fat'] = nut['trans_fat_g'] = ''
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT})
        key = tuple(r.values())
        if key in seen: continue
        seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
