"""Black Bear Diner US: raw/blackbear.txt -> csv/blackbear.csv. raw is the dish list behind Black Bear Diner's nutrition
widget (blackbeardiner.com/nutrition/ links 'See Nutrition & Allergen Information' to app.everybite.com/widget/black-bear),
read from the widget's own data, one row per dish:
'category|name|serving grams|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Rows with 0 g and all-zero nutrients are placeholders (Soft Drink, Kids' Soft Drink, It's A Wrap Buffet, Butter Chip) and are
dropped. A dish repeated in a second category with the same numbers is kept once (catering and family meals excepted)."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
COMP_SEC = {'Choice of Side', 'Extras & Condiments'}
NOTE_SEC = {'Catering Menu': 'catering order (whole tray or box)', 'Family Meals': 'family meal (serves several)',
            'Regional Specials': 'regional special, select locations', 'Holiday Specials': 'seasonal holiday special'}
def uni(s):
    return re.sub(r'\{([0-9a-f]+)\}', lambda m: chr(int(m.group(1), 16)), s).replace('(R)', '')
def main(src, out):
    rows, seen, seenv = [], set(), set()
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = l.split('|'); assert len(c) == 14, l
        sec, name, g, v = c[0], uni(c[1]), c[2], c[3:]
        if g in ('0', '') and all(x in ('0', '') for x in v): continue
        if sec not in NOTE_SEC and sec != 'Catering Menu' and (name, tuple(v)) in seenv: continue
        seenv.add((name, tuple(v)))
        note, serving, kind, used = [], '', 'item', ''
        if name.endswith('*'): name = name[:-1]; note.append('marked * in the guide (cooked to order)')
        m = re.match(r'(.*) - (Large|Small)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*) \((Bottle|Glass)\)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(Bowl|Cup) of (Chili|Soup)(?: \((Soup of the Day)\))?$', name)
        if m: name, serving = m.group(2) if not m.group(3) else 'Soup of the Day', m.group(1).lower()
        m = re.match(r'(.*) (\d) pcs$', name)
        if m: name, serving = m.group(1), m.group(2) + ' pieces'
        if sec in COMP_SEC:
            kind, used = 'component', 'entr\u00e9e side choice' if sec == 'Choice of Side' else 'condiment'
        if re.match(r'(Add-On |Add |Loaded Side)', name):
            kind = 'component'
            used = {'Diner Classics': 'add-on side for Diner Classics', 'Griddle': 'griddle topping'}.get(sec, 'add-on')
        if sec in NOTE_SEC: note.append(NOTE_SEC[sec])
        if 'Available in limited locations only' in name:
            name = name.replace(' (Available in limited locations only)', ''); note.append('limited locations only')
        nut = dict(zip(NUT, v))
        r = dict(section=sec, name=name, serving=serving, serving_g=g if g != '0' else '', kind=kind, used_in=used,
                 note='; '.join(note), **nut)
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
