"""Freddy's Frozen Custard & Steakburgers: parse raw/freddys.txt (dump of the official nutrition page's expandable item panels) into csv/freddys.csv.
Each line is 'category # item name # cal # fat cal # fat # sat # trans # chol # sodium # carb # fiber # sugar # protein'. Empty fields were blank on the site."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
COMPONENT_SECTIONS = {'Frozen Custard Toppings', 'Condiments & Sandwich Add-Ons'}
SERVING = re.compile(r'\((\d+(?:\.\d+)? ?(?:oz|g)\b[^)]*|\d+ Slices)\)', re.I)
NOTES = {
    'Single Steakburger (No Cheese)': 'as printed on the site: 12 g fat does not match 160 calories from fat (about 18 g)',
    'Peanut Butter Blossom Cookie Concrete - Regular': 'as printed on the site: the values are identical to the Hershey Snowfall Sundae - Regular row and sit below the Mini, so they are probably copied by mistake',
}
def main(src, out):
    rows, seen = [], set()
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        p = [x.strip() for x in l.split(' # ')]
        sec, name, vals = p[0], p[1], p[2:]
        assert len(vals) == 11, l
        if name == 'Make any Sandwich a Lettuce Wrap':
            if name in seen: continue
            sec, kind, note = 'Modifiers', 'component', 'change in nutrition when a sandwich is served in lettuce instead of a bun (values are the difference, not a portion)'
        else:
            if name == 'Steakburger Taco' and sec == 'Limited Time Offerings': continue  # also listed under Steakburgers with the same values
            kind = 'component' if sec in COMPONENT_SECTIONS else 'item'
            note = NOTES.get(name, '')
        key = (sec, name)
        assert key not in seen, key
        seen.add(key); seen.add(name)
        m = SERVING.search(name)
        d = dict(section=sec, name=name, serving=m.group(1) if m else '', serving_g='', kind=kind, used_in='', note=note)
        d.update(zip(COLS, vals))
        rows.append(d)
    head = ['section','name','serving','serving_g','kind','used_in','note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
