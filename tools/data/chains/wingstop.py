"""Wingstop: raw/wingstop.txt -> csv/wingstop.csv.
raw/wingstop.txt is Wingstop's official Nutritional Guide PDF (April 2025) read glyph by glyph.
Food pages: 'page|R|y|name|serving|15 cells' (cal, fat, sat, trans, chol, sodium, carbs, fiber, sugars,
added sugars, protein, vitamin D mcg, calcium mg, iron mg, potassium mg). The beverage page is a different
table kept as T lines: name ~ portion ~ ml ~ cal ~ fat cal ~ fat ~ sat ~ sugars ~ sodium ~ carbs."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','added_sugar_g',
       'protein_g','vit_d_mcg','calcium_mg','iron_mg','potassium_mg']
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT + ['fat_cal']
SEC = {(0, 'CLASSIC WINGS'): 'Classic Wings', (0, 'BONELESS'): 'Boneless Wings'}
rows, sec = [], None
def row(**k):
    d = dict.fromkeys(COLS, ''); d.update(k); rows.append(d)
for line in open('raw/wingstop.txt').read().rstrip('\n').split('\n'):
    c = line.split('|'); p = int(c[0])
    if c[1] == 'U': continue
    if c[1] == 'T':
        t = c[3].split(':', 1)[1].split(' ~ ')[0] if ':' in c[3] else c[3]
        y = float(c[2])
        if p == 0 and t in ('CLASSIC WINGS', 'BONELESS'): sec = SEC[(0, t)]
        elif p == 1 and t == 'CHICKEN': sec = 'Chicken Tenders' if y > 300 else 'Chicken Sandwich'
        elif p == 2 and t == 'SIDES': sec = 'Sides'
        elif p == 3 and t == 'BEVERAGES': sec = 'Beverages'
        elif p == 3 and sec == 'Beverages':
            segs = [s.split(':', 1)[1] for s in c[3].split(' ~ ')]
            if not re.fullmatch(r'\d+', segs[-1]): continue
            vals = segs[-8:]; head = segs[:-8]
            portion = head[-1]; name = ' '.join(head[:-1])
            name = re.sub(r'- ', ' - ', name).replace('  ', ' ')
            m = re.search(r' (\d+)oz$', name); oz = m.group(1); name = name[:m.start()]
            ml, cal, fat_cal, fat, sat, sug, sod, carb = vals
            row(section='Beverages', name=name, serving=f'{portion} ({oz} fl oz, {ml} ml)', kind='item',
                note='fountain drink; the guide gives no protein, fiber or cholesterol for drinks',
                cal=cal, fat_cal=fat_cal, fat_g=fat, sat_fat_g=sat, sugar_g=sug, sodium_mg=sod, carb_g=carb)
        continue
    name, serving, cells = c[3], c[4], c[5:]
    m = re.match(r'^(.*?)\s*\(([\d.]+)g\)$', serving)
    size, grams = (m.group(1), m.group(2)) if m else (serving, '')
    if size == '1ea': size = '1 piece' if sec in ('Classic Wings', 'Boneless Wings', 'Chicken Tenders') else '1 each'
    if size == '1ea' or size == '1 each': size = '1 each'
    size = size.replace('3.25oz Cup', '3.25 oz cup').replace('5 Sticks', '5 sticks')
    size = re.sub(r'^(\d+)oz$', r'\1 oz', size); size = re.sub(r'^(\d+)ea$', r'\1 pieces', size)
    kind, note, used = 'item', '', ''
    if sec in ('Classic Wings', 'Boneless Wings', 'Chicken Tenders'):
        kind = 'component'; name = f'{name}'
        note = 'per piece, sauced or rubbed in this flavor; an order is a count of pieces in one or more flavors'
        used = 'wing and tender combos by piece count'
    elif sec == 'Chicken Sandwich':
        name = f'{name} Chicken Sandwich'
    elif sec == 'Sides':
        for sz in ('Regular', 'Large'):
            if name.endswith(' ' + sz): name = name[:-len(sz) - 1]; size = f'{sz} ({size})'
        if name.endswith('Dip'): kind = 'component'; used = 'dip cup with wings or tenders, or sold alone'
        if name.startswith('Veggie Sticks'): used = 'comes with wing orders'
    row(section=sec, name=name, serving=size, serving_g=grams, kind=kind, used_in=used, note=note,
        **dict(zip(NUT, cells)))
w = csv.DictWriter(open('csv/wingstop.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows))
