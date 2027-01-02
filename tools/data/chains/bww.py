"""Buffalo Wild Wings: raw/bww.txt -> csv/bww.csv.
raw/bww.txt is BWW's official Nutrition Guide PDF (valid 11-10-2026 to 02-23-2027) read glyph by glyph.
Lines: 'page|T|y|x:text ~ x:text' for text, 'page|R|y|x:name ~ x:text|cal|fat|sat|trans|chol|sodium|carb|fiber|sugar|protein'
for rows whose numbers lined up with the 10 columns. Where glyphs overlapped, some numbers land in the name field as
'~ x:value' segments; those are put back into the empty column nearest their x position. Rows whose printed text is
scrambled beyond that (the MAKE 'EM SAUCY / ADD A DRY RUB tables) are skipped, never guessed."""
import csv, re
NUT = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
ANCH = [208,247,286,325,364,403,442,481,519,557]
COLS = ['section','name','serving','serving_g','kind','used_in','note'] + NUT
BOILER = re.compile(r'^(\(R\)|\^TM|BUFFALO WILD WINGS|NUTRITION GUIDE.*|\* NUTRITION ABBREVIATION KEY ON PAGE 18.*|Fat .*Sat Fat.*)$')
rows = []
def add(**k):
    d = dict.fromkeys(COLS, ''); d.update(k); rows.append(d)

def segs(s):
    out = []
    for p in s.split(' ~ '):
        if ':' in p and re.match(r'^\d+:', p):
            x, t = p.split(':', 1); out.append((int(x), t))
        elif p: out.append((40, p))
    return out

def fill(nameseg, cells):
    """Split the name field into the name text and stray number segments, and put each stray segment's values
    into the empty columns from the nearest anchor on."""
    name_parts, extra = [], []
    for x, t in segs(nameseg):
        (name_parts if x < 150 else extra).append((x, t))
    cells = [c.strip() for c in cells]
    for x, t in extra:
        t = re.sub(r'(\d)\. (\d)', r'\1.\2', t)
        vals = re.findall(r'[\d.\-]+\s*/\s*[\d.\-]+|[\d.\-]+', t)
        start = min(range(10), key=lambda i: abs(ANCH[i] - (x + 12)))
        i = start
        for v in vals:
            while i < 10 and cells[i] != '': i += 1
            if i >= 10: break
            cells[i] = v; i += 1
    return name_parts, cells

def split_pair(cells, n):
    """'a / b' cells -> n-th value; a cell without a slash applies to both."""
    out = []
    for c in cells:
        if '/' in c: c = [p.strip() for p in c.split('/')][n]
        out.append(c)
    return out

def clean(cells):
    out = []
    for c in cells:
        c = c.replace('`', '').strip()
        if c == '--': c = ''
        out.append(c)
    return out

def nice(n):
    n = n.replace('(R)', '').replace('^TM', '').replace('{f1}', 'ñ').replace('{e9}', 'é').replace('{f3}', 'ó')
    return re.sub(r'\s+', ' ', n).strip()

lines = open('raw/bww.txt').read().rstrip('\n').split('\n')
sec, sub, base, base_used, mode, last_item = None, None, None, None, None, None
pending = None          # name text waiting for an empty-name value row (wrapped names)
pending_row = None      # a value row waiting for the continuation text line
skip = False

