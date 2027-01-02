"""Parse the Jamba Oct 2026 nutrition PDF dump (raw/jamba.txt) into csv/jamba.csv.
Dump lines are 'y|x:text # x:text ...' per PDF row, with 'PAGE n' separators.
Rotated header text, the allergen text and the ingredient-list column were left out at dump time."""
import csv, re, sys
SECTIONS = {"SMOOTHIES":"Smoothies","BOWLS - SMOOTHIE":"Smoothie Bowls","FUSION BOWLS - SMOOTHIE":"Fusion Smoothie Bowls",
 "BOWLS - WAFFLE":"Waffle Bowls","BOWLS - OATMEAL":"Oatmeal Bowls","BITES FOOD & BAKERY":"Bites, Food & Bakery",
 "BLENDED COFFEE":"Blended Coffee","OVER ICE BEVERAGES":"Over Ice Beverages",
 "CLOUD WHIP TOPPED OVER ICE BEVERAGES":"Cloud Whip Topped Over Ice Beverages","FRESH JUICES & SHOTS":"Fresh Juices & Shots",
 "TOPPINGS":"Toppings","BOOSTS":"Boosts","LIQUID BASES":"Liquid Bases","FROZEN INCLUSIONS":"Frozen Inclusions",
 "Grab 'n Go":"Grab 'n Go","Side Dip Cups":"Side Dip Cups","Pumpkin LTO":"Pumpkin (limited time)",
 "Monthly Mystery":"Monthly Mystery","Melts":"Melts"}
COMPONENT_SECTIONS = {"Toppings","Boosts","Liquid Bases","Frozen Inclusions","Side Dip Cups"}
COMPONENT_NAMES = {"Blueberry Dipper, Serving","Ranch Dressing, Serving"}
NUMS = ['fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g','caffeine_mg']
NUMRE = re.compile(r'^\d+(\.\d+)?$')

def lines(path):
    page = None
    for raw in open(path, encoding='utf-8'):
        raw = raw.rstrip('\n')
        if not raw: continue
        if raw.startswith('PAGE '): page = int(raw[5:]); continue
        y, rest = raw.split('|', 1)
        segs = []
        for s in rest.split(' # '):
            x, t = s.split(':', 1)
            segs.append((int(x), t))
        yield page, float(y), segs

def classify(segs):
    name, cal, nums = None, None, []
    for x, t in segs:
        if x < 100 and not NUMRE.match(t): name = t
        elif 215 <= x < 245 and NUMRE.match(t): cal = t
        elif 250 <= x < 280: pass  # allergen text
        elif x >= 845 and NUMRE.match(t): nums.append((x, t))
        elif x >= 100 and t == 'Menu Item': return 'skip', None, None, None
    return 'line', name, cal, nums

def parse(path):
    groups, cur, orphan, section = [], None, None, None
    for page, y, segs in lines(path):
        kind, name, cal, nums = classify(segs)
        if kind == 'skip': continue
        has_vals = cal is not None or nums
        if name and not has_vals and name in SECTIONS:
            section = SECTIONS[name]; cur = None; continue
        if name:
            # continuation of a wrapped name (size word / 'Milk') just below the current group
            if not has_vals and cur and cur['page'] == page and cur['y'] - y <= 14 and cur['vals_seen'] and cur['open']:
                cur['name'] += ' ' + name; cur['open'] = False; continue
            cur = {'page': page, 'y': y, 'section': section, 'name': name, 'cal': cal, 'nums': list(nums),
                   'vals_seen': bool(has_vals), 'open': name.rstrip().endswith((',', '2', '%')) or not has_vals}
            if orphan and orphan['page'] == page and abs(orphan['y'] - y) <= 14 and len(cur['nums']) < 10:
                cur['cal'] = cur['cal'] or orphan['cal']; cur['nums'] += orphan['nums']; cur['vals_seen'] = True
                cur['open'] = name.rstrip().endswith(',')
            orphan = None
            groups.append(cur); continue
        # values-only line
        if cur and cur['page'] == page and abs(cur['y'] - y) <= 14 and (not cur['vals_seen'] or len(cur['nums']) < 10):
            if cal: cur['cal'] = cal
            cur['nums'] += nums; cur['vals_seen'] = True
        else:
            orphan = {'page': page, 'y': y, 'cal': cal, 'nums': list(nums)}
    return groups

def tidy(n):
    n = re.sub(r'\s+', ' ', n).strip()
    n = n.replace('2 % Milk', '2% Milk').replace(' ,', ',').replace('​', '')
    n = re.sub(r'Medium 2% Milk', 'Medium, 2% Milk', n)
    n = re.sub(r'Large 2% Milk', 'Large, 2% Milk', n)
    n = re.sub(r'Large 2 %$', 'Large, 2% Milk', n)
    n = n.replace('Large,, ', 'Large, ').replace('Small,, ', 'Small, ').replace('Medium,, ', 'Medium, ')
    return n

def main(src, out):
    rows, seen = [], {}
    for g in parse(src):
        name = tidy(g['name'])
        nums = [t for x, t in sorted(g['nums'])]
        if g['cal'] is None or len(nums) != 10:
            sys.exit(f'bad row: {name} cal={g["cal"]} nums={nums}')
        vals = [g['cal']] + nums
        if name in seen:
            if seen[name] != vals: sys.exit(f'repeat differs: {name} {seen[name]} {vals}')
            continue
        seen[name] = vals
        sec = g['section']
        kind = 'component' if sec in COMPONENT_SECTIONS or name in COMPONENT_NAMES else 'item'
        serving = '8 fl oz' if sec == 'Liquid Bases' else ''
        if serving: name = name.replace(', 8 fl oz', '')
        caf = vals[-1]
        note = f'caffeine {caf} mg' if caf not in ('0',) else ''
        d = dict(section=sec, name=name, serving=serving, serving_g='', kind=kind, used_in='', note=note,
                 cal=vals[0], cal_from_fat='', **dict(zip(NUMS[:-1], vals[1:-1])))
        rows.append(d)
    head = ['section','name','serving','serving_g','kind','used_in','note','cal','cal_from_fat'] + NUMS[:-1]
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind']=='item' for r in rows), 'items')

if __name__ == '__main__': main(*sys.argv[1:])
