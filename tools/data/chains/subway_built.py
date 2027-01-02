"""Turn raw/subway_p1.txt + raw/subway_p2.txt (Subway PDF pages 1-2) into CSV rows for assembled items."""
import csv, sys, re
def clean(n):
    n = n.replace('®','').replace('6"','6in').replace('**','').replace(',','')
    return re.sub(r'\s+',' ',n).strip()
rows = []
def load(path, prefixed):
    out = []
    for l in open(path, encoding='utf-8').read().splitlines():
        p = l.split('|')
        if prefixed: p = p[1:]
        out.append(p)
    return out
lines = load('raw/subway_p1.txt', True) + load('raw/subway_p2.txt', True)
# block -> (section prefix, serving, note)
BLOCKS = {
 '6" Sandwiches': ('6in sandwiches', '6 inch', 'PDF: double values for a footlong (one footlong = two 6in servings)'),
 'Fresh Fit®': ('fresh fit 6in', '6 inch', 'PDF: values include multigrain bread and all the fresh vegetables'),
 "Kids' Mini Sub": ("kids' mini sub", 'mini sub', 'PDF: values include mini multigrain bread and all the fresh vegetables'),
 'Wraps': ('wraps', '12 inch wrap', 'PDF: values include 12in wrap, cheese, select fresh vegetables and footlong meat portion'),
 'Protein Pockets': ('protein pockets', '9 inch wrap (pocket)', 'PDF: values include 9in wrap (pocket), cheese, select fresh vegetables and suggested sauce'),
 'Salads': ('salads', 'salad', 'PDF: values include lettuce, spinach, tomatoes, onions, green peppers, cucumbers, olives, protein and cheese; dressing not included unless noted'),
 'PROTEIN BOWLS': ('protein bowls', 'protein bowl', 'PDF: values include footlong meat portion, lettuce, spinach, tomatoes, onions, green peppers, cucumbers and olives; dressing and cheese not included unless noted'),
 'Egg Patty on 6" Artisan Italian **': ('egg patty on 6in artisan italian', '6 inch', 'PDF: values include 6in Artisan Italian, egg and American cheese; double for a footlong'),
}
SKIP = {'SANDWICHES','WRAPS','SALADS','BREAKFAST & PIZZA & SLIDERS'}
block = None; group = None
for p in lines:
    name = p[0]
    vals = p[1:]
    if name in BLOCKS:
        block = BLOCKS[name]; group = None; continue
    if name in SKIP or name == '': continue
    nums = [v for v in vals if v != '']
    if not nums:
        group = clean(name).lower(); continue
    if len(vals) != 16 or not all(re.fullmatch(r'[<\d.]+', v) for v in vals):
        sys.exit('bad row: %r' % p)
    section = block[0] + (': ' + group if group and block[0] not in ("kids' mini sub", 'protein pockets', 'fresh fit 6in') else '')
    note = block[2]
    if '**' in name: note += '; marked ** in the PDF (local favorite)'
    nm = clean(name)
    if block[1] == '6 inch' and not nm.startswith('6in'): nm = '6in ' + nm
    # serving_g, cal, fat, sat, trans, chol, sodium, carb, fiber, sugar, added, protein, A, C, Ca, Fe
    rows.append([section, nm, block[1]] + vals + ['item', note])
w = csv.writer(sys.stdout, lineterminator='\n')
for r in rows: w.writerow(r)
print(len(rows), file=sys.stderr)
