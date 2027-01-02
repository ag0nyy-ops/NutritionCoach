"""True Food Kitchen US: raw/truefood.txt -> csv/truefood.csv. raw is the official 'Summer 2026 Nutritional Guide'
(truefoodkitchen.com/wp-content/uploads/2026/07/Nutritional-Guide-Summer-2026.pdf, every page footed 'Summer 2026'), linked as
'Download Guide' from truefoodkitchen.com/nutritionalguide/ (reached from /nutrition). Rows copied from the text layer:
'name|cal|fat|sat|chol|sodium|carbs|fiber|sugars|protein|flag', with '# FOOD - X' / '# BEVERAGE - X' section lines.
flag is the word from the row's note 'Analysis and allergens do not include the choice of <flag>' (protein, side, milk), blank
when the note has no such line. The guide has no trans fat and no calories-from-fat column."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SEC = {'ENTR{c9}ES': 'Entrées'}
SAUCES = ('House-Made Original Ranch', 'Peri Peri Ketchup', 'Chili Garlic Crunch', 'Thai Basil Vinaigrette', 'TFK Special Sauce')
def title(s):
    s = SEC.get(s, s)
    return ' '.join(w if w in ('&',) else (w.capitalize() if w.isupper() else w) for w in s.split(' ')).replace('Non-alcoholic', 'Non-Alcoholic')
def main(src, out):
    rows, seen, sec = [], set(), ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            sec = title(re.sub(r'^(FOOD|BEVERAGE) - ', '', line[2:])); continue
        c = line.split('|'); assert len(c) == 11, line
        name, flag = c[0], c[10]
        nut = dict(zip(PDF, c[1:10])); nut['cal_from_fat'] = ''; nut['trans_fat_g'] = ''
        note, serving, kind, used = [], '', 'item', ''
        if name.endswith('*'):
            name = name[:-1]; note.append('may be served raw or undercooked')
        if flag: note.append(f'values do not include the choice of {flag}')
        m = re.match(r'(.*) \((\d+(?:\.\d+)?) ?oz\)$', name)
        if m: name, serving = m.group(1), m.group(2) + ' oz'
        m = re.match(r'(.*) \((\d)\)$', name)
        if m: name, serving = m.group(1), m.group(2) + ' count'
        m = re.match(r'(Mimosa|Wine) \((glass|half bottle|full bottle|Bottle)\)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        name = name.replace('Sustainably - Raised', 'Sustainably-Raised').replace('TFK Special sauce', 'TFK Special Sauce')
        if name.startswith('Add On: '):
            name, kind, used = name[8:], 'component', 'protein add-on for bowls and salads'
        elif name.startswith(SAUCES):
            kind, used = 'component', 'pizza dip' if name.startswith('House-Made') else 'sauce or dressing on the side'
        elif sec == 'Sides':
            kind, used = 'component', 'side for burgers, sandwiches and entrées'
        if sec == 'Kids' and not name.startswith("Kid's"): name = 'Kids ' + name
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
