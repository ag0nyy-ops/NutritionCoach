"""Huddle House US: raw/huddlehouse.txt -> csv/huddlehouse.csv. raw is the official nutrition guide
(a.storyblok.com/f/140760/x/3d26059f12/160108-hh-nutritional-guide-august-2025-final.pdf, 'NUTRITION GUIDE - August 2025',
linked as 'Nutrition' from huddlehouse.com/menu), copied row by row with each value placed in its column by position:
'# Heading' lines, then 'name|cal|cal from fat|fat|sat|trans|poly|mono|chol|sodium|potassium|carbs|fiber|sugars|added sugars|protein'.
Empty cells are blank in the PDF. One beverage block (after the 20 oz block) has no heading in the PDF."""
import csv, re, sys
PDF = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'poly_fat_g', 'mono_fat_g', 'chol_mg', 'sodium_mg', 'potassium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'added_sugar_g', 'poly_fat_g', 'mono_fat_g', 'potassium_mg']
FIXNAME = {'Vegetable Medly': 'Vegetable Medley', 'Huddleburger(R) Smash Deluxe with Bacon': 'Huddleburger Smash Deluxe with Bacon'}
def main(src, out):
    rows, seen, sec, prev_bev = [], {}, '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            if h == '(R)': continue
            sec = h.rstrip('.').replace('&TO', '& TO'); continue
        c = line.split('|'); assert len(c) == 16, line
        name = FIXNAME.get(c[0].strip(), c[0].strip()); nut = dict(zip(PDF, [x.strip() for x in c[1:]]))
        if sec.startswith('Beverages - Large 20') and name == 'Chocolate Milk' and nut['cal'] == '260': sec = 'Beverages - 12 oz (no heading in the PDF)'
        serving, kind, used, note = '', 'item', '', ''
        m = re.match(r'Beverages - .*?(\d+ oz)', sec)
        if m: serving = m.group(1)
        if 'Kid' in sec and sec.startswith('Beverages'): name = "Kid's " + name
        m = re.match(r'(.*) (Large|Small)$', name)
        if m and sec == 'Appetizers': name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*) - (Slice)$', name)
        if m: name, serving = m.group(1), 'slice'
        if name.startswith('Add - '):
            name = name[6:]; m = re.match(r'(.*) \((\d+)oz\)$', name)
            if m: name, serving = m.group(1), m.group(2) + ' oz'
            kind, used, name = 'component', 'add to an appetizer', name + ' (add-on)'
        if sec == 'Lunch & Dinner Sides': kind, used = 'component', 'side for a platter, sandwich or dinner (also sold on its own)'
        elif sec == 'Breakfast - Protein & Sides': kind, used = 'component', 'breakfast side or protein (also sold on its own)'
        elif sec == 'Dressings And Sauces': kind, used = 'component', 'dressing or sauce'
        if 'No Sides' in sec: note = 'sides not included'
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
