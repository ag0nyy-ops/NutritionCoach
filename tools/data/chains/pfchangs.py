"""P.F. Chang's US: raw/pfchangs.txt -> csv/pfchangs.csv. raw is the official national menu nutrition PDF
(pfchangs.com/docs/default-source/pdf/pfc-national-menu-nutrition-holiday-2026.pdf, 'Revised October, 2026', linked as
"View P.F. Chang's Nutritionals" from pfchangs.com/nutrition), copied row by row: '# Heading' lines, then
'name|servings|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein'. One row ('?Kids Soda') has ranges
and only 10 cells and is handled by hand below."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIXNAME = {'Dashi Risooto w/ Scallops': 'Dashi Risotto w/ Scallops', 'Kung Pao Brussel Sprouts': 'Kung Pao Brussels Sprouts'}
def clean(h):
    return h.replace('{c9}', 'É').replace('{e8}', 'è').replace('{2026}', '').strip()
def main(src, out):
    rows, seen, sec, menu, note_sec = [], {}, '', 'main', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = clean(line[2:])
            if h.startswith(("While we're", 'your order', 'MAIN MENU')): continue
            note_sec = 'values do not include rice' if 'DO NOT INCLUDE RICE' in h else ''
            h = re.sub(r'\s*-?\s*\(?VALUES DO NOT INCLUDE RICE\)?', '', h).strip(' -')
            if h == 'HOUSE SPECIALS': menu = 'house'
            elif h.startswith("CHEF'S FEAST") or h.startswith('NOODLES & RICE CHEF'): menu = 'feast'
            elif h.startswith('MAIN ENTR') or h.startswith('NOODLES & RICE TRADITIONAL') or h in ('ADD EXTRA PROTEIN', 'SIDES'): menu = 'main'
            elif h == 'LUNCH SPECIALS': menu = 'lunch'
            elif h == 'GLUTEN-FREE LUNCH': menu = 'gflunch'
            elif h.startswith('KIDS'): menu = 'kids'
            elif h == 'DESSERTS': menu = 'main'
            elif h.startswith(('GLUTEN-FREE', 'GF ')): menu = 'gf'
            t = h.title().replace("'S", "'s").replace('Gf ', 'Gluten-Free ').replace('Entr\u00c9Es', 'Entrées').replace('Entrées / Traditional Sized', 'Entrées').replace('Chef\'s Feast/Medium Sized/Meal Deals Entrees', "Chef's Feast Entrées").replace('Noodles & Rice Traditional Sized', 'Noodles & Rice')
            pre = {'house': 'House Specials: ', 'lunch': 'Lunch: ', 'gflunch': 'Gluten-Free Lunch: '}.get(menu, '')
            sec = t if t.startswith(pre.split(':')[0]) else pre + t
            sec = sec.replace('Lunch: Lunch Specials', 'Lunch Specials').replace('Gluten-Free Lunch: Gluten-Free Lunch', 'Gluten-Free Lunch').replace('House Specials: House Specials', 'House Specials')
            continue
        if line.startswith('?Kids Soda'):
            name, serving, note = 'Kids Soda', '', 'varies by soda: the PDF gives ranges (0-80 cal, 0-35 mg sodium, 0-25 g carbs and sugar); the highest value is shown'
            nut = dict(cal='80', cal_from_fat='0', fat_g='0', sat_fat_g='0', trans_fat_g='', chol_mg='', sodium_mg='35', carb_g='25', fiber_g='0', sugar_g='25', protein_g='0')
            rows.append(dict(section=sec, name=name, serving=serving, kind='item', used_in='', note=note, **nut)); continue
        c = line.split('|'); assert len(c) == 13, line
        name = clean(c[0]); name = FIXNAME.get(name, name); nut = dict(zip(NUT, [x.strip() for x in c[2:]]))
        serving, note = '', note_sec
        if name.endswith('*'): name, note = name.rstrip('*'), (note + '; ' if note else '') + 'raw or undercooked item'
        if name.startswith('GF '): name = name[3:]
        m = re.search(r'\s*half order$', name, re.I)
        if m: name, serving = name[:m.start()], 'half order'
        m = re.search(r' (Bowl|Cup|cup|To Share|For One)$', name) if 'Fruit' not in name else None
        if m: name, serving = name[:m.start()], m.group(1).lower()
        m = re.search(r'\s*(?:- individual serving )?\((\d+)oz\)$', name)
        if m: name, serving = name[:m.start()], m.group(1) + ' oz'
        m = re.search(r' chefs? feast$', name, re.I)
        if m: name = name[:m.start()]
        name = re.sub(r'\)(?=\S)', ') ', name)
        kind, used = 'item', ''
        s = sec
        if s.endswith('Protein Options'): kind, used = 'component', 'add to a salad'
        elif s.endswith('Served With Choice Of') or s.endswith('Choose Your Rice'): kind, used = 'component', 'rice or noodle choice for a ' + {'house': 'House Special', 'lunch': 'lunch special', 'gflunch': 'gluten-free lunch'}[menu]
        elif s.endswith('Starter'): kind, used = 'component', 'starter choice for a ' + ('House Special' if menu == 'house' else 'lunch special')
        elif s.endswith('Add A Half Appetizer'): kind, used = 'component', 'half appetizer added to a lunch special'
        elif s.endswith('Soup & Salad Combo'): kind, used = 'component', 'part of the lunch soup and salad combo'
        elif s == 'Add Extra Protein': kind, used = 'component', 'extra protein for an entrée, noodles or fried rice'
        elif s in ('Sides', 'Gluten-Free Sides', 'Kids Sides'): kind, used = 'component', 'side' if s != 'Kids Sides' else 'kids meal side'
        if menu == 'feast': name += " (Chef's Feast size)"
        elif menu == 'lunch': name += ' (lunch)'
        elif menu == 'gflunch': name += ' (gluten-free lunch)'
        elif menu == 'gf' or c[0].startswith('GF '): name += ' (gluten-free)'
        r = dict(section=s, name=name, serving=serving, kind=kind, used_in=used, note=note, **nut)
        key = (s, name.lower(), serving)
        if key in seen:
            if all(seen[key][k] == r[k] for k in NUT): continue
            r['name'] += ' (second listing)'
        seen[(s, r['name'].lower(), serving)] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
