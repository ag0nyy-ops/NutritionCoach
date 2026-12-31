"""Waffle House US: raw/wafflehouse.txt -> csv/wafflehouse.csv. raw is `pdftotext -table` of Waffle House's
Nutritionals & Allergens PDF (wafflehouse.com, updated 08/27/26). A row printed at the left margin is a dish; indented
rows under it are what the dish includes or lets you pick, kept once each as components. -table splits some words apart, so
word spacing is taken from raw/wafflehouse_names.txt (`pdftotext -raw` of the same PDF)."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
N = r'(?:<\s?\d+(?:\.\d+)?|\d+(?:\.\d+)?)'
ROW = re.compile(r'^(.*?\S)\s{2,}(%s(?:\s+%s){9})(?:\s{2,}\D.*)?$' % (N, N))
RAW = ''
def respace(s):
    pat = r' ?'.join(map(re.escape, re.sub(r'\s+', '', s)))
    found = re.findall(pat, RAW) if pat else []
    ok = [f for f in found if f.count(' ') >= len(s.split()) // 3]
    return min(ok, key=lambda f: f.count(' ')) if ok else s
def clean(s):
    s = re.sub(r'\s+', ' ', s)
    return s.replace('™', '').replace('®', '').strip(' :*')
NUMS = re.compile(r'^\s*(%s(?:\s+%s){9})(?:\s{2,}\D.*)?$' % (N, N))
def main(src, out):
    global RAW
    RAW = re.sub(r'[ \t]+', ' ', open(src.replace('.txt', '_names.txt'), encoding='utf-8').read())
    rows, comps, seen, sec, parent, pending = [], {}, set(), None, None, None
    for line in open(src, encoding='utf-8').read().split('\n'):
        line = line.replace('\f', '')
        m, n = ROW.match(line), NUMS.match(line)
        if n and pending:
            name, vals, pending = pending, [v.replace(' ', '') for v in n.group(1).split()], None
            indented = False
        elif not m:
            t = re.sub(r'\s+', ' ', line).strip()
            if not t or '(g)' in t or t.startswith(('Name', 'Updated', 'Country Ham Biscuits are')): continue
            if len(line) - len(line.lstrip()) > 20: sec, parent, pending = clean(respace(t)).replace(' Continued', '').replace(' CONTINUED', '').title().replace("'S", "'s"), None, None
            elif not t.endswith('choice of:'): pending = line.strip()
            continue
        else:
            name, vals, pending = m.group(1), [v.replace(' ', '') for v in m.group(2).split()], None
            indented = len(name) - len(name.lstrip()) >= 3
        name = clean(respace(name.strip()))
        name = clean(re.sub(r'^(Includes|Plus your choice of|Choice of|Plus)\b:?', '', name, flags=re.I))
        name = re.sub(r'^(your choi ?ce of|Add-ons|Add-|Ons|Meats|Toppings)\b:?\s*', '', name, flags=re.I).replace('( ', '(').lstrip('- ')
        assert name and sec, line
        row = dict(section=sec, name=name, serving='1 serving', kind='item', used_in='', **dict(zip(NUT, vals)))
        if indented and parent:
            key = (name.lower(), tuple(vals))
            if key in comps:
                if parent not in comps[key]['used_in'] and len(comps[key]['used_in']) < 300: comps[key]['used_in'] += '; ' + parent
                continue
            row.update(kind='component', section='Sides & Choices', used_in=parent)
            comps[key] = row
        else:
            parent = name
            if (name, tuple(vals)) in seen: continue
            seen.add((name, tuple(vals)))
        rows.append(row)
    names = {}
    for r in rows:       # same name, different numbers (another meal or size): tell them apart by the dish
        k = (r['section'], r['name'])
        if k in names: r['name'] += ' (%s)' % (r['used_in'].split('; ')[0] if r['used_in'] else names[k] + 1)
        names[k] = names.get(k, 0) + 1
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, ['section', 'name', 'serving', 'kind', 'used_in'] + NUT); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
