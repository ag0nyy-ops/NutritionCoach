import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g','caffeine_mg']
COMP = re.compile(r'Bread Portion|Breakfast Portion|Sandwich Portion|Half Portion|Whole Portion|^Dressing|^Sauce|^Spread|Cream Cheese Spread|^Egg Whites$|^Scrambled Egg$|Pump|Sweetener|^Sugar$|Sugar Packet|Half & Half|Additional Shot|Cold Foam|Substitute Almondmilk|Add on|Side Portion', re.I)
def rows():
    for path, sec in (('raw/panera_food.txt', None), ('raw/panera_drinks1.txt', 'DRINKS'), ('raw/panera_drinks2.txt', 'DRINKS')):
        for line in open(path):
            parts = [p.strip() for p in line.rstrip('\n').split(' | ')]
            if not line.strip(): continue
            if sec: parts = [sec] + parts
            yield parts
w = csv.writer(sys.stdout)
w.writerow(['section','name','serving'] + COLS + ['kind','note'])
for section, name, serving, vals in rows():
    v = vals.split()
    note = ''
    if v[0] == 'UNCLEAR':
        v = v[1:]
        # first 8 columns (cal..carb) line up; the guide prints one value too few after that, so the rest stay empty
        v = v[:8] + [''] * 4
        note = 'guide prints one value too few for this row; fiber, sugar, protein and caffeine left empty'
    v = ['' if x == 'N/A' else x for x in v]
    assert len(v) == 12, (name, v)
    kind = 'component' if (section == 'BREADS' or section == 'DRESSINGS/SAUCES/SPREADS' or COMP.search(name)) else 'item'
    w.writerow([section, name, serving] + v + [kind, note])
