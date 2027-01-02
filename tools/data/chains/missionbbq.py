"""MISSION BBQ: raw/missionbbq.txt -> csv/missionbbq.csv. raw is the official 'Nutritional Info' PDF
(mission-bbq.com/wp-content/uploads/MISSION-BBQ-Nutritional-Info.pdf, title 'Nutritional Info - Updated 8.2025', 81 pages,
one full nutrient label per page), linked as 'Nutritional info' from the menu page mission-bbq.com/menu-b/.
Each label's 'Per Serving' column was copied as one row:
'page|title|gram_weight_g|cal|cal_from_fat|fat|sat|trans|chol_mg|chol_g|sodium|carbs|fiber|fiber_2016|total_fiber|sugars|added_sugars|protein|potassium'.
Labels name nutrients slightly differently (Fat/Total Fat, Dietary Fiber/Dietary Fiber (2016)/Total Dietary Fiber), so each
gets its own raw column; fiber uses Dietary Fiber, else Dietary Fiber (2016), else Total Dietary Fiber. One label (page 66)
gives Cholesterol in g (0.00), kept as 0.00 mg. '# n|...' lines are the section divider pages. A '>' in the guide marks a
lower bound (some ingredient data missing) and is kept, without the space."""
import csv, re, sys
SEC = {'PROTEINS': 'Proteins', 'SIDES': 'Sides', 'SAUCES': 'Sauces & Dressings', 'BLACK / PLATE / SPECIALS': 'Black Plate Specials',
       'SEASONAL / SIDES': 'Seasonal Sides', 'SEASONAL / SWEETS': 'Seasonal Sweets'}
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g',
       'added_sugar_g', 'potassium_mg']
def v(x): return x.strip().replace('> ', '>')
def split(name):
    m = re.match(r'(Brisket|Turkey) \(Meat Market ?(\d) ?oz\. portion\)(?: - (Lean|Moist))?$', name)
    if m: return ((m.group(3) + ' ' if m.group(3) else '') + m.group(1), 'meat market, %s oz' % m.group(2))
    m = re.match(r'(Brisket|Turkey) \(Sandwich (\d)oz\. portion\)(?: - (Lean|Moist))?$', name)
    if m: return ((m.group(3) + ' ' if m.group(3) else '') + m.group(1) + ' Sandwich', '%s oz meat' % m.group(2))
    m = re.match(r'Brisket \(Slider\) - (Lean|Moist)$', name)
    if m: return (m.group(1) + ' Brisket Slider', '')
    m = re.match(r'(Pulled Chicken|Pulled Pork) \((Meat Market|Sandwich|Slider)\)$', name)
    if m: return ((m.group(1), 'meat market, 8 oz') if m.group(2) == 'Meat Market' else (m.group(1) + ' ' + m.group(2), ''))
    m = re.match(r'(Classic Sausage|Jalapeno & Cheese Sausage) \(Meat Market\)$', name)
    if m: return (m.group(1), 'meat market')
    m = re.match(r'Turkey \(Slider\)$', name)
    if m: return ('Turkey Slider', '')
    m = re.match(r'Baby Back Ribs \((Single|Five|Ten) Bone Serving\)$', name)
    if m: return ('Baby Back Ribs', {'Single': '1 bone', 'Five': '5 bones', 'Ten': '10 bones'}[m.group(1)])
    m = re.match(r'Salad \((Entree|Side)\)$', name)
    if m: return ('Salad', m.group(1).lower())
    return (name, '')
def main(src, out):
    rows, seen, sec = [], set(), ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# columns'): continue
        if line.startswith('# '):
            sec = SEC[line.split('|', 1)[1]]; continue
        c = line.split('|'); assert len(c) == 19, line
        (pg, title, g, cal, cff, fat, sat, trans, chol, cholg, sod, carb, fib, fib16, tfib, sug, add, pro, pot) = [v(x) for x in c]
        name, serving = split(title)
        nut = dict(cal=cal, cal_from_fat=cff, fat_g=fat, sat_fat_g=sat, trans_fat_g=trans, chol_mg=chol or cholg, sodium_mg=sod,
                   carb_g=carb, fiber_g=fib or fib16 or tfib, sugar_g=sug, protein_g=pro, added_sugar_g=add, potassium_mg=pot)
        note = []
        if fib16 and not fib: note.append('fiber is the label\'s Dietary Fiber (2016) value (Total Dietary Fiber: %s)' % (tfib or 'blank'))
        elif tfib and not fib: note.append('fiber is the label\'s Total Dietary Fiber value')
        if cholg: note.append('label gives cholesterol as %s g' % cholg)
        if any(x.startswith('>') for x in nut.values()): note.append("'>' values are lower bounds as printed (some ingredient data missing)")
        if title == 'Chicken': note.append('portion not named in the guide')
        kind, used = 'item', ''
        if sec in ('Sides', 'Seasonal Sides') and not (name == 'Salad' and serving == 'entree'):
            kind, used = 'component', 'side for sandwiches, platters and meals'
        if sec == 'Sauces & Dressings': kind, used = 'component', 'table sauce or salad dressing'
        r = dict(section=sec, name=name, serving=serving, serving_g=g, kind=kind, used_in=used, note='; '.join(note), **nut)
        key = (sec, name, serving); assert key not in seen, key; seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
