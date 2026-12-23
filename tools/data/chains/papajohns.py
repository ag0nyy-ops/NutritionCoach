"""Papa Johns: raw/papajohns.txt -> csv/papajohns.csv.
raw/papajohns.txt is a compact copy of Papa Johns' own nutritional-details pages
(papajohns.com/company/nutritional-details/<page>.html), one line per table column:
  @@PAGE <page> :: <page headings>
  # <item title>          N <item text>          F <page footer>
  C|crust|pizza size|serving size|other descriptor|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein
Where the item's descriptor table and its values table label a column differently, both are kept as 'A // B'
(A = descriptor table, B = the values table's own header)."""
import csv, re
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
UNIT = {k: ('mg' if k.endswith('_mg') else 'g' if k.endswith('_g') else '') for k in NUT}
COLS = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
SECTION = {'index': 'Specialty Pizzas', 'papa-bowls': 'Papa Bowls', 'papadias': 'Papadias', 'sandwiches': 'Sandwiches',
           'wings': 'Wings', 'sides': 'Sides', 'desserts': 'Desserts', 'dipping-sauces': 'Dipping Sauces',
           'extras': 'Extras', 'drinks': 'Drinks', 'crust': 'Crust', 'cheese': 'Cheese', 'sauce': 'Sauce',
           'toppings': 'Toppings'}
COMPONENT_PAGES = ('crust', 'cheese', 'sauce', 'toppings', 'dipping-sauces', 'extras')
odd = []  # values kept as printed because their unit doesn't match the column

def clean(k, v, where):
    v = v.strip()
    if v in ('', '-', '--', '--g', '--mg'): return ''
    m = re.fullmatch(r'(\d+(?:\.\d+)?)\s*(g|mg)?', v)
    if m and (m.group(2) is None or m.group(2) == UNIT[k] or float(m.group(1)) == 0):
        return m.group(1)
    odd.append(f'{where}: {k}={v!r}')
    return v

def pick(s, which):
    """'A // B' -> A or B; plain -> s."""
    parts = s.split(' // ')
    return parts[which] if len(parts) > 1 else s

def title_flags(t):
    flags = []
    if re.search(r'\(no longer available\)', t, re.I):
        flags.append('no longer available (the page lists it as no longer available)')
        t = re.sub(r'\s*\(no longer available\)', '', t, flags=re.I)
    if re.search(r'\(Canada\)', t):
        flags.append('Canada only'); t = t.replace(' (Canada)', '')
    if t.isupper(): t = t.title()
    return t.strip(), flags

KEEP = re.compile(r'^(Served|Comes|Includes|Your choice|Only available|Available in|Eight .* served|Get eight .* served)', re.I)
def note_bits(ntext):
    out = []
    for s in re.split(r'(?<=[.!])\s+', ntext):
        if KEEP.match(s.strip()): out.append(s.strip())
    return out

rows = []
def row(**k):
    d = dict.fromkeys(COLS, ''); d.update(k); rows.append(d)

page = title = None; flags = []; ntext = ''; footers = {}
items = []  # (page, title, flags, ntext, cells)
for line in open('raw/papajohns.txt').read().rstrip('\n').split('\n'):
    if line.startswith('@@PAGE '):
        page = line[7:].split(' :: ')[0]; continue
    if line.startswith('# '):
        title, flags = title_flags(line[2:]); ntext = ''; continue
    if line.startswith('N '):
        ntext += ' ' + line[2:]; continue
    if line.startswith('F '):
        footers.setdefault(page, []).append(line[2:]); continue
    c = line.split('|')[1:]
    items.append((page, title, list(flags), ntext.strip(), c))

