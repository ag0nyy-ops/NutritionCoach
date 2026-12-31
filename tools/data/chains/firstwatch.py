"""First Watch: build the chain CSV from raw/firstwatch.txt, which was read from firstwatch.com:
  #T|<menu category>                      a table on /nutrition-and-allergens
  I|<item page>|<name>|<12 values>         one item row of that table
  U|<id>|<ingredient>|<12 values>          an ingredient row from an item page ("The fresh ingredients" or
                                           "Substitutions" checkboxes; numbers from the page's own nutrition data)
  R|<item page>|<included ids>|<substitution ids>
Values: cal, cal_from_fat, fat, sat fat, trans fat, cholesterol, sodium, carbs, fiber, sugars, added sugars, protein."""
import csv, re, sys

COLS = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'added_sugar_g', 'protein_g']
HEAD = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + COLS

def clean(s):
    return s.replace('{e9}', 'é').replace(' (R)', '').replace('(R)', '').strip()

def main(src, out):
    items, ingr, links, sec = [], {}, [], None
    for line in open(src, encoding='utf-8'):
        f = line.rstrip('\n').split('|')
        if f[0] == '#T': sec = f[1]
        elif f[0] == 'I': items.append((sec, f[1], clean(f[2]), f[3].split(',')))
        elif f[0] == 'U': ingr[int(f[1])] = (clean(f[2]), f[3].split(','))
        elif f[0] == 'R': links.append((f[1], [int(x) for x in f[2].split()], [int(x) for x in f[3].split()]))
    rows, seen, slugname = [], {}, {}
    for sec, slug, name, vals in items:
        serving = '1 serving'
        m = re.match(r'^(.*?) - (Bowl|Cup)$', name) or re.match(r'^(.*?) \((Small|Large)\)$', name)
        if m: serving = m.group(2).lower()
        if sec == "Kid's Menu": name = "Kids' " + name
        if sec == 'Two For You Menu': serving = 'half'
        key = (name, tuple(vals))
        if key in seen:
            r = rows[seen[key]]
            if sec != r['section'] and sec not in r['note']:
                r['note'] = (r['note'] + '; ' if r['note'] else 'also listed under ') + sec if not r['note'] else r['note'] + ', ' + sec
            continue
        seen[key] = len(rows)
        slugname.setdefault(slug, name)
        rows.append(dict(section=sec, name=name, serving=serving, kind='item', used_in='', note='', **dict(zip(COLS, vals))))
    comp, compkey = [], {}
    for slug, inc, sub in links:
        item = slugname.get(slug)
        if not item: continue
        for ids, role in ((inc, 'included'), (sub, 'substitution')):
            for i in ids:
                nm, vals = ingr[i]
                r2 = role
                m = re.match(r'^(Add|Sub|Substitute) (.*)$', nm)
                if m: nm, r2 = m.group(2), ('add-on' if m.group(1) == 'Add' else 'substitution')
                use = f'{item} ({r2})'
                key = (nm, tuple(vals))
                if key in compkey:
                    c = comp[compkey[key]]
                    if use not in c['used_in'].split('; '): c['used_in'] += '; ' + use
                    continue
                shown = nm
                if any(c['base'] == nm for c in comp): shown = f'{nm} (as in {item})'
                compkey[key] = len(comp)
                comp.append(dict(section='Ingredients', name=shown, base=nm, serving='portion as used', kind='component', used_in=use, note='', **dict(zip(COLS, vals))))
    # the first row of a name that later got "(as in ...)" twins gets its own item named too
    names = {}
    for c in comp: names.setdefault(c['base'], []).append(c)
    for base, cs in names.items():
        if len(cs) > 1 and cs[0]['name'] == base:
            cs[0]['name'] = f"{base} (as in {cs[0]['used_in'].split(' (')[0]})"
    allrows = rows + comp
    for r in allrows:
        cal, fat = float(r['cal']), float(r['fat_g'])
        if fat * 9 > cal * 1.15 + 10: r['note'] = (r['note'] + '; ' if r['note'] else '') + f'fat ({fat:g} g) is more than the calories allow; kept as published'
        if float(r['sugar_g']) > float(r['carb_g']) + 0.5: r['note'] = (r['note'] + '; ' if r['note'] else '') + 'sugars above carbohydrates; kept as published'
    with open(out, 'w', newline='') as fh:
        w = csv.DictWriter(fh, HEAD); w.writeheader()
        for r in allrows: w.writerow({k: r.get(k, '') for k in HEAD})
    print(len(rows), 'items', len(comp), 'components')

if __name__ == '__main__': main(*sys.argv[1:])
