"""Shoney's US: raw/shoneys.txt -> csv/shoneys.csv. raw is the HTML nutrition tables on https://www.shoneys.com/nutrition
(Shoney's 'Nutrition Guide' page, analysis by MenuTrinfo, LLC; footer link 'Nutrition Guide' on shoneys.com), copied row by row
from the page's 19 tables: a header row per table ('Section|Calories|...') then 'name|cal|cal_from_fat|fat|sat|trans|poly|mono|chol|sodium|
potassium|carbs|fiber|sugars|protein'. Rows the page marks as sub-items (class 'sub-item': add-ons and substitutions listed under the item
they go with) start with '> '. The first 12 tables are the menu; the last 7 (Breads to Vegetables) are the page's buffet sections
(ids buffet-breads, buffet-breakfast, buffet-salad, buffet-desserts, buffet-soups, buffet-rotation-vegetables...)."""
import csv, re, sys
SRC = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'poly_fat_g', 'mono_fat_g', 'chol_mg', 'sodium_mg', 'potassium_mg',
       'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g',
       'poly_fat_g', 'mono_fat_g', 'potassium_mg']
BUFFET_FROM = 'Breads'
COMP_SECTIONS = {'Dressings, Sauces & Gravies', 'Sides', 'Buffet Breads', 'Buffet Rotation Vegetables', 'Buffet Vegetables'}
SERV = re.compile(r'^(.*?)(?: - | \()((?:\d+(?:/\d+)?|Whole|Kids) ?(?:fl oz|Each|Slices?|Pieces?|Piece|Cup|cup|Link|Patty|Strip|Pancakes)?)\)?$')
def clean(n):
    return re.sub(r'\s+', ' ', n.replace('{e9}', 'é')).strip()
def split_serving(name):
    if name == 'Re-order (2 Pancakes)': return 'Pancakes Re-order', '2 pancakes'
    m = re.match(r'^(.*) - (\d+ (?:Each|Piece)) (\(.*\))$', name)
    if m: return m.group(1) + ' ' + m.group(3), m.group(2).lower()
    m = SERV.match(name)
    if m and m.group(2) not in ('',):
        return m.group(1).strip(), m.group(2).lower()
    return name, ''
def main(src, out):
    rows, sec, buffet, parent = [], '', False, ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        is_sub = line.startswith('> ')
        c = line[2:].split('|') if is_sub else line.split('|')
        assert len(c) == 15, line
        if c[1] == 'Calories':
            if c[0] == BUFFET_FROM: buffet = True
            sec = ('Buffet ' if buffet else '') + clean(c[0]); continue
        name = clean(c[0]); nut = dict(zip(SRC, [x.strip() for x in c[1:]]))
        name, serving = split_serving(name)
        kind, used, note = 'item', '', ''
        if is_sub:
            kind, used = 'component', parent
        else:
            parent = name + (', ' + serving if serving else '')
            if sec in COMP_SECTIONS: kind, used = 'component', 'side' if 'Gravies' not in sec else 'dressing, sauce or gravy'
            if serving == 'side order' or name.endswith('- Side Order'): pass
        if name.endswith(' - Side Order'):
            name, serving, kind, used = name[:-len(' - Side Order')], 'side order', 'component', 'breakfast side'
        if sec == 'Buffet Vegetables' and 'Gravy' in name: used = 'gravy'
        if buffet: note = 'buffet item'
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **nut))
    # Sub-items repeat under several items: merge identical ones (joining used_in); same name with different values keeps
    # one row per value set, named for the items it goes with.
    groups = {}
    for r in rows: groups.setdefault((r['section'], r['name'], r['serving']), []).append(r)
    final, done = [], set()
    for r in rows:
        k = (r['section'], r['name'], r['serving'])
        if k in done: continue
        done.add(k); g = groups[k]
        vals = {}
        for x in g: vals.setdefault(tuple(x[n] for n in NUT), []).append(x)
        for v, xs in vals.items():
            y = dict(xs[0]); uses = []
            for x in xs:
                if x['used_in'] and x['used_in'] not in uses: uses.append(x['used_in'])
            y['used_in'] = '; '.join(uses)
            if len(vals) > 1: y['name'] = '%s (for %s)' % (y['name'], ' / '.join(re.sub(r' \([^)]*\)', '', u) for u in uses))
            final.append(y)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(final)
    print(len(final), 'rows', sum(r['kind'] == 'item' for r in final), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
