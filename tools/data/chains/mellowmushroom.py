"""Mellow Mushroom: raw/mellowmushroom.txt -> csv/mellowmushroom.csv. raw is Mellow Mushroom's Interactive Nutrition Menu
(nutritionix.com/mellow-mushroom/menu/premium, 'Last Updated: 12/11/2026'), reached from the 'Nutrition' link in the
mellowmushroom.com footer (nutritionix.com/mellow-mushroom/portal, Mellow's Nutrition Portal). Copied row by row from the
table: '# Section[note]' lines, then 'name|cal|cal from fat|fat|sat fat|trans fat|chol|sodium|carbs|fiber|sugars|protein'.
Section notes ran into the section name in the table and are split off. Sizes in names (counts, slice sizes, half/whole,
tray sizes, wing counts for sauces) move into serving."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SECNOTE = re.compile(r'^(Wing Flavors|Boneless Wing Flavors|Pizza Slices|Subs & Wraps)(.+)$')
SLICE = {'Gluten Free Slice': 'gluten free slice', 'Large Slice': 'large slice (1 of 8)', 'Medium Slice': 'medium slice (1 of 8)',
         'Small Slice': 'small slice (1 of 4)'}
def clean(n): return n.replace('(R)', '\u00ae').strip()
def main(src, out):
    rows, seen, sec, secnote = [], set(), '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            s = line[2:]; m = SECNOTE.match(s)
            sec, secnote = (m.group(1), m.group(2).strip()) if m else (s, '')
            continue
        if sec == 'Interactive Nutrition Menu': continue
        c = line.split('|'); assert len(c) == 12, line
        name, vals = clean(c[0]), [x.strip() for x in c[1:]]
        serving, note, kind, used = '', [], 'item', ''
        m = re.match(r'(.*?)(?:,| -) (Gluten Free Slice|Large Slice|Medium Slice|Small Slice)$', name)
        if m: name, serving = m.group(1), SLICE[m.group(2)]
        m = re.match(r'(.*) - (\d+) Count$', name)
        if m: name, serving = m.group(1), m.group(2) + ' count'
        m = re.match(r'(.*) - (\d+) (Boneless )?Wings$', name)
        if m: name, serving = m.group(1), 'for %s %swings' % (m.group(2), (m.group(3) or '').lower())
        m = re.match(r'(.*) - (Half|Whole|Reg)$', name)
        if m: name, serving = m.group(1), {'Reg': 'regular'}.get(m.group(2), m.group(2).lower())
        m = re.match(r'(.*) \((\d+ oz)\)$', name)
        if m: name, serving = m.group(1), m.group(2)
        m = re.match(r'(.*) (Large|Small) Tray - Catering$', name)
        if m: name, serving = m.group(1) + ' Tray', m.group(2).lower() + ' tray'
        if name.endswith(' - Catering'): name = name[:-len(' - Catering')]
        m = re.match(r'(Baked Pizza (?:Thin )?Crust), (Large|Medium|Small)$', name)
        if m:
            name, serving = m.group(1), m.group(2).lower()
            note.append('the table gives the size only; values are on the per-slice scale of the topping rows')
        if name == 'Wings, Boneless': name = 'Boneless Wings'
        if sec == 'Miscellaneous' and name == 'Toast Points': continue  # same row and values as under Munchies
        if sec in ('Wing Flavors', 'Boneless Wing Flavors'):
            kind, used = 'component', ('boneless wings' if sec.startswith('Boneless') else 'wings') + ' (sauce or rub only)'
        elif sec.startswith('Wing Dipping Sauce'):
            serving = 'with 5 count wings' if sec.endswith(' - 5 Count') else 'with 10 or 15 count wings'
            kind, used = 'component', 'wings'
        elif sec in ('Cheeses', 'Fruits & Veggies'):
            kind = 'component'
            used = 'build-your-own pizza topping, per slice' if 'slice' in serving else 'topping (portion with no pizza size given)'
        elif sec == 'Miscellaneous':
            kind = 'component'
            used = {'Baked Pizza Crust': 'build-your-own pizza crust', 'Baked Pizza Thin Crust': 'build-your-own pizza crust',
                    'Gluten Free Crust': 'build-your-own pizza crust (gluten free)', 'Croutons': 'salads'}.get(name, '')
            if name.startswith('Olive Oil') or name.startswith('Black Truffle Oil'): used = 'pizza or dish add-on' + (', per slice' if 'slice' in serving else '')
            if name in ('Bread Multi Grain', 'Hoagie Roll'): used = 'sub bread'
        elif sec in ('Salad Bases', 'Salad Dressings'): kind, used = 'component', 'salads'
        if secnote: note.append(secnote[0].lower() + secnote[1:])
        if name == 'Coke Zero': note.append('as printed: 75 sits in the trans fat column and sodium is 0 (Diet Coke shows 75 mg sodium)')
        nut = dict(zip(NUT, vals))
        dsec = 'Wing Dipping Sauce' if sec.startswith('Wing Dipping Sauce') else sec
        key = (dsec, name, serving)
        if key in seen:
            assert False, key
        seen.add(key)
        rows.append(dict(section=dsec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **nut))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
