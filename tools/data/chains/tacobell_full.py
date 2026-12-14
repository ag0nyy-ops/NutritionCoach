"""raw/tacobell_full.txt (Taco Bell's full nutrition table, 573 rows) -> CSV rows. Add-on rows from the old CSV are kept."""
import csv, re, sys
HEAD_NOTES = {
 'VEGGIE CRAVINGS': 'Taco Bell: first QSR to offer an American Vegetarian Association (AVA) certified vegetarian menu',
 'CANTINA MENU': 'At participating locations only', 'LAS VEGAS CANTINA MENU': 'At participating locations only',
}
KNOWN = ['NEW','CANTINA CHICKEN MENU','TACOS','BURRITOS','NACHOS','QUESADILLAS','SPECIALTIES','SIDES & SWEETS','DRINKS','LIVE MAS CAFE',
 'LUXE VALUE MENU','VEGGIE CRAVINGS','BREAKFAST (REGIONAL)','CANTINA MENU','CANTINA BEER, WINE AND SPIRITS','LAS VEGAS CANTINA MENU',
 'DIRTY SODAS','FOUNTAIN BEVERAGES (16 OZ)','FOUNTAIN BEVERAGES (20 OZ)','FOUNTAIN BEVERAGES (30 OZ)']
out = []; sec = None; secnote = ''
for l in open('raw/tacobell_full.txt', encoding='utf-8').read().splitlines():
    p = l.split('|')
    if len(p) == 1:
        h = next((k for k in sorted(KNOWN, key=len, reverse=True) if p[0].startswith(k)), None)
        if not h: sys.exit('unknown header ' + l)
        sec = h.lower(); secnote = HEAD_NOTES.get(h, ''); continue
    if len(p) != 12: sys.exit('bad ' + l)
    name = re.sub(r'\s+', ' ', p[0].replace('®', '').replace('™', '')).strip()
    m = re.search(r'\((\d+(?:\.\d+)?\s*(?:fl )?oz|\d+ ?mL|\d+\.\d+ fl oz)\)', name) or re.search(r'\((\d+)oz\)', name)
    serving = (m.group(1).replace('oz', ' oz').replace('  ', ' ') if m else '1 item')
    serving = re.sub(r'\s+', ' ', serving).strip()
    notes = []
    if secnote: notes.append(secnote)
    if '(V)' in name: notes.append('(V) = vegetarian, as marked on the table')
    if re.search(r'regional', name, re.I) or sec == 'breakfast (regional)': notes.append('regional item')
    vals = [v.replace(',', '') for v in p[1:]]
    out.append([sec, name, serving] + vals + ['item', '; '.join(notes)])
old = list(csv.reader(open('csv/tacobell.csv', encoding='utf-8')))
head = old[0]
addons = [r for r in old[1:] if r and r[0].startswith('add-ons')]
w = csv.writer(open('csv/tacobell.csv', 'w', encoding='utf-8'), lineterminator='\n')
w.writerow(head)
for r in out: w.writerow(r)
for r in addons: w.writerow(r)
print(len(out), len(addons))
