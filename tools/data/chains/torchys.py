"""Torchy's Tacos US: raw/torchys.txt -> csv/torchys.csv. raw is the official '2026 Nutritional Evaluations' PDF
(deo-tenant-media.s3.bhs.io.cloud.ovh.net/36d14d49db95a7ed2965f3a28f7c9755/media/9a0f7e0a-7ed9-45fd-aa86-6b96e489b850.pdf,
(c)2026, linked as 'Nutrition' from https://torchystacos.com/), read from the text layer by position:
'name|cal|protein|carbs|cal from fat|fat|chol|sat fat|sodium|vit A %|vit C %|calcium %|iron %|fiber|sugars|trans'
(column order as printed; the vertical header reads CALORIES, PROTEIN, TOTAL CARBS, CALORIES/FAT, TOTAL FAT, CHOLESTEROL,
SATURATED FAT, SODIUM, VITAMIN A (IU)%, VITAMIN C (mg)%, CALCIUM (mg)%, IRON (mg)%, DIETARY FIBER, SUGARS, TRANS FAT).
'# ' lines are headings (the repeated page title and the footer are skipped)."""
import csv, re, sys
SRC = ['cal', 'protein_g', 'carb_g', 'cal_from_fat', 'fat_g', 'chol_mg', 'sat_fat_g', 'sodium_mg', 'vitamin_a_pct', 'vitamin_c_pct', 'calcium_pct', 'iron_pct', 'fiber_g', 'sugar_g', 'trans_fat_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'vitamin_a_pct', 'vitamin_c_pct', 'calcium_pct', 'iron_pct']
DRINKS = ('Fountain, Bubblers and Tea Drinks', 'Mocktails', 'Damn Good Drinks')
def main(src, out):
    rows, sec, secnote = [], '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            if h.startswith(('TORCHYS TACOS 2026', 'ALL CALORIE', 'CALORIE NEEDS')): continue
            sec, secnote = h, ''
            if h.startswith('Fountain'): sec, secnote = 'Fountain, Bubblers and Tea Drinks', '22 oz cup; the guide notes a 32 oz range of 0-340 cal'
            if h == 'Kids Meal with bottled water': sec, secnote = 'Kids Meals', 'with bottled water'
            continue
        c = line.split('|'); assert len(c) == 16, line
        name, serving, note = c[0].strip(), '', []
        m = re.match(r'^(.*?) - (regular|small|Regular|Small)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        if name == 'Chips 4.5 oz': name, serving = 'Chips', '4.5 oz'
        name = name.replace('Threesome with Roja - and chips', 'Threesome with Roja and chips').replace('Threesome with Tomatillo - and chips', 'Threesome with Tomatillo and chips')
        name = name.replace('Airstream salad - with', 'Airstream salad with').replace('champagne vinn', 'champagne vinaigrette')
        m = re.match(r'^(.*?) (on (?:flour|corn) .*)$', name)
        if m and sec not in DRINKS: name = m.group(1); note.append(m.group(2))
        if sec in ('Fountain, Bubblers and Tea Drinks',) and not name.startswith('Javo'): serving = '22 oz'
        if secnote: note.append(secnote)
        kind, used = 'item', ''
        if sec == 'Tortillas': kind, used = 'component', 'tortilla for tacos and burritos'
        nut = dict(zip(SRC, [x.strip() for x in c[1:]]))
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
