"""Krispy Kreme: per-product nutrition PDFs (linked from each menu page) -> CSV.

raw/krispykreme.txt holds one record per PDF page:
  F <file>|<page>|<title>|<revised>|<col1;col2;...>|<12-char key mask>
  then one value line per column (only the nutrients the mask marks as printed),
  and T blocks with the raw table lines of the two landscape PDFs (espresso, chillers).
raw/kk/products.txt maps each menu page to its PDF.
"""
import csv, re, sys

NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg',
       'carb_g', 'fiber_g', 'sugar_g', 'added', 'protein_g']
COLS = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg',
        'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SECTIONS = {'doughnuts/all': 'Doughnuts', 'seasonal-beverages': 'Seasonal Beverages',
            'hot-coffee-and-espresso': 'Hot Coffee & Espresso', 'iced-coffee-and-espresso': 'Iced Coffee & Espresso',
            'frozen-lattes': 'Frozen Lattes', 'chillers': 'Chillers', 'ghiradelli-hot-chocolate': 'Hot Chocolate',
            'brew-box': 'Brew Box'}
SHOTS = 'Flavor Shots & Sauces'


def clean(s):
    return re.sub(r'\s+', ' ', s.replace('®', '').replace('™', '')).strip()


def val(v):
    v = v.strip()
    m = re.fullmatch(r'less than (\d+)\s*(mg|gram|g)?', v)
    return '<' + m.group(1) if m else v


def serving(s):
    s = s.strip()
    m = re.match(r'Brew Box Contains (\d+) Servings- (\d+) fl\. oz\.', s)
    if m:
        return f'{m.group(2)} fl oz (Brew Box, {m.group(1)} servings per box)'
    s = re.sub(r'fl\.? oz\.?', 'fl oz', s)
    s = re.sub(r'\bDoughnut Dots?\b', lambda x: x.group(0).lower(), s)
    s = re.sub(r'\bDoughnuts?\b', lambda x: x.group(0).lower(), s)
    return s.replace('Tbsp', 'tbsp')


def read_raw(path):
    recs, tables, cur, tcur = {}, {}, None, None
    for l in open(path).read().split('\n'):
        if l.startswith('T '):
            tcur = l[2:].replace('-nutrition.pdf', ''); tables[tcur] = []; cur = None; continue
        if tcur is not None:
            tables[tcur].append(l); continue
        if l.startswith('F '):
            f, page, title, rev, cols, mask = l[2:].split('|')
            cur = {'page': int(page), 'title': title, 'rev': rev, 'cols': cols.split(';'), 'mask': mask, 'vals': []}
            recs.setdefault(f, []).append(cur); continue
        l = l.strip()
        if l.startswith('x '):
            continue
        keys = [k for k, b in zip(NUT, cur['mask']) if b == '1']
        vs = l.split(',')
        assert len(vs) == len(keys), (cur['title'], l)
        cur['vals'].append({k: val(v) for k, v in zip(keys, vs)})
    for f, pages in recs.items():
        for p in pages:
            assert len(p['vals']) == len(p['cols']), (f, p['page'])
    return recs, tables


