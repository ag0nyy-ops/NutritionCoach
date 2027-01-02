"""Cheddar's Scratch Kitchen US: raw/cheddars.txt -> csv/cheddars.csv. raw is the official nutrition guide
(media.cheddars.com/images/site/pdf/Cheddars_Nutrition_Guide.pdf, 'Printed information effective: November 2, 2026',
linked as 'VIEW AND PRINT' from cheddars.com/nutritional-info), copied row by row from its text layer:
'# Heading' lines, '>' marks a row indented under the one above, then
'name|cal|cal from fat|fat|sat|trans|chol|protein|sodium|carbs|fiber|sugars' (the PDF's own column order).
Rows whose values are all '#N/A' are sub-headings. 'less than 1 g' is kept as '<1'."""
import csv, re, sys
PDF = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'protein_g', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SKIP_HEAD = {'ingredients', 'sides', 'Served with fries', 'Choice of Dresing'}
TRIO = 6  # rows after 'Cheddar's Trio Sampler (Choice of 3)' are the sampler-size choices
WINE = {'Sweet White / Blush': 'Sweet White / Blush Wine', 'Sparkling': 'Sparkling Wine', 'White': 'White Wine', 'Red': 'Red Wine'}
def val(x):
    x = x.strip()
    m = re.match(r'less than (\d+)', x)
    return '<' + m.group(1) if m else x
def split_serving(name):
    note = ''
    if '(where available)' in name:
        name, note = name.replace('(where available)', '').strip(), 'where available'
    serving = ''
    m = re.search(r'\s*\((\d+(?:\.\d+)? fl\. oz\.)\)', name) or re.search(r'\s+-\s+(\d+(?:\.\d+)? fl\.? oz\.?)$', name)
    if m: serving, name = m.group(1), (name[:m.start()] + name[m.end():]).strip()
    m = re.match(r'(.*), (\d+ oz\.|Bottle|Split)$', name)
    if m and m.group(1) in WINE: name, serving = WINE[m.group(1)], m.group(2)
    m = re.match(r'Soup - (\w+), (cup|bowl)$', name)
    if m: name, serving = m.group(1) + ' Soup', m.group(2)
    m = re.match(r'Beer, Light$', name)
    if m: name = 'Light Beer'
    serving = serving.lower().replace('fl. oz.', 'fl oz').replace('fl oz.', 'fl oz').replace(' oz.', ' oz')
    return name, serving, note
def main(src, out):
    rows, sec, top, prev, trio, served_fries = [], 'Appetizers', '', None, 0, False
    comps = {}
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        ind = line.startswith('>')
        if ind: line = line[1:]
        if line.startswith('# '):
            h = line[2:]
            if h == 'Served with fries': served_fries = True
            if h in SKIP_HEAD: continue
            sec = h.title() if h.isupper() else h; top = sec; served_fries = served_fries and sec == 'Sandwiches & Burgers'
            if h == 'Served with fries': continue
            continue
        c = line.split('|'); assert len(c) == 12, line
        raw = c[0].replace('{e9}', 'é').strip()
        if all(x == '#N/A' for x in c[1:]):
            if not raw or raw.startswith(('Gluten-friendly items', 'All bundles', 'Choice of')): continue
            if raw.startswith("Cheddar's Trio Sampler"): trio, prev = TRIO, raw; continue
            if raw.isupper():
                s = raw.title().replace("'S", "'s").replace('Non-Alc', 'Non-Alcoholic')
                sec = s; top = s; served_fries = False
                continue
            if top == 'Party Bundles & Pans' or sec.startswith('Party'):
                sec = 'Party Bundles & Pans: ' + raw; continue
            continue
        v = [val(x) for x in c[1:]]
        nut = dict(zip(PDF, v))
        name, serving, note = split_serving(raw)
        if name.startswith('Side - '): name = name[7:]
        if name.startswith('Served with choice of salad dressing '):
            name, note = name.replace('Served with choice of salad dressing ', ''), 'served with choice of dressing'
        kind, used = 'item', ''
        s = sec
        if trio:
            trio -= 1; kind, used, name = 'component', "Cheddar's Trio Sampler (Choice of 3)", name + ' (Trio Sampler portion)'
        elif ind and prev:
            if name == 'With Mashed Potatoes':
                name, used = prev + ' (with mashed potatoes instead of rice)', ''
            else:
                kind, used = 'component', 'served with or added to: ' + prev
                if name.startswith('Add '): name = name[4:] + ' (add-on)'
        elif sec == 'Dressings & Dipping Sauces': kind, used = 'component', 'dressing or dipping sauce'
        elif sec in ('Made From Scratch Sides', 'Gluten-Friendly Sides'): kind, used = 'component', 'side for an entrée (also sold on its own)'
        elif '(add on)' in name: kind, used, name = 'component', 'add to a salad', name.replace(' (add on)', '') + ' (add-on)'
        elif sec == 'Family Bundles' and serving == '6 fl oz': kind, used = 'component', 'sauce for a family bundle'
        elif sec == 'Family-Size Sides': kind, used = 'component', 'family bundle side (choice of two)'
        elif sec == 'Family Salad' and serving == '8 fl oz': kind, used = 'component', 'dressing for the Family House Salad'
        if served_fries and kind == 'item': note = (note + '; ' if note else '') + 'served with fries (fries listed separately)'
        if s == 'Lunch': name += ' (lunch)'
        elif s.startswith('Gluten-Friendly'): name += ' (gluten-friendly)'
        elif s == 'Family Bundles' and 'bundle' not in name.lower(): name += ' (family bundle)'
        elif s.startswith('Family') and s != 'Family Bundles' and 'family' not in name.lower() and 'gallon' not in name.lower(): name += ' (family size)'
        elif s.startswith('Party'): name += ' (party pan)'
        if kind == 'component' and used.startswith('served with or added to'):
            s = 'Sides, dressings and add-ons'
        if not ind and not trio: prev = name
        r = dict(section=s, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        key = (s, name.lower(), serving)
        if key in comps:
            o = comps[key]
            if all(o[k] == r[k] for k in NUT):
                if used and used not in o['used_in']: o['used_in'] += '; ' + used.replace('served with or added to: ', '')
                continue
            r['name'] += ' (second listing)'
        comps[(s, r['name'].lower(), serving)] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
