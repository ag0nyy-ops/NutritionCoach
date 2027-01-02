"""Jack in the Box: raw/jitb.txt -> csv/jitb.csv.
table.txt is the table of the official 2026 nutrition PDF (linked as "Nutrition" on jackinthebox.com), read glyph by glyph:
panel|y|font|name|allergens|serving g|cal|fat cal|fat|sat|trans|chol|sodium|potassium|carb|fiber|sugar|protein.
F2 lines are section headings, F3 lines are footnotes. A '+' inside a cell marks a kerning gap in the PDF, not a sum."""
import csv, re
NUT = ['cal','fat_cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','potassium_mg','carb_g','fiber_g','sugar_g','protein_g']
COLS = ['section','name','serving','serving_g','kind','note'] + NUT
ALG = {'M':'milk','E':'egg','P':'peanuts','T':'tree nuts','F':'fish','C':'crustacean shellfish','S':'soy','W':'wheat'}
COMP_SECTIONS = {'Cheeses','Dipping Sauces','Sandwich Sauces','Other'}
COMP_SALAD = {'Buttermilk Ranch Dressing','Balsamic Vinaigrette Dressing','Tri-Colored Tortilla Strips','Wheat Caesar Croutons','Creamy Southwest Dressing'}
SIZE = re.compile(r"^(\d+ ?pc\.?|\d+ Tacos?|Small|Medium|Large|Kid's|[\d.]+ ?(fl\. )?oz\.?|\d+ packet|\d+ cup)$", re.I)
REP = {'Rg': 'Regular', 'Lg': 'Large', 'Rg.': 'Regular', 'Lg.': 'Large'}
def alg(c):
    c, out, i = c.replace('+', '').replace(',', ''), [], 0
    while i < len(c):
        if c[i:i+2] == 'ss': out.append('sesame'); i += 2
        else: out.append(ALG[c[i]]); i += 1
    return ', '.join(dict.fromkeys(out))
def num(v):
    v = v.replace('+', '')
    if v in ('--', ''): return ''
    return '0' + v if v.startswith('.') else v
def split(raw):
    n = raw.replace('(R)', '').replace('(TM)', '').strip()
    flags = {f for f in '*^#' if f in n}
    n = re.sub(r'\s*[*^#]\s*', ' ', n).strip()
    n = re.sub(r'\s+', ' ', n).replace('Hidden Valley ', '')
    serving = ''
    m = re.match(r'^(Rg|Lg) (.*)$', n)
    pre = REP[m.group(1)] if m else ''
    if m: n = m.group(2)
    m = re.match(r'^(.*?)\s*-\s*([^-]+)$', n)
    if m and (SIZE.match(m.group(2).strip()) or m.group(2).strip() in REP):
        n, serving = m.group(1).strip(), REP.get(m.group(2).strip(), m.group(2).strip())
    m = re.match(r'^(.*?) \(([^()]+)\)( \(Seasonal\))?$', n)
    if m and SIZE.match(m.group(2)):
        n, serving = m.group(1) + (m.group(3) or ''), m.group(2)
    m = re.match(r'^(.*) \((\d+)pc\)$', n)
    if m: n, serving = m.group(1), m.group(2) + ' pc.'
    serving = re.sub(r'^(\d+) ?pc\.?$', r'\1 pc.', serving)
    serving = re.sub(r'^(\d+)oz$', r'\1 oz', serving)
    if pre: serving = pre + (', ' + serving if serving else '')
    return n.replace('Jack Wrap-', 'Jack Wrap -').replace('Topping-', 'Topping'), serving, flags
rows, sec = [], None
for line in open('raw/jitb.txt').read().rstrip('\n').split('\n'):
    c = line.split('|')
    if c[2] == 'F2':
        sec = re.sub(r'(\w) (\w{1,4})\b', lambda m: m.group(1) + m.group(2) if m.group(0) in ('a shioned','e s','i pping','a ndwich','r ages') else m.group(0), c[3])
        sec = sec.replace('Old-Fa shioned', 'Old-Fashioned').replace('Shake s', 'Shakes').replace('Di pping', 'Dipping').replace('Sa ndwich', 'Sandwich').replace('Bever ages', 'Beverages').replace('(R)', '')
        continue
    if c[2] != 'F1': continue          # footnotes, blank lines and the four rows whose names are not text in the PDF
    name, serving, flags = split(c[3])
    d = dict.fromkeys(COLS, ''); d.update(section=sec, name=name, serving=serving)
    dash = [k for k, v in zip(['serving_g'] + NUT, c[5:18]) if v == '--']
    vals = [num(v) for v in c[5:18]]
    d['serving_g'] = vals[0]
    for k, v in zip(NUT, vals[1:]): d[k] = v
    notes = []
    if c[4]: notes.append('allergens: ' + alg(c[4]))
    if '*' in flags: notes.append('does not include salad dressing or crunchy toppings')
    if '^' in flags: notes.append('buns contain sesame in some regions')
    if '#' in flags: notes.append('packaged in a facility that also packages tree nuts')
    if sec == "Jack's Munchie Meals": notes.append('the PDF footnote for this section says the nutrition includes a 20 fl oz Coca-Cola (small drink), but the values match the items alone')
    if name == 'Jumbo Jack Cheeseburger' and d['serving_g'] == '38':
        d['serving_g'] = '238'; notes.append('this row prints 38 g; the same item under Jack\'s Deals prints 238 g, used here')
    if name == 'Meat Lovers Breakfast Burrito' and serving == '' and 'no salsa' in c[3]:
        pass
    if c[3].startswith('Meat Lovers Breakfast Burrito (no salsa)'):
        for k in ['serving_g'] + NUT: d[k] = ''
        notes = ['the PDF prints the Hash Brown row\'s numbers and allergens here, so the values are left empty']
    if name == 'Sweet N':
        name = d['name'] = 'Sweet N (name cut off in the PDF)'
    blank = [k for k in ['serving_g'] + NUT if d[k] == '' and k not in dash] if not notes or not notes[0].startswith('the PDF prints') else []
    if blank: notes.append('blank in the PDF: ' + ', '.join(blank))
    if dash: notes.append('printed as -- in the PDF: ' + ', '.join(dash))
    if c[3].startswith('Meat Lovers Breakfast Burrito (with salsa)'): notes.append('potassium prints as 30 next to the blank sodium and carb cells, which looks out of place')
    d['kind'] = 'component' if (sec in COMP_SECTIONS or name in COMP_SALAD) else 'item'
    d['note'] = '; '.join(notes)
    rows.append(d)
w = csv.DictWriter(open('csv/jitb.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows), sum(r['kind'] == 'item' for r in rows))
