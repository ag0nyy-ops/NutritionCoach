"""Olive Garden US: raw/olivegarden.txt -> csv/olivegarden.csv. raw is the official Nutrition Information PDF
(media.olivegarden.com/en_us/pdf/olive_garden_nutrition.pdf, footer US_112326) read row by row from its text layer:
'SECTION|name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. '<1' is the PDF's
'less than 1 g'. A few rows printed 'less than 5' mg cholesterol across two lines; those are fixed here."""
import csv, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def title(s):
    s = s.replace('(SERVES 4 - 6)', '(serves 4-6)')
    return ' '.join(w.capitalize() if w.isupper() and len(w) > 1 else w for w in s.split()).replace('&', '&')
def main(src, out):
    rows, prev, seen = [], '', set()
    L = open(src, encoding='utf-8').read().rstrip('\n').split('\n')
    for i, line in enumerate(L):
        c = line.split('|'); assert len(c) == 13, line
        sec, name, v = c[0], c[1], c[2:]
        if name.startswith('than 5 '): name = name[7:]
        nxt = L[i + 1].split('|')[1] if i + 1 < len(L) else ''
        if v[5] == '<1' and nxt.startswith('than 5 '): v[5] = '<5'
        if v[5] == '<1': v[5] = '<5'
        sec = title(sec)
        kind, used, serving = 'item', '', '1 order'
        if name.startswith('add '):
            kind, used = 'component', f'add-on for {prev}'
            name = name[4:].capitalize() + ' (add-on)'
        else:
            prev = name
        if sec == 'Create Your Own Pasta':
            kind, used = 'component', 'Create Your Own Pasta: pick a pasta, a sauce and optional protein or topping'
        key = (name, tuple(v))
        if kind == 'item' and key in seen: continue
        seen.add(key)
        if sec == 'Lighter Portions': sec = 'Lunch & Lighter Portions'
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='', **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
