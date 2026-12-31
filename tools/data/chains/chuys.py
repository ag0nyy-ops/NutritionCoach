"""Chuy's: chain CSV from raw/chuys.txt, the positioned text of the nutritional chart linked from chuys.com/faqs
(updated for the 12.29 menu). Columns after the serving size: calories, calories from fat, total fat, saturated fat,
trans fat, cholesterol, sodium, carbohydrates, fiber, sugar, protein. The category label is printed left of the first
item of each group and the text layer ran the two together ("AppetizerQsueso"); those are split by hand below."""
import csv, re, sys

COLS = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
HEAD = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + COLS
MERGED = {'AppetizerQsueso': ('Appetizers', 'Queso'), 'Salad DreCsrseianmgys Jalapeno': ('Salad Dressings', 'Creamy Jalapeno'),
          'House SpeKciinagl tMieemsorial Combo': ('House Specialties', 'King Memorial Combo'),
          'EnchiladaTsex-Mex Enchiladas': ('Enchiladas', 'Tex-Mex Enchiladas'), 'Kids SideMsac & Cheese': ('Kids Sides', 'Mac & Cheese')}
NOTES = {'Salads': 'salad dressing not included; add a dressing row', 'Burritos': 'rice and sauce not included',
         'Tacos': 'rice and beans not included', 'House Specialties': 'rice and beans not included',
         'Enchiladas': 'rice, beans and sauce not included', 'Kids': 'kids side not included; add a kids side row'}

def main(src, out):
    rows, sec, group = [], None, ''
    for line in open(src, encoding='utf-8'):
        p, y, rest = line.rstrip('\n').split('|', 2)
        segs = [(int(s.split(':', 1)[0]), s.split(':', 1)[1]) for s in rest.split('~')]
        t0 = segs[0][1]
        if t0.startswith(('Calor', 'Category', 'Updated', '*')): continue
        if len(segs) == 1:
            group = t0.rstrip(':'); continue
        texts = [t for x, t in segs]
        if t0 in MERGED: sec, name = MERGED[t0]; rest_ = texts[1:]; group = ''
        elif segs[0][0] < 100: sec, name = t0, texts[1]; rest_ = texts[2:]; group = ''
        else: name, rest_ = t0, texts[1:]
        serving, vals = rest_[0].replace('entr{e9}e', 'entrée').replace('6oz', '6 oz'), [v.replace(',', '') for v in rest_[1:]]
        assert len(vals) == 11, (line, vals)
        name = name.replace('Torilla', 'Tortilla')
        kind, used, note = 'item', '', NOTES.get(sec, '')
        if group.startswith('Relleno & Enchilada Combo'):
            kind, used, note = 'component', 'Relleno & Enchilada Combo: choose any two (rice and beans not included)', ''
        elif group == 'Custom Enchiladas':
            name = f'Custom {name}'
        if sec in ('Salad Dressings', 'Sauces', 'Kids Sides'):
            kind = 'component'; used = {'Salad Dressings': 'salad dressing', 'Sauces': 'enchilada or burrito sauce', 'Kids Sides': 'kids side'}[sec]; note = ''
        if sec == 'Sides': note = ''
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(COLS, vals))))
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, HEAD); w.writeheader()
        for r in rows: w.writerow(r)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')

if __name__ == '__main__': main(*sys.argv[1:])