def emit_row(name, cells, x):
    global last_item
    cells = clean(cells)
    note, used, kind, serving = '', '', 'item', ''
    nm = nice(name)
    sel = ''
    if ' - at select locations' in nm or nm.endswith('- at select locations'):
        nm = nm.replace(' - at select locations', '').replace('- at select locations', '').strip(); sel = 'at select locations'
    if nm.endswith(' - limited time'): nm = nm[:-15]; sel = 'limited time'
    m = re.search(r' - ((?:\d+(?:\.\d+)?) (?:fl oz|tsp|tbsp|ea))$', nm)
    if m: serving = m.group(1).replace('ea', 'each'); nm = nm[:m.start()]
    if any('-' in c[1:] for c in cells if c):   # a min-max range, e.g. 'Add Signature Sauce' 15-80
        return
    if mode == 'wings':
        kind = 'component'; used = base_used
        serving = f'{sub.lower()[:-1] if sub else "sauce"} for {base_used}'
        note = 'nutrition of the sauce or rub on this count and type of wing; add it to the plain wing row'
        add(section=sec, name=nm, serving=serving, kind=kind, used_in=used, note=note + ('; ' + sel if sel else ''),
            **dict(zip(NUT, cells)))
        return
    if mode == 'cups':
        kind = 'component'; used = 'dip or sauce cup ordered on the side'
    elif mode == 'veggies':
        if 'Dressing' in nm or 'Mustard' in nm or 'Ranch' in nm:
            kind = 'component'; used = 'dip cup with wings'
            if nm.endswith(' - Large'): nm = nm[:-8]; serving = 'Large'
            else: serving = serving or 'Regular'
        else:
            used = 'side with wings'
    elif mode == 'extras':
        kind = 'component'; used = 'add-on or dip for appetizers and sides'
    elif mode in ('sampler_apps', 'sampler_sauces'):
        kind = 'component'; used = 'Ultimate Sampler (choose 4 apps and 4 sauces)'
        serving = 'sampler portion' if mode == 'sampler_apps' else serving
    elif mode in ('burger_protein', 'sandwich_protein'):
        kind = 'component'; used = 'protein swap on burgers' if mode == 'burger_protein' else 'protein choice on chicken sandwiches'
    elif mode == 'burger_toppings':
        kind = 'component'; used = 'burger topping'
    elif mode == 'deluxe':
        kind = 'component'; used = 'Make It Deluxe add-on for chicken sandwiches'
    elif mode == 'fry_toppings':
        kind = 'component'; used = 'topping on French fries, potato wedges or tots'
    elif mode == 'dressings':
        kind = 'component'; used = 'salad dressing'
    elif mode == 'accomp':
        kind = 'component'; used = 'dessert topping'
    elif mode == 'flavors':
        kind = 'component'; used = 'flavor add-in for drinks'
    elif mode == 'party_accomp':
        kind = 'component'; used = 'served with each 50 party wings'
    elif mode == 'party_sauces':
        kind = 'component'; used = 'party wings (2 sauces of 8 fl oz per 50 wings)'
    if x >= 44 and mode not in ('sampler_apps', 'sampler_sauces'):   # indented add-on under the last item
        kind = 'component'; used = f'add-on for {last_item}'
        nm = re.sub(r'^add ', 'Add ', nm)
    if mode == 'wine':
        m = re.match(r'^(.*) / (.*)$', nm); nm, serving = m.group(1), m.group(2).replace('mL', 'ml')
    if sec == 'Kids' and kind == 'item': nm = 'Kids ' + nm
    if mode == 'sodas':
        serving = serving or '20 oz cup, standard ice'
        if 'Bottle' in nm or 'Water' in nm or 'Milk' in nm or 'Juice' in nm or 'Coffee' in nm: serving = ''
    if nm in ('Old Fashioned',) and any(r['name'] == nm and r['section'] == sec for r in rows):
        nm = 'Old Fashioned (second listing)'; note = 'the guide lists Old Fashioned twice with different values'
    if 'Teriyaki' in nm and cells[0] == '100' and cells[5] == '3885':
        note = 'printed this way in the guide (sodium, carbs and sugar look out of line with the other counts)'
    if nm == 'Honey Garlic' and serving == '8 fl oz' and cells[7] == '1.76':
        note = 'fiber printed as 1.76'
    if sel: note = (note + '; ' if note else '') + sel
    if kind == 'item': last_item = nm
    add(section=sec, name=nm, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, cells)))

def emit(name, nameseg_x, cells):
    """name already joined; cells may hold 'a / b' pairs for Regular / Large or 'X or Y' rows."""
    if any('/' in c for c in cells):
        n = nice(name)
        if 'Regular / Large' in n or 'REGULAR / LARGE' in (sub or ''):
            base_n = n.replace(', Regular / Large', '')
            for i, sz in enumerate(('Regular', 'Large')):
                c = split_pair(cells, i)
                emit_row(base_n + ('' if mode == 'fry_toppings' else ''), c, nameseg_x)
                rows[-1]['serving'] = sz + (' order' if mode == 'fry_toppings' else '')
            return
        m = re.match(r'^(.*?)(?:,)? with (.+?) or (.+?)(, JFK Airport)?$', n)
        if m:
            for i, opt in enumerate((m.group(2), m.group(3))):
                c = split_pair(cells, i)
                nm = f'{m.group(1)} with {opt}' + (', JFK Airport' if m.group(4) else '')
                if m.group(4):
                    c[5] = ''
                emit_row(nm, c, nameseg_x)
                if m.group(4): rows[-1]['note'] = 'JFK Airport only; sodium left empty because the printed value is unreadable'
            return
        return  # unknown paired row: skip
    emit_row(name, cells, nameseg_x)

