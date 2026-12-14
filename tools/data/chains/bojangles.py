"""Bojangles: parse the saved text of the 2025 menu nutrition wall sign PDF into the build CSV.
The page has three side-by-side panels; each row is name|size|calories|cal from fat|fat|sat fat|trans fat|
cholesterol|carbohydrates|sodium|sugar|protein|dietary fiber (the sign's own column order), then allergen marks.
Lone (R) and TM lines are trademark marks printed on their own baseline and are skipped."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
NUM = re.compile(r'^\d*\.?\d+$')
SIZE = {'Sm': 'Small', 'Ind.': 'Individual', 'Medium': 'Medium', 'Picnic': 'Picnic', 'Regular': 'Regular', 'Small': 'Small', 'Large': 'Large'}
COMP = re.compile(r'^(Add |.*Sauce$|.*Dressing$|Ken\'s Thousand Island|Ken\'s Fat Free Ranch|.*Croutons$)')
def fix(s): return re.sub(r'\s+', ' ', s.replace('(R)', '®').replace('^TM', '™').replace('{f1}', 'ñ').replace('*', '')).strip()
def is_head(l): t = l.split('|')[0]; return re.fullmatch(r"[A-Z' ]{4,}", t) is not None
def serving(size):
    if size in SIZE: return SIZE[size]
    m = re.fullmatch(r'(\d+) pc', size)
    if m: return '1 piece' if m[1] == '1' else f'{m[1]} pieces'
    if size == '1 Bowl': return '1 bowl'
    if size == '1/2 Gal': return 'half gallon'
    return re.sub(r'(\d)oz$', r'\1 oz', size)
def main(raw, out):
    rows = []; sec = None; secnote = ''; pending = None; tail = False; skip = False
    for l in open(raw).read().split('\n'):
        if l.startswith('## panel'): skip = False; continue
        if skip or l in ('(R)', '^TM'): continue
        if l.startswith('*Only'): skip = True; continue
        if is_head(l):
            p = l.split('|'); sec = p[0].title().replace("'S", "'s").replace('Fixin\'s', "Fixin's"); secnote = p[1] if len(p) > 1 else ''; tail = False; continue
        p = [x for x in l.split('|') if x != 'X']
        if len(p) < 12:
            if tail: rows[-1][1] = fix(rows[-1][1] + ' ' + l); rows[-1][6] = note_for(l, rows[-1][6]); tail = False
            else: pending = l
            continue
        vals = p[-11:]; head = p[:-11]
        assert all(NUM.match(v) for v in vals), l
        vals = [('0' + v if v.startswith('.') else v) for v in vals]
        cal, calfat, fat, sat, trans, chol, carb, sod, sugar, prot, fiber = vals
        if len(head) == 1: name, size = pending, head[0]; tail = True; pending = None
        else: name, size = head[0], head[1]; tail = False
        notes = []
        if '*' in name or '*' in l: notes.append('only at participating stores')
        raw_name = name
        name = fix(name)
        sv = serving(size)
        m = re.fullmatch(r'(.*?) \((\d+)oz\)', name)
        if m: name = m[1]; sv = f'{sv}, {m[2]} oz'
        m = re.fullmatch(r'Bo Bites™? (\d+)pc Ala Carte', name)
        if m: name = 'Bo Bites™ (a la carte)'
        if sec == 'Salads' and secnote: notes.append('dressing and croutons not included')
        if sec == "Kids' Meal": notes.append('kids meal with water, green beans and a biscuit, as the sign heads the section')
        if sec == 'Salads' and name == 'Garden Salad' and any(r[1] == 'Garden Salad' for r in rows): notes.append('the sign lists Garden Salad twice with different values and does not say how they differ'); name = 'Garden Salad (second listing)'
        if name in ('Cajun Filet Biscuit', "Bo's Chicken Biscuit"): notes.append('the sign prints the same values for the Cajun Filet Biscuit and Bo\'s Chicken Biscuit')
        if float(sugar) > float(carb): notes.append('the sign prints more sugar than carbs; kept as printed')
        kind = 'component' if COMP.match(name) else 'item'
        rows.append([sec, name, sv, '', kind, '', '; '.join(notes), cal, calfat, fat, sat, trans, chol, sod, carb, fiber, sugar, prot])
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows); print(len(rows), 'rows')
def note_for(l, n):
    if '*' in l and 'participating' not in n: return '; '.join(x for x in [n, 'only at participating stores'] if x)
    return n
if __name__ == '__main__': main(*sys.argv[1:])
