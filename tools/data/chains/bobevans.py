"""Bob Evans US: raw/bobevans.txt -> csv/bobevans.csv. raw is Bob Evans' five Nutritional Guide PDFs linked from
bobevans.com/nutrition (All-Day Breakfast, Lunch & Dinner, Kid's Menu and Beverages are Fall FY2027; Shareables, Sides,
Bakery is Spring FY2027), read from the text layer line by line as 'y|x:text~x:text|cal|cal_from_fat|fat|sat|trans|
chol|sodium|carbs|fiber|sugars|protein', with y the line's height on the page and x where each piece of text starts.
The guides are three-column tables: the dish, then 'Includes:' text or a choice group ('Choice of Breakfast Meat:'),
then each choice with its own nutrition. Dish rows are items; each choice is a component, grouped under its label.
'## <guide> <page>' lines start a page (bf breakfast, ld lunch & dinner, kd kids, sh shareables/sides/bakery,
bv beverages)."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
ZONES = {'bf': (140, 235), 'ld': (250, 385), 'kd': (260, 370), 'sh': (165, 250), 'bv': (140, 9999)}
GARBLED = {'FFrreesshh BBeerrrriieess ((FFlloorriiddaa OOnnllyy))': 'Fresh Berries (Florida Only)',
           'FSruensrhis Bee Srarvieesr s(F Bloreriadkaf aOsnt lVya)lue Menu': 'Sunrise Breakfast Value Menu',
           'FFraermsh- FBreersrhie Cs o(Fmlobroidsa Only)': 'Farm-Fresh Combos',
           "FFraermshe Br'esr Criheos i(cFelorida Only)": "Farmer's Choice"}
SKIP = re.compile(r"^(Total Carbs|Dietary Fiber|\(g\)|Calories|Nutrition Guide|Lunch & Dinner|Kid's Menu|Shareables, Sides, Bakery|Beverages|"
                  r"All-Day Breakfast|Fall FY2027|Nutritional Guide (Fall|Spring) FY2027.*|\d+ of \d+|Page \d+ of \d+|\* 2,000 calories.*|"
                  r"general nutrition advice.*|needs vary)$")
CONT_A = {'Chocolate Strawberry Brioche French': 'Toast', 'Lemon Garlic Chicken and Steak Tips': 'Combo', 'Chopped Steak with Mushrooms and': 'Onions'}
LINE_FIX = {"75:1/2 Cranberry Pecan Chicken Salad (No With Grilled Chicken": "75:1/2 Cranberry Pecan Chicken Salad (No Dressing) with Grilled Chicken",
            "75:Dressing)~258:Colonial Dressing": "258:Colonial Dressing"}
DROP = {('ld', 'Colonial Dressing', '140|110|2|0|0|160|9|0|9|0|0')}  # shifted print of the Pick-Two Colonial dressing row
def clean(s):
    s = s.replace('{e9}', 'é').replace('{e8}', 'è').replace('Strawberrries', 'Strawberries').replace('Chessy', 'Cheesy')
    s = s.replace('Onio Rings', 'Onion Rings').replace('Sausage Gravy (Bowl))', 'Sausage Gravy (Bowl)')
    s = s.replace('vegetable Soup (Includes @ Crackers)', 'Hearty Vegetable Soup (includes 2 Crackers)')
    return re.sub(r'\s+', ' ', re.sub(r'\s+,', ',', s)).strip()
def parse(src):
    pages, cur = [], None
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if l.startswith('## '):
            g, p = l[3:].split(); cur = {'doc': g, 'page': int(p), 'lines': []}; pages.append(cur); continue
        f = l.split('|'); y = float(f[0]); txt = f[1]
        for a, b in LINE_FIX.items(): txt = txt.replace(a, b)
        vals = f[2:] if len(f) > 2 else None
        if vals and all(v == '' for v in vals[:10]): vals = None   # footer
        bt, ct = ZONES[cur['doc']]
        cells = {'A': [], 'B': [], 'C': []}
        for c in (txt.split('~') if txt else []):
            x, t = c.split(':', 1); x = int(x); t = clean(t)
            if not t: continue
            cells['A' if x < bt else 'B' if x < ct else 'C'].append(t)
        cur['lines'].append({'y': y, 'A': ' '.join(cells['A']), 'B': ' '.join(cells['B']), 'C': ' '.join(cells['C']), 'v': vals,
                             'hdr': 'Calories' in txt})
    return pages
LABEL = re.compile(r"(:$|^\(\d\):$|^Choice|^Choose|^Pick (One|Two|A )|^Served [Ww]ith Choice|^Includes Breakfast|^Includes Griddle|^Dressing:)")
def is_label(t): return bool(t) and not t.startswith(('Includes:', 'Bowl Includes')) and bool(LABEL.search(t))
def main(src, out):
    pages = parse(src)
    blocks = []   # each: dict(section, name, lines)
    for pg in pages:
        doc = pg['doc']; L = [l for l in pg['lines'] if l['y'] > 30]
        sec = pg.get('sec')
        hdr_y = [l['y'] for l in L if l['hdr']]
        orphan = []
        blk = None
        for l in L:
            for k in 'ABC':
                if SKIP.match(l[k]): l[k] = ''
            if l['hdr']:
                t = l['A'].replace('Calories', '').strip()
                t = GARBLED.get(t, t)
                if t and not SKIP.match(t): sec = t; blk = None
                continue
            near_hdr = any(abs(l['y'] - h) <= 12 for h in hdr_y)
            if near_hdr and l['A'] and not l['B'] and not l['C'] and not l['v']:
                t = l['A']
                if t.startswith(('with: Choice of Bread', 'Served with: Choice of Bread')): continue
                sec = t.replace(' Served', ''); blk = None; continue
            if l['A'].startswith(('with: Choice of Bread', 'Served with: Choice of Bread')): continue
            if not (l['A'] or l['B'] or l['C'] or l['v']): continue
            if l['A']:
                if sec == '3-Course Any Entrée': sec = 'Dinner Bell Plates'
                nm = blk['name'] if blk else ''
                cont = blk and (l['A'][0] in '(' or l['A'][0].islower() or nm.count('(') > nm.count(')') or CONT_A.get(nm) == l['A'])
                if cont: blk['name'] += ' ' + l['A']; blk['lines'].append(dict(l, A=''))
                else:
                    blk = {'doc': doc, 'section': sec, 'name': l['A'], 'lines': [], 'y': l['y']}; blocks.append(blk)
                    for o in orphan:
                        if o['y'] - l['y'] <= 10: blk['lines'].append(o)
                        else: blocks.append({'doc': doc, 'section': o['sec'], 'name': '', 'lines': [o], 'y': o['y']})
                    orphan = []
                    blk['lines'].append(dict(l, A='', own=True))
                continue
            if blk is None: orphan.append(dict(l, sec=sec))
            else: blk['lines'].append(l)
        for o in orphan: blocks.append({'doc': doc, 'section': o['sec'], 'name': '', 'lines': [o], 'y': o['y']})
    # merge section-level orphans with the same section into one pseudo block
    rows, comp_seen = [], {}
    def num(v):
        try: return float(v)
        except: return 0.0
    for b in blocks:
        doc, S = b['doc'], b['section'] or ''
        Ls = b['lines']
        cands = [l for l in Ls if l['C'] and not l['v'] and not l['C'].startswith('Includes') and l['C'] != 'Crackers']
        for l in Ls:
            if not l['v'] and not l['C'] and l['B'].startswith('Served with ') and not l['B'].endswith(':'): cands.append(dict(l, C=l['B'][len('Served with '):], sw=True))
        used = set()
        opts, variants, own = [], [], None
        labels = []
        for l in Ls:
            if is_label(l['B']): labels.append((l['y'], l['B']))
        # join label fragments
        lab = []
        for y, t in sorted(labels, key=lambda z: -z[0]):
            if lab and lab[-1][2] - y <= 11 and not lab[-1][1].endswith(':'): lab[-1] = ((lab[-1][0] + y) / 2, lab[-1][1] + ' ' + t, y)
            else: lab.append((y, t, y))
        vb = [l for l in Ls if l['v'] and l['B'] and not l['C'] and not is_label(l['B']) and not l['B'].startswith(('Includes', 'Bowl Includes', 'Served with ')) and not l.get('own')]
        vb2 = [l for l in Ls if l['v'] and l['B'] and not is_label(l['B']) and not l['B'].startswith(('Includes', 'Bowl Includes', 'Served with ')) and (l['C'].startswith('Includes') or not l['C'])]
        multi_var = len(vb2) >= 2
        for l in Ls:
            if not l['v']: continue
            v = l['v']
            if l['C'] and not l['C'].startswith('Includes'):
                opts.append((l['y'], l['C'], v, None)); continue
            if multi_var and l in vb2:
                variants.append((l['B'], v)); continue
            longdesc = l['B'] and ',' in l['B'] and len(l['B']) > 25 and not is_label(l['B']) and not l['C']
            if l.get('own') or longdesc or l['B'].startswith(('Includes', 'Bowl Includes')) or (not l['B'] and not l['C'] and not any(abs(c['y'] - l['y']) <= 8 for c in cands)):
                if own is None: own = v; continue
            if l['B'].startswith('Served with ') and not l['B'].endswith(':'):
                opts.append((l['y'], l['B'][len('Served with '):], v, 'served with')); continue
            near = sorted([c for c in cands if abs(c['y'] - l['y']) <= 8 and id(c) not in used], key=lambda c: -c['y'])
            if near:
                for c in near: used.add(id(c))
                opts.append((l['y'], ' '.join(c['C'] for c in near).replace(', ,', ','), v, 'served with' if any(c.get('sw') for c in near) else None)); continue
            if l['B'] and not is_label(l['B']):
                opts.append((l['y'], l['B'], v, 'dressing' if 'Dressing' in l['B'] else 'add-on')); continue
            if own is None: own = v
            else: opts.append((l['y'], '?', v, None))
        base = b['name']
        serv0 = '1 serving'
        base = re.sub(r' Cup$', '', base) if base.endswith('Crackers) Cup') else base
        if base.endswith(' 4 Hand Breaded Tenders'): base, serv0 = base[:-len(' 4 Hand Breaded Tenders')], '4 tenders'
        if doc == 'sh' and S == 'Premium Sides' and base in ('French Fries', 'Mashed Potatoes'): base = 'Loaded ' + base
        if doc == 'kd' and base and not base.lower().startswith('kid'): base = "Kids' " + base
        if base.startswith('Kid Sundae') or base.startswith('Kids Sundae'): base = "Kids' Sundae"
        secname = {'bf': '', 'ld': '', 'kd': "Kids' Menu: ", 'sh': '', 'bv': 'Beverages: '}[doc] + S
        bread = S in ('Comfort Food Classics', 'Dinner Bell Plates')
        labnames = []
        for y, t, _ in lab: labnames.append(t.rstrip(':'))
        free = sorted([o for o in opts if o[3] is None], key=lambda o: -o[0])
        assign, i = {}, 0
        for li, (ly, lt, _) in enumerate(lab):
            if i >= len(free): break
            start = free[i][0]; target = 2 * ly - start
            j = min(range(i, len(free)), key=lambda k: abs(free[k][0] - target))
            j = min(j, len(free) - (len(lab) - li))
            j = max(j, i)
            if li == len(lab) - 1: j = len(free) - 1
            for k in range(i, j + 1): assign[id(free[k])] = lt.rstrip(':')
            i = j + 1
        def lab_for(o):
            if o[3]: return o[3]
            if id(o) in assign: return assign[id(o)]
            return 'served with' if base else S.lower()
        note = ''
        if labnames: note = 'pick: ' + '; '.join(dict.fromkeys(n.lower() for n in labnames))
        if bread: note = (note + '; ' if note else '') + 'listed without its choice of bread'
        def emit(name, v, kind, used_in='', serving='1 serving', extra=''):
            nt = '; '.join(x for x in [note if kind == 'item' else '', extra] if x)
            if v[1] and num(v[2]) * 9 > max(num(v[0]) * 1.5, 50): nt = (nt + '; ' if nt else '') + f'total fat printed as {v[2]} g, which cannot fit the calories; left blank'; v = v[:2] + [''] + v[3:]
            if num(v[3]) > num(v[2]) and v[2] != '': nt = (nt + '; ' if nt else '') + 'saturated fat printed above total fat; kept as printed'
            if num(v[9]) > num(v[7]): nt = (nt + '; ' if nt else '') + 'sugars printed above carbohydrates; kept as printed'
            rows.append(dict(section=secname, name=name, serving=serving, kind=kind, used_in=used_in, note=nt, **dict(zip(NUT, v))))
        comp_sec = secname
        if S == 'Salad Dressings':
            for var, v in variants: emit(f'{base} dressing ({var} portion)', v, 'component', 'salad dressing', serving=f'{var} portion')
            if own: emit(f'{base} dressing', own, 'component', 'salad dressing')
            continue
        if base and own and (doc, base, '|'.join(own)) not in DROP:
            k = 'component' if S == 'Addition' else 'item'
            emit(base, own, k, 'omelet addition' if k == 'component' else '', serving=serv0)
        for var, v in variants:
            emit(f'{base} ({var.lower()})' if base else var, v, 'item', serving=var.lower())
        for o in opts:
            y, nm, v = o[0], o[1].rstrip(','), o[2]
            nm = re.sub(r' Cup$', '', nm)
            nm = {'Fresh-Cut Fruit (Apples, Blueberries': 'Fresh-Cut Fruit (Apples, Blueberries, Bananas)',
                  '* Grill Oil - added to grilled vegetables': 'Grill Oil (added to grilled vegetables)'}.get(nm, nm).replace(' (without Oil)*', ' (without oil)')
            if (doc, nm, '|'.join(v)) in DROP: continue
            g = lab_for(o)
            if S == '3-Course Any Entrée': g = '3-course add-on: pick one starter and one dessert'
            if base.startswith("Load 'Em Up"): g = "Load 'Em Up topping for fries, hash browns or home fries"
            if 'Style of Chicken' in g and own is None and base:
                emit(f'{base} with {nm}', list(v), 'item'); continue
            key = (comp_sec, nm)
            vv = tuple(v)
            if key in comp_seen:
                r0, v0 = comp_seen[key]
                if v0 == vv:
                    gl = g.lower()
                    if gl not in r0['used_in'].split('; '): r0['used_in'] += '; ' + gl
                    continue
                nm2 = f'{nm} (as in {base})' if base else nm
                key = (comp_sec, nm2)
                if key in comp_seen: continue
                nm = nm2
            emit(nm, list(v), 'component', g.lower())
            comp_seen[key] = (rows[-1], vv)
    # drop exact duplicate items across guides (same name and values)
    seen, final = set(), []
    for r in rows:
        k = (r['kind'], r['name'], tuple(r[n] for n in NUT))
        if k in seen: continue
        seen.add(k); final.append(r)
    with open(out, 'w', newline='') as fh:
        w = csv.DictWriter(fh, ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT); w.writeheader(); w.writerows(final)
    print(len(final), 'rows', sum(r['kind'] == 'item' for r in final), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