for ln in lines:
    c = ln.split('|'); p, typ, y = int(c[0]), c[1], float(c[2])
    if typ == 'T':
        sg = segs(c[3]); x0, t = sg[0]
        if BOILER.match(t) or t.startswith('PAGE ') or (x0 > 150 and len(sg) == 1): continue
        if pending_row is not None:
            # continuation line after a value row
            nm, cells, px = pending_row; pending_row = None
            if t.startswith('- at select locations') or t.startswith('at select locations'):
                emit(nm.rstrip(' -') + ' - at select locations', px, cells); continue
            if t.startswith('or '):
                emit(nm + ' ' + t, px, cells); continue
            if t == 'add Signature Sauce or Dry Rub':
                continue
            if not t.isupper() or t.startswith('Beer Cheese') or t.startswith('Bleu Cheese'):
                emit(nm + ' ' + t, px, cells); continue
            emit(nm, px, cells)
        head = t.split(' ')[0]
        T = t
        if T.startswith('BONELESS WINGS'): sec, mode, skip = 'Boneless Wings', 'wings', False; continue
        if T.startswith('BONE-IN WINGS'): sec, mode, skip = 'Bone-In Wings', 'wings', False; continue
        if T.startswith('CAULIFLOWER WINGS'): sec, mode, skip = 'Cauliflower Wings', 'wings', False; continue
        if T.startswith('guest.') or T.startswith('All wings') or T.startswith('are listed'): continue
        m = re.match(r'^(\d+) COUNT (BONELESS|BONE-IN) WINGS(?: \((FLATS|DRUMS) ONLY\))?,$', T)
        if m:
            cnt, kindw, part = m.groups()
            kw = 'boneless wings' if kindw == 'BONELESS' else 'bone-in wings'
            base = f'{cnt} Count {"Boneless" if kindw == "BONELESS" else "Bone-In"} Wings' + (f' ({part.title()} Only)' if part else '')
            base_used = f'{cnt} count {kw}'
            pending = base; continue
        m = re.match(r'^(SMALL|LARGE) CAULIFLOWER WINGS,$', T)
        if m:
            base = f'{m.group(1).title()} Cauliflower Wings'; base_used = f'{m.group(1).lower()} cauliflower wings'
            pending = base; continue
        if T == 'add Signature Sauce or Dry Rub': continue
        if mode == 'wings' and T in ('SIGNATURE SAUCES', 'DRY RUBS'): sub = 'Sauces' if T == 'SIGNATURE SAUCES' else 'Rubs'; continue
        if T.startswith('VEGGIES & DIPS'): sec, mode = 'Veggies & Dips', 'veggies'; continue
        if T.startswith('SAUCES, DRY RUBS & EXTRAS'): sec, mode = 'Sauces & Dry Rubs', 'cups'; continue
        if mode == 'cups' and T in ('SIGNATURE SAUCES', 'DRY RUBS'): continue
        if T == 'EXTRAS': sec, mode = 'Extras', 'extras'; continue
        if T.startswith('CHICKEN DIPPERS'): sec, mode, skip = 'Chicken Dippers', 'items', False; continue
        if T.startswith("MAKE 'EM SAUCY") or T.startswith('ADD A DRY RUB'): skip = True; continue
        if T.startswith('DIPPING SAUCE'): sec, mode, skip = 'Chicken Dippers', 'cups', False; continue
        if T == 'APPETIZERS': sec, mode, skip = ('Party Menu' if p >= 14 else 'Appetizers'), 'items', False; continue
        if T == 'ULTIMATE SAMPLER': sec = 'Appetizers'; continue
        if T.startswith('Choice of 4 of the following apps'): mode = 'sampler_apps'; continue
        if T.startswith('Choice of 4 of the following sauces'): mode = 'sampler_sauces'; continue
        if T.startswith('BURGERS'): sec, mode = 'Burgers', 'items'; continue
        if T == 'PROTEIN OPTIONS': mode = 'burger_protein' if sec == 'Burgers' else 'sandwich_protein'; continue
        if T == 'TOPPINGS': mode = 'burger_toppings'; continue
        if T.startswith('SANDWICHES'): sec, mode = 'Sandwiches', 'items'; continue
        if T == 'MAKE IT DELUXE': mode = 'deluxe'; continue
        if T.startswith('SIDES & SUBSTITUTIONS'): sec, mode = 'Sides', 'items'; continue
        if T.startswith('OPTIONAL TOPPINGS FOR FRENCH FRIES'): mode = 'fry_toppings'; sub = T; continue
        if T.startswith('WRAPS & TACOS'): sec, mode, sub = 'Wraps & Tacos', 'items', None; continue
        if T.startswith('BIG SALADS'): sec, mode = 'Big Salads', 'items'; continue
        if T == 'DRESSINGS': mode = 'dressings'; continue
        if T.startswith('KIDS'): sec, mode = 'Kids', 'items'; continue
        if T == 'SIDES': mode = 'items'; sec = 'Party Menu' if p >= 14 else 'Kids'; continue
        if T.startswith('DESSERTS'): sec, mode = 'Desserts', 'items'; continue
        if T == 'ACCOMPANIMENTS': mode = 'accomp'; continue
        if T.startswith('BREAKFAST'): sec, mode = 'Breakfast', 'items'; continue
        if T == 'PARTY MENU': sec, mode = 'Party Menu', 'items'; continue
        if T.startswith('WINGS & ACCOMPANIMENTS'): mode = 'items'; continue
        if T.startswith('2 sauces (8 fl oz'): continue
        if T.startswith('ACCOMPANIMENTS Each 50'): mode = 'party_accomp'; continue
        if sec == 'Party Menu' and T == 'SIGNATURE SAUCES': mode = 'party_sauces'; continue
        if T.startswith('DIPPERS & MORE'): mode = 'items'; continue
        if T == 'SWEETS': mode = 'items'; continue
        if T == 'BEVERAGES': continue
        if T.startswith('HANDCRAFTED & ZERO PROOF'): sec, mode = 'Beverages', 'items'; continue
        if T.startswith('SODAS & MORE'): sec, mode = 'Beverages', 'sodas'; continue
        if T == 'FLAVORS': sec, mode = 'Beverages', 'flavors'; continue
        if T.startswith('MIXERS'): sec, mode = 'Mixers', 'items'; continue
        if T.startswith('COCKTAILS'): sec, mode = 'Cocktails', 'items'; continue
        if T.startswith('WINE'): sec, mode = 'Wine', 'wine'; continue
        if p == 17: continue
        if skip: continue
        # otherwise a wrapped item name start
        pending = t; continue
    # value row
    if skip: continue
    nameseg, cells = c[3], c[4:]
    parts, cells = fill(nameseg, cells)
    name = ' '.join(t for _, t in parts)
    if p == 0 and y > 670: continue      # units row
    if re.fullmatch(r'(\(m?g\)\s*)*', ''.join(cells).replace('|', '')) and not name: continue
    if all(re.fullmatch(r'\(m?g\)', x or '(g)') for x in cells): continue
    x = parts[0][0] if parts else 40
    if mode == 'wings' and not name:
        add(section=sec, name=pending, serving='plain, no sauce or rub', kind='component' if False else 'item',
            used_in='', note='wings only; add the sauce or dry rub row for this count, and dips or veggies separately',
            **dict(zip(NUT, clean(cells))))
        pending = None; continue
    if not name and pending:
        pending_row = (pending, cells, 40); pending = None; continue
    emit(name, x, cells)
