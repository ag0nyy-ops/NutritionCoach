"""Maggiano's US: raw/maggianos.txt -> csv/maggianos.csv. raw is `pdftotext -raw -enc UTF-8` of the official Nutrition Guide
("Nutrition Data Effective 3/17/26") behind the 'Nutrition Guide' button on maggianos.com/faq. Each dish is one line: name then
calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fiber, sugars, protein; section lines end in those column names."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def main(src, out):
    rows, seen, sec = [], set(), None
    for t in open(src, encoding='utf-8').read().split('\n'):
        t = t.strip()
        if t.startswith('Cals...'): break
        if t.endswith('Prot (g)'):
            sec = re.sub(r'^PP ', 'Party Platters: ', t.split(' Cals ')[0]); continue
        m = re.match(r'(.*?)((?: \d+(?:\.\d+)?){10})$', t)
        if not m or not sec: continue
        name, vals = m.group(1), m.group(2).split()
        kind, used = ('component', 'add to a salad') if sec == 'Salads' and name.startswith('Add ') else ('item', '')
        if sec.startswith('Family Style'): name += ' (family style, per person)'
        if sec.startswith('Kids') and not name.startswith('Kid'): name = 'Kids ' + name
        if sec.startswith('Gluten-Free') and 'Fusilli' not in name: name += ' (gluten-free)'
        if (sec, name) in seen: continue
        seen.add((sec, name))
        rows.append(dict(section=sec, name=name, serving='1 serving', kind=kind, used_in=used, **dict(zip(NUT, vals))))
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'kind', 'used_in'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', len(seen))
if __name__ == '__main__': main(*sys.argv[1:])
