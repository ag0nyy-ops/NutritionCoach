"""Seasons 52 US: raw/seasons52.txt -> csv/seasons52.csv. raw is the official nutrition guide
(media.seasons52.com/images/site/ext/nutrition/Seasons52_Nurition_Guide.pdf, 'Valid: December 8, 2026', linked as
'Nutritional Guide' from seasons52.com/nutrition), copied row by row: '# Heading' lines, then
'name|cal|fat|sat|trans|sodium|carbs|protein|fiber|cal from fat|chol|sugars' (the PDF's own column order).
'{fix}' marks a value whose text was clipped in the PDF; it is fixed by hand below."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'sodium_mg', 'carb_g', 'protein_g', 'fiber_g', 'cal_from_fat', 'chol_mg', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIXVAL = {('Avocado Stack', 'chol_mg'): '<5'}  # printed 'less than 5 mg', clipped to 'ess than 5 mg'
COMP = {'Entrée & Salad Accompaniments': 'add to an entrée or salad', 'For The Table': 'shared side (also sold on its own)',
        'Catering Salad Add-Ons (Serves 4-6)': 'add to a catering salad'}
def val(x):
    x = x.strip()
    m = re.match(r'less than (\d+)', x)
    return '<' + m.group(1) if m else x
def main(src, out):
    rows, seen, sec = [], {}, ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            sec = line[2:].replace('{c9}', 'É').title().replace("'S", "'s").replace('Entr\u00c9E', 'Entrée').replace('Serves', 'Serves').replace('Add-Ons', 'Add-Ons'); continue
        c = line.split('|'); assert len(c) == 12, line
        name = c[0].replace('{e9}', 'é').replace('{e8}', 'è').strip()
        nut = dict(zip(PDF, [val(x.replace('{fix}', '')) for x in c[1:]]))
        for k in PDF:
            if (name, k) in FIXVAL: nut[k] = FIXVAL[(name, k)]
        serving, note, kind, used = '', '', 'item', ''
        m = re.match(r'(.*?)(?:,| -) (Cup|Bowl)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        m = re.match(r'(.*) - (Half)$', name)
        if m: name, serving = m.group(1), 'half'
        m = re.match(r'(.*) - (\d+) oz\.$', name)
        if m: name, serving = m.group(1), m.group(2) + ' oz'
        m = re.match(r'Wine, (\w+) (.*)$', name)
        if m: name, serving = m.group(1) + ' Wine', m.group(2).replace('oz Glass', ' oz glass').replace('Bottle 750ml', '750 ml bottle')
        m = re.match(r'(.*?) \(example: [^)]*\)(?: - (12 oz\.))?$', name) or re.match(r'(.*?) \((?:under|6%)[^/]*/example: [^)]*\) - (12 oz\.)$', name)
        if m: name, serving = m.group(1), '12 oz'
        if name.startswith('Regular Beer'): name, serving = 'Regular Beer (under 6% ABV)', '12 oz'
        if name.startswith('High Alcohol Beer'): name, serving = 'High Alcohol Beer (6% ABV and up)', '12 oz'
        m = re.match(r'(.*) \((1 gallon)\)$', name)
        if m: name, serving = m.group(1), m.group(2)
        if name.startswith('Catering - '):
            name = name[11:].replace('Add - ', '') + ' (catering)'; note = 'serves 4-6'
        if sec in COMP: kind, used = 'component', COMP[sec]
        if name.startswith('Add '): kind, used, name = 'component', 'add to a kids meal', name[4:] + ' (kids add-on)'
        if sec == 'Kids' and kind == 'item': name = 'Kids ' + name
        if sec == 'Happy Hour Small Plates' or (sec == 'Happy Hour'): name += ' (happy hour)'
        if sec == 'Lunch Features': name += ' (lunch)'
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
