"""Dutch Bros: parse the saved text of nutritional-guide.pdf into the build CSV.
raw/dutchbros_1.txt is full rows (name|Type|Size|numbers|allergens); _2 and _3 are compact:
'N <name>' sets the drink, 'XY|numbers' is a row (X = Hot/Iced/Blended/Toasted, Y = Large/Medium/Small/Kids/Nitro).
Allergen text is dropped. Column sets differ by section and are picked by how many numbers a row has."""
import csv, re, sys
T = {'H':'Hot','I':'Iced','B':'Blended','T':'Toasted'}
S = {'L':'Large','M':'Medium','S':'Small','K':'Kids','N':'Nitro'}
STD = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g','caffeine_mg']
SETS = {12: STD,
        15: STD[:11] + ['protein_dv_pct','calcium_mg','calcium_dv_pct','caffeine_mg'],
        14: STD[:11] + ['caffeine_mg','magnesium','vitamin_c'],
        10: ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g'],
        11: STD[:11]}
SECS = [('DUTCH FAVES','Dutch Faves'), ('ZERO SUGAR ADDED','Zero Sugar Added Dutch Faves'), ('COFFEE CLASSICS','Coffee Classics'),
        ('PROTEIN COFFEE','Protein Coffee'), ('DUTCH BROS REBEL','Rebel Energy Drinks'), ('MYST','Myst Energy Refresher'),
        ("POPPIN' BOBA","Poppin' Boba"), ('DUTCH COCOA','Dutch Cocoa'), ('CHAI','Chai'), ('BLENDED FREEZE','Blended Freeze'),
        ('SHAKES','Shakes'), ('Chocolate Milk','Chocolate Milk'), ('SPARKLING SODA','Sparkling Soda'), ('LEMONADE','Lemonade'),
        ('TEA','Tea'), ('SMOOTHIE','Smoothie'), ('TOPPINGS','Toppings'), ('ESPRESSO','Espresso'), ("EATS N' SWEETS","Eats N' Sweets"),
        ('Hazelnut Truffle','Seasonal: Hazelnut Truffle'), ('Candy Cane Classics','Seasonal: Candy Cane Classics'),
        ('Merry Magic','Seasonal: Merry Magic'), ('Sprinkle Cookie','Seasonal: Sprinkle Cookie'),
        ('Holliday Sugar Cookie Cake Pop','Seasonal: Holiday Sugar Cookie Cake Pop')]
NUM = re.compile(r'^(<1|\d+(\.\d+)?)$')
def nums(parts):
    while parts and not NUM.match(parts[-1].strip()): parts = parts[:-1]   # drop allergen text
    return parts
def main(raw_dir, out):
    lines = []
    for f in ('dutchbros_1.txt','dutchbros_2.txt','dutchbros_3.txt'):
        lines += open(f'{raw_dir}/{f}').read().split('\n')
    head = []
    for k in STD + SETS[15] + SETS[14]:
        if k not in head: head.append(k)
    rows, sec, name = [], None, None
    for l in lines:
        l = l.strip()
        if not l or l.startswith('## '): continue
        if l.startswith('Ca|e|e|') or l.startswith('All nutrition information'): break   # footnotes
        hit = [v for k, v in SECS if l.startswith(k) and not re.search(r'\|\d', l)]
        if hit: sec = hit[0]; continue
        if l.startswith('N '): name = l[2:]; continue
        p = l.split('|')
        m = re.match(r'^([HIBT])([LMSKN])$', p[0])
        if m:   # compact row
            n, serving, kind = nums(p[1:]), f'{T[m[1]]} {S[m[2]]}', 'item'; nm = name
        elif len(p) > 2 and p[1] in ('Hot','Iced','Blended','Toasted'):
            nm, serving, n, kind = p[0], f'{p[1]} {p[2]}', nums(p[3:]), 'item'
        elif len(p) > 2 and not NUM.match(p[1]):   # Soft Top|2 Scoops, espresso Dub Shot, cake pop
            nm, serving, n = p[0], p[1], nums(p[2:]); kind = 'component' if sec in ('Toppings','Espresso') else 'item'
        else:   # food: name|numbers
            nm, serving, n, kind = p[0], '1 item', nums(p[1:]), 'item'
        cols = SETS[len(n)]
        d = dict(zip(cols, n))
        note = 'seasonal / limited time' if sec.startswith('Seasonal') else ''
        if sec == 'Myst Energy Refresher' and len(n) == 14: note = 'magnesium and vitamin C units are not printed in the guide'
        rows.append([sec, nm, serving, '', kind, '', note] + [d.get(k, '') for k in head])
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + head)
    w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
