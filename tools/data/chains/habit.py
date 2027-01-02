"""The Habit Burger Grill US: raw/habit.txt -> csv/habit.csv. raw is the two HTML tables on
https://www.habitburger.com/nutritional-information/ (page modified 2026-12-02; linked as 'Nutritional Information' from
habitburger.com), copied cell by cell: 'NAME|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein|8 allergen cells'.
Each table opens with a heading row (skipped); a row with one cell is a section heading. Allergen cells are kept in raw
only. Names are upper case on the page and are title-cased here; a trailing portion like '(1 OZ)', '(5PC)', '(2TBS)',
'(1 SLICE)' moves to serving."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SRC = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
KEEP = {'BBQ': 'BBQ', 'DR': 'Dr', 'WITH': 'with', 'ON': 'on', 'AND': 'and', "KID'S": "Kid's"}
def title(s):
    s = s.replace('{c9}', 'É')
    out = []
    for i, w in enumerate(s.split(' ')):
        u = w.upper()
        if u in KEEP and (i or u not in ('WITH', 'ON', 'AND')): out.append(KEEP[u])
        else: out.append('-'.join(p[:1].upper() + p[1:].lower() for p in w.split('-')) if not w.startswith('(') else '(' + w[1:2].upper() + w[2:].lower())
    return ' '.join(out).replace("Kid'S", "Kid's").replace('(With ', '(with ')
UNIT = {'OZ': 'oz', 'PC': 'piece', 'TBS': 'tbsp', 'TBSP': 'tbsp', 'TSP': 'tsp', 'SLICE': 'slice', 'STRIPS': 'strips', 'SCOOP': 'scoop'}
def main(src, out):
    rows, sec = [], ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|')
        if len(c) == 1: sec = title(c[0]); continue
        assert len(c) == 19, line
        if c[1].startswith('Calories'): continue
        name, serving, note = c[0], '', ''
        m = re.search(r'\s*\((\d+) ?(OZ|PC|TBS|TBSP|TSP|SLICE|STRIPS|SCOOP)\)$', name)
        if m: name, serving = name[:m.start()], m.group(1) + ' ' + UNIT[m.group(2)]
        name = title(name)
        if name == 'Classic Ranch': name = 'Classic Ranch Dressing'
        if name == 'Egg, Hardboiled': name = 'Hardboiled Egg'
        kind, used = 'item', ''
        if sec == 'Bread Options': kind, used = 'component', 'bun or bread for burgers and sandwiches (iceberg lettuce = lettuce wrap)'
        elif sec == 'Dressings & Sauces': kind, used = 'component', 'dressing or sauce'
        elif sec == 'Optional Items': kind, used = 'component', 'add-on or swap for burgers, sandwiches, salads and kids meals'
        if sec == "Kid's Meals" and not name.startswith('Kid'): name = "Kid's " + name
        if sec == 'Salads (with Dressing)': note = 'with dressing'
        if sec == 'Desserts (with Whipped Cream)': note = 'with whipped cream'
        nut = dict(zip(SRC, [x.strip() for x in c[1:11]])); nut['cal_from_fat'] = ''
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
