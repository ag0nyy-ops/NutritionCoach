"""Bonchon US: raw/bonchon.txt -> csv/bonchon.csv. raw is the 'Nutritional Information' PDF
(https://bonchon-brand.files.svdcdn.com/production/Downloads/Nutrition-Facts_2026-july-2026.pdf, 'Nutrition-Facts_2026-july-2026',
linked as 'Download' from https://www.bonchon.com/downloads/nutritional-information), pages 2-6 (pages 7-9 are allergens).
Rows were rebuilt from the text layer: each page has two tables side by side; names wrap above/below their value line and are
joined with ' / '. Row format: 'page|half|section|name|units|cal|fat_cal|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein'
(units = pieces for fried chicken and desserts, ounces for the other tables). An empty section continues the one above.
Names starting with '+' or '-' are versions of the item above them."""
import csv, re, sys
VAL = ['units', 'cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = VAL[1:]
def main(src, out):
    rows, seen, sec, base, counts = [], set(), '', '', {}
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|'); assert len(c) == 16, line
        if c[2]: sec = c[2]
        name = c[3]; v = dict(zip(VAL, c[4:]))
        name = name.replace('Bul- / gogi', 'Bulgogi').replace(' / (', ' (').replace(' / ', ' ')
        note = []
        if 'Potsickers' in name: name = name.replace('Potsickers', 'Potstickers'); note.append("printed 'Potsickers'")
        name = re.sub(r'(Potstickers) (Soy Garlic|Spicy)$', r'\1 (\2)', name)
        if name == 'Miso Soup' and sec == 'SALADS': continue  # printed again, same values, under Sides
        kind, used, serving = 'item', '', ''
        section = sec.title().replace(', Wraps & Tacos', ', Wraps & Tacos')
        if sec == 'SIGNATURE FRIED CHICKEN':
            m = re.match(r'(Small|Medium|Large) (Wings|Drumsticks|Strips|Boneless|Combo) (SPICY|SOY GARLIC|Korean BBQ|Yangnyeom|Classic Crunch)$', name)
            assert m, name
            flavor = m.group(3).title() if m.group(3).isupper() else m.group(3)
            name = f'{m.group(2)} ({flavor})'
            serving = f'{m.group(1).lower()} ({v["units"]} pcs)'
            k = (name, m.group(1)); counts[k] = counts.get(k, 0) + 1
        elif sec == 'DESSERT':
            serving = f'{v["units"]} pc' if v['units'] == '1' else f'{v["units"]} pcs'
            if name != 'Korean Donuts': name = f'Dessert flavor: {name}'; note.append("listed by flavor under DESSERT, per piece")
        else:
            if name[0] in '+-':
                sep = ' + ' if name[0] == '+' else ' - '
                name = base + sep + name[1:].strip()
            else:
                base = name
            serving = '1 each' if v['units'] == '1' else f'{v["units"]} oz'
            if sec == 'SIDES': kind, used = 'component', 'side'
        nut = {k: v[k] for k in NUT}
        key = (name, serving, tuple(nut.values()))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=section, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **nut))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
