"""Carrabba's and Bonefish Grill US (Bloomin' Brands nutrition PDFs): raw/<chain>.txt -> csv/<chain>.csv.
raw is the chain's own nutrition PDF (read with pdftotext) copied row by row: '# Section' lines, then
'name|qty measure|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. Wrapped names are joined.
Values stay as printed ('<1' kept, '--' left blank). Usage: bloomin.py raw.txt out.csv"""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
COMP = {'Sides': 'side choice for an entrée', 'Signature Sides': 'side choice for an entrée', 'Premium Sides': 'side choice for an entrée',
        'Pick Your Sides': 'side choice for an entrée', 'Add to Any Entrée': 'add to an entrée'}
def main(src, out):
    rows, sec, part, seen, names = [], None, None, set(), set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            sec = line[2:]
            if sec in ('LUNCH', 'Lunch'): part = 'lunch'
            elif sec.startswith('Catering'): part = 'catering'
            elif sec in ('Airport', 'Dulles Airport'): part = 'airport'
            elif sec == 'Delta Catering': part = 'Delta catering'
            elif sec in ('Beverages', 'Happy Hour', 'Cocktails') and part == 'lunch': part = None
            continue
        c = line.split('|'); assert len(c) == 13, line
        name, meas, v = c[0].strip(), c[1].strip().lower(), ['' if x in ('--', '-') else x for x in c[2:]]
        kind, used = 'item', ''
        low = name.lower()
        if sec in COMP: kind, used = 'component', COMP[sec]
        elif re.match(r'add( on)? ', low): kind, used = 'component', 'add-on'
        elif re.search(r'\b(dressing|sauce)\b', low) and re.search(r'fluid ounce|ounce', meas): kind, used = 'component', 'sauce or dressing'
        label = sec.title().replace("'S", "'s") if sec.isupper() else sec
        if part and part.lower() not in label.lower(): label = f'{part[0].upper()}{part[1:]}: {label}'
        key = (name.lower(), meas, tuple(v))
        if key in seen: continue
        seen.add(key)
        if name.lower() in names: name += f' ({part or label})'
        n = 2
        base = name
        while name.lower() in names: name = f'{base} #{n}'; n += 1   # printed more than once with different values
        names.add(name.lower())
        rows.append(dict(section=label, name=name, serving=meas, kind=kind, used_in=used, note='regional' if '(regional)' in low else '', **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
