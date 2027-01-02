"""Twin Peaks US: raw/twinpeaks.txt -> csv/twinpeaks.csv. raw is the official 'Nutrition and Allergen Information as of
July 6, 2026' (api.twinpeaksrestaurant.com/wp-content/uploads/TP-ANI-MASTER-Sent-07.06.2026.pdf, linked as 'Download Guide'
under 'Nutrition & Allergen Guide' on twinpeaksrestaurant.com/menu). Only pages 1-4 (the July 6, 2026 guide) were copied; the
same file goes on with older-dated copies (May 30, May 29 and March 4, 2026) on pages 5-16, which were not used.
Rows copied from the text layer: 'M|name|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein' for a main row,
'S|...' for an indented sub-row, '@M|name' / '@S|name' for a heading row with no values (parent of the sub-rows below it),
'# SECTION note' for section headings. '--'/'---' (info not available) are left blank. The guide has no calories-from-fat
column (its key lists one, the table does not)."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
KEEP = {'OG', 'TP', 'BBQ', 'B.L.T.', 'XX', 'II'}
SMALL = {'with', 'and', 'without', 'of', 'or'}
def uni(s):
    return re.sub(r'\{([0-9a-f]+)\}', lambda m: chr(int(m.group(1), 16)), s).replace('(R)', '')
def tc(s):
    out = []
    for w in uni(s).split(' '):
        if w in KEEP or not re.search(r'[A-Z]', w) or w != w.upper(): out.append(w); continue
        if w.startswith('W/'): out.append('w/' + w[2:].capitalize()); continue
        t = re.sub(r"[A-Z][A-Z'\u00c0-\u00dd]*", lambda m: m.group(0)[0] + m.group(0)[1:].lower(), w)
        if out and t.lower() in SMALL: t = t.lower()
        out.append(t)
    s = ' '.join(out)
    return s[0].upper() + s[1:] if s else s
def split_without(n):
    m = re.match(r'(.*?),? (without .*)$', n)
    return (m.group(1), m.group(2)) if m else (n, '')
def main(src, out):
    rows, seen, sec, secnote, parent, last_m = [], set(), '', '', '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h = line[2:]
            m = re.match(r'(.*?)\s+((?:Listed|Based on) .*)$', h)
            sec, secnote = (m.group(1), m.group(2)) if m else (h, '')
            sec = tc(sec).replace('Add Choice of Wing Sauce or Rub', 'Wing Sauces & Rubs')
            secnote = secnote.replace('Listed as served', '')
            parent = last_m = ''; continue
        c = line.split('|')
        if c[0] in ('@M', '@S'):
            parent = uni(c[1]); continue
        assert len(c) == 12, line
        lvl, raw = c[0], uni(c[1])
        v = ['' if x in ('--', '---') else x for x in c[2:]]
        nut = dict(zip(PDF, v)); nut['cal_from_fat'] = ''
        if lvl == 'M': parent = ''; last_m = raw
        par = parent if lvl == 'S' else ''
        if lvl == 'S' and not par: par = last_m
        name, serving, kind, used, note = raw, '', 'item', '', []
        P = par.upper()
        R = raw.upper()
        if sec == 'Wing Sauces & Rubs':
            name, kind, used = tc(raw), 'component', 'wing sauce or rub'; note.append('per 6 wings')
        elif sec == 'Salad Dressings' or P.startswith('ADD ENTR\u00c9E SALAD DRESSING'):
            m = re.match(r'(.*) \((\d) fl\)$', raw); name, serving = m.group(1), m.group(2) + ' fl oz'
            kind, used = 'component', 'salad dressing'
        elif P in ('BLUE CHEESE DRESSING', 'RANCH DRESSING'):
            m = re.match(r'for (.*) \((\d) fl\)$', raw)
            name, serving, kind, used = tc(P), m.group(2) + ' fl oz', 'component', 'wing dressing'; note.append('for ' + m.group(1).lower())
        elif P.startswith('ADD CHOICE OF CHEESE'):
            name, kind, used = raw + ' Cheese', 'component', 'burger cheese choice'
        elif P.startswith('ADD ENTR\u00c9E SIDE') or R.startswith('ADD ENTR\u00c9E SIDE ') or 'ENTR\u00c9E PORTION' in R:
            n = re.sub(r'^ADD ENTR\u00c9E SIDE ', '', raw).replace(' (entr\u00e9e portion)', '')
            name, serving, kind, used = tc(n), 'entr\u00e9e side portion', 'component', 'entr\u00e9e side'
        elif P.startswith('ADD KIDS SIDE'):
            name, kind, used = 'Kids ' + tc(raw), 'component', 'kids side'
        elif P.startswith('TRIPLE PLAY'):
            name, kind, used = tc(raw), 'component', 'Triple Play dip choice (pick 3)'
        elif P.startswith('TWICE BAKED POTATO ADD'):
            name, kind, used = tc(re.sub(r'^ADD-ON ', '', raw)), 'component', 'Twice Baked Potato add-on'
        elif P.startswith('CHICKEN & SHRIMP COMBO'):
            if R.startswith('ADD '):
                name, kind, used = tc(re.sub(r'^ADD (SIDE )?', '', raw)), 'component', 'Chicken & Shrimp Combo side'
            else:
                name, kind, used = 'Chicken & Shrimp Combo: ' + tc(raw), 'component', 'Chicken & Shrimp Combo (each item listed separately)'
        elif P.startswith('SWEET N'):
            name, serving = tc(par), raw.lower()
        elif P.startswith('BRISKET CHILI'):
            if R.startswith('ADD '): name, kind, used = tc(raw[4:]), 'component', 'Brisket Chili add-on'
            else: name, serving = 'Brisket Chili', raw.lower(); note.append('without slice of grilled sourdough')
        elif P.startswith('BEYOND MEAT PATTY'):
            name, w = split_without(raw); name = tc(name); note.append(w.lower())
        elif lvl == 'S' and R.startswith('ADD '):
            name, kind, used = tc(re.sub(r'^ADD ', '', raw, flags=re.I)), 'component', tc(split_without(par)[0]) + ' add-on'
            m = re.match(r'(.*) \((\d) fl\)$', name)
            if m: name, serving = m.group(1), m.group(2) + ' fl oz'
        elif lvl == 'S':
            pn, pw = split_without(par)
            sn, sw = split_without(raw)
            sn = sn.rstrip(',')
            if pn.upper().startswith('GAME DAY FRANKS'):
                name = tc(pn) + ' ' + sn
            else:
                name = tc(pn) + ' - ' + tc(sn).replace('Sub ', 'with ')
            if sw or pw: note.append((sw or pw).lower())
        else:
            n, w = split_without(raw); name = tc(n)
            if w: note.append(w.lower())
            m = re.match(r'(.*) (\d+) Wings$', name)
            if m: name, serving = m.group(1) + ' Wings', m.group(2) + ' count'
            if R.startswith('ADD '):
                name, kind = tc(n[4:]), 'component'
                used = {'Wings': 'wings add-on'}.get(sec, sec.lower() + ' add-on')
                m = re.match(r'(.*) \((\d) sticks\)$', name)
                if m: name, serving = m.group(1), m.group(2) + ' sticks'
            elif sec == 'Sides':
                kind, used = 'component', 'side'
        if secnote and kind == 'item' and not note: note.append(secnote[0].lower() + secnote[1:].lower())
        if sec == 'Fountain Drinks': serving = '10 fl oz'; note = []
        if sec == 'Lunch': name = 'Lunch ' + name
        name = re.sub(r'\s+', ' ', name).strip().replace(' - with ', ' with ')
        r = dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT})
        key = (sec, name.lower(), serving)
        gkey = (name.lower(), serving, tuple(v)) if used == 'entr\u00e9e side' else None
        if key in seen or (gkey and gkey in seen): continue
        seen.add(key)
        if gkey: seen.add(gkey)
        rows.append(r)
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
