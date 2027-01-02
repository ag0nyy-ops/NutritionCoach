"""Hooters US: raw/hooters.txt -> csv/hooters.csv. raw is the official nutrition PDF linked from
hooters.com/nutritional-information (hoa-master-ani-update-09112023.pdf, dated 9/11/2023), copied row by row:
'# Heading @fontsize' lines (8.5/9.0 = menu section, 7.6/8.0 = dish or option group), then
'name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. Rows under a dish heading that only
name a variant (6 PIECE, FRIED, Single, 6 FL.) are joined to the dish name. The catering pages start at
'INDIVIDUAL MEAL BASKETS'. '--' and '---' are left blank."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
VARIANT = re.compile(r'^(\d+ PIECE|FRIED|GRILLED|Single|Double|\d+ FL\.|[\d./]+ (POUND|LBS\.)|BEEF|CHICKEN|(.+ )?-? ?(FROZEN|ROCKS)|'
                     r'FRIED CHICKEN|GRILLED CHICKEN|GRILLED SHRIMP|HOLD THE CHICKEN|SWEET|UNSWEET|LEMONADE)$')
PREFIX_ALL = {'SLIDERS WITHOUT CURLY FRIES', 'TEX MEX NACHOS'}
DRESS = {'BALSAMIC', 'BLEU CHEESE', 'CAESAR', 'HONEY DIJON', 'LITE ITALIAN', 'RANCH', 'BALSAMIC VINAIGRETTE', 'CAESAR SALAD'}
SMALL = {'AND', 'OF', 'WITH', 'OR', 'THE', 'A', 'N', 'FOR', 'ON', 'IN', 'TO'}
def tc(s):
    s = s.replace('{d1}', 'Ñ').replace('{d3}', 'Ó').replace('{e9}', 'é')
    out = []
    for i, w in enumerate(s.split()):
        if w.isupper() or re.match(r"^[A-Z0-9'&./()#-]+$", w):
            lw = w.lower()
            w = lw if (lw.upper() in SMALL and i) else re.sub(r"(^|[(/-])([a-z])", lambda m: m.group(1) + m.group(2).upper(), lw)
            w = re.sub(r"'S\b", "'s", w).replace("Bbq", "BBQ").replace("Ipa", "IPA").replace("Tso'S", "Tso's")
        out.append(w)
    return ' '.join(out)
def split_note(s):
    note = []
    for pat in (r'\s+ADD (?:CHOICE OF|Tots).*$', r'\s+Add Choice of.*$', r'\s+Listed (?:without|with|as|per).*$', r'\s+All Options Listed Separately$'):
        m = re.search(pat, s)
        if m: note.append(m.group(0).strip()); s = s[:m.start()]
    return s.strip(), '; '.join(tc(n).lower() for n in note)
def serving_of(name, sub):
    m = re.match(r'^(.*?)\s*-?\s*(\d+) FL\.( CAN)?$', name)
    if m: return m.group(1).strip(' -'), f'{m.group(2)} fl oz' + (' can' if m.group(3) else '')
    m = re.match(r'^(.*?) - (BIG DADDY|PITCHER)$', name)
    if m: return m.group(1), {'BIG DADDY': 'Big Daddy', 'PITCHER': 'pitcher'}[m.group(2)]
    m = re.match(r'^(.*?) \((\d+(?:\.\d+)?) FL\.\)$', name)
    if m: return m.group(1), f'{m.group(2)} fl oz'
    m = re.search(r'\((\d+(?:\.\d+)?) FL\.\)', sub or '')
    if m: return name, f'{m.group(1)} fl oz'
    if re.search(r'per 10 wings', sub or '', re.I): return name, 'per 10 wings'
    return name, '1 serving'
def main(src, out):
    rows, seen = [], set()
    sec = sub = parent = None; catering = False; after_salad = False; prev_head = False
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            h, fs = line[2:].rsplit(' @', 1); fs = float(fs)
            if h.startswith('INDIVIDUAL MEAL BASKETS'): catering = True
            if fs >= 8.5: sec, sub, parent = h, None, None
            else:
                parent = sub if prev_head and sub else (parent if sub and not prev_head else None)
                sub = h
            after_salad = False; prev_head = True
            continue
        prev_head = False
        c = line.split('|'); assert len(c) == 12, line
        raw, v = c[0].strip(), ['' if x in ('--', '---') else x for x in c[1:]]
        subname, subnote = split_note(sub) if sub else ('', '')
        secname, secnote = split_note(sec or '')
        if parent:
            pn = split_note(parent)[0]
            if pn in ('WINGS', 'SLIDERS'): subname = f'{subname} {pn.title()}'
        name, note = split_note(raw)
        if sub and subname in ('DESSERT SHOOTERS', 'ASSORTED MINI DESSERTS', 'RED BULL'):
            name = {'DESSERT SHOOTERS': 'Dessert Shooter', 'ASSORTED MINI DESSERTS': 'Mini Dessert', 'RED BULL': 'Red Bull'}[subname] + ' ' + name
        elif sub and subname == 'TEA GALLON':
            name = {'SWEET': 'Sweet Tea', 'UNSWEET': 'Unsweetened Tea', 'LEMONADE': 'Lemonade'}[name]
        elif sub and (VARIANT.match(name) or subname in PREFIX_ALL):
            joined = f'{subname}: {name}' if subname in PREFIX_ALL else f'{subname} {name}'
            name, note = joined.replace(' - ', ' '), '; '.join(x for x in (note, subnote) if x)
        name, serving = serving_of(name, (sub or '') + ' ' + (sec or ''))
        if subname == 'TEA GALLON': serving = '1 gallon'
        if subname == 'ASSORTED MINI DESSERTS': serving = '1 each'
        m = re.search(r' (\d+) Slices$', name, re.I)
        if m: name, serving = name[:m.start()], f'whole ({m.group(1)} slices)'
        if raw == 'WITH CHILI': name = 'CHIPS AND QUESO WITH CHILI'
        if 'Feeds Approximately 10' in (sec or '') and subname in ('SIDES', 'SALADS', 'DRESSINGS'): note = '; '.join(x for x in (note, 'feeds about 10') if x)
        if name.startswith('SIDE - GARDEN SALAD'): after_salad = True
        S = secname + ' ' + subname
        kind, used = 'item', ''
        if raw in DRESS and (after_salad or re.search(r'DRESSING', S) or sec == 'BASKET ADD-ONS'):
            kind = 'component'
            if 'Entr' in S: used, name = 'dressing for an entrée salad (3 fl oz)', name + ' dressing (entrée salad)'; serving = '3 fl oz'
            elif catering and sec != 'BASKET ADD-ONS': used, name = 'catering dressing, feeds about 10', name + ' dressing'
            elif sec == 'BASKET ADD-ONS': used, name = 'dressing for a catering basket', name + ' dressing (basket)'
            else: used, name = 'dressing for a side garden salad (1.5 fl oz)', name + ' dressing (side salad)'; serving = '1.5 fl oz'
        elif re.search(r'BUFFALO SAUCE|DRY RUB|SIGNATURE SAUCE|SAUCES & DRY RUBS|\bEXTRAS\b|Build Your Own|CHOICE OF FRIES|CHOICE SIDE|Choice of Side|FLAVOR IT UP|BASKET ADD-ONS|BUFFALO @|DRY RUBS @|SIGNATURE SAUCES', S + ' @') \
                or re.match(r'ADD[- ]', raw):
            kind = 'component'
            used = ('build-your-own burger or chicken sandwich part' if 'Build Your Own' in S else
                    'sauce or dry rub for wings, tenders or shrimp' if re.search(r'SAUCE|RUB|BUFFALO', S) and 'SIDE' not in S else
                    'flavor add-on for tea or lemonade' if 'FLAVOR' in S else
                    'side choice for an entrée' if re.search(r'SIDE|FRIES|BASKET', S, re.I) else 'add-on')
        if catering: sec_out = 'Catering: ' + tc(secname); name += ' (catering)'
        else: sec_out = tc(secname)
        name = tc(name)
        key = (name.lower(), serving, tuple(v))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=sec_out, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
