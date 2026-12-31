"""raw/<chain>.txt (`pdftotext -raw` of the chain's nutrition PDF) -> csv/<chain>.csv, for guides that print one dish per
line with every value after the name. Usage: rawrows.py <chain> raw.txt out.csv. Per-chain layout is in CHAINS:
the value columns, which lines are section headings, and which parts of the file to skip."""
import csv, re, sys
N = r'(?:<\s?\d+(?:\.\d+)?|less than \d+(?:\.\d+)?(?: ?m?g)?|\d[\d,]*(?:\.\d+)?|\.\d+|-)'
BASE = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg']
CHAINS = {
 'yardhouse': dict(cols=BASE + ['protein_g', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g'], start='APPS rr', first='Apps', stop='ALLERGEN GUIDE',
                   section=lambda t: bool(re.fullmatch(r"(GS )?[A-Z0-9 &,'+\-]{4,}( #N/A)*", t)) and not t.startswith('#')),
 'bjs': dict(cols=BASE + ['sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g'], start='SHAREABLE APPETIZERS',
             section=lambda t: bool(re.fullmatch(r"[A-Z0-9 &,'+\-]{5,}", t)) and not t.startswith(('1126', 'NOVEMBER', 'NUTRITIONAL'))),
 'firstwatch': dict(cols=BASE + ['sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g'], start='2026 HOLIDAY SEASONAL LTO MENU',
                    section=lambda t: bool(re.fullmatch(r"[A-Z0-9 &,'’+\-()/.]{4,}", t)) and t not in ('ALLERGEN GUIDE', 'TREE NUTS', 'PEANUTS', 'EGGS SOY', 'MILK SHELLFISH GLUTEN', 'CELERY', 'SESAME') and 'ALLERGEN' not in t),
 'cheddars': dict(cols=BASE + ['protein_g', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g'], start='APPETIZERS', section=lambda t: caps(t)),
 'ocharleys': dict(cols=BASE + ['sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g'], start='APPETIZERS', section=lambda t: caps(t)),
 'captainds': dict(cols=BASE[:5] + ['poly_fat_g', 'mono_fat_g', 'chol_mg', 'sodium_mg', 'potassium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g'],
                   start='Core - Add Ons & Appetizers', section=lambda t: bool(re.match(r'(Core|LTO|Limited|Catering|Family|Beverage|Regional|Test)\b[^0-9]*$', t))),
 'capitalgrille': dict(cols=['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'sodium_mg', 'carb_g', 'protein_g', 'fiber_g', 'cal_from_fat', 'chol_mg', 'sugar_g'],
                       start='APPETIZERS', section=lambda t: caps(t)),
 'eddiev': dict(cols=['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'sodium_mg', 'carb_g', 'protein_g', 'fiber_g', 'cal_from_fat', 'chol_mg', 'sugar_g'],
                start='OYSTER BAR', section=lambda t: caps(t)),
}
PER = r'\(nutritionals listed are[^)]*\)'      # a note printed inside or beside dish names
def caps(t): return bool(re.fullmatch(r"[A-ZÉ0-9 &,'’+\-()/.:]{4,}", t)) and bool(re.search('[A-Z]{3}', t))
def value(v):
    m = re.match(r'(?:less than |<\s?)([\d.]+)', v)
    return '<' + m.group(1) if m else ('' if v == '-' else v.replace(',', ''))
def main(key, src, out):
    c = CHAINS[key]; n = len(c['cols'])
    row = re.compile(r'^(.*?)((?:(?:^|\s)%s){%d})$' % (N, n))
    rows, seen, sec, group, buf, on = [], set(), None, None, [], False
    skip, size = False, '1 serving'
    sec = c.get('first')
    text = open(src, encoding='utf-8').read()
    text = re.sub(r'\s*\bless than\s+(\d+)\s+(m?g)\b', r' less than \1 \2', text)      # '< 1 g' wrapped onto its own lines
    text = re.sub(r'(less than \d+ m?g)[ ]*\n(?=(?:\d[\d.]*(?: \d| less|$)|less than))', r'\1 ', text, flags=re.M)
    for line in text.split('\n'):
        t = re.sub(r'\s+', ' ', line.replace('\f', '').replace('®', '').replace('™', '')).strip()
        if not on:
            if t != c['start']: continue
            on = True
        if c.get('stop') == t: break
        if key == 'firstwatch':
            if re.fullmatch(r'202\d .*MENU|FIRST WATCH CORE MENU', t):
                skip = 'TEST' in t
                if not skip: sec, group, buf = t.title().replace('Lto', 'LTO').replace('First Watch ', ''), None, []
                menu = sec
                continue
            if skip: continue
        m = row.match(t)
        if not m:
            if c['section'](t):
                head = re.sub(r'( #N/A)+$', '', t).replace(' rr', '')
                if key == 'firstwatch': head = sec.split(': ')[0] + ': ' + head.title().replace('’S', '’s')
                else: head = head.title().replace("'S", "'s").replace("Bj's", "BJ's")
                sec, group, buf, size = head, None, [], '1 serving'
            elif re.match(r'^\d+ fluid ounces', t): size, buf = t.split()[0] + ' fl oz', []
            elif re.search(r'values listed are per (slice|square)', t, re.I): size, buf = '1 ' + t.split()[-1].lower(), []
            elif key == 'firstwatch' and t.endswith(':'): group, buf = t[:-1], []
            elif t.endswith('#N/A') or re.search(r'\((g|mg|kcal|Grams|Milligrams|cal)\)|^(Page \d|Menu Item|Calories|Total |from Fat|Added |Dietary |1126_)|calories a day', t): buf = []
            else: buf.append(t)
            continue
        name = re.sub(PER, '', m.group(1)).strip()
        vals = [value(v) for v in re.findall(r'(?:^|\s)(%s)' % N, m.group(2))]
        assert len(vals) == n, line
        if not name:                       # the name is on the line(s) above
            name = re.sub(PER, '', ' '.join(buf[-3:])).strip()
            if not name: continue
        prev, buf = buf, []
        if key == 'ocharleys' and prev and (name[:1].islower() or name in ('Ribs', 'Boom') or prev[-1].endswith((',', ' w/', ' &', ' and', ' with', ' no'))):
            name = prev[-1] + ' ' + name                        # the name's first line is above the values
        name = re.sub(r'^COMBO cont\. |\(nutritionals listed are[^)]*\)', '', name).strip(' *')
        name = re.sub(r'\s+', ' ', name)
        serving, m3 = size, re.match(r'^(.*?) \((\d+ oz)\)$', name)
        if m3 and key == 'bjs': name, serving = m3.group(1), m3.group(2).replace(' oz', ' fl oz')
        if '(TEST)' in name or name.startswith('GS ') and key == 'bjs': continue
        kind, used = 'item', ''
        if key == 'firstwatch':
            m2 = re.match(r'^(Choice of [^:]+): (.*)$', name)
            if m2: name, kind, used = m2.group(2), 'component', m2.group(1) + (' for ' + group if group else '')
            elif group and name in ('House Syrup',): kind, used = 'component', 'comes with ' + group
            else: group = None if not group or not name.startswith(group.split(' Breakfast')[0]) else group
        if re.search(r'ADD[- ]?ONS?|DRESSING|SAUCES|TOPPERS|RUBS', (sec or '').upper()): kind = 'component'
        k = (name, serving, tuple(vals), kind)
        if k in seen: continue
        seen.add(k)
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, **dict(zip(c['cols'], vals))))
    used_names = {}
    for r in rows:                         # same section and name with other numbers: keep both apart
        k = (r['section'], r['name'], r['serving']); used_names[k] = used_names.get(k, 0) + 1
        if used_names[k] > 1: r['name'] += ' (%d)' % used_names[k]
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'kind', 'used_in'] + c['cols']); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