if pending_row: emit(*pending_row[:1], pending_row[2], pending_row[1])
def note_add(r, n): r['note'] = (r['note'] + '; ' if r['note'] else '') + n
for r in rows:
    n = r['name']
    if re.match(r'^(Kids )?(NEW|New) (?!York|Belgium)', n):
        n = re.sub(r'^(Kids )?(NEW|New) ', r'\1', n); note_add(r, 'marked new in the guide')
    m = re.match(r'^(.*), see Big Salads for Dressings$', n)
    if m: n = m.group(1); note_add(r, 'without dressing; see Big Salads for dressings')
    if n.endswith(', Regular'): n = n[:-9]; r['serving'] = 'Regular'
    m = re.match(r'^(.*) \((Hawaii only|ND & SD only)\)$', n)
    if m: n = m.group(1); note_add(r, m.group(2).replace('&', 'and'))
    m = re.match(r'^Pickles - 6 ea \(6 ea per 50 Nashville Hot wings\)$', n)
    if m: n = 'Pickles'; r['serving'] = '6 each'; note_add(r, '6 come with each 50 Nashville Hot wings')
    m = re.match(r'^(.*), 21 oz Schooner$', n)
    if m: n = m.group(1); r['serving'] = '21 oz schooner'
    if r['section'] == 'Party Menu':
        if n.startswith('Classic Chicken Wraps with'): n = n.replace(' (6 ea)', ''); r['serving'] = '6 wraps'
        m = re.match(r'^(.*) \(25 ea\)$', n)
        if m: n = m.group(1); r['serving'] = '25 pieces'
        if n == 'Cauliflower Wings': r['serving'] = 'party size'
        if n == 'B-Dubs Dip': r['used_in'] = 'dip with party Chicken Dippers (25 pieces)'
    r['name'] = n.strip()
w = csv.DictWriter(open('csv/bww.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows))
