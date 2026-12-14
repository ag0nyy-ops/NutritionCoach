"""El Pollo Loco: parse the saved text of the M5 2026 nutrition guide PDF into the build CSV.
Rows are name|serving (oz)|calories|cal from fat|fat|sat fat|trans fat|cholesterol|sodium|carbs|fiber|sugars|protein|allergen X marks.
Drinks print the name once and then a Regular/Large row; two drink names wrap onto a line of their own."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
NUM = re.compile(r'^\d[\d.]*$')
SIZES = ('Regular', 'Large', 'Original', 'Bottle')
NOTES = {'***': 'limited locations', '**': 'Texas and Louisiana locations only', '*': 'dressing not included'}
COMP = re.compile(r'(Sauce|Dressing|Ranch|Sour Cream|Salsa Fresca|Salsa|Salsa Roja|Tortillas \(2\))$')
def fix(s): return s.replace('{e9}', 'é').replace('{f3}', 'ó').replace('(R)', '').strip()
def is_sec(l): w = l.split(' ')[0]; return '|' not in l and len(w) >= 3 and w == w.upper()
def main(raw, out):
    rows = []; sec = None; drink = None; dnote = ''; seen = set()
    for l in open(raw).read().split('\n'):
        if not l.strip() or l.startswith(('## page', 'NUTRITION ')): continue
        if is_sec(l): sec = fix(l).title().replace('(Small)', '(small)').replace('(Entree Only)', '(entrée only)').replace('(Entrée Only)', '(entrée only)').replace('(Without Ice)', '(without ice)'); continue
        if '|' not in l:  # wrapped drink flavor
            drink = f'{drink} {l}'; rows[-1][1] = drink; continue
        p = l.split('|')
        while p and p[-1] == 'X': p.pop()
        p = [x for s in p for x in (s.split(' ') if re.fullmatch(r'\d+ \d+', s) else [s])]
        vals = p[-12:]; head = p[:-12]
        assert len(vals) == 12 and all(NUM.match(v) for v in vals), l
        mark = ''
        head2 = []
        for h in head:
            m = re.fullmatch(r'(.*?)\s*(\*{1,3})', h)
            if m: mark = m[2]; h = m[1]
            if h: head2.append(h)
        size = None
        if head2 and head2[-1] in SIZES: size = head2.pop()
        if sec.startswith('Drinks'):
            if head2: drink = fix(' '.join(head2)); dnote = NOTES.get(mark, '')
            name = drink; mark = mark or next((k for k, v in NOTES.items() if v == dnote), '')
        else:
            name = fix(' '.join(head2))
            m = re.fullmatch(r'(.*?)(?:, (Small|Regular)| \((small|regular|side)\))', name)
            if m: name, size = m[1], (m[2] or m[3]).capitalize()
        unit = 'oz, without ice' if sec.startswith('Drinks') and size != 'Bottle' else 'oz'
        serving = f'{vals[0]} {unit}' + ('' if not size else '')
        if size: serving = f'{size}, {serving}'
        key = (name, serving, tuple(vals))
        if key in seen: continue
        seen.add(key)
        note = NOTES.get(mark, '')
        if re.search(r'\|\d+ \d+\|', l): note = "the PDF prints cholesterol and sodium run together ('80 310'), read as 80 mg and 310 mg"
        kind = 'component' if COMP.search(name) else 'item'
        rows.append([sec, name, serving, '', kind, '', note] + vals[1:])
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows); print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
