"""Yard House US: raw/yardhouse.txt -> csv/yardhouse.csv. raw is the nutrition part (pages 3-6) of the official
'Nutrition, Dietary & Allergen Guide' (media.yardhouse.com/en_us/pdf/Nutrition_Dietary_Allergen_Guide.pdf,
'Valid November 16, 2026', linked as 'Nutritional Menu [PDF]' from yardhouse.com/nutrition), copied row by row:
'# Heading' lines (lower-case headings are the PDF's notes under a heading), then
'name|cal|cal from fat|fat|sat|trans|chol|protein|sodium|carbs|fiber|sugars' (the PDF's column order).
'{fix}' marks a value read out of text that overlaps a repeated column header in the PDF (digits kept, letters dropped).
'>' (indent) is ignored: it only reflects each page's left margin."""
import csv, re, sys
PDF = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'protein_g', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIXNAME = {'CHICTKhEaNi Grilled Pork Chop': 'Thai Grilled Pork Chop', 'Wine Sparkling': 'Sparkling Wine'}
FIXVAL = {('Sunset Sangria', 'protein_g'): '<1'}  # overlapped text reads 'less ... than 1 g' around 'Protein'
COMP_SECTIONS = {'Salad Add-Ons': 'add to a salad', 'Taco Shell Options': 'taco shell choice', 'Burger & Sandwich Sides': 'side for a burger or sandwich (choice of side)',
                 'Gluten Sensitive: Sides': 'side (gluten sensitive menu)', 'Gluten Sensitive: Entree Salad Add Ons': 'add to a salad (gluten sensitive menu)',
                 'Gluten Sensitive: Dressings & Sauces': 'dressing or sauce (gluten sensitive menu)'}
def val(x):
    x = x.replace('{fix}', '').strip()
    if x == '-': return ''
    m = re.match(r'less than (\d+)', x)
    return '<' + m.group(1) if m else x
def title(h):
    t = h.title().replace("'S", "'s").replace(' + ', ' + ')
    return t
def main(src, out):
    rows, seen, sec, secnote, gs = [], {}, '', '', False
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        line = line.lstrip('>')
        if line.startswith('# '):
            h = line[2:]
            if h[0].islower() or h.startswith('Only '):
                secnote = h[0].upper() + h[1:]; continue
            gs = h.startswith('GS ')
            base = title(h[3:] if gs else h) if h.isupper() else h
            sec = ('Gluten Sensitive: ' + base) if gs else base; secnote = ''
            continue
        c = line.split('|'); assert len(c) == 12, line
        raw = c[0].replace('^TM', '™').strip()
        nut = dict(zip(PDF, [val(x) for x in c[1:]]))
        name = FIXNAME.get(raw, raw); serving, note = '', secnote
        for k in PDF:
            if (name, k) in FIXVAL: nut[k] = FIXVAL[(name, k)]
        if name.endswith(' where available'): name, note = name[:-16], (note + '; ' if note else '') + 'where available'
        if gs and name.startswith('GS '): name = name[3:]
        m = re.search(r' \(Does not include choice of pasta or rice\)$', name)
        if m: name, note = name[:m.start()], 'does not include the choice of pasta or rice (listed separately)'
        m = re.match(r'(.*?),? (small|regular|large)$', name)
        if m: name, serving = m.group(1), m.group(2)
        m = re.match(r'(.*) - (Cup|Bowl|cup|bowl)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*) \((1)\)$', name)
        if m: name, serving = m.group(1), '1 taco'
        m = re.match(r'(.*) - (Pint/Goblet|23 oz\.|Half Yard|Growler|Bottle)$', name)
        if m: name, serving = m.group(1), m.group(2).lower().replace(' oz.', ' oz')
        m = re.match(r'Wine - (Red|White), (.*)$', name) or re.match(r'(Sparkling Wine|Wine Sparkling), (.*)$', name)
        if m: name, serving = (m.group(1) + ' Wine' if m.group(1) in ('Red', 'White') else 'Sparkling Wine'), m.group(2).lower().replace(' oz.', ' oz')
        if sec == 'Gluten Sensitive: Dressings & Sauces': serving = '2 fl oz'
        if name == 'Thai Grilled Pork Chop': sec = 'Steak & Chops'
        kind, used = 'item', ''
        if sec in COMP_SECTIONS: kind, used = 'component', COMP_SECTIONS[sec]
        elif name == 'Pickle': kind, used = 'component', 'served with sliders, burgers and sandwiches'
        elif name.startswith('Add '): kind, used, name = 'component', 'add-on', name[4:] + ' (add-on)'
        elif name.startswith('Choice of '): kind, used, name = 'component', 'choice of pasta or rice for Spicy Jambalaya', name[10:]
        elif name in ('Spicy Rice & Pinto Beans', 'Buttered Jasmine Rice & Pinto Beans'): kind, used = 'component', 'taco combo side'
        elif name == 'Gluten-free Bun': kind, used = 'component', 'bun swap for a burger or sandwich'
        elif name in ("Kid's French Fries", "Kid's Fruit Cup", "Kid's Milk"): kind, used = 'component', "kids meal side or drink"
        if name in ('Beer (6% ABV and up)',) and serving == '23 oz' or name == 'Cider' and serving == '23 oz':
            note = (note + '; ' if note else '') + 'values as printed (they do not scale like the other sizes)'
        if (kind == 'component' or name == "Kid's Oreo Sundae") and note.startswith(secnote) and secnote:
            note = note[len(secnote):].lstrip('; ')
        if gs: name += ' (gluten sensitive)'
        if name == 'Thai Grilled Pork Chop': pass
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen:
            if all(seen[key][k] == r[k] for k in NUT): continue
            r['name'] += ' (second listing)'
        seen[(sec, r['name'].lower(), serving)] = r; rows.append(r)
        if name == 'Thai Grilled Pork Chop': sec = 'Chicken'
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
