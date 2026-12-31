"""Chains whose official guide is a plain table: raw/<chain>.txt -> csv/<chain>.csv. raw is the chain's own nutrition
PDF (read with pdftotext) copied row by row: a '## col,col,...' line naming the value columns, '# Section' lines, then
'name|value|...'. Wrapped names are joined and the g / mg unit printed after a number is dropped; values otherwise stay
as printed ('<1' kept, '--' left blank). Usage: tables.py raw.txt out.csv"""
import csv, os, re, sys
# chain -> (component sections {section: used_in}, sections whose names get a suffix {section: suffix})
CHAINS = {
    'millers': ({'ZINGER® & WING SAUCES (1 FL. OZ)': 'sauce for Zingers or wings', 'DRESSING (1 fl. oz.)': 'salad dressing',
                 'SIDES': 'side choice for an entrée', 'PREMIUM SIDES': 'side choice for an entrée', 'ADD ONS': 'add-on'},
                {'KIDS MENU': 'kids', 'LUNCH SPECIALS': 'lunch', 'DEALS OF THE DAY': 'deal of the day', 'ALL DAY EVERY DAY DEALS': 'deal'}),
    'pfchangs': ({'Protein Options': 'protein for a salad or soup', 'SERVED WITH CHOICE OF…': 'rice or noodles with an entrée',
                  'ADD EXTRA PROTEIN': 'add-on', 'SIDES': 'side', 'CHOOSE YOUR RICE': 'rice with an entrée', 'KIDS SIDES': 'kids meal side',
                  'MARKET SIDES': 'side'},
                 {"CHEF'S FEAST/MEDIUM SIZED/MEAL DEALS ENTREES": 'medium', "NOODLES & RICE CHEF'S FEAST": 'medium',
                  'LUNCH SPECIALS- VALUES DO NOT INCLUDE RICE': 'lunch', 'ADD A HALF APPETIZER': 'lunch add-on',
                  'SOUP & SALAD COMBO': 'lunch combo', 'GLUTEN-FREE LUNCH - (VALUES DO NOT INCLUDE RICE)': 'GF lunch'}),
}
def title(s):
    if not (s.isupper()): return s
    return ' '.join(w.lower() if w in ('&', 'OF', 'AND', 'THE') else w.capitalize() for w in s.split()).replace('Gf ', 'GF ').replace('Ltos', 'Limited Time')
def main(src, out):
    comp, suffix = CHAINS[os.path.splitext(os.path.basename(src))[0]]
    rows, sec, cols, seen, names = [], None, None, set(), set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '): cols = line[3:].split(','); continue
        if line.startswith('# '): sec = line[2:]; continue
        c = line.split('|'); assert len(c) == len(cols) + 1, line
        name, v = c[0].strip(), dict(zip(cols, ('' if x in ('--', '-') else x for x in c[1:])))
        servings = v.pop('servings', '1')
        serving = '1 fl oz' if sec and re.search(r'1 fl\. oz', sec, re.I) else ('1 serving' if servings == '1' else f'1 of {servings} servings')
        kind, used = 'item', ''
        if sec in comp: kind, used = 'component', comp[sec]
        label = title(sec)
        key = (name.lower(), serving, tuple(v.values()))
        if key in seen: continue
        seen.add(key)
        if name.lower() in names: name += f' ({suffix.get(sec) or label})'
        base, n = name, 2
        while name.lower() in names: name = f'{base} #{n}'; n += 1   # printed more than once with different values
        names.add(name.lower())
        rows.append(dict(section=label, name=name, serving=serving, kind=kind, used_in=used, note='', **v))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + [c for c in cols if c != 'servings']
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