def main(raw, products, out):
    recs, tables = read_raw(raw)
    rows, seen, shots = [], set(), {}

    def add(section, name, serv, d, kind='item', note=''):
        key = (section, name, serv)
        if key in seen:
            return False
        seen.add(key)
        notes = [note] if note else []
        if d.get('added', '') not in ('', '0'):
            notes.append(f"added sugars {d['added']} g")
        rows.append([section, name, serv, '', kind, '', '; '.join(notes)] + [d.get(c, '') for c in COLS])
        return True

    for line in open(products).read().split('\n'):
        if not line.strip():
            continue
        path, pname, url = line.split('|')
        section = next(v for k, v in SECTIONS.items() if k in path)
        f = url.rsplit('/', 1)[1].split('?')[0]
        f = f[:-len('-nutrition.pdf')] if f.endswith('-nutrition.pdf') else f[:-4]
        pname = clean(pname)
        if f == '31071':
            add_espresso(tables[f], section, add); continue
        if f == '41147':
            if not any(r[1].startswith('Lemonade Chiller') for r in rows):
                add_chillers(tables[f], section, add)
            continue
        base = pname
        if f == '13027':
            base = 'Original Glazed Doughnut Dots'
        if f == 'Original+Glazed%E2%84%A2+Flavored+Iced+Coffee':
            base, section = 'Original Glazed Flavored Iced Coffee', 'Iced Coffee & Espresso'
        for p in recs[f]:
            title = clean(p['title'].replace('{99}', '').replace('(R)', ''))
            head = title.split(' / ')[0]
            if re.search(r'(Flavor|Sauce) Shot$', head):
                for col, d in zip(p['cols'], p['vals']):
                    k = (head, serving(col))
                    shots.setdefault(k, [d, []])
                    if pname not in shots[k][1]:
                        shots[k][1].append(pname)
                continue
            name, note = base, []
            if 'with Skim Milk' in head:
                name += ' (skim milk)'
            elif 'with Oatmilk' in head:
                name += ' (oat milk)'
            if 'made with 2% milk' in title:
                note.append('made with 2% milk')
            if head.endswith('with Milk'):
                note.append('made with milk (type not named)')
            if f == 'Original+Glazed%E2%84%A2+Flavored+Iced+Coffee':
                note.append('this label is the one the Original Glazed Latte menu page links; it is an iced coffee label and differs from the Iced Original Glazed Coffee label')
            if f in ('CLASSIC+BLEND+COFFEE', 'DECAFFEINATED+CLASSIC+BLEND+COFFEE') and 'Ground' in pname:
                note.append('label shows brewed coffee')
            if f == 'K+CUPS':
                note.append('one label for all K-Cup flavors (brewed)')
            def oz(c):
                m = re.match(r'(\d+)', c); return (int(m.group(1)) if m else 0, 'Brew' in c)
            for col, d in sorted(zip(p['cols'], p['vals']), key=lambda cd: oz(cd[0])):
                n = list(note)
                if d.get('protein_g', 'x') == '' and 'protein_g' in d:
                    n.append('protein not printed for this size')
                if d.get('sugar_g') == '0' and re.fullmatch(r'\d+', d.get('carb_g', '')) and int(d['carb_g']) >= 8 and 'milk' in ' '.join(note):
                    n.append('label prints 0 g sugars for a milk drink; kept as printed')
                ok = add(section, name, serving(col), d, note='; '.join(n))
                if not ok and (section, name, serving(col)) in seen:
                    prev = next(r for r in rows if r[:3] == [section, name, serving(col)])
                    if [prev[7 + i] for i in range(len(COLS))] != [d.get(c, '') for c in COLS]:
                        dup = 'the PDF prints a second label for this with slightly different values; the first is kept'
                        if dup not in prev[6]:
                            prev[6] = (prev[6] + '; ' if prev[6] else '') + dup

    for (head, serv), (d, used) in shots.items():
        add(SHOTS, head, serv, d, kind='component', note='')
        rows[-1][5] = '; '.join(used)

    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + COLS)
    w.writerows(rows); print(len(rows), 'rows')


def cells(line):
    y, rest = line.split('|', 1)
    return int(y), [(int(s.split('~', 1)[0]), s.split('~', 1)[1]) for s in rest.split('|') if '~' in s]


def add_espresso(lines, section, add):
    order = []
    for l in lines:
        if l.startswith('##') or not l.split('|', 1)[1]:
            continue
        y, cs = cells(l)
        if y > 500:  # title and column headers
            continue
        if len(cs) == 11:
            order.append(dict(zip(COLS, [v for _, v in cs])))
        elif len(cs) == 1 and re.match(r'\d+ f[lf]\.? oz\.', cs[0][1]):
            order[-1]['_serv'] = cs[0][1]
    # value rows sit between the size word (Single...) above and the ounces below, in label order
    assert len(order) == 4
    for s, d in zip(['Single', 'Double', 'Triple', 'Quad'], order):
        sv = re.sub(r'f[lf]\.? oz\.?', 'fl oz', d['_serv'])
        note = 'label prints "4 ff oz"' if 'ff oz' in d['_serv'] else ''
        add(section, 'Espresso', f'{s} ({sv})', d, note=note)


def add_chillers(lines, section, add):
    vals = []
    for l in lines:
        if l.startswith('##') or not l.split('|', 1)[1]:
            continue
        y, cs = cells(l)
        if len(cs) == 12 and 'fl. oz.' in cs[0][1]:
            vals.append((serving(cs[0][1]), dict(zip(COLS, [v for _, v in cs[1:]]))))
    assert len(vals) == 6
    for i, nm in enumerate(['Lemonade Chiller', 'Strawberry Chiller']):
        for sv, d in vals[i * 3:i * 3 + 3]:
            add(section, nm, sv, d, note='label heading: for locations using the Bunn machine')


if __name__ == '__main__':
    main(*sys.argv[1:4])
