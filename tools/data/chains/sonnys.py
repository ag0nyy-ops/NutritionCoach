"""Sonny's BBQ US: raw/sonnys.txt -> csv/sonnys.csv. raw is the official 'Nutritional Guide' PDF
(storyblok.pleinaircdn.com/f/292834525581132/x/2e852cbfc0/sonnys-bbq-menu-nutritionals-2023.pdf, 'Printed information is
valid as of 10/18/2023', linked as 'Nutrition PDF' under 'Nutritions & Allergens' on sonnysbbq.com/menu), pages 3-16,
copied row by row: '# SECTION' and '## sub-heading' lines, then
'name|serving size (g)|calories|calories from saturated fat|fat|saturated fat|carbs|protein|sodium|cholesterol|trans fat|fiber|total sugars'
(the column order of the PDF's slanted headers). Two bulk Mac & Cheese rows have no size label in the text layer; they sit
above and below 'Medium' like every other bulk side's Small and Large rows, so they are named Small and Large here."""
import csv, re, sys
PDF = ['serving_g', 'cal', 'sat_fat_cal', 'fat_g', 'sat_fat_g', 'carb_g', 'protein_g', 'sodium_mg', 'chol_mg', 'trans_fat_g', 'fiber_g', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'sat_fat_cal']
SEC = {"GARDEN OF EATIN'": "Garden of Eatin' (Salads)", 'ALL-YOU-CAN-EAT': 'All-You-Can-Eat', 'BBQ BY THE POUND': 'BBQ by the Pound'}
def title(s):
    return SEC.get(s, s.title().replace('Bbq', 'BBQ'))
def main(src, out):
    rows, seen, sec, sub, prev, prev_sz = [], set(), '', '', '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '): sub = line[3:]; prev = prev_sz = ''; continue
        if line.startswith('# '): sec, sub, prev = title(line[2:]), '', ''; continue
        c = line.split('|'); assert len(c) == 13, line
        name, vals = c[0].strip(), dict(zip(PDF, [x.strip() for x in c[1:]]))
        serving, sg = '', vals.pop('serving_g')
        if not re.fullmatch(r'[\d.]+', sg): serving, sg = sg, ''
        kind, used, note, section = 'item', '', '', sec
        if sec == 'Appetizers' and name in ('Pulled Pork', 'Pulled Chicken', 'Chopped Brisket'):
            kind, used, name = 'component', 'Loaded Tots meat (the tots row is without meat)', name
        if name.startswith('Add '):
            kind, name = 'component', name[4:]
            used = 'sandwich add-on' if sec == 'BBQ Sandwiches' else 'salad add-on'
        if sec == 'Sidekicks': kind, used = 'component', 'side (sidekick) for dinners, lunch plates and kids meals; also sold on its own'
        if sec == 'BBQ Sauces': kind, used = 'component', 'table sauce'
        m = re.match(r'^(Regular|Large) (.*Sandwich)$', name)
        if m and sec == 'BBQ Sandwiches': name, serving = m.group(2), m.group(1).lower()
        m = re.match(r'^Chicken Lunch = \{bc\} Chicken \((dark|white) meat\)$', name)
        if m: name, serving = 'Chicken Lunch', f'1/4 chicken, {m.group(1)} meat'
        if name == 'Family Feast (feeds 4)': name, serving = 'Family Feast', 'whole (feeds 4)'
        if name == 'Per Serving' and prev == 'Family Feast': name, serving = 'Family Feast', 'per serving (1 of 4)'
        if sec == 'Kids Menu':
            section = 'Kids Menu' + (': ' + sub if sub else '')
            if not name.startswith(("Kid's", '2% Milk', 'Fruit Juice')): name = 'Kids ' + name
            if sub.startswith('Entrees'): note = 'without the sidekick'
        if sec == 'BBQ by the Pound':
            if sub:
                section, nm = 'BBQ by the Pound: Sides', sub
                size = name or ('Small' if not prev_sz else 'Large')
                serving, name = size.lower(), nm
                prev_sz = size
            else:
                serving = 'whole chicken' if name == 'Whole Chicken' else '1 lb'
        vals['cal_from_fat'] = ''
        key = (section, name.lower(), serving)
        assert key not in seen, key
        seen.add(key)
        r = dict(section=section, name=name, serving=serving, serving_g=sg, kind=kind, used_in=used, note=note, **{k: vals[k] for k in NUT})
        rows.append(r); prev = name
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
