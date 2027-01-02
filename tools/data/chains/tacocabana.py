"""Taco Cabana US: raw/tacocabana.txt -> csv/tacocabana.csv. raw is the official 'Nutritional Guide' PDF
(tacocabana.com/wp-content/uploads/2025/01/TacoCabana_NutritionalGuide_Jan_2025_R2_LR_M.pdf, Jan 2025, (c)2025; it is what
https://www.tacocabana.com/nutrition, the 'Nutrition' link on tacocabana.com, opens), read from the text layer by position:
'name|serving oz|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein|allergens' (allergen letters: N none, M milk,
E eggs, W wheat, P peanuts, S soy, F fish, H shellfish, T tree nuts, G gluten, Z sesame, V vegetarian; kept in raw only).
'<page># text' lines are headings; their bold part is doubled in the text layer ('SSoofftt TTaaccooss') and is undoubled here.
Lines starting '||' or '|SS|' are page-header debris. The first row of pages 2-7 is overlaid with invisible glyphs in the
text layer; those six rows were read glyph by glyph and are marked '+' in raw.
Sized items print the item name once, vertically centred between its size rows (Small above, Regular below; drinks Kid's
and Small above, Medium and Large below; group meals two rows above and two below), so a name row with no values takes
the same number of size rows from before and after it."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SRC = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIZE = re.compile(r"^(?:(Small|Regular)(?: \((\d+) f?oz\))?|(Medium|Large|Kid's|Queso|Shredded Cheese|\* Half Order|\* Full Order|Half Order \(Meat Only\)|Full Order \(Meat Only\)))$")
def undouble(t):
    out = []
    for w in t.split(' '):
        if len(w) >= 2 and len(w) % 2 == 0 and all(w[i] == w[i + 1] for i in range(0, len(w), 2)): w = w[::2]
        out.append(w)
    return ' '.join(out)
def clean(n):
    return re.sub(r'\s+', ' ', n.replace('(R)', '').replace('^TM', '').replace('Premium(R)Orange', 'Premium Orange')).strip()
def title(t):
    return ' '.join(w.lower() if w == 'AND' else w if w in ('&', 'and', "Kid's") else (w[:1] + w[1:].lower() if w.isupper() else w) for w in t.split(' ')).replace("Kid'S", "Kid's").replace('Add-Ons', 'Add-Ons')
def main(src, out):
    rows, major, sub, subnote = [], '', '', ''
    pend, take, label = [], 0, None   # size rows waiting for a name; rows still owed to the current name
    duo = 0
    def emit(name, v, serving='', note=''):
        sec = sub or major
        oz = v[0]
        unit = 'fl oz' if sec in ('Drinks', 'Fountain Drinks') or 'Margarita' in name else 'oz'
        if serving: serving = serving + ', ' + oz + ' ' + unit
        else: serving = oz + ' ' + unit
        nut = dict(zip(SRC, v[1:11])); nut['cal_from_fat'] = ''
        kind, used = 'item', ''
        if major == 'Add-ons': kind, used = 'component', 'add-on'
        elif sec in ('Cabana Bowls', 'Jr. Cabana Bowls', 'Cabana Burritos', 'Jr. Cabana Burritos') and name in ('Refried Beans', 'Black Beans', 'Fried Bowl'):
            kind, used = 'component', 'choice of beans (or the fried bowl shell) for ' + sec.lower()
        elif sec == 'Cabana Salads' and name != 'Cabana Salad w/ Salsa Ranch': kind, used = 'component', 'protein or dressing for the Cabana Salad'
        elif sec == 'Enchiladas' and 'Topping' in name: kind, used = 'component', 'enchilada topping'
        elif sec == 'Flautas' and 'Small' in name: kind, used = 'component', 'flauta dip'
        elif sec == 'Plates': kind, used = 'component', 'plate base: add tacos, flautas, enchiladas or carne guisada and beans'
        elif sec == 'Combos': kind, used = 'component', 'combo side: add tacos or flautas and a drink'
        elif name in ('Honey Sauce', 'Dulce de Leche'): kind, used = 'component', 'dessert add-on'
        notes = [x for x in (note, subnote) if x]
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(notes), **{k: nut[k] for k in NUT}))
    def sized(lab, sz, v, extra=''):
        m = SIZE.match(sz); s = (m.group(1) or m.group(3)).lstrip('* ').lower()
        note = 'marked * in the guide' if sz.startswith('*') else ''
        if s == "kid's": s = 'kids'
        if s in ('half order', 'full order') : s += ' (with sides)'
        emit(lab, v, s, '; '.join(x for x in (note, extra) if x))
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith(('||', '|SS|')): continue
        line = line.lstrip('+')
        m = re.match(r'^\d# (.*)$', line)
        if m:
            t = undouble(m.group(1)); head, _, note = t.partition(' - ')
            head, note = head.strip(), note.strip()
            assert not take and (not pend or head in ('Steak Fajita', 'Chicken Fajita', 'Mixed Fajita')), (line, pend, take)
            if head in ('Steak Fajita', 'Chicken Fajita', 'Mixed Fajita'):   # group-meal name rows
                label = head + ' Group Meal'; [sized(label, a, b) for a, b in pend]; take, pend = len(pend), []; continue
            if head == 'Crispy Tacos' and major == 'Taco Duos': continue
            if head.isupper() or head.replace(' ', '').replace('-', '').replace("'", '').replace(',', '').replace('.', '').isupper():
                major, sub, subnote = title(head), '', note
            else: sub, subnote = head, note
            if major == 'Taco Duos': sub = 'Taco Duos'
            continue
        c = line.split('|'); assert len(c) == 13, line
        name, v = clean(c[0]), [x.strip() for x in c[1:12]]
        if not any(v):   # a name row (or allergen-only row)
            if not name: continue
            label = name; [sized(label, a, b) for a, b in pend]; take, pend = len(pend), []
            continue
        if SIZE.match(name):
            if take: sized(label, name, v); take -= 1
            else: pend.append((name, v))
            continue
        # two-line names in the nachos lists
        m = re.match(r'^(Bean (?:&|and) Cheese Nachos|Brisket Nachos) (Queso)$', name)
        if m: label = m.group(1).replace(' and ', ' & '); sized(label, 'Queso', v, 'without sour cream or guacamole' if label.startswith('Bean') else ''); continue
        m = re.match(r'^\((without .*)\) Shredded Cheese$', name)
        if m: sized(label, 'Shredded Cheese', v, 'without sour cream or guacamole'); continue
        if (sub or major) == 'Taco Duos':
            duo += 1; name = re.sub(r'^Soft Tacos ', '', name)
            name = ('Soft Taco Duo ' if duo <= 3 else 'Crispy Taco Duo ') + name
        sec = sub or major
        if sec in ('Burritos',) and name.startswith('Beef'): name = 'Burrito ' + name
        if sec in ('Cabana Bowls', 'Jr. Cabana Bowls', 'Cabana Burritos', 'Jr. Cabana Burritos') and name not in ('Refried Beans', 'Black Beans', 'Fried Bowl'):
            name = name + ' ' + {'Cabana Bowls': 'Cabana Bowl', 'Jr. Cabana Bowls': 'Jr. Cabana Bowl', 'Cabana Burritos': 'Cabana Burrito', 'Jr. Cabana Burritos': 'Jr. Cabana Burrito'}[sec]
        if sec == 'Tortas': name = name + ' Torta'
        if name == 'Cheese Quesadilla 6"': name = "Kid's Cheese Quesadilla"; emit(name, v, '6 inch'); continue
        if sec in ('Breakfast Tacos', 'Breakfast Burritos'): name = name + (' Breakfast Taco' if sec == 'Breakfast Tacos' else ' Breakfast Burrito')
        m = re.search(r' 12 oz Cup$', name)
        if m: name = name[:m.start()]
        emit(name, v)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    seen, final = set(), []
    for r in rows:
        k = (r['section'], r['name'], r['serving'], tuple(r[x] for x in NUT))
        if k in seen: continue
        seen.add(k); final.append(r)
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(final)
    print(len(final), 'rows', sum(r['kind'] == 'item' for r in final), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
