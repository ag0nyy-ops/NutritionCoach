"""Outback Steakhouse US: raw/outback.txt -> csv/outback.csv. raw is the official full nutrition PDF
(obs-full-nutrition-information.pdf, 'Created: September 2026', linked as 'Download our nutrition information' from
outback.com/nutrition), copied row by row: '# Section' lines, then
'name|qty measure|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
The upper-case sections (AUSSIE-TIZERS .. BREAKFAST) are the airport menu; 'Outback Steakhouse at Amalie Arena' is the
arena stand. Values stay as printed ('<1' kept, '--' left blank)."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
# section -> name suffix that tells repeats of the same dish apart
SUFFIX = {"What's For Lunch?": 'lunch', 'Aussie 3 Course': '3-course', 'Take Home Meals': 'take home',
          'Catering--Individual Packaged Meals': 'catering', 'Catering--Buffet Style': 'catering'}
SIDES = {'Steakhouse Potatoes and Sides', 'FRESHLY MADE SIDES'}
DRINKS = {'Soft Drinks & Spirit Free Beverages', 'Waters', 'Beer: Varies By Location', 'Wine: Varies by Location',
          'Beverages: Cocktails', 'Booze-Free Bevvies'}
def title(s): return ' '.join(w.capitalize() if w.isupper() else w for w in s.replace('AUSSIE-TIZERS', 'Aussie-Tizers').split())
def main(src, out):
    rows, sec, seen, names, airport, dropped = [], None, set(), set(), False, 0
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            raw = line[2:]
            if raw == 'AUSSIE-TIZERS': airport = True
            if raw.startswith('Outback Steakhouse at Amalie'): airport = False
            sec = ('Airport: ' + title(raw)) if airport else ('Amalie Arena' if raw.startswith('Outback Steakhouse at') else raw)
            src_sec = raw; continue
        c = line.split('|'); assert len(c) == 13, line
        name, meas, v = c[0].strip(), c[1].strip(), ['' if x == '--' else x for x in c[2:]]
        if not name: dropped += 1; continue          # one beer row has no name in the PDF
        serving = (meas or '1 Serving').lower()
        if src_sec in DRINKS and serving == '1 serving': serving = '1 drink'
        kind, used = 'item', ''
        low = name.lower()
        if re.search(r' for (side|entree) salads?$', low) or re.search(r'dressing for (side|entree) salads?$', low):
            kind, used = 'component', 'dressing for a side salad' if 'side salad' in low else 'dressing for an entrée salad'
        elif src_sec in ('Plus It Up', 'PLUS IT UP'):
            kind, used = 'component', 'add to a steak or entrée'
        elif re.match(r'add( on)? ', low):
            kind, used = 'component', 'add-on'
        elif src_sec in SIDES:
            kind, used = 'component', 'side choice for an entrée'
        elif src_sec == 'Big Bowl Salads' and low.startswith('outback center-cut sirloin'):
            kind, used = 'component', 'protein for a Big Bowl salad'; name += ' (salad protein)'
        elif src_sec == 'BREAKFAST' and low.startswith('side item--'):
            kind, used = 'component', 'breakfast side'; name = name[len('Side Item--'):].strip().capitalize() + ' (breakfast side)'
        elif src_sec == 'Take Home Meals' and re.search(r'sauce|for bowls|base|^seasoned rice|mac & cheese|^broccoli|mashed', low):
            kind, used = 'component', 'part of a take home bowl or family meal'
        elif src_sec == 'Joey Menu' and re.match(r'fresh fruit|kids fries|kids veg', low):
            kind, used = 'component', 'kids meal side'
        if src_sec == 'Joey Menu' and not re.match(r'kids?\b|joey', low): name += ' (kids)'
        if src_sec in SUFFIX and 'serves' not in low: name += f' ({SUFFIX[src_sec]})'
        if airport: name += ' (airport)'
        if sec == 'Amalie Arena': name += ' (Amalie Arena)'
        note = 'regional' if '(regional)' in low else ''
        key = (name.lower(), serving, tuple(v))
        if key in seen: continue
        seen.add(key)
        if src_sec in SIDES and name == 'Aussie Cheese Fries': name += ' (side)'
        if name.lower() in names: name += ' (second listing)'   # the PDF lists a few dishes twice with different values
        names.add(name.lower())
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items', dropped, 'unnamed dropped')
if __name__ == '__main__': main(*sys.argv[1:])
