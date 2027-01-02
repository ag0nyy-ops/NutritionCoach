"""Teriyaki Madness US: raw/teriyakimadness.txt -> csv/teriyakimadness.csv. raw is the official 'Teriyaki Madness Nutritional
Information' PDF (teriyakimadness.com/wp-content/uploads/2025/07/Teriyaki-Madness-Nutritional-Summaries-2025-05-20.pdf, 4 pages,
dated 2025-05-20 in its file name) plus the limited-time 'Nutrition & Allergen Info: Chili Crisp Miso Chicken Yakisoba' PDF
(teriyakimadness.com/wp-content/uploads/2026/10/ChiliCrispMisoInfo.pdf), both linked from teriyakimadness.com/nutritionals/.
Rows copied from the text layer as 'name|cal|cal_from_fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein';
'# ' lines are the guide's section headings. Item names wrapped over 2-4 lines in the PDF and were joined."""
import csv, re, sys
SRC = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SEC = {'Proteins with Sauce:': 'Proteins', 'Bases: (Rice, Noodles & Veggies)': 'Bases', 'Appetizers': 'Appetizers',
       'CHILI CRISP MISO (LTO PDF)': 'Limited Time'}
def main(src, out):
    rows, seen, sec = [], set(), None
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            sec = 'Sauces' if h.startswith('Sauces & Dressings') else SEC[h]
            continue
        c = line.split('|'); assert len(c) == 12, line
        name, nxt = c[0], None
        # The 'Bases' heading sat 12pt under the last salmon row and joined its name in the text layer.
        if name.endswith(' Bases: (Rice, Noodles & Veggies)'):
            name, nxt = name[:-len(' Bases: (Rice, Noodles & Veggies)')], 'Bases'
        note, kind, used = [], 'component', ''
        if name.startswith('NEW '): name = name[4:]; note.append('new')
        if '(NEW) ' in name: name = name.replace('(NEW) ', ''); note.append('new')
        serving = ''
        if sec == 'Limited Time':
            m = re.match(r'(.*?) (?:- (JUNIOR|REGULAR|LARGE)|\((1 FL OZ)\))$', name)
            name, serving = m.group(1).title().replace('Chili-Crisp', 'Chili-Crisp'), (m.group(2) or m.group(3)).lower()
            note.append('limited time')
        else:
            m = re.match(r'(.*?) \((.*)\)$', name)
            name, serving = m.group(1), m.group(2)
        name = name.replace(' as a base in place of Rice or Noodles', ' (as base in place of rice or noodles)')
        name = name.replace(' as base in place of Rice or Noodles', ' (as base in place of rice or noodles)')
        name = name.replace(' added to bowl on top of base', ' (added on top of base)')
        if sec == 'Proteins': used = 'bowl or plate protein (sauce included); pair with a Bases row'
        elif sec == 'Bases': used = 'veggie add-on on top of a bowl base' if 'added on top' in name else 'bowl or plate base'
        elif sec == 'Sauces' or (sec == 'Limited Time' and 'Sauce' in name): used = 'sauce served separately (already included in protein, appetizer and bowl rows)'
        else: kind = 'item'
        if serving.lower().startswith('1oz') or serving == '1 fl oz': serving = serving.replace('1oz', '1 oz')
        nut = dict(zip(SRC, [v.strip().replace(',', '') for v in c[1:]]))
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **nut)
        key = (sec, name, serving)
        if key not in seen: seen.add(key); rows.append(r)
        if nxt: sec = nxt
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + SRC
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
