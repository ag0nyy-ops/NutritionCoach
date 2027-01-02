"""Red Robin US: raw/redrobin.txt -> csv/redrobin.csv. raw is Red Robin's Nutritional Guide PDF
(redrobin.com/sites/default/files/2023-12/0124_NS_US-ALL.pdf, 'Live Date: 10/02/2023', footer US-ALL_0124), linked as
'download a PDF here' from redrobin.com/nutrition-information, read row by row:
'name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. From page 4 on, lines that only held
(R)/TM marks and the repeated column headers were left out of raw. Burgers, sandwiches and kids meals are listed
without sides; the build-your-own parts (buns, patties, cheeses, sides, sauces, dressings) are kept as components."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
COMP = {'SALAD DRESSINGS': 'salad dressing (2 oz with a side salad, 3 oz with an entrée salad)', 'SUBSTITUTIONS & SIDES': 'side or add-on',
        'FUN WITH BUNS': 'bun choice for a burger', 'PICK YOUR PROTEIN': 'patty choice for a burger', 'CHEESES': 'cheese for a burger',
        'DIPPING SAUCES': 'dipping sauce'}
def clean(s):
    s = s.replace('{221a}', '').replace('{2020}', '').replace('{f1}', 'ñ').replace('{e9}', 'é').replace('{c9}', 'É').replace('*', '')
    return re.sub(r'\s+', ' ', s).strip()
SIZES = [(r'^(.*?) (\d+(?:\.\d+)?) ?oz\.?( Bottle| Can)?$', lambda m: f'{m.group(2)} fl oz' + (m.group(3) or '').lower()),
         (r'^(.*?) (Adult|Kid|Monster|Bowl|Cup)$', lambda m: m.group(2)), (r'^(.*?) \((High|Low)\)$', None),
         (r'^(.*?) (\d+) pieces$', lambda m: f'{m.group(2)} pieces'), (r'^(.*?) \((8)oz\)$', lambda m: '8 oz'),
         (r'^(.*?) \(per serving\)$', lambda m: '1 serving'), (r'^(.*?) (\d)oz$', lambda m: f'{m.group(2)} oz')]
def main(src, out):
    rows, sec, sub = [], None, None
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if l.startswith('## '): continue
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1)
            if fs == '16.0': sec, sub = clean(h).replace(' continued', ''), None
            elif fs == '7.0': sub = clean(h)
            continue
        c = l.split('|'); assert len(c) == 12, l
        name, v = clean(c[0]), [x.strip() for x in c[1:]]
        if name.endswith(' .0') and '' in v: name = name[:-3]; v[v.index('')] = '0'
        note = []
        if '(Select Locations Only)' in name: note.append('select locations only'); name = re.sub(r'\s*\(Select Locations Only\)', '', name)
        if 'New Mexico Only' in name: note.append('New Mexico only'); name = name.replace(' (New Mexico Only)', '')
        if 'School Lunch Program' in name: note.append('school lunch program only'); name = name.replace(' Available only for the School Lunch Program', '')
        if sub and sub.startswith('Jump Starters'): name += ' (Jump Starter)'; note.append('select locations only')
        name = name.replace('(Entree) ', '').replace('Includes Steak Fries', 'with Steak Fries')
        serving = None
        for pat, f in SIZES:
            m = re.match(pat, name)
            if m:
                if f is None:
                    name = m.group(1); note.append(('higher' if m.group(2) == 'High' else 'lower') + ' end of the printed range')
                    serving = 'high' if m.group(2) == 'High' else 'low'
                else: name, serving = m.group(1).strip(), f(m)
                break
        if serving and sec not in ('BEER', 'WINE'): serving = serving.replace(' fl oz', ' oz')
        m = re.search(r' \((one slice|two slices|three slices|crumbles|per cookie)\)', name)
        if m: serving = {'per cookie': '1 cookie'}.get(m.group(1), m.group(1)); name = name.replace(m.group(0), '')
        if sec == 'KIDS MENU': name += ' (kids)' if not name.startswith(("Red's", 'Lil')) else ''
        kind = 'component' if sec in COMP else 'item'
        used = COMP.get(sec, '')
        if sec == 'APPETIZERS' and sub == 'Wings' and ' with ' in name and not name.startswith(('Saucy', 'Bar Wing')):
            kind, used = 'component', 'wing sauce side (as printed)'
        secname = {'OUR BURGERS': 'Burgers', 'VEGGIE & MORE': 'Veggie & More', 'TAVERN BURGERS': 'Tavern Burgers', 'ENTRÉES': 'Entrées',
                   'SANDWICHES & WRAPS': 'Sandwiches & Wraps', 'SALADS & SOUPS': 'Salads & Soups', 'KIDS MENU': 'Kids Menu',
                   'MILKSHAKES AND MALTS': 'Milkshakes & Malts', 'FROM THE BAR': 'From the Bar'}.get(sec, sec.title())
        rows.append(dict(section=secname, name=name, serving=serving or '1 serving', kind=kind, used_in=used, note='; '.join(note), **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
