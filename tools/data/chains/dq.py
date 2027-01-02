"""Dairy Queen: raw/dq.txt (food + treats tables) and raw/dq_bk.txt (breakfast table) -> csv/dq.csv.
Lines are 'S|<section>' or cells joined by '|', copied from the official tables on dairyqueen.com."""
import csv, re
STD = ['cal','fat_cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
SUP = ['serving_g','cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g',
       'vit_a_dv_pct','vit_c_dv_pct','calcium_dv_pct','iron_dv_pct','vit_b6_dv_pct','vit_b12_dv_pct','vit_e_dv_pct']
COLS = ['section','name','serving','serving_g','kind','note'] + STD + SUP[11:]
SIZE = re.compile(r"^(Mini|Small|Medium|Large|Kids'?|Extra Large|XLarge|Double|Triple|Single|Regular|Original|\d+ (pc|Piece)|\d+ oz|RTD|Store Made|Manufactured|6 Pack)$", re.I)
COMP_SECTIONS = {'DRESSING, SAUCES, AND DIPS', 'MOBILE ADD ONS', 'SUPPLEMENTAL FACTS'}
COMP_NAMES = {'Make It A Malt Adds', 'Add DQ Sprinkles', 'American Cheese', 'Pepper Jack Cheese', 'Shredded Cheese', 'Swiss Cheese'}
def clean(n): return n.replace('(R)', '').replace('^TM', '').replace('  ', ' ').strip()
def split(sec, n):
    if sec == 'MOBILE ADD ONS' and ' - ' in n:
        a, b = n.split(' - ', 1); return a, b
    m = re.match(r'^(.*?)\s*-\s*([^-]+)$', n)
    if m and SIZE.match(m.group(2).strip()):
        base, s = m.group(1).strip(), m.group(2).strip()
        m2 = re.match(r'^(.*?)\s*-\s*([^-]+)$', base)   # "Buster Bar- 6 Pack - Store Made"
        if m2 and SIZE.match(m2.group(2).strip()): base, s = m2.group(1).strip(), m2.group(2).strip() + ', ' + s
        return base, s
    m = re.match(r"^(Fries|Onion Rings), (.+)$", n)
    if m: return m.group(1), m.group(2)
    m = re.match(r'^(.*) \((\d+)\)$', n)
    if m: return m.group(1), m.group(2) + ' (count)'
    return n, ''
rows, seen_lt = [], 0
for path, part in (('raw/dq.txt', 'ft'), ('raw/dq_bk.txt', 'bk')):
    sec = None
    for line in open(path).read().rstrip('\n').split('\n'):
        if line.startswith('S|'):
            sec = line[2:].replace('(R)', '').strip()
            if sec == 'LIMITED TIME':
                seen_lt += 1; sec = 'LIMITED TIME (FOOD)' if seen_lt == 1 else 'LIMITED TIME (TREATS)'
            continue
        c = line.split('|')
        if c[0] == 'Menu Item': continue
        name, serving = split(sec, clean(c[0]))
        d = dict.fromkeys(COLS, ''); d.update(section=sec, name=name, serving=serving)
        notes = []
        if sec == 'SUPPLEMENTAL FACTS':
            for k, v in zip(SUP, c[1:]): d[k] = '' if v == '-' else v
            if len(c) > 19 and c[19]: notes.append('allergens (published codes): ' + c[19])
            notes.append("'-' in the table left empty; vitamins are % Daily Value")
        else:
            vals = c[1:12]
            if name.startswith('Parmesan Garlic Sauced') and serving == '4 Piece':
                d.update(cal=vals[0], fat_cal=vals[1], fat_g=vals[2], sat_fat_g=vals[3])
                notes.append('the published row is shifted (11 numbers with one missing, last value repeated); only calories through saturated fat are kept')
            else:
                for k, v in zip(STD, vals): d[k] = v
            if len(c) > 12 and c[12]: notes.append('allergens (published codes): ' + c[12])
        d['kind'] = 'component' if (sec in COMP_SECTIONS or name in COMP_NAMES) else 'item'
        d['note'] = '; '.join(notes)
        rows.append(d)
w = csv.DictWriter(open('csv/dq.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind']=='item' for r in rows))
