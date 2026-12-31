"""LongHorn Steakhouse US: raw/longhorn.txt -> csv/longhorn.csv. raw is LongHorn's Nutrition & Allergen Guide
(media.longhornsteakhouse.com/en_us/pdf/nutrition_allergen_guide.pdf, 'valid as of 11/24/26'), nutrition pages
2-15, read row by row: 'name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Printing quirks fixed here:
- '< 1 g' (and '2 g', '3g', '.5') printed off to the side land at the end of the name; they fill the row's empty
  columns left to right.
- '< 5' mg cholesterol sits on its own line above its row.
- Long names wrap: a 9.5pt heading line before a row and the one after it are joined into the name.
- '+ X' rows are what the item comes with (sauce, side), kept as components.
- Lunch pages repeat dinner rows; a lunch row is only kept (as '(lunch)') where its numbers differ."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
TAIL = re.compile(r'\s+(<\s?1 ?g|\d+ ?g|\.5)$')
def clean(s):
    return re.sub(r'\s+', ' ', s.replace('(R)', '').replace('{f3}', 'ó').replace('{f1}', 'ñ').replace('{c9}', 'É').replace('*', '')).strip()
SIZE = [(r'^(.*?) - (Cup|Bowl)$', None), (r'^(.*?) \((bowl)\)$', None), (r'^(.*?) - ?(Half-Rack|Full-Rack|Glass|LongPour|Bottle)$', None),
        (r'^(Baby Back Ribs) (Half-Rack|Full-Rack)$', None), (r'^(.*?) (\d+(?:\.\d+)?) ?oz\.?$', 'oz'), (r'^(.*?) (\d+) ct\.$', 'ct'),
        (r'^(.*?) ?(Long Pour)$', None), (r'^(.*?) \((\d+) tenders\)$', 'tenders'), (r'^(Hand-Breaded Chicken Tenders) (\d+) Tenders$', 'tenders')]
def split_size(name, sec):
    for pat, unit in SIZE:
        m = re.match(pat, name)
        if m:
            base, sz = m.group(1).strip(), m.group(2)
            if unit == 'oz': sz = f'{sz} fl oz' if sec in ('BEER',) else f'{sz} oz'
            elif unit == 'ct': sz = f'{sz} shrimp'
            elif unit == 'tenders': sz = f'{sz} tenders'
            else: sz = {'LongPour': 'Long Pour', 'bowl': 'Bowl'}.get(sz, sz)
            return base, sz
    m = re.match(r'^(.*?) (\d+)oz\.$', name)
    if m: return m.group(1), f'{m.group(2)} oz'
    return name, None
def main(src, out):
    L = [l for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n')]
    recs = []  # ('head', text, fs) | ('row', name, vals)
    for l in L:
        if l.startswith('## ') or re.match(r'^\|{11}\d+$', l): continue
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1)
            if fs in ('6.0', '', '6.4', '9.0', '7.5') or not h.strip(): continue
            recs.append(['head', clean(h), float(fs)])
        else:
            c = l.split('|'); assert len(c) == 12, l
            recs.append(['row', clean(c[0]), c[1:]])
    rows, sec, sub, pend_chol, i = [], None, None, None, 0
    lunch = False
    while i < len(recs):
        r = recs[i]
        if r[0] == 'head':
            if r[2] >= 11:
                if r[1].startswith('LUNCH ENTR'): lunch = True
                if r[1].startswith('DINNER ENTR'): lunch = False
                if r[1] not in ('LUNCH ENTRÉES', 'DINNER ENTRÉES', 'SOUPS & SALADS', 'BEVERAGES'): sec = r[1]
                i += 1; continue
            # 9.5 heading: prefix of the next row; the heading after that row is its suffix
            j = i; pre = []
            while j < len(recs) and recs[j][0] == 'head' and recs[j][2] == 9.5: pre.append(recs[j][1]); j += 1
            if j < len(recs) and recs[j][0] == 'row':
                recs[j][1] = ' '.join(pre + [recs[j][1]]) if not re.fullmatch(r'(<\s?1 ?g\s*)+|(<\s?1 g 2 g)|', recs[j][1]) else ' '.join(pre) + ' ' + recs[j][1]
                if j + 1 < len(recs) and recs[j + 1][0] == 'head' and recs[j + 1][2] == 9.5:
                    nm = recs[j][1]; tail = ''
                    while True:
                        m = TAIL.search(nm)
                        if not m: break
                        tail = m.group(0) + tail; nm = nm[:m.start()]
                    recs[j][1] = nm + ' ' + recs[j + 1][1] + tail
                    recs[j + 1] = ['skip']
            i = j; continue
        if r[0] == 'skip': i += 1; continue
        name, v = r[1], [x.strip() for x in r[2]]
        if not name and all(x == '' for k, x in enumerate(v) if k != 5):
            pend_chol = v[5]; i += 1; continue
        tails = []
        while True:
            m = TAIL.search(' ' + name) if name else None
            if not m: break
            tails.insert(0, m.group(1)); name = (' ' + name)[:m.start()].strip()
        for t in tails:
            k = v.index('')
            v[k] = '<1' if t.startswith('<') else ('0.5' if t == '.5' else t.replace(' ', '').rstrip('g'))
        if pend_chol and v[5] == '': v[5] = pend_chol.replace(' ', ''); pend_chol = None
        v = ['' if x == '-' else x for x in v]
        assert '' not in v[:1], (name, v)
        recs[i] = ['done', name, v, sec, lunch]
        i += 1
    out_rows, last_item, seen = [], None, {}
    SECN = {'EPIC BEGINNINGS (APPETIZERS)': 'Appetizers', 'DRESSINGS & DIPPING SAUCES': 'Dressings & Dipping Sauces',
            'STEAKHOUSE LUNCH PLATES': 'Lunch Plates', 'GRILL MASTER COMBOS': 'Grill Master Combos', "CHILDREN'S MENU": "Children's Menu"}
    for r in recs:
        if r[0] != 'done': continue
        _, name, v, s, lunch = r
        s = s.replace('**', '')
        secname = SECN.get(s, s.title().replace("'S", "'s"))
        kind, used, note = 'item', '', ''
        avail = ' (where available)' in name
        name = re.sub(r'\s+', ' ', name.replace('(where available)', '')).strip()
        if avail: note = 'where available'
        if name.startswith('+ '):
            kind, name = 'component', name[2:]
            used = f'comes with {last_item}'
            if s not in ('EPIC BEGINNINGS (APPETIZERS)',): secname = 'Served With Entrées'
        if s == 'DRESSINGS & DIPPING SAUCES':
            kind = 'component'; used = 'dressing or dip: 1.5 oz with sides and dips, 3 oz with steakhouse salads'
        if s == 'GREAT STEAK ADDITIONS': kind = 'component'; used = 'add to a steak'
        if s == 'MARGARITAS' and not re.search(r'Margarita', name): name = re.sub(r'^(.*?)( Long Pour)?$', r'\1 Margarita\2', name)
        name = name.replace('MargaritaLong', 'Margarita Long')
        base, size = split_size(name, s)
        if s == 'MARGARITAS' and size is None: size = 'regular'
        if s == 'WINE': base = base + ' Wine'
        if size is None and kind == 'item' and s == 'SOUPS': size = None
        serving = size or '1 serving'
        if s == 'MARGARITAS' and size == 'Long Pour': serving = 'Long Pour'
        if kind == 'item':
            last_item = f'{base} ({size})' if size else base
            last_item = last_item.replace(' (lunch)', '')
        if lunch and kind == 'item':
            dup = [o for o in out_rows if o['name'] in (base, base.replace(' Lunch', '')) and [o[k] for k in NUT] == v]
            if any(o for o in out_rows if o['name'] == base and o['serving'] == serving and [o[k] for k in NUT] == v):
                continue
        key = (base, serving, tuple(v), kind)
        if key in seen:
            o = seen[key]
            if kind == 'component' and used and used.replace('comes with ', '') not in o['used_in'] and len(o['used_in']) < 300:
                o['used_in'] += '; ' + used.replace('comes with ', '')
            continue
        o = dict(section=secname + (' (lunch)' if lunch and s in ('BEYOND STEAK', 'LEGENDARY STEAKS') else ''), name=base, serving=serving,
                 kind=kind, used_in=used, note=note, **dict(zip(NUT, v)))
        seen[key] = o; out_rows.append(o)
    # lunch rows identical to a dinner row are dropped (dinner pages come later, so drop lunch copies now)
    final = []
    for o in out_rows:
        if o['section'].endswith('(lunch)'):
            twin = [d for d in out_rows if not d['section'].endswith('(lunch)') and d['name'] == o['name'] and d['serving'] == o['serving'] and d['kind'] == o['kind']]
            if twin and [twin[0][k] for k in NUT] == [o[k] for k in NUT]: continue
            if twin: o['name'] += ' (lunch)'
            o['section'] = o['section'].replace(' (lunch)', '')
        final.append(o)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(final)
    print(len(final), 'rows', sum(r['kind'] == 'item' for r in final), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
