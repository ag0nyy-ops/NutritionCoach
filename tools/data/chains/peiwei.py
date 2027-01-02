"""Pei Wei US: raw/peiwei.txt -> csv/peiwei.csv. raw is the HTML nutrition tables on https://www.peiwei.com/nutritional-information/
(linked as 'Nutritional Info' in the site menu and 'Nutritional Information' in the footer), copied cell by cell:
'name|servings per portion|cal per serving|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Each table starts with its heading row and a second (hidden, mobile) heading row; both are skipped. Values are per
serving; most entrees and bowls list 2 servings per portion, so those rows are a half portion (serving '1/2 portion').
The Gluten-Free and Tofu Entrees tables repeat rows from other tables: exact repeats are dropped and the kept row gets a
'gluten-free menu' note. Fixes: '60 (1 pc)'/'70 (1pc)' calorie cells give 1-piece servings, '300mg' sodium loses its
unit, 'Mixes Salad Greens' -> 'Mixed Salad Greens'. Fountain Drink is printed as ranges: the highest value is shown."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def clean(n):
    for a, b in (('{e9}', 'é'), ('{c9}', 'É'), ('(R)', '')):
        n = n.replace(a, b)
    return re.sub(r'\s+', ' ', n).strip()
def main(src, out):
    rows, index, sec = [], {}, ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|'); assert len(c) == 13, line
        if c[1].upper() == 'SERVINGS PER PORTION':
            if c[1] == 'SERVINGS PER PORTION': sec = clean(c[0]).title().replace('Entrées', 'Entrées')
            continue
        name, per = clean(c[0]), c[1]
        v = [x.strip() for x in c[2:]]
        serving, note = [], []
        m = re.match(r'^(\d+) \((\d+) ?pc\)$', v[0])
        if m: v[0] = m.group(1); serving.append(m.group(2) + ' piece')
        v[6] = re.sub(r'mg$', '', v[6])
        if any('-' in x for x in v):
            rng = ', '.join(f'{k} {x}' for k, x in zip(NUT, v) if '-' in x)
            note.append('varies by drink: the site gives ranges (' + rng + '); the highest value is shown')
            v = [x.split('-')[-1] for x in v]
        m = re.search(r'\s*\((1 pc|6 ct|Bowl)\)$', name)
        if m:
            name = name[:m.start()]; serving.append({'1 pc': '1 piece', '6 ct': '6 count', 'Bowl': 'bowl'}[m.group(1)])
        m = re.search(r' - Regular$', name)
        if m: name = name[:m.start()]
        if name == 'Mixes Salad Greens': name = 'Mixed Salad Greens'
        if per == '2': serving.insert(0, '1/2 regular portion' if m else '1/2 portion'); note.insert(0, 'values per serving; the site lists 2 servings per portion')
        elif per != '1': raise ValueError(line)
        kind, used = 'item', ''
        if sec in ('Grains', 'Greens', 'Noodles'): kind, used = 'component', 'base for entrées'
        nut = dict(zip(NUT, v))
        key = (name.lower(), tuple(v))
        if key in index:
            if sec == 'Gluten-Free':
                r = index[key]
                if 'gluten-free menu' not in r['note']: r['note'] = '; '.join(x for x in (r['note'], 'gluten-free menu') if x)
            continue
        if sec == 'Gluten-Free': note.append('gluten-free menu')
        r = dict(section=sec, name=name, serving=', '.join(serving), kind=kind, used_in=used, note='; '.join(note), **nut)
        index[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
