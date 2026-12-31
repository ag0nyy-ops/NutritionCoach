"""Corner Bakery Cafe US: raw/cornerbakery.txt -> csv/cornerbakery.csv. raw is the official 'Corner Bakery Menu Nutrition
Information' guide (cornerbakerycafe.com/wp-content/uploads/2025/06/CB_Nutrition_Allergen_Info.pdf, 'correct as of June 29, 2026',
linked as 'Nutrition' from cornerbakerycafe.com), nutrition pages 1-5 and 11 (pages 6-10 are the allergen grid), copied row by row:
'## Section (note)' heading lines, '# text' sub-headings/legend, '%% Label|spec' column-spec lines ('16oz / 24oz',
'12z /16z /20z', 'Whole/Skim', or '0' for a row that is 0 everywhere), then
'name|cal|fat|sat|trans|carbs|fiber|sugar|protein|chol|sodium'. Cells like '190/120' give one value per variant of the spec in force
(sizes, or whole/skim milk; entree/cafe for the big-salad dressings); a cell without '/' applies to every variant.
Text-layer fixes (noted in the meta): the three Truffle Hot Chocolate rows had the calories (and for 20 oz the fat) overprinted
on the word 'Cream'; they are read back as 350/280, 480/390 and 610/490 cal and 24/7 g fat. The 12 oz Chai Tea Latte's sat fat
'60' is read as 6/0 (whole/skim, as on every other milk row)."""
import csv, re, sys
PDF = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'chol_mg', 'sodium_mg']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
FIX = {
 '12oz. Truffle Hot Chocolate w/ Whipped 3C50r/e28a0m': ('12oz. Truffle Hot Chocolate w/ Whipped Cream', ['350/280']),
 '16oz. Truffle Hot Chocolate w/ Whipped 4C80r/e39a0m': ('16oz. Truffle Hot Chocolate w/ Whipped Cream', ['480/390']),
 '20oz. Truffle Hot Chocolate w/ Wh6i10p / p49e0d Cr2e4 a/ 7m': ('20oz. Truffle Hot Chocolate w/ Whipped Cream', ['610/490', '24/7']),
}
TAG = re.compile(r'\s*-\s*((?:VG|V|GC\*?)(?:\s*,\s*(?:VG|V|GC\*?))*)\s*$')
TAGN = {'V': 'vegetarian', 'VG': 'vegan', 'GC': 'gluten conscious', 'GC*': 'gluten conscious, prepared in a facility that may contain gluten'}
SKIPH = ('*All Scramblers', 'GC-', 'GC*', 'V-', 'VG-', "Corner Bakery Cafe's", 'from Trustwell', 'regarding its', 'ingredients, sources',
         'product formulations', 'Nutritional analysis', 'formulations, or', 'or gluten free', 'accordance with', 'June 29')
def spec_list(s):
    s = s.strip()
    if s == 'Whole/Skim': return ['whole milk', 'skim milk']
    return [re.sub(r'(\d+)o?z', r'\1 oz', p.strip()) for p in s.split('/')]
