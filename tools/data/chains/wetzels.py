"""Wetzel's Pretzels US: raw/wetzels.txt -> csv/wetzels.csv. raw is the official 'Nutritional Information' PDF
(wetzels.com/assets/pdf/Nutrition-Info.pdf, 'Nutrition Info Reference v.061325', (c)2025) plus the limited-time PDF
(wetzels.com/assets/pdf/LTO-Nutrition.pdf, 'Cat in the Hat Promotional Information', Reference v.100826), both linked from
https://www.wetzels.com/nutrition, read from the text layer by position:
'name|serving weight (g)|size|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|added sugars|protein'.
'# ' lines are headings or footnotes; the '## ' line opens the limited-time PDF's row.
Text-layer glitches fixed here: digits split by a space ('1 50', '2. 5', '0 .0', '11 2') are joined, and in the fountain
rows and Ranch the calorie value ran into the size cell ('22 fl.oz 130||') and is moved back."""
import csv, re, sys
SRC = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
def main(src, out):
    rows, sec, lto = [], '', False
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '): lto, sec = True, 'Limited Time'; continue
        if line.startswith('# '):
            h = line[2:]
            if not h.startswith(('Percent', 'The Nutritional', 'Product variations', 'production', 'limited time')): sec = h
            continue
        c = line.split('|'); assert len(c) == 14, line
        name, wt, size = c[0].strip(), c[1].strip(), c[2].strip()
        v = c[3:]
        m = re.match(r'^(.*?) (\d+)$', size)
        if m and v[0] == '': size, v[0] = m.group(1), m.group(2)
        v = [re.sub(r'(?<=[\d.]) (?=[\d.])', '', x.strip()) for x in v]
        assert all(re.fullmatch(r'[\d.]+', x) for x in v), line
        serving, note = [], []
        m = re.match(r'^(.*?) \((Regular|Large|X-Large)\)$', name)
        if m: name = m.group(1); serving.append(m.group(2).lower())
        if size: serving.append(size.replace('fl.oz', 'fl oz'))
        if wt: serving.append(wt if wt.endswith(('g', 'oz')) else wt + ' g')
        if lto: note.append('limited time: Cat in the Hat promotion')
        kind, used = 'item', ''
        if sec == 'Dips': kind, used = 'component', 'dip for pretzels and bitz'
        if name == 'Root Beer' and wt == '924': note.append('serving weight printed as 924 g (other 22 fl oz drinks are 624 g)')
        nut = dict(zip(SRC, v)); nut['cal_from_fat'] = ''
        rows.append(dict(section=sec, name=name.replace('Dr.Pepper', 'Dr Pepper').replace('Mt.Dew', 'Mt. Dew').replace('Dr.Coco', 'Dr. Coco'), serving=', '.join(serving), kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
