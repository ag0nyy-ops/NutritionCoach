"""Perkins Restaurant & Bakery US: raw/perkins.txt -> csv/perkins.csv. raw is the official nutritional guide
(a.storyblok.com/f/99717/x/f41566b855/nutritional-guide.pdf, code PERK7F_N_1124, 'updated as of November, 2024', linked as
'Nutritional Guide' from perkinsrestaurants.com), copied row by row: '# Heading' / '## Subheading' lines ('?' lines are
headings that sat mid-column), then 'name|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
The guide has no calories-from-fat column. A few section headings ran into the first item's name and are split off below."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
PREFIX = [("HONEST-TO-GOODNESS BENEDICTS Entr{e9}e counts include fresh fruit. Counts do not include side choices. ", 'Honest-to-Goodness Benedicts', 'Entrée includes fresh fruit; side choices not included'),
          ("BUILD-A-BREAKFAST continued ", None, None),
          ("Entr{e9}e counts include 2 eggs. Counts do not include substitutions or side choices. ", None, 'Platters include 2 eggs; substitutions and side choices not included'),
          ("EVERYONE'S LOOKING AT YOUR SUMPTIOUS SKILLET ", 'Sumptuous Skillets', '')]
FILLINGS = {'Diced Ham', 'Sausage', 'Applewood Bacon', 'Applewood Smoked Bacon', 'American Cheese', 'Swiss Cheese', 'Cheddar Cheese', 'Pepper Jack Cheese',
            'Hollandaise Sauce', 'Mushrooms', 'Tomatoes', 'Onions', 'Green Peppers'}
COMP_SUB = {'Substitutions': 'substitution', 'Side Choices': 'side choice', 'Sides': 'kids meal side', 'Mammoth Muffin': 'side choice',
            'Craving more with Build-A-Breakfast? Add:': 'Build-A-Breakfast add-on', 'Add To Any Entrée': 'add to any entrée',
            'Salad Dressing Choices (Dressings may vary.)': 'salad dressing choice', 'Bowl of Soup': 'Lunch Duo or Trio choice',
            'Half Sandwiches': 'Lunch Duo or Trio choice', 'Signature Side Salads': 'Lunch Duo or Trio choice', 'Pies & Treats': 'Lunch Duo or Trio choice',
            'Build Your Own Sampler': 'Build Your Own Sampler choice'}
def val(x):
    x = x.strip(); m = re.match(r'less than (\d+)', x)
    return '<' + m.group(1) if m else x
def tc(h):
    return h.title().replace("'S", "'s").replace('Kidperks', 'KidPerks').replace('Build-A-Breakfast', 'Build-A-Breakfast').replace('No Fuss, Just Classic Dinners', 'Classic Dinners')
def main(src, out):
    rows, seen, sec, sub, note_sec, sampler, prev_sub = [], {}, '', '', '', 0, ''
    MUFFINS = {'Apple Cinnamon', 'Banana Nut', 'Blueberry', 'Chocolate Chocolate Chip', 'Cranberry Orange', 'Lemon Poppyseed', 'Pineapple Upside Down', 'Raspberry Cream'}
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith(('# ', '?')):
            h = line[2:] if line.startswith('# ') else line[1:]
            if h == '(R)' or h.endswith(' continued'): continue
            if h.startswith('Counts'): note_sec = h; continue
            sec, sub, note_sec = tc(h), '', ''; continue
        if line.startswith('## '):
            h = line[3:].replace('{e9}', 'é')
            if h.startswith(('The Dietary', 'may be', 'resources', 'is based', 'information given', 'prepared', 'ingredients', 'expect')): continue
            if h.endswith(' continued'): continue
            if h.startswith('Mammoth Muffin'): prev_sub = sub
            sub = h; sampler = 6 if h == 'Build Your Own Sampler' else 0; continue
        c = line.split('|'); assert len(c) == 11, line
        name = c[0]; note = note_sec
        for p, s, n in PREFIX:
            if name.startswith(p):
                name = name[len(p):]
                if s: sec, sub = s, ''
                if n is not None: note_sec = n; note = n
        name = name.replace('{e9}', 'é').replace('^TM ', '').replace('(R) ', '').replace(' , ', ', ').strip()
        nut = dict(zip(PDF, [val(x) for x in c[1:]])); nut['cal_from_fat'] = ''
        if sub.startswith('Mammoth Muffin') and name.replace('(R) ', '') not in MUFFINS: sub = prev_sub
        if sub: note = ''
        serving, kind, used = '', 'item', ''
        m = re.match(r'(.*), (Cup|Bowl|cup|bowl|Slice|small|large|6 oz\.?|1 scoop)$', name)
        if m: name, serving = m.group(1), m.group(2).lower().replace('6 oz.', '6 oz')
        if sec == 'Farm Fresh Omelets' and name in FILLINGS or sec == '55 Plus All Day Breakfast' and name in FILLINGS:
            kind, used = 'component', 'omelet filling (add to a Build-Your-Own omelet)'
        elif sub in COMP_SUB and not (sub == 'Build Your Own Sampler' and sampler <= 0):
            kind, used = 'component', COMP_SUB[sub]
            if sub == 'Build Your Own Sampler': sampler -= 1; name += ' (sampler portion)'
        elif sec == 'Build-A-Breakfast': kind, used = 'component', 'Build-A-Breakfast choice'
        elif sec == 'Dinner Sides': kind, used = 'component', 'side choice for a dinner (also sold on its own)'
        elif name.startswith('Glazed Strawberries') and sec.startswith('55'): kind, used = 'component', 'topping'
        elif name.startswith('Add '): kind, used, name = 'component', 'add to an entrée', name[4:] + ' (add-on)'
        if sub.startswith('Mammoth Muffin') and not name.startswith('Mammoth'): name = 'Mammoth Muffin, ' + name
        if sec == 'KidPerks' and not re.search(r'kids', name, re.I): name = 'Kids ' + name
        if sec.startswith('55 Plus') and kind == 'component': name += ' (55 Plus)'
        if kind == 'component' and note == note_sec: note = ''
        s = sec + (': ' + sub if sub and kind == 'item' and sub not in ('Build Your Own Sampler',) else '')
        if kind == 'component': s = sec + (': ' + sub if sub else (': Omelet fillings' if 'omelet' in used else (': Add-ons' if 'add' in used else '')))
        r = dict(section=s, name=name, serving=serving, kind=kind, used_in=used, note=note, **{k: nut[k] for k in NUT})
        scope = 'C' if kind == 'component' else s
        key = (scope, name.lower(), serving)
        if key in seen:
            o = seen[key]
            if all(o[k] == r[k] for k in NUT):
                if used and used not in o['used_in']: o['used_in'] += '; ' + used
                continue
            r['name'] += ' (side)' if used == 'side choice' else ' (' + (sub or sec) + ')'
        if kind == 'component':
            for (sc, n2, sv), o in seen.items():
                if sc != 'C' and n2 == r['name'].lower() and sv == serving and not all(o[k] == r[k] for k in NUT): r['name'] += ' (side)' if used.startswith('side') else ' (' + used + ')'; break
        seen[(scope, r['name'].lower(), serving)] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
