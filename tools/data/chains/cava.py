"""CAVA: parse the saved line dump of the nutrition guide PDF (KT6_26 retail guide, pages 1-3) into the build CSV.
Each data line is 'y x:text x:text ...'; numbers are read in printed order."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
NUM = re.compile(r'^\d+(\.\d+)?$')
SECS = {'CURATED BOWLS':('Curated Bowls','item','1 bowl'), 'CURATED PITAS':('Curated Pitas','item','1 pita'),
        'BASES':('Bases','component','1 base portion'), 'MAINS':('Mains','component','1 main portion'),
        'KIDS MEAL':("Kids Meal",'component',"kids' portion"), 'TOPPINGS':('Toppings','component','1 topping portion'),
        'DIPS + SPREADS':('Dips + Spreads','component','1 dip/spread portion'), 'DRESSINGS':('Dressings','component','1 dressing portion'),
        'SIDES':('Sides','item','1 side'), 'DRINKS*':('Drinks','item',None)}
def parse(line):
    y, rest = line.split(' ', 1)
    segs = re.findall(r'(\d+):(.*?)(?= \d+:|$)', rest)
    name = segs[0][1] if int(segs[0][0]) < 100 else ''
    nums = [t for x, s in segs[(1 if name else 0):] for t in s.split() if NUM.match(t)]
    return name, nums
def main(src, out):
    L = [l for l in open(src).read().split('\n') if l and not l.startswith('## ')]
    rows, sec, seen, i = [], None, set(), 0
    while i < len(L):
        name, nums = parse(L[i])
        if name in SECS: sec = SECS[name]; i += 1; continue
        if name == '(R)': i += 1; continue
        if sec is None: i += 1; continue
        if name and not nums and i + 2 < len(L):
            n2, nums2 = parse(L[i+1]); n3, nums3 = parse(L[i+2])
            if not n2 and len(nums2) == 11 and n3 and not nums3:
                name, nums = name + ' ' + n3, nums2; i += 2
        i += 1
        if len(nums) != 11: continue
        section, kind, serving = sec
        note = ''
        if name == 'Crazy Feta': name = 'Crazy Feta®'
        if section == 'Drinks':
            m = re.match(r'^(.*?) - (Kids|Small|Large) ?\((\d+) ?oz\)$', name)
            if m: name, serving = m.group(1), f'{m.group(2)} ({m.group(3)} fl oz)'
            else: serving = '1 serving'
            note = 'self-service juice and fountain values are without ice (per the guide)' if m else ''
        key = (section, name, serving); assert key not in seen, key; seen.add(key)
        rows.append([section, name, serving, '', kind, '', note] + nums)
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
