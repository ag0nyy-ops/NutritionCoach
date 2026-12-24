"""Generic parser for chains whose official nutrition is the Nutritionix interactive menu linked from their own site
(restaurant.nutritionix.com/<slug>). raw/<chain>.txt is that menu's data file copied category by category:
'# Category' lines, then 'name|serving qty unit|serving g|cal|fat|sat fat|trans fat|cholesterol|sodium|carbs|fiber|
sugars|protein'. Usage: nix.py raw.txt out.csv [component-section-regex]"""
import csv, html, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIZE_RE = re.compile(r'^(.*?),? (\d+(?:\.\d+)? ?(?:fl oz|oz|Count|Each|gallon|Piece|pc|ct))$|^(.*?), (Cup|Bowl|Kid Cup|Regular Cup|To-Go Cup|Kids|Half Order|Full Order|Small|Medium|Large|Regular)$|^(.*?) - (Cup|Bowl|Half Order|Full Order|Regular Cup)$', re.I)
def fda(k, x):
    """Round a computed value the way US nutrition labels round it (21 CFR 101.9)."""
    x = float(x)
    if k == 'cal': return '0' if x < 5 else str(int(5 * round(x / 5))) if x <= 50 else str(int(10 * round(x / 10)))
    if k in ('fat_g', 'sat_fat_g', 'trans_fat_g'):
        return '0' if x < 0.5 else (str(round(x * 2) / 2).rstrip('0').rstrip('.') if x < 5 else str(int(round(x))))
    if k == 'chol_mg': return '0' if x < 2 else ('<5' if x < 5 else str(int(5 * round(x / 5))))
    if k == 'sodium_mg': return '0' if x < 5 else (str(int(5 * round(x / 5))) if x <= 140 else str(int(10 * round(x / 10))))
    return '0' if x < 0.5 else ('<1' if x < 1 else str(int(round(x))))
def main(src, out, comp_re=r'Sauce|Dressing|Add-?On|Extras|Toppings|Condiment', skip_zero=''):
    rows, sec, seen = [], None, set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '): sec = html.unescape(line[2:]).strip(); continue
        c = line.split('|'); assert len(c) == 13, line
        name = html.unescape(c[0]).replace('\u00ae', '(R)').replace('\u2122', '(TM)').strip()
        qty_unit, grams, vals = c[1].strip(), c[2].strip(), [v.strip() for v in c[3:]]
        note = ''
        if any(v.startswith('~') for v in vals):
            vals = [fda(k, v[1:]) if v.startswith('~') else v for k, v in zip(NUT, vals)]
            note = "computed by the menu from the dish's default build; rounded with US label rounding rules"
            if grams: grams = str(int(round(float(grams))))
        if skip_zero and all(v in ('0', '') for v in vals): continue
        serving = qty_unit if not qty_unit.endswith(' order') else '1 order'
        m = SIZE_RE.match(name)
        if m:
            g = [x for x in m.groups() if x is not None]
            name, serving = g[0].strip(' -,'), g[1]
        if grams in ('0', '0.0'): grams = ''
        kind = 'component' if re.search(comp_re, sec, re.I) or re.search(r'\(Add-?on\)|\bDressing\b|Dipping Sauce|\bFlavor\b|\bSauce \(Serves', name, re.I) else 'item'
        key = (name, serving, tuple(vals))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=sec, name=name, serving=serving, serving_g=grams, kind=kind, note=note, **dict(zip(NUT, vals))))
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows:', sum(r['kind'] == 'item' for r in rows), 'items,', sum(r['kind'] == 'component' for r in rows), 'components')
if __name__ == '__main__': main(*sys.argv[1:])
