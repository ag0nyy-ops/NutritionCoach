"""White Castle: parse raw/whitecastle.txt (dump of the site's restaurant nutrition selector) into csv/whitecastle.csv.
Line 1 lists the selector's groups; each later line is 'group # item name # serving # cal # fat cal # fat # sat # trans # chol # sodium # carb # fiber # sugar # protein'."""
import csv, sys
SECTION = {0: 'Big Red Fountain', 1: 'Sliders', 2: 'Breakfast', 3: 'Bottled Beverages', 4: 'Condiments', 5: 'Dessert On-A-Stick',
           6: 'Beverages', 7: 'Shakes', 8: 'Sides', 9: 'ICEE Crave Coolers', 10: 'Sides'}
FLOZ = {0, 3, 6, 7, 9}  # drink groups: the serving column is fluid ounces
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
def main(src, out):
    lines = open(src, encoding='utf-8').read().rstrip('\n').split('\n')
    rows = []
    for l in lines[1:]:
        p = l.split(' # ')
        g, name, serving, vals = int(p[0]), p[1], p[2], p[3:]
        assert len(vals) == 11, l
        sec = SECTION[g]
        if g == 7 and name.startswith('SIMPLY'): sec = 'Beverages'
        note = ''
        if g == 0:
            note = 'the site lists this under BIG RED fountain drinks; the values look like a soda, not a shake, so the item name on the site is probably wrong'
        d = dict(section=sec, name=name, serving=f'{serving} fl oz' if g in FLOZ or name.startswith('SIMPLY') else '',
                 serving_g='' if g in FLOZ else serving, kind='component' if g == 4 else 'item', used_in='', note=note)
        d.update(zip(COLS, vals))
        rows.append(d)
    head = ['section','name','serving','serving_g','kind','used_in','note'] + COLS
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