def parts(v): return [p.strip().replace('< ', '<') for p in v.split('/')]
def main(src, out):
    rows, seen = [], {}
    sec = secnote = sub = ''; spec = None
    def add(r):
        key = (r['section'], r['name'].lower(), r['serving'])
        if key not in seen: seen[key] = r; rows.append(r)
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '):
            h = line[3:].rstrip('*').strip(); m = re.match(r'(.*?)\s*\((.*)\)$', h)
            sec, secnote = (m.group(1), m.group(2)) if m else (h, '')
            sec = sec.title().replace('Bbq', 'BBQ'); sub = ''; spec = None; continue
        if line.startswith('# '):
            h = line[2:]
            if not h.startswith(SKIPH): sub = h
            continue
        zero = False
        if line.startswith('%% '):
            label, val = line[3:].split('|')
            if val != '0': spec = spec_list(val); continue
            c = [label] + ['0'] * 10; zero = True
        else:
            c = line.split('|')
        if c[0] in FIX:
            nm, pre = FIX[c[0]]; c = [nm] + pre + c[1:]
        assert len(c) == 11, line
        name = c[0].strip(); vals = c[1:]
        note, kind, used, serving = [], 'item', '', ''
        if name == '12oz. Chai Tea Latte' and vals[2] == '60': vals[2] = '6/0'; note.append("sat fat printed as '60', read as 6/0")
        if name.startswith('*'):
            name = name.lstrip('* ').strip(); kind = 'component'
        m = TAG.search(name)
        if m:
            name = name[:m.start()].strip(); note += [TAGN[t.strip()] for t in m.group(1).split(',')]
        elif re.search(r'\s-V$', name): name = name[:-3].strip(); note.append('vegetarian')
        m = re.search(r'\((add for (?:the )?(?:total|full) nutritionals|subtract to customize|Add)\)', name)
        if m: name = (name[:m.start()] + name[m.end():]).strip(); kind = 'component'
        m = re.match(r'(\d+)oz\. (.*)$', name)
        if m: serving, name = m.group(1) + ' oz', m.group(2)
        for pat, sv in ((r'\((entree)(?: size)?\)', 'entree'), (r'\((cafe)(?: size)?\)', 'cafe'), (r'\((cup)\)', 'cup'), (r'\((bowl)\)', 'bowl'),
                        (r'\((side)\)', 'side'), (r'\((4 stack)\)', '4 stack'), (r'\((3 slices)\)', '3 slices'), (r'\((2) ea\)', '2 each'),
                        (r'\((slice)\)', 'slice'), (r' - Bottle \((12oz)\)', '12 oz bottle'), (r'\((2)\)', '2 each')):
            mm = re.search(pat, name)
            if mm: name = (name[:mm.start()] + name[mm.end():]).strip(); serving = (serving + ' ' + sv).strip() if serving else sv
        name = re.sub(r'\s+', ' ', name).replace('dijionnaise', 'dijonnaise').replace('Oat Milk (may contain gluten )', 'Oat Milk')
        if c[0].startswith('Oat Milk'): note.append('may contain gluten')
        if name == "BELT on Mom's White Bread": note.append('protein (345) and cholesterol (36) look swapped in the guide; kept as printed')
        if sec == 'Breakfast Sides': kind, used = 'component', 'breakfast side (add/subtract to customize)'
        elif sub == 'Oatmeal Toppings': kind, used = 'component', 'oatmeal topping'
        elif sub.startswith('Salad Dressings'): kind, used = 'component', 'salad dressing (already included in the salad values; subtract to customize)'
        elif sub == 'Additional Salad Sides': kind, used = 'component', 'salad side'
        elif sub.startswith(('Syrups/Sauces', 'Customize Coffee')) or spec and sub == '' and False: pass
        if sec == 'Cold Coffee Beverages' and name in ('Hazelnut Syrup', 'Vanilla Syrup', 'Vanilla Sugar-free Syrup', 'Caramel Sauce', 'Chocolate Sauce'):
            kind, used = 'component', 'syrup or sauce added to a coffee drink'
        if name in ('Skim Milk', 'Whole Milk', 'Almond Milk', 'Oat Milk', 'Soy Milk', 'Cold Foam', 'Whipped Cream'):
            kind, used = 'component', 'coffee drink add-in or milk swap'
        if name == 'Sweet Crisp' and kind == 'component': used = 'add to a parfait or oatmeal'
        if used.startswith('salad dressing') and 'Dressing' not in name: name = re.sub(r'^(.*?) \(', r'\1 Dressing (', name)
        if kind == 'component' and not used:
            used = {'Breakfast Bowls': 'add to a breakfast bowl', 'Breakfast Wraps': 'with a breakfast wrap', 'Pancakes & French Toast': 'with pancakes (already included)',
                    'Fruit & Grains': 'add to a parfait or oatmeal', 'Bagels / Muffins / Sweet Breads': 'bagel spread', 'Fresh Salads': 'add to or swap on a salad',
                    'Soups & Chili': 'side with soup', 'Pasta Dishes': 'side with pasta', 'Sandwiches': 'side with a sandwich',
                    'Hot Coffee Beverages': 'hot chocolate topping (included; subtract to customize)'}.get(sec, 'add-on')
        if secnote and kind == 'item': note.insert(0, secnote)
        if sub.startswith('Bagels and Spreads') and kind == 'item': note.insert(0, 'spread not included')
        P = [parts(v) for v in vals]; n = max(len(p) for p in P)
        if zero and spec and spec[0].endswith('oz'): n = len(spec)
        if n == 1:
            nut = dict(zip(PDF, [p[0] for p in P])); nut['cal_from_fat'] = ''
            add(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note='; '.join(note), **{k: nut[k] for k in NUT})); continue
        if sub.startswith('Salad Dressings (entree/cafe'): var = ['entree', 'cafe']
        else: var = spec
        assert var and len(var) == n, (line, var)
        for i, v in enumerate(var):
            nut = dict(zip(PDF, [p[i] if len(p) == n else p[0] for p in P])); nut['cal_from_fat'] = ''
            nm, sv, nt = name, serving, list(note)
            if v.endswith('milk'): nm = name + ' (' + v + ')'
            elif v in ('entree', 'cafe'): sv = v + ' size'
            elif kind == 'component': sv = 'for a ' + v + ' drink'
            else: sv = v
            if name == 'Vanilla Sweet Cream Cold Brew Coffee': nt.append('printed as two values (120 / 180 cal) under the whole/skim columns; the pair may be 16/24 oz sizes')
            if nut['sugar_g'] == '378': nt.append("sugar printed as '36/378' in the guide; kept as printed")
            if nut['sodium_mg'] == '22' and name == 'Truffle Mocha Latte': nt.append("sodium printed as '220/22' in the guide; kept as printed")
            add(dict(section=sec, name=nm, serving=sv, kind=kind, used_in=used, note='; '.join(nt), **{k: nut[k] for k in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
