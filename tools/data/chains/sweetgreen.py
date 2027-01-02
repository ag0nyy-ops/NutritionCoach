"""Sweetgreen: parse the saved text of sweetgreen.com/nutrition/nomad (nutrition tables + ingredient builds) into the build CSV."""
import csv, re, sys
COLS = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
SERVING = {'Warm Plates':'1 plate','Wraps':'1 wrap','Bowls':'1 bowl','Salads':'1 salad','Kids Meals':"1 kids' meal",'Sides':'1 side','Dessert':'1 piece','Drinks':'1 drink'}
def main(src, out):
    lines = open(src).read().split('\n')
    tables, builds, sec, mode = {}, {}, None, None
    i = 0
    while i < len(lines):
        l = lines[i]
        if l.startswith('## SRC'): break
        if l.startswith('## ING '):
            sec, mode = l[7:], 'ing'; i += 1
            first = True
            while i < len(lines) and not lines[i].startswith('## '):
                name = lines[i][4:] if first else lines[i]; first = False
                builds[(sec, name)] = lines[i+1]; i += 2
            continue
        if l.startswith('## '):
            sec, mode = l[3:], 'tab'; tables[sec] = []; i += 2; continue
        tables[sec].append(l.split('|')); i += 1
    rows, seen = [], set()
    for sec, body in tables.items():
        for r in body:
            assert len(r) == 13, r
            full = r[0].replace('{f1}', 'ñ')
            name, serving = full, SERVING[sec]
            m = re.match(r'^(.*) \((Regular|Large)\)$', full)
            if m and sec == 'Drinks':
                name, serving = m.group(1), m.group(2) + ' drink'
            nums = [v.replace(',', '') for v in r[2:12]]
            g = '' if r[1] == '-' else r[1]
            b = builds.get((sec, r[0]), '').replace('{f1}', 'ñ')
            note = 'default build: ' + b if re.search(r'\(\d+g\)', b) else ''
            key = (sec, name, serving); assert key not in seen, key; seen.add(key)
            rows.append([sec, name, serving, g, 'item', '', note] + nums)
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
