"""Qdoba: raw/qdoba.txt -> csv/qdoba.csv.
raw/qdoba.txt is the official Nutrition Facts 2026 PDF (Nutrition_11.3.26) read glyph by glyph:
'page|T|text' (a text line), 'page|H' (the column header), 'page|R|name|14 cells'. Cells in PDF order:
allergens, serving (g, or fl oz for drinks), cal, fat cal, fat, sat fat, trans fat, chol, carbs, fiber,
sugars, protein, sodium, potassium."""
import csv, re
NUT = ['cal','fat_cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','carb_g','fiber_g','sugar_g','protein_g','sodium_mg','potassium_mg']
COLS = ['section','name','serving','serving_g','kind','note'] + NUT
ALL = {'S':'soy','E':'egg','F':'fish','M':'milk','P':'peanuts','C':'crustacean shellfish','T':'tree nuts','W':'wheat','G':'gluten','Se':'sesame'}
COMP = {'Ingredients for Entrees', 'Ingredients for Kids Items'}
DRINK = {'Fountain Beverages', 'Bottled Beverages', 'Milks'}
def allergens(code):
    star = code.endswith('*'); code = code.rstrip('*')
    if code in ('', '-'): return []
    out = [ALL[x] for x in re.findall(r'Se|[SEFMPCTWG]', code)]
    s = 'allergens: ' + ', '.join(out)
    if star: s += ' (marked * in the PDF; red letters there mean may contain)'
    return [s]
rows, sec = [], None
def add(**k):
    d = dict.fromkeys(COLS, ''); d.update(k); rows.append(d)
for line in open('raw/qdoba.txt').read().rstrip('\n').split('\n'):
    c = line.split('|')
    if c[1] == 'H': continue
    if c[1] == 'T':
        t = c[2]
        if t.startswith('Signature Eats'): sec = 'Signature Eats'; continue
        if t in ('Ingredients for Entrees','Small Bites','Limited Time Offerings','Ingredients for Kids Items','Dessert'): sec = t; continue
        if t.startswith('Menu Board Entree Calorie Ranges'): sec = 'Menu Board Entree Calorie Ranges'; continue
        if t.startswith('Create Your Own QDOBA Kit'): sec = 'Create Your Own QDOBA Kit'; continue
        m = re.match(r'^(.*?) - (served .*?) \((?:cal|Cal)\.? ?([\d ,-]+?)\.?\)$', t)
        if sec == 'Menu Board Entree Calorie Ranges' and m:
            add(section=sec, name=m.group(1), kind='item', cal=re.sub(r'\s*-\s*', ' - ', m.group(3).strip()),
                note='calorie range only (' + m.group(2) + '); ranges are based on base ingredients')
        continue
    name, cells = c[2], c[3:]
    if not name: continue                                   # page-number rows ('Nof5')
    if name.startswith('Fountain Beverages'): sec = 'Fountain Beverages'; continue
    if name.startswith('Bottled Beverages'): sec = 'Bottled Beverages'; continue
    if name.startswith('Milk,') and sec == 'Bottled Beverages': sec = 'Milks'
    notes = []
    if sec == 'Create Your Own QDOBA Kit':
        add(section=sec, name='Create Your Own QDOBA Kit', kind='item', serving='feeds 4-6', cal='1170 - 2090',
            note='calorie range only (' + name + '); ranges are based on base ingredients'); continue
    if sec == 'Menu Board Entree Calorie Ranges':
        n, served = name.split(' - ', 1)
        rng = re.search(r'cal\.? ([\d -]+)', ''.join(cells)).group(1).strip()
        add(section=sec, name=n, kind='item', cal=re.sub(r'\s*-\s*', ' - ', rng),
            note='calorie range only (' + served + '); ranges are based on base ingredients'); continue
    code = cells[0]
    m = re.search(r' ([SEFMPCTWG]{3,})$', name)           # dessert rows print the codes in the name cell
    if m and not code: code, name = m.group(1), name[:m.start()]
    notes += allergens(code)
    if '*select locations only*' in name: name = name.replace('*select locations only*', '').strip(); notes.append('select locations only')
    if '(Select Locations)' in name: name = name.replace('(Select Locations)', '').strip(); notes.append('select locations only')
    if '(v)' in name: name = name.replace('(v)', '').strip(); notes.append('vegan')
    if name.endswith('**'): name = name[:-2]; notes.append('marked ** in the PDF (the ** footnote is about calorie ranges)')
    name = name.replace('^TM', '™')
    serving, sg = '', ''
    if sec in DRINK:
        m = re.search(r'\((\d+(?:\.\d+)?) ?fl\.? ?[oO]z\.?\)', name)
        size = re.search(r'\((Reg|Lrg)\)$|\) (Reg|Lrg)$| (Reg|Lrg)$', name)
        if size:
            s = next(x for x in size.groups() if x); name = name[:size.start()].strip() + ('' if size.group(1) else ')' if size.group(2) else '')
            serving = {'Reg': 'Regular', 'Lrg': 'Large'}[s] + ' (' + cells[1] + ' fl oz)'
        elif m:
            serving = m.group(1) + ' fl oz'; name = (name[:m.start()] + name[m.end():]).replace('  ', ' ').strip()
            if m.group(1) != cells[1]: notes.append('the name says ' + m.group(1) + ' fl oz but the fl oz column prints ' + cells[1])
        else:
            serving = cells[1] + ' fl oz'
        name = name.replace(' /', '').replace('/ ', ', ').strip()
    else:
        m = re.search(r'\(?\s*(\.?\d+(?:\.\d+)?) ?oz\.? ?\)', name)
        t = re.search(r'\((\d+(?:\.\d+)?)"\)', name)
        if m:
            v = m.group(1); v = '0' + v if v.startswith('.') else v
            serving = v + ' oz'; name = (name[:m.start()] + name[m.end():]).replace(' ,', ',').replace('  ', ' ').strip().rstrip(',')
        elif t:
            serving = t.group(1) + ' in tortilla'; name = name[:t.start()].strip()
        if cells[1] not in ('', '-'):
            sg = cells[1]
            if not serving: serving = cells[1] + ' g'
    vals = cells[2:14]
    if all(v == '-' for v in vals):
        notes.append('no values printed; the PDF says to use the menu board calorie range')
        vals = [''] * 12
    if name.startswith('Jarritos Mineragua'): notes.append('carbs print 36 g with 0 calories and 0 sugars; kept as printed')
    if sec == 'Ingredients for Kids Items': notes.append('kids meal portion')
    d = dict(section=sec, name=name.strip(), serving=serving, serving_g=sg,
             kind='component' if sec in COMP or name.startswith('Chicken Tinga') else 'item', note='; '.join(notes))
    d.update(zip(NUT, vals)); add(**d)
w = csv.DictWriter(open('csv/qdoba.csv', 'w', newline=''), COLS); w.writeheader(); w.writerows(rows)
print(len(rows))