for page, title, flags, ntext, c in items:
    crust, size, serv, extra = c[0], c[1], c[2], c[3]
    vals = c[4:]
    sec = SECTION[page]
    where = f'{title} [{crust} {size} {serv} {extra}]'.replace('  ', ' ')
    if not any(v.strip() for v in vals) or not serv and not extra:
        print('SKIP (no values or no serving):', where, vals[:1]); continue
    nut = {k: clean(k, v, where) for k, v in zip(NUT, vals)}
    if not any(nut.values()):
        print('SKIP (empty):', where); continue
    notes = list(flags)
    if 'Canada' in ntext and 'Canada only' not in notes and 'Available in Canada only' in ntext: notes.append('Canada only')
    bits = [b for b in note_bits(ntext) if 'Canada' not in b]
    if bits:
        notes.append('menu text: ' + ' '.join(bits))
        if any(re.search(r'sauce|icing|dipping', b, re.I) for b in bits) and page not in COMPONENT_PAGES:
            notes.append('the table does not say whether that side is counted in these values')
    kind = 'component' if page in COMPONENT_PAGES else 'item'
    name, serving, serving_g, used = title, '', '', ''
    # --- pizzas and build-your-own parts
    if crust or re.match(r'1 slice / \d+ slices per pizza|1 Slice$|1 serving', serv):
        cr = pick(crust, 0); sz = pick(size, 1)
        if ' // ' in crust: notes.append(f"the values table labels this column '{pick(crust, 1)}'")
        if ' // ' in size: sz = f'{pick(size, 1)} ({pick(size, 0)})'
        if cr.endswith(' Pizza') or ' - ' in cr:
            cr = {'Thin Crust Pizza': 'Thin Crust', 'Pan Crust Pizza': 'Pan Crust'}.get(cr, '')
        spec = ' '.join(x for x in (sz if sz not in ('', 'N/A') else '', cr) if x)
        pizza = f'{spec} pizza'.strip() if spec else 'pizza'
        art = 'an' if re.match(r'[AEIOU]', pizza) else 'a'
        m = re.match(r'1 [Ss]lice / (\d+) slices per pizza', serv)
        m2 = re.match(r'1 serving \((\d+)g\) / (\d+) servings per pizza', serv)
        if m:
            portion = f'1 slice (1/{m.group(1)} of {art} {pizza})'
        elif m2:
            portion = f'1 serving (1/{m2.group(2)} of {art} {pizza})'; serving_g = m2.group(1)
        elif serv == '1 Slice':
            portion = f'1 slice of {art} {pizza}'
            notes.append('the site gives no slice count for this pizza')
        else:
            raise SystemExit('pizza serving? ' + where)
        if page == 'crust':
            name = cr or title; serving = portion.replace('1 slice', 'crust for 1 slice', 1); used = pizza
        elif page in ('cheese', 'sauce', 'toppings'):
            name = re.sub(r'-(Light|Extra)$', r' (\1)', title); serving = 'on ' + portion; used = pizza
            if page == 'cheese': notes.append('page footnote: Calories listed per slice for a one-topping pizza.')
        else:
            serving = portion
    # --- everything else
    elif page in ('papa-bowls', 'papadias', 'sandwiches'):
        m = re.fullmatch(r'1 (Papa Bowl|Papadia|Sandwich) / (\d+)g', serv)
        serving = f'1 {m.group(1).lower() if m.group(1) == "Sandwich" else m.group(1)} ({m.group(2)}g)'; serving_g = m.group(2)
    elif page == 'wings':
        n = re.search(r'(\d+) wings', extra).group(1)
        serving = f'1 order of {n} wings'
    elif page == 'drinks':
        sz = pick(extra.replace('Size: ', ''), 1)
        if ' // ' in extra: notes.append(f"the size row above the table reads '{pick(extra.replace('Size: ', ''), 0)}'; this follows the values table's own size header")
        if not serv: notes.append("the serving row above the table has no entry for this column; the values table's own header gives the size")
        sz = sz.replace(' Oz', ' oz').replace(' Liter', ' L')
        serving = f'1 bottle ({sz})'
    elif page == 'dipping-sauces':
        name = extra.replace('Dipping Sauces: ', '')
        if serv == '1 cup':
            serving = '1 dipping cup'
        else:
            serving = f'1 dip cup ({serv})'; serving_g = serv.rstrip('g')
            notes.append('one of the four dip cups served with the Papa Dippa pizza (no longer available)')
    elif page == 'extras':
        if re.fullmatch(r'\d+g', serv): serving = serv; serving_g = serv.rstrip('g')
        else: serving = serv
    elif page in ('sides', 'desserts'):
        m = re.fullmatch(r'1 (Papa Bite|stick|knot|slice|square) / (\d+) \w+(?: \w+)? per order', serv)
        if m:
            unit = m.group(1) if m.group(1) == 'Papa Bite' else m.group(1)
            sz = re.search(r'Size: (\d+")', extra)
            serving = f'1 {unit} ({m.group(2)} per {sz.group(1)} order)' if sz else f'1 {unit} ({m.group(2)} per order)'
        elif re.fullmatch(r'1 stick \((\d+)g\)', serv):
            g = re.search(r'\((\d+)g\)', serv).group(1); sz = re.search(r'Size: (\S+)', extra).group(1)
            serving = f'1 stick ({g}g; from the {sz} order)'; serving_g = g
            notes.append('the page does not say how many sticks are in an order; the menu text says it is cut into 6 pieces')
        else:
            serving = serv
    else:
        raise SystemExit('unhandled: ' + where)
    try:
        if float(nut['sat_fat_g']) > float(nut['fat_g']):
            notes.append('as printed: saturated fat is higher than total fat on the page')
    except ValueError: pass
    row(section=sec, name=name, serving=serving, serving_g=serving_g, kind=kind, used_in=used,
        note='; '.join(notes), **nut)

# Jay (Dec 23): let people build the pizza instead of listing every specialty pizza. Specialty pizzas on Original,
# Thin or Gluten Free crust are dropped (crust, sauce, cheese and toppings cover them); the ones on Epic Stuffed or
# Pan crust stay, because the site gives no crust row for those crusts. Pizzas the page lists as no longer available go too.
BUILDABLE = ('Original Crust', 'Thin Crust', 'Gluten Free')
rows = [r for r in rows if r['section'] != 'Specialty Pizzas' or
        (not any(k in r['serving'] for k in BUILDABLE) and 'no longer available' not in r['note'])]
for r in rows:
    if r['section'] == 'Specialty Pizzas': r['section'] = 'Stuffed & Pan Crust Pizzas'
keys = [(r['section'], r['name'], r['serving']) for r in rows]
dup = {k for k in keys if keys.count(k) > 1}
assert not dup, dup
with open('csv/papajohns.csv', 'w', newline='') as f:
    w = csv.DictWriter(f, COLS); w.writeheader(); w.writerows(rows)
print(len(rows), 'rows;', sum(r['kind'] == 'item' for r in rows), 'items,', sum(r['kind'] == 'component' for r in rows), 'components')
print('kept as printed (unit mismatch):'); print('\n'.join(odd))
for p, fs in footers.items(): print('FOOTER', p, fs)
