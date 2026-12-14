"""Parse the line dump of SONIC's Nov 2026 Nutrition Guide PDF into a CSV."""
import csv, re, sys
src, out = sys.argv[1], sys.argv[2]
NUM = re.compile(r'^(<?\d+(\.\d+)?)$')
SIZES = ['WACKY PACK!', 'MINI', 'SMALL', 'MEDIUM', 'LARGE', 'RT 44', '10 OZ', '16 OZ', '20 OZ', '32 OZ']
COMP = {'MAKE IT YOURS', 'DRINK ADD-INS & TOPPINGS', 'CONDIMENTS & DIPPING SAUCES'}
def fix(s):
    s = s.replace('^TM', '').replace('S()*-', 'SUPER')
    s = re.sub(r'\bB R EA K FAST\b', 'BREAKFAST', s)
    s = s.replace('TOASTE R', 'TOASTER').replace('SUPER SONIC', 'SUPERSONIC')
    s = re.sub(r'(\w)\((\w)', r'\1-\2', s)  # HAND(MIXED -> HAND-MIXED
    return re.sub(r'\s+', ' ', s).strip()
rows, section, note = [], None, ''
for line in open(src, encoding='utf-8'):
    line = line.rstrip('\n')
    if line.startswith('21:This nutrition'):
        break
    if not line or line.startswith('#P'):
        continue
    cells = line.split('|')
    nums = []
    while cells and NUM.match(cells[-1]):
        nums.insert(0, cells.pop())
    texts = []
    for c in cells:
        m = re.match(r'^(\d+):(.*)$', c)
        x, t = (int(m.group(1)), m.group(2)) if m else (None, c)
        if t.strip() in ('', '*', '®', '^TM'):
            continue
        texts.append((x, t))
    if len(nums) == 10 and texts:
        name = fix(' '.join(t for _, t in texts))
        serving = ''
        for sz in SIZES:
            if name.endswith(' ' + sz) or name.endswith(',' + sz):
                serving = sz
                name = name[: -len(sz)].rstrip(' ,')
                break
        if serving == 'WACKY PACK!':
            serving = 'Wacky Pack (kids)'
        elif serving:
            serving = serving.lower() if serving != 'RT 44' else 'RT 44'
        kind = 'component' if section in COMP else 'item'
        rows.append([section, name, serving, '', *nums, kind, note])
        continue
    if nums:
        raise SystemExit('odd row: ' + line)
    if texts and texts[0][0] == 19:
        section = fix(' '.join(t for _, t in texts if not t.startswith('All Slushes')))
        if section == 'TOASTER SANDWICHES':
            pass
        section = section.replace('WACKY PACK! KIDS MEALS', 'WACKY PACK KIDS MEALS')
        note = 'All Slushes contain sugar (guide note).' if section == 'SLUSHES' else ''
        if section == 'LIMITED TIME ONLY':
            note = 'Limited time only'
        continue
    if texts and texts[0][0] is not None and texts[0][0] <= 22:
        continue  # footer text
    if texts:
        raise SystemExit('unparsed: ' + line)
hdr = ['section', 'name', 'serving', 'serving_g', 'cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g', 'kind', 'note']
with open(out, 'w', newline='', encoding='utf-8') as f:
    w = csv.writer(f); w.writerow(hdr); w.writerows(rows)
from collections import Counter
print(len(rows), Counter(r[0] for r in rows))
