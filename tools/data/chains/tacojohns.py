"""Taco John's US: raw/tacojohns.txt -> csv/tacojohns.csv. raw is the official nutrition guide
(tacojohns.com/wp-content/uploads/2026/12/TAC-27-P1_NUTRITION-GUIDE_ED.pdf, dated 12/18/2026, linked as 'Download Nutritional
Information (PDF)' from tacojohns.com/nutrition-information/), copied row by row: 'name|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Section headings (with their notes) ran into the first item's name in the text layer and are split off below; rows before
TACOS sit under the guide's 'LIMITED TIME ONLY. AT PARTICIPATING LOCATIONS.' heading. Page 4 is two overlaid copies of the
drinks list, so only its clean drink rows were copied (checked line by line against the text layer)."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
HEAD = re.compile(r'^((?:TACOS|BURRITOS|ENTREES|LOCAL FAVORITES|KIDS MENU|VALUE MENU|SIDES|SWEET TREATS|DIPS, CONDIMENTS & DRESSINGS|BREAKFAST|DRINKS))\s+((?:All |Crispy Chicken Tenders are listed).*?information\.\s+)*(.*)$')
def val(x):
    x = x.strip().replace('(g0)', '0').replace('< ', '<')
    return x
def clean(n):
    for a, b in (('{e9}', 'é'), ('{f1}', 'ñ'), ('{99}', ''), ('{92}', "'"), ('(R)', '')):
        n = n.replace(a, b)
    return re.sub(r'\s+', ' ', n).strip()
def main(src, out):
    rows, seen, sec, secnote = [], {}, 'Limited Time', 'limited time, at participating locations'
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith(('?', '#')): continue
        c = line.split('|'); assert len(c) == 11, line
        name = c[0]
        m = HEAD.match(name)
        if m:
            sec = m.group(1).title().replace(', Condiments &', ', Condiments &')
            secnote = clean(m.group(2) or ''); name = m.group(3)
        note = []
        if '{2605}' in name: note.append('at select locations only'); name = name.replace('{2605}', '')
        if sec == 'Limited Time': note.append(secnote)
        name = clean(name); nut = dict(zip(PDF, [val(x) for x in c[1:]])); nut['cal_from_fat'] = ''
        serving, kind, used = '', 'item', ''
        m = re.match(r'(.*), (Small|Medium|Large|Junior|Packet|[\d.]+ (?:fl )?oz)$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        if name == 'Tartar Sauce Packet': name, serving = 'Tartar Sauce', 'packet'
        if name == 'Junior Potato Olés': name, serving = 'Potato Olés', 'junior'
        if sec == 'Dips, Condiments & Dressings' or name == 'Tartar Sauce': kind, used = 'component', 'dip, condiment or dressing'
        elif name.startswith(('Make it Super', 'Smother Any Burrito')): kind, used = 'component', 'add-on'
        if sec == 'Kids Menu' and not (name == 'Potato Olés'): name = 'Kids ' + name
        if sec == 'Kids Menu' and name == 'Potato Olés': kind, used = 'component', 'kids meal side'
        if secnote and sec != 'Limited Time' and kind == 'item' and 'listed without' in secnote: note.append(secnote.replace('All ', 'all ', 1))
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(n for n in note if n), **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        if key in seen: continue
        seen[key] = r; rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
