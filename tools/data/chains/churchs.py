"""Church's Texas Chicken: parse the saved text of the nutrition and allergen PDF into the build CSV.
Each saved line is y|segments (allergen columns already dropped). Nutrient column order on the guide:
Portion, Calories, Calories from Fat, Total Fat, Saturated Fat, Trans Fat, Cholesterol, Sodium,
Carbohydrates, Dietary Fiber, Sugars, Protein. Items sold in several sizes or counts print the name once,
centred between its size rows, so rows are grouped into runs of rising size and each run takes the name
printed inside it. Page 1 sections come from the rotated side labels (split at the gaps between blocks);
page 2 is Beverages, whose rotated label letters print as stray single letters and are skipped."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
VAL = re.compile(r'^(<\d+|\d*\.?\d+)$')
RANK = {'REG.': 1, 'MED.': 2, 'LG.': 3}
SIZE = {'REG.': 'Regular', 'MED.': 'Medium', 'LG.': 'Large'}
PIECES = re.compile(r'^(WING|LEG|THIGH|BREAST|TENDER|BONELESS WING|JALAPE.*O CHEESE BOMBERS|JALAPE.*O PEPPER|HONEY-BUTTER BISCUIT|APPLE PIE|DINNER ROLLS|BACON$|SAUSAGE PATTY)')
SMALL = {'AND', 'WITH', 'OF'}
def fix(s):
    s = s.replace('{d1}', 'Ñ').replace('(R)', '®').replace('^TM', '™').replace('*', '')
    s = ' '.join(w.capitalize() if w.upper() not in SMALL else w.lower() for w in s.split(' '))
    s = re.sub(r"(['-])(\w)", lambda m: m[1] + (m[2] if m[1] == "'" else m[2].upper()), s)
    s = s.replace('Ñ', 'ñ').replace("'S", "'s").replace('Bbq', 'BBQ').replace('Hi-C', 'Hi-C').replace('Cob ', 'COB ').replace('Dr ', 'Dr ')
    return s.replace(' - ', ' - ').strip()
def section(page, y):
    if page == 2: return 'Beverages'
    if y >= 710: return 'Main Courses'
    if y >= 440: return 'Sides & Desserts'
    if y >= 335: return 'Sauces & Gravy'
    if y >= 215: return 'Breakfast'
    return 'Local Favorites'
def rank(size):
    size = size.replace(' ', '')
    return RANK.get(size, None) or float(size)
def main(raw, out):
    rows = []; groups = []; page = 0
    for l in open(raw).read().split('\n'):
        if l.startswith('## page'): page = int(l.split()[-1]); continue
        p = l.split('|'); y = int(p[0]); s = p[1:]
        if y < 120 or y > 910 or (page == 2 and y >= 880): continue
        s = [x for x in s if x != '(R)']
        if s and re.fullmatch(r'[A-Z]', s[0]) and len(s) > 1: s = s[1:]
        if not s or (len(s) == 1 and re.fullmatch(r'[A-Z]|\(R\)', s[0])): continue
        notes = []
        if s[-1].endswith(' {2022}'): s[-1] = s[-1][:-7]
        if len(s) == 1 and s[0] == '200': continue
        if len(s) == 1:
            name = s[0]; g = groups[-1]
            if g['name'] is None and g['sec'] == section(page, y): g['name'] = name
            else: groups.append({'name': name, 'sec': section(page, y), 'rows': [], 'last': 0, 'sized': None})
            continue
        if len(s) == 11 and s[0] == 'LG.':
            # Dr Pepper large: the guide prints its sodium (200) a little above the row's baseline.
            s = s[:7] + ['200'] + s[7:]; notes.append('sodium printed slightly above the row on the guide; placed in the sodium column')
        vals = s[-11:]; head = s[:-11]
        assert len(head) in (1, 2) and all(VAL.match(v) for v in vals), l
        name = head[0] if len(head) == 2 else None; size = head[-1]
        g = groups[-1] if groups else None
        r = rank(size)
        new = (g is None or g['sec'] != section(page, y) or r <= g['last'] or g.get('sized') != (size.replace(' ', '') in RANK)
               or (name and g['name'] and name != g['name']))
        if new:
            g = {'name': None, 'sec': section(page, y), 'rows': []}; groups.append(g)
        if name: g['name'] = name
        g['last'] = r; g['sized'] = size.replace(' ', '') in RANK; g['rows'].append((size.replace(' ', ''), vals, notes))
    for g in groups:
        if not g['rows']: continue
        assert g['name'], g
        nm = fix(g['name'])
        for size, vals, notes in g['rows']:
            if size in SIZE: sv = SIZE[size]
            elif PIECES.match(g['name']): n = int(size); sv = '1 piece' if n == 1 else f'{n} pieces'
            else: sv = '1 serving' if size == '1' else size
            kind = 'component' if g['sec'] == 'Sauces & Gravy' else 'item'
            nt = list(notes)
            if float(vals[9].lstrip('<')) > float(vals[7].lstrip('<')): nt.append('the guide prints more sugar than carbs; kept as printed')
            if float(vals[3].lstrip('<')) > float(vals[2].lstrip('<')): nt.append('the guide prints more saturated fat than total fat; kept as printed')
            if nm == 'Grits': nt.append('the guide prints 23 g fiber; kept as printed')
            if nm in ('Chicken Sandwich - Original', 'Chicken Sandwich - Spicy') : nt.append('the guide prints the same fat, sodium and macros for both sandwiches')
            cal, calfat, fat, sat, trans, chol, sod, carb, fib, sug, prot = vals
            rows.append([g['sec'], nm, sv, '', kind, '', '; '.join(nt), cal, calfat, fat, sat, trans, chol, sod, carb, fib, sug, prot])
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows); print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
