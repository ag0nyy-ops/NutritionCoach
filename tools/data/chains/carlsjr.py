"""Carl's Jr.: parse the saved text of carlsjr.com/nutritional_info (9 tables) into the build CSV.
Rows are name|serving size|calories..protein; 'a / b / c' cells are Small / Medium / Large. Allergen column dropped."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
def cell(v): v = v.strip(); return '' if v == '-' else (str(int(v)) if re.fullmatch(r'0\d+', v) else v)
def main(raw, out):
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    sec = None; n = 0
    for l in open(raw).read().split('\n'):
        if l.startswith('# '):
            sec = l[2:].split(':')[0].title().replace("'S", "'s").replace('^Tm', '^TM').replace('(R)', '(R)'); continue
        p = l.split('|'); name = p[0]
        note = ''
        if name.endswith('**'): name = name[:-2]; note = 'marked ** on the page'
        kind = 'component' if sec == 'Dipping Sauces' else 'item'
        if '/' in p[2]:   # three sizes in one row
            base = name.split(' - ')[0]
            for i, size in enumerate(['Small','Medium','Large']):
                vals = [cell(re.split(r'\s*/\s*', c)[i]) for c in p[1:]]
                w.writerow([sec, base, size, vals[0], kind, '', note] + vals[1:]); n += 1
            continue
        serving, sg = '1 item', cell(p[1])
        if sg.endswith('oz'): serving, sg = sg, ''
        m = re.match(r'(.*) - (Single|Double|Triple)$', name)
        if m: name, serving = m[1], m[2]
        if name == 'Diet Dr Pepper(R)' and serving == '32 oz': note = 'sodium printed as 1184 mg (the other sizes run 70-136)'
        if name.startswith('Natural-Cut Fries'): note = 'fiber and sugar printed as 3/5/06 and 3/4/05; read as 3/5/6 and 3/4/5'
        w.writerow([sec, name, serving, sg, kind, '', note] + [cell(c) for c in p[2:]]); n += 1
    print(n, 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
