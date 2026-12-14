"""Del Taco: parse the saved text of the Nov 2026 nutrition PDF into the build CSV.
Item rows are name|serving|calories|fat|sat fat|trans fat|cholesterol|sodium|carbs|fiber|sugars|protein.
Section names are printed in front of the first item of each section; some names wrap onto the next line.
The meal rows only give calorie ranges, so they are left out (meals = item + fries + drink)."""
import csv, re, sys
COLS = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
SERV = re.compile(r'^(\d[\d.]*)g$|^(\d[\d.]* fl oz)$')
SIZEP = re.compile(r'(.*) \((Large|Regular|Small)\)$')
SHAKE = re.compile(r'^(Large|Regular|Mini) Shake \((.*)\)$')
SKIP = ('## page', 'DEL TACO MENU ITEMS', 'e l|)', 'Menu Item Name', 'P9-2026', '*Fountain')
def fix(s): return s.replace('{e9}', 'é').replace('^TM', '™').strip()
def is_sec(s): return any(c.isalpha() for c in s) and s == s.upper() and not s.startswith('(')
def main(raw, out):
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    sec = None; pend = []; n = 0; meals = False
    for l in open(raw).read().split('\n'):
        if not l or l.startswith(SKIP) or set(l.split('|')) == {'(R)'}: continue
        if l.startswith('We calculated'): break
        if l.startswith('MEALS|Calorie Range'): meals = True; continue
        if meals:
            if l.startswith('## page 4') or l.startswith('Barq'): meals = False
            else: continue
        p = [s for s in l.split('|') if s != '(R)']
        i = next((k for k, s in enumerate(p) if SERV.match(s)), None)
        if i is None: pend += p; continue
        name_parts = pend + p[:i]; pend = []
        if len(name_parts) > 1 and is_sec(name_parts[0]): sec = name_parts.pop(0).title().replace(' & ', ' & ')
        if sec is None or l.startswith(('Barq', 'Bottled', 'Coca', 'Diet', 'Dirty', 'Dr ', 'Fanta', 'Fuze', 'Gold', 'Hi-C', 'Hot Coffee', 'Iced', 'Minute', 'POWERADE', 'Real', 'Simply', 'Sprite')) and 'fl oz' in p[i]:
            sec = 'Beverages'
        name = fix(' '.join(name_parts)); vals = p[i+1:]
        assert len(vals) == 10, (l, vals)
        m = SERV.match(p[i]); sg = m[1] or ''; serving = m[2] or '1 item'
        size = None
        mm = SIZEP.match(name)
        if mm: name, size = mm[1], mm[2]
        mm = SHAKE.match(name)
        if mm: size, name = mm[1], f'{mm[2]} Shake'
        if size: serving = f'{size}, {serving}' if serving != '1 item' else size
        kind = 'component' if sec == 'Sauce Packets' else 'item'
        note = 'limited time (page footnote on the FLAMIN\' HOT items)' if 'FLAMIN' in name else ''
        if name.startswith('CHEETOS'): note += '; the PDF prints 28g for a 2 oz bag, so the gram weight looks like a typo'
        if sec == 'Beverages': note = (note + '; ' if note else '') + 'fountain drinks and iced tea vary by location'
        w.writerow([sec, name, serving, sg, kind, '', note] + vals); n += 1
    print(n, 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
