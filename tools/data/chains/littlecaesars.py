"""Little Caesars US nutrition guide (usnutritionguide.pdf) -> CSV.
Input: raw/littlecaesars.txt, rows 'R|label|11 values|allergen marks' read from the PDF by x position."""
import csv, re, collections
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
L = open('raw/littlecaesars.txt').read().split('\n')
L = L[:[i for i,l in enumerate(L) if l.startswith('R|MEALS')][0]]   # combos (calorie ranges) and footers left out
def fix(s): return s.replace('{f1}','ñ').replace('(R)','®').replace('^TM','™').strip()
SECT = {
 'LARGE EXTRAMOSTBESTEST PIZZAS': ('Large ExtraMostBestest Pizzas','1 whole large pizza','item'),
 'LARGE SPECIALTY PIZZAS': ('Large Specialty Pizzas','1 whole large pizza','item'),
 'LARGE CLASSIC PIZZAS': ('Large Classic Pizzas','1 whole large pizza','item'),
 'DETROIT-STYLE DEEP DISH PIZZAS': ('Detroit-Style Deep Dish Pizzas','1 whole Detroit-Style Deep Dish pizza','item'),
 'DETROIT-STYLE DEEP DISH PIZZAS SPECIALTY': ('Detroit-Style Deep Dish Specialty Pizzas','1 whole Detroit-Style Deep Dish pizza','item'),
 'SIDES': ('Sides','1 order','item'),
 'CAESAR WINGS': ('Caesar Wings','1 order','item'),
 'CAESAR DIPS(R) (serving size: 1 container)': ('Caesar Dips','1 container','item'),
 'THIN CRUST PIZZAS': ('Thin Crust Pizzas','1 whole large pizza','item'),
 'MAKE IT STUFFED CRUST': ('Make It Stuffed Crust','added to 1 whole pizza','component'),
 'EXTRAS': ('Extras',None,'item'),
 'CUSTOM ROUND PIZZAS (1-2 TOPPINGS). ADD CALORIES TO BAS': ('Custom Round Pizza (1-2 toppings)','on 1 whole large round pizza','component'),
 'CUSTOM DETROIT-STYLE DEEP DISH (1-3 TOPPINGS). ADD CALOR': ('Custom Detroit-Style Deep Dish (1-3 toppings)','on 1 whole Detroit-Style Deep Dish pizza','component'),
}
TOP_NOTE = "amounts are the highest count for each topping; the guide says to add topping calories to the cheese pizza base for the total"
rows=[]; sec=None
for l in L:
    p = l.split('|')
    if len(p) < 2: continue
    lab = p[1]
    if lab in SECT: sec = SECT[lab]; continue
    if p[0] != 'R' or not sec: continue
    vals = p[2:13]
    if not all(re.fullmatch(r'\d+(\.\d+)?', v) for v in vals): continue
    name = fix(lab); serving = sec[1]; kind = sec[2]; note=''; used_in=''
    if lab == '' and vals[0]=='840' and vals[10]=='12':
        name = 'Cookie Dough Brownie made with M&M\'S® MINIS Chocolate Candies'; serving='1 full package'; secname='Sides'
    elif lab == '(R)' and vals[0]=='800' and vals[10]=='8':
        name = 'Cookie Dough Brownie made with TWIX® Cookie Bar Pieces'; serving='1 full package'
    assert name and name != '®', l
    m = re.search(r' - at participating locations$', name)
    if m: name = name[:m.start()]; note = 'at participating locations'
    m = re.fullmatch(r'(.*?) \((.*)\)', name)
    if m and sec[0]=='Sides':
        name, inside = m.group(1), m.group(2).replace(' & ',' and ')
        serving = '1 sauce cup' if inside=='1 sauce cup' else '1 order (%s)' % inside
    if sec[0]=='Caesar Wings':
        note = "the guide gives no piece count for this row; its meal combo lists Caesar Wings as an 8-piece order"
    if sec[0].startswith('Custom'):
        if name=='Base Pizza':
            name='Base Pizza (cheese)'; note='crust, sauce and cheese; the same values as the cheese pizza in the guide'
            used_in = 'custom round pizza' if 'Round' in sec[0] else 'custom Detroit-Style Deep Dish'
        else:
            note = TOP_NOTE; used_in = 'custom round pizza' if 'Round' in sec[0] else 'custom Detroit-Style Deep Dish'
    if sec[0]=='Make It Stuffed Crust':
        used_in = 'any round pizza' if 'round' in name else 'any Detroit-Style Deep Dish pizza'
    if name=='Ranch':
        note = 'as printed: sodium 48 mg and sugars 32 g on the page (Buffalo Ranch shows 580 mg and 3 g)'
    f=[float(v) for v in vals]
    if f[3]>f[2]: note=(note+'; ' if note else '')+'as printed: saturated fat is higher than total fat on the page'
    rows.append([sec[0], name, serving, '', kind, used_in, note]+vals)
keys = collections.Counter((r[0],r[1],r[2]) for r in rows)
assert all(c==1 for c in keys.values()), [k for k,c in keys.items() if c>1]
with open('csv/littlecaesars.csv','w',newline='') as fh:
    w=csv.writer(fh); w.writerow(['section','name','serving','serving_g','kind','used_in','note']+COLS); w.writerows(rows)
print(len(rows), collections.Counter(r[4] for r in rows), collections.Counter(r[0] for r in rows))
