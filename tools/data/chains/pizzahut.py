"""Pizza Hut: raw/pizzahut.txt -> csv/pizzahut.csv.
raw/pizzahut.txt is the whole official Pizza Hut nutrition table (nutritionix.com/pizza-hut/menu/premium, the
'Full Menu Nutrition' link on pizzahut.com), one line per row. '# ' lines are the table's section headers with
their own notes; other lines are name|cal|fat|sat fat|trans fat|chol|sodium|carbs|fiber|total sugars|protein."""
import csv, re
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
COLS = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
BUILD = ('CHEESE', 'CRUST', 'CRUST FINISHER', 'DRIZZLES & FINISHERS', 'SAUCE', 'TOPPINGS')
rows = []
def row(**k):
    d = dict.fromkeys(COLS, ''); d.update(k); rows.append(d)

def split_header(h):
    words = h.split(' '); i = 0
    while i < len(words) and not re.search(r'[a-z]', words[i]) and not re.match(r'\d', words[i]):
        i += 1
    return ' '.join(words[:i]), ' '.join(words[i:])

def pretty(t):
    t = t.title().replace("N' Crispy", "'N Crispy").replace("'N Crispy", "'N Crispy")
    return t.replace('P\'Zone', "P'ZONE").rstrip(' -')

sec = title = desc = None; frac = None
for line in open('raw/pizzahut.txt').read().rstrip('\n').split('\n'):
    if line.startswith('# '):
        title, desc = split_header(line[2:])
        sec = pretty(title)
        m = re.search(r'1/(\d+)(?:th)? of pizza', desc)
        frac = m.group(1) if m else None
        continue
    c = line.split('|'); name = c[0].replace('; Slice', ' Slice'); vals = dict(zip(NUT, c[1:]))
    group = title.split(' - ')[0]
    spec = ' - '.join(title.split(' - ')[1:])  # size / crust part of a build header
    kind, serving, used, note = 'item', '1 order', '', ''
    if group in BUILD:
        kind = 'component'
        what = pretty(spec) if spec else ''
        if group == 'CRUST FINISHER':
            what = "Hand Tossed or Original Stuffed Crust"
        pizza = f'{what} pizza'.replace('Big New Yorker pizza', 'Big New Yorker')
        if frac:
            serving = f'on 1 slice (1/{frac}) of a {pizza}'
        else:
            serving = f'on 1 slice of a {pizza}'
            note = 'slice size not stated in this section; the other Big New Yorker sections give 1/6 of the pizza'
        serving = re.sub(r' a ([AEIOU])', r' an \1', serving)
        if group == 'CRUST':
            serving = serving.replace('on 1 slice', 'crust for 1 slice', 1)
        used = 'Pizza Hut build-your-own pizza'
        note = '; '.join(x for x in [desc.strip(), note] if x)
    elif group.startswith('WING SAUCES'):
        kind = 'component'
        serving = 'sauce or rub for 6 traditional wings' if 'TRADITIONAL' in title else 'sauce or rub for 8 boneless wings'
        used = 'wings'; note = desc
    elif group == 'SALAD DRESSING':
        kind = 'component'; used = 'salads'
        if 'Cup (Side Salad)' in name: serving = '1 cup (side salad portion)'
        elif 'Entree/Shared' in name: serving = 'entree or shared salad portion'
        elif 'Packet' in name: serving = '1 packet'
    elif group == 'DIPPING SAUCE':
        kind = 'component'; used = 'breadsticks, wings, sides and pizza crusts'
        m = re.search(r'\((\d+) oz\)', name)
        serving = f'1 cup ({m.group(1)} oz)' if m else '1 cup'
        if name.startswith('Ketchup Dip Cup (2)'): serving = '2 cups'
    elif group == 'SANDWICH SIDES':
        kind = 'component'; used = 'sandwich meals'; serving = '1 side'
    elif frac or group == 'DEEP DISH PIZZA':
        serving = f'1 slice (1/{frac} of the pizza)' if frac else '1 slice'
        if group == 'BUFFET SLICES': serving = f'1 buffet slice (1/{frac} of the pizza)'
        if group.startswith('REGIONAL'): note = 'regional; not on every menu'
        if desc and not frac: note = desc
    else:
        m = re.match(r'^(\d+) oz Fountain - ', name)
        if m: serving = f'{m.group(1)} fl oz fountain cup'
        for pat, s in [(r'\((\d+) ?L\)', '{} L bottle'), (r'\((\d+) fl oz\)', '{} fl oz bottle'),
                       (r'\((\d+) Pieces\)', '{} pieces'), (r'- (\d+) Count$', '{} wings'), (r'\(1\)$', '1 piece')]:
            m2 = re.search(pat, name)
            if m2: serving = s.format(m2.group(1)) if '{}' in s else s
        if group == 'BUFFET PASTA': serving = '4 oz'
        if group == 'BEER AND WINE': serving = '1 serving (size not given in the table)'
        if group in ('SALAD', 'SANDWICH'): note = desc
        if name.startswith('Cinnabon Mini Rolls'): serving = 'as labeled: 1 roll (10 rolls per order)'; note = "the table's label is ambiguous; 830 cal reads like a whole order, but the table does not say"
        if name.startswith('The Ultimate Chocolate Chip Cookie'): serving = '1/8 of the cookie'
        if name.startswith('Triple Chocolate Brownie'): serving = '1/9 of the brownie'
        if name in ('Breadstick', 'Breadstick - Bacon Cheddar', 'Breadstick - Cheese', 'Breadstick - Roasted Garlic',
                    'Cinnamon Stick', 'Fried Apple Pie', 'Garlic Bread', 'Garlic Bread with Cheese'):
            serving = '1 piece'
        if name.endswith('Packet'): serving = '1 packet'
        if name.endswith('Half Melt'): serving = '1 half Melt'
        elif name.endswith('- Pizza Hut Melt'): serving = '1 Melt'
    row(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **vals)

keys = [(r['section'], r['name'], r['serving']) for r in rows]
dup = {k for k in keys if keys.count(k) > 1}
assert not dup, dup
w = csv.DictWriter(open('csv/pizzahut.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'item' for r in rows), sum(r['kind'] == 'component' for r in rows))
