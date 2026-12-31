"""Benihana US: raw/benihana.txt -> csv/benihana.csv. raw is Benihana's food nutrition PDF, January 2025
(c114d5a3-benihana-food-nutritional-info-1.2025_d.pdf, linked from benihana.com/benihana-nutritional-information),
copied row by row: '# Heading @fontsize' lines, then
'name|serving oz|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Hibachi dinners are printed as parts: the protein rows under each entrée and the course rows (soup, salad, shrimp
appetizer, vegetables, sauces, rice, dessert) under the '... HEADER' sections, so those are kept as components.
The group (event) menu repeats rows already listed and is skipped."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIX = {'{c9}': 'É', '{e9}': 'é', 'SauceTM': 'Sauce', 'Colassal': 'Colossal', 'Apetizer': 'Appetizer', 'Ice cream': 'Ice Cream',
       'Spicy Teriyaki S.': 'Spicy Teriyaki Sauce', 'Black Pepper Teriyaki S.': 'Black Pepper Teriyaki Sauce'}
def fix(s):
    for a, b in FIX.items(): s = s.replace(a, b)
    return re.sub(r'\s+', ' ', s).strip()
COUNT = re.compile(r'^(.*?)\s*(?:-?\(\s*Yakisoba\)\s*)?(\d+(?:\.\d+)?)\s*(\(EA\)|EA|each|shrimp|tail|pc|roll|oz|serving)$', re.I)
def serving_of(name, oz):
    m = re.match(r'^(.*?) \(\s*(\d+) (oz|pt)\)$', name)
    if m: return m.group(1), (f'{m.group(2)} oz' if m.group(3) == 'oz' else f'{m.group(2)} pint'), oz
    m = COUNT.match(name)
    if m:
        base, n, u = m.group(1).strip(' -'), m.group(2), m.group(3).lower()
        if u == 'oz': return base, f'{n} oz', n
        unit = {'(ea)': 'pieces', 'ea': 'pieces', 'each': 'pieces', 'shrimp': 'shrimp', 'tail': 'tail', 'pc': 'piece', 'roll': 'roll', 'serving': 'serving'}[u]
        if unit == 'pieces' and n == '1': unit = 'piece'
        return base, f'{n} {unit}', oz
    m = re.match(r'^(.*?) \((\d+) pieces?/([\d.]+) oz\)$', name)
    if m: return m.group(1), f'{m.group(2)} pieces ({m.group(3)} oz)', oz
    m = re.match(r'^(.*?) \((\d+) pieces?\)$', name) or re.match(r'^(.*?) \((\d+) wings\)$', name)
    if m: return m.group(1), m.group(2) + (' wings' if 'wings' in name else (' piece' if m.group(2) == '1' else ' pieces')), oz
    m = re.match(r'^(.*?) ([\d.]+) / \((\d+) EA\)$', name) or re.match(r'^(.*?) ([\d.]+) /\((\d+) EA\)$', name)
    if m: return m.group(1), f'{m.group(2)} oz + {m.group(3)} shrimp', oz
    m = re.match(r'^(.*?) ([\d.]+) / ([\d.]+)$', name)
    if m: return m.group(1), f'{m.group(2)} oz + {m.group(3)} oz', oz
    return name, (f'{oz} oz' if oz else '1 serving'), oz
def main(src, out):
    lines = [l for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n') if not l.startswith('## ')]
    # glue name pieces printed as headings: "Benihana's Original" + "Yum Yum Sauce", "TM 1 oz" under "Benihana Original"
    items = []
    for i, l in enumerate(lines):
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1)
            if fs != '6.0': continue
            h = fix(h)
            prev = items[-1] if items else None
            if prev and prev[0] == 'row' and prev[1].startswith('Benihana') and re.match(r'^(Yum Yum|Garlic) Sauce', h):
                m = re.match(r'^(.*?)( \(1 pt\))?$', h)
                prev[1] = prev[1].replace("Benihana's", 'Benihana') + ' ' + m.group(1) + (' (1 pt)' if m.group(2) else '')
                continue
            if prev and prev[0] == 'row' and prev[1].startswith('TM ') and re.match(r'^(Yum Yum|Garlic) Sauce$', h):
                prev[1] = 'Benihana Original ' + h + prev[1][2:]
                continue
            if h == 'Benihana Original' and i + 1 < len(lines) and lines[i + 1].startswith('TM '): continue
            items.append(['head', h])
        else:
            c = l.split('|'); assert len(c) == 13, l
            items.append(['row', fix(c[0]), c[1], [x.replace('< ', '<') for x in c[2:]]])
    rows, seen = [], set()
    sec = sub = None; lead = None; skip = False
    for it in items:
        if it[0] == 'head':
            h = it[1]
            if h.isupper() or 'HEADER' in h.upper() or h.startswith('ENTRÉE COMPLEMENTS'):
                sec, sub, lead = h, None, None
                skip = h.startswith('GROUP MENU') or h in ('SHIBUYA', 'OSAKA', 'KYOTO', 'GINZA')
            else:
                sub = h; lead = None
                if sec in ('SHIBUYA', 'OSAKA', 'KYOTO', 'GINZA', 'GROUP MENU', 'GROUP MENU HEADER'): skip = True
            continue
        if skip: continue
        _, name, oz, v = it
        kind, used, note = 'item', '', ''
        raw = name
        name, serving, oz2 = serving_of(name, oz)
        S = sec or ''
        nice_sec = {'SUSHI ENTRÉES HEADER': 'Sushi Entrées', '5 COURSE ENTRÉE HEADER': '5-Course Hibachi Dinner',
                    '6 COURSE ENTRÉE HEADER': '6-Course Hibachi Dinner', 'LUNCH ENTRÉE HEADER': 'Lunch', 'LUNCH ENTREES': 'Lunch',
                    'CHILDRENS MENU HEADER': "Children's Menu", 'CHILDRENS MENU FOOD': "Children's Menu", 'ENTRÉES': "Children's Menu",
                    'COMBINATIONS': "Children's Menu", 'NIGIRI WITH RICE ADDED IN': 'Nigiri', 'SASHIMI': 'Sashimi',
                    'ENTRÉE COMPLEMENTS - Add to any of our entrées': 'Entrée Add-ons', 'TAKE HOME': 'Take Home',
                    'TO GO SAUCES': 'To-Go Sauces', 'SOUP & SALAD': 'Soup & Salad', 'FRIED RICE': 'Fried Rice'}.get(S, S.title().replace("'S", "'s").replace(' And ', ' and '))
        if 'HEADER' in S.upper():
            kind = 'component'
            used = {'SUSHI ENTRÉES HEADER': 'comes with sushi entrées', '5 COURSE ENTRÉE HEADER': 'course included with 5-course hibachi entrées',
                    '6 COURSE ENTRÉE HEADER': 'course included with 6-course hibachi entrées and specialties',
                    'LUNCH ENTRÉE HEADER': 'comes with lunch hibachi entrées', 'CHILDRENS MENU HEADER': "comes with children's entrées",
                    'Lunch Boat Header': 'comes with the lunch boat', 'Poke Bowl Header': 'poke bowl base'}.get(S, S)
            if S == 'Poke Bowl Header': nice_sec = 'Poke Bowls'
            if S == 'Lunch Boat Header': nice_sec = 'Lunch'
        if S == 'SUSHI ENTRÉES':
            if re.search(r'Combination|Assortment', name): lead = name; nice_sec = 'Sushi Entrées'
            else: kind, used, nice_sec = 'component', f'part of the {lead}', 'Sushi Entrées'; name = f'{lead}: {name}'
        if S in ('SASHIMI', 'NIGIRI WITH RICE ADDED IN'):
            name = f"{name} {'Sashimi' if S == 'SASHIMI' else 'Nigiri'}"; serving = f'1 piece ({oz} oz)'
        if sub and S in ('SPECIALTIES', 'SEAFOOD', 'STEAK AND CHICKEN', 'SMALL PLATES') and sub not in ('Tokyo Wings',):
            kind, used = 'component', f'protein part of {sub} (add the 6-course sides)'
            name = f'{sub}: {name}'
        if sub and S in ('SMALL PLATES',) and sub in ('Sushi Sampler', 'Sashimi Sampler'):
            used = f'part of the {sub}'
        if sub == 'Tokyo Wings' and (S != 'HAPPY HOUR' or 'wings' in raw): name = f'Tokyo Wings, {re.sub(" \\(6 wings\\)$", "", name)}'; oz = oz
        if sub == 'Seaweed Salad': name = 'Seaweed Salad'
        if sub in ('Tempura', 'Pan Fried Gyoza Dumplings') and name.startswith('Shrimp Saute'):
            kind, used = 'component', 'add-on'
        if S == 'SPECIALTY SUSHI' and name == 'Crispy Rice': lead = name; kind = 'component'; used = 'Crispy Rice base (as printed)'
        if sub == 'Crispy Rice' or (S == 'SPECIALTY SUSHI' and lead == 'Crispy Rice' and name.startswith('Spicy ')): name = f'Crispy Rice, {name}'
        if S.startswith('ENTRÉE COMPLEMENTS'): kind, used = 'component', 'add-on to any entrée'
        if S == 'LUNCH ENTREES':
            if sub: pass
            elif re.search(r'Yakisoba', raw) and raw != 'Yakisoba':
                kind, used = 'component', 'protein for lunch yakisoba'
                name = re.sub(r'\s*\((for Yakisoba|Julienne - Yakisoba)\)', '', name).replace(' -( Yakisoba)', '')
                name = 'Lunch Yakisoba ' + name
            elif name == 'Yakisoba': name = 'Lunch Yakisoba (noodles)'; kind, used = 'component', 'noodles for lunch yakisoba (add a protein)'
            else: name += ' (lunch)'
        if sub and sub.startswith('Lunch Duet'): kind, used, name, nice_sec = 'component', 'pick 2 for the lunch duet', 'Lunch Duet: ' + name, 'Lunch'
        if sub == 'Sushi Combination': kind, used, name, nice_sec = 'component', 'part of the lunch sushi combination', 'Lunch Sushi Combination: ' + name, 'Lunch'
        if S == 'Lunch Boat Header' and not sub: name = 'Lunch Boat: ' + name
        if sub and sub.startswith('Lunch Boat (choose'): kind, used, nice_sec, name = 'component', 'pick 1 protein for the lunch boat', 'Lunch', 'Lunch Boat: ' + name.replace('Lunch Boat ', '') + ' (protein choice)'
        if S == 'Poke Bowl Header' and not sub: name = 'Poke Bowl base: ' + name
        if sub == 'Poke Bowl': kind, used, note = 'item', '', 'poke only; add a poke bowl base (rice or mixed greens)'
        if S == 'TO GO SAUCES': kind, used = 'component', 'sauce or dressing'
        if S in ('CHILDRENS MENU HEADER',): name = name + " (kids)"
        if S in ('ENTRÉES', 'COMBINATIONS', 'CHILDRENS MENU FOOD'): name += ' (kids)'
        if S == 'HAPPY HOUR' or sub in ('Pan Fried Gyoza Dumplings',) and S == 'HAPPY HOUR': nice_sec = 'Happy Hour'
        serving_g = round(float(oz2) * 28.3495) if oz2 and re.match(r'^[\d.]+$', str(oz2)) and float(oz2) > 0 else ''
        if 'oz +' in serving or serving.endswith(('piece', 'pieces', 'shrimp', 'tail', 'roll', 'serving', 'pint')) and not oz: serving_g = ''
        if S == 'HAPPY HOUR':
            if any(r['cal'] == v[0] and r['protein_g'].split('.')[0] == v[10].split('.')[0] and r['carb_g'] == v[7] for r in rows): continue
            name += ' (happy hour)'
        key = (nice_sec, name.lower(), tuple(v))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=nice_sec, name=name, serving=serving, serving_g=serving_g, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
