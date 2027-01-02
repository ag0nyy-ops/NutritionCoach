"""Panda Express: raw/panda.txt -> csv/panda.csv.
raw/panda.txt is the nutrition table on pandaexpress.com/nutritioninformation, copied row by row:
'S|<section>', or name|portion|cal|fat cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|protein|<allergens marked Contains>."""
import csv, re
NUT = ['cal','fat_cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','note'] + NUT
COMP = {'Base','Vegetables','Chicken','Chicken Breast','Beef','Seafood','Sauces & More'}
def tc(s):
    s = s.replace('(R)', '').strip().title()
    s = re.sub(r"'S\b", "'s", s)
    for a, b in (('Xxx', 'XXX'), ('Hi-C', 'Hi-C'), ('(Tx Only)', '(TX only)'), ('Dr Pepper', 'Dr Pepper'), ('Bbq', 'BBQ')): s = s.replace(a, b)
    return s
rows, sec = [], None
for line in open('raw/panda.txt').read().split('#FOOT')[0].strip().split('\n'):
    c = line.split('|')
    if c[0] == 'H': continue
    if c[0] == 'S': sec = tc(c[1]); continue
    raw = c[0]
    name = tc(raw.rstrip('*'))
    d = dict.fromkeys(COLS, ''); d.update(section=sec, name=name)
    p = c[1]
    notes = []
    if re.match(r'^\.?[\d.]+$', p):
        d['serving'] = (('0' + p) if p.startswith('.') else p) + ' oz'
    else:
        d['serving'] = p.lower().replace('oz', 'oz').replace('pcs', 'pcs')
        g = re.search(r'([\d.]+) ?G\b', p)
        if g: d['serving_g'] = g.group(1)
    for k, v in zip(NUT, c[2:13]): d[k] = v
    if any('-' in d[k] for k in NUT): notes.append('the site prints a range across flavors; kept as printed')
    if c[13]: notes.append('allergens: ' + c[13].lower().replace(',', ', '))
    if raw.endswith('**'): notes.append('regional beverage offering')
    elif raw.endswith('*'): notes.append('regional entree / limited time only')
    if sec == 'Fountain & Panda Crafted Beverages': notes.append('portion is the cup size')
    if 'Cub Meal' in sec: notes.append('kids meal portion')
    if name == 'Hi-C Flashin Fruit Punch' and d['serving'] == '12 oz': notes.append('sugars (69 g) print higher than carbs (40 g); kept as printed')
    d['kind'] = 'component' if (sec in COMP or 'Cub Meal' in sec) else 'item'
    d['note'] = '; '.join(notes)
    rows.append(d)
w = csv.DictWriter(open('csv/panda.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'item' for r in rows))
