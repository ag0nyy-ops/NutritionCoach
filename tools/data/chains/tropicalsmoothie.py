"""Tropical Smoothie Cafe: turn the line dump of the official nutrition guide PDF
(raw/tropicalsmoothie.txt, one line per text row: y|x:text<TAB>x:text...) into the CSV.
Page 0 = smoothies, supplements, add-ins, bottled drinks (15 columns incl. Splenda columns
and caffeine); page 1 = food (11 columns); pages 2-3 = seasonal smoothie sheets."""
import csv, re, sys
ALLERGENS = {1:'egg',2:'fish',3:'milk',4:'peanuts',5:'shellfish',6:'soy',7:'tree nuts',8:'wheat',9:'sesame',10:'supplements'}
HEAD = ['section','name','serving','serving_g','kind','used_in','note','cal','cal_from_fat','fat_g','sat_fat_g',
        'trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
P0 = ['cal','cal_splenda','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g',
      'carb_splenda','fiber_g','sugar_g','sugar_splenda','protein_g','caffeine']
P1 = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
P2 = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','carb_g','fiber_g','sugar_g','protein_g','sodium_mg','caffeine']
P3 = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','carb_g','fiber_g','sugar_g','sodium_mg','protein_g']
NUMRE = re.compile(r'^(\d+(\.\d+)?|\.\d+|N/A)$')

def num(v):
    if v == 'N/A': return ''
    return '0' + v if v.startswith('.') else v

def parse(path):
    pages, cur = [], None
    for line in open(path, encoding='utf-8').read().split('\n'):
        if not line: continue
        if line.startswith('PAGE '):
            cur = []; pages.append(cur); continue
        y, rest = line.split('|', 1)
        segs = []
        for s in rest.split('\t'):
            x, t = s.split(':', 1)
            segs.append((int(x), t))
        cur.append((int(y), segs))
    return pages

def strip_margin(segs):
    """Drop the vertical side-label letters at x 108/112 ('G','N','T'..., sometimes glued to allergen digits)."""
    out = []
    for x, t in segs:
        if x in (108, 112):
            t = re.sub(r'^\S\s*', '', t) if len(t) == 1 or re.match(r'^\S \d', t) else t
            if not t: continue
        out.append((x, t))
    return out

SECTION_MAP = {
    'SMOOTHIES': ('Smoothies', 'item', '24 fl oz'),
    'KIDS SMOOTHIES (12 OZ.)': ('Kids Smoothies', 'item', '12 fl oz'),
    'SUPPLEMENTS': ('Smoothie Supplements', 'component', '1 supplement portion'),
    'FRESH ADD-INS': ('Smoothie Fresh Add-Ins', 'component', '1 add-in portion'),
    'BOTTLED BEVERAGES': ('Bottled Beverages', 'item', None),
    'TROPIC BOWLS': ('Tropic Bowls', 'item', '1 bowl'),
    'BREAKFAST': ('Breakfast', 'item', '1 item'),
    'WRAPS & BOWLS': ('Wraps & Bowls', 'item', None),
    'SANDWICHES': ('Sandwiches', 'item', '1 sandwich'),
    'FLATBREADS': ('Flatbreads', 'item', '1 flatbread'),
    '‘DILLAS': ("'Dillas", 'item', "1 'dilla"),
    'TOASTED SNACK ROLLS': ('Toasted Snack Rolls', 'item', '1 snack roll'),
    'KIDS FOOD ITEMS': ('Kids Food', 'item', '1 item'),
    'SIDES': ('Sides', 'item', '1 side'),
    'COOKIES': ('Cookies', 'item', '1 cookie'),
}

def row(section, name, serving, kind, vals, note_parts):
    r = {k: '' for k in HEAD}
    r.update(section=section, name=name, serving=serving, kind=kind, note='; '.join(p for p in note_parts if p))
    for k in HEAD[7:]:
        if k in vals: r[k] = vals[k]
    return r

def main(raw, out):
    pages = parse(raw)
    rows = []
    for pi, cols in ((0, P0), (1, P1)):
        lines = [(y, strip_margin(s)) for y, s in pages[pi]]
        lines = [(y, s) for y, s in lines if s]
        section = None
        pend = []          # allergen digit lines waiting for the item just below them
        for y, segs in lines:
            texts = [t for _, t in segs]
            if len(segs) == 1 and texts[0] in SECTION_MAP:
                section = SECTION_MAP[texts[0]]; continue
            if all(re.fullmatch(r'\d+( \d+)*', t) for t in texts):
                pend.append((y, [int(n) for t in texts for n in t.split()])); continue
            if section is None or len(segs) != len(cols) + 1 or not all(NUMRE.match(t) for t in texts[1:]):
                continue
            name = texts[0]
            vals = dict(zip(cols, (num(t) for t in texts[1:])))
            allerg = []
            for py, codes in pend:
                if 0 < py - y <= 6: allerg = codes
            pend = [p for p in pend if p[0] - y > 6]
            sec, kind, serving = section
            notes = []
            if sec == 'Bottled Beverages':
                m = re.search(r'\s*\(([\d.]+) fl oz\.\)$', name)
                serving = m.group(1) + ' fl oz'; name = name[:m.start()]
            if sec == 'Wraps & Bowls':
                serving = '1 bowl' if name.endswith('Bowl') else '1 wrap'
            if sec == 'Tropic Bowls' and name.endswith('Drizzle'):
                sec, kind, serving = 'Bowl Drizzles', 'component', '1 drizzle'
            if sec == 'Sides':
                if name in ('Apple', 'Banana'): serving = '1 ' + name.lower()
                elif re.search(r"Lay’s|Vickie|SunChips", name): serving = '1 bag'
            if pi == 0 and vals.get('cal_splenda') and vals['cal_splenda'] != vals['cal']:
                notes.append('made with Splenda instead of turbinado sugar: %s cal, %s g carbs, %s g sugars'
                             % (vals['cal_splenda'], vals['carb_splenda'], vals['sugar_splenda']))
            if pi == 0 and name == 'Detox Island Green':
                notes.append('no turbinado sugar (only natural sugars)')
            if vals.get('caffeine'): notes.append('caffeine %s mg' % vals['caffeine'])
            if allerg: notes.append('contains: ' + ', '.join(ALLERGENS[a] for a in allerg))
            if 10 in allerg: notes.append('values include the supplement')
            rows.append(row(sec, name, serving, kind, vals, notes))
    # seasonal sheets (pages 2 and 3): label line and value line are paired by hand from the dump
    def vrow(page, y, cols):
        for yy, segs in pages[page]:
            if yy == y:
                nums = [t for x, t in segs if NUMRE.match(t) and x < 940]
                return dict(zip(cols, map(num, nums)))
        raise SystemExit('missing line %d/%d' % (page, y))
    jb = 'Salted Caramel Javablender'
    jb_note = ['seasonal (guide dated 9/16/26 to 1/5/2027)', 'contains: milk, soy, wheat']
    v = vrow(2, 251, P2); rows.append(row('Seasonal Smoothies', jb, '24 fl oz', 'item', v, ['as listed (no turbinado sugar added)', 'caffeine %s mg' % v['caffeine']] + jb_note))
    v = vrow(2, 214, P2); rows.append(row('Seasonal Smoothies', jb + ' (add turbinado sugar)', '24 fl oz', 'item', v, ['caffeine %s mg' % v['caffeine']] + jb_note))
    v = vrow(2, 176, P2); rows.append(row('Seasonal Smoothies', jb + ' (add half turbinado sugar)', '24 fl oz', 'item', v, ['caffeine 180 mg'] + jb_note))
    v = vrow(2, 140, P2); rows.append(row('Seasonal Smoothies', jb + ' (sub Splenda)', '24 fl oz', 'item', v, ['caffeine %s mg' % v['caffeine']] + jb_note))
    ct = 'Cranberry Truffle'
    ct_note = ['seasonal (guide dated 11/4/2026 to 1/5/2027)', 'contains: milk, soy, wheat']
    rows.append(row('Seasonal Smoothies', ct, '24 fl oz', 'item', vrow(3, 253, P3), ct_note))
    rows.append(row('Seasonal Smoothies', ct + ' (add half turbinado sugar)', '24 fl oz', 'item', vrow(3, 215, P3), ct_note))
    rows.append(row('Seasonal Smoothies', ct + ' (no turbinado sugar)', '24 fl oz', 'item', vrow(3, 178, P3), ct_note))
    rows.append(row('Seasonal Smoothies', ct + ' (sub Splenda)', '24 fl oz', 'item', vrow(3, 140, P3), ct_note))
    w = csv.DictWriter(open(out, 'w', newline='', encoding='utf-8'), HEAD)
    w.writeheader(); w.writerows(rows)
    from collections import Counter
    print(len(rows), Counter(r['section'] for r in rows))

if __name__ == '__main__': main(*sys.argv[1:])
