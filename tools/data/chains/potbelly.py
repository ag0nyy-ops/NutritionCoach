"""Potbelly: parse the saved Nutritionix premium table text into the build CSV."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
SAND = {'Sandwiches - Originals': (', Originals', 'Originals sandwich'),
        'Sandwiches - BIGS': (', BIGS', 'BIGS sandwich'),
        'Sandwiches - Skinnys': (', Skinny', 'Skinny sandwich')}
TOP = re.compile(r'^(Premium )?Toppings - (Originals & Wraps|BIGS|Skinnys|Salad|Kids)$')
ON = {'Originals & Wraps': ('portion on an Originals sandwich or wrap', 'Originals sandwiches and wraps'),
      'BIGS': ('portion on a BIGS sandwich', 'BIGS sandwiches'),
      'Skinnys': ('portion on a Skinny sandwich', 'Skinny sandwiches'),
      'Salad': ('portion on a full salad', 'Salads'),
      'Kids': ("portion on a kids' sandwich", "Kids' combos")}
def main(src, out):
    rows, sec, secnote, seen = [], None, '', set()
    for line in open(src).read().split('\n'):
        if line.startswith('## '):
            sec, _, secnote = line[3:].partition(' :: '); continue
        f = line.split('|'); name, vals = f[0], [v.replace(',', '') for v in f[1:]]
        assert len(vals) == 11, line
        note, serving, kind, section, used_in = '', '1 serving', 'item', sec, ''
        t = TOP.match(sec)
        if sec in SAND:
            suf, serving = SAND[sec]; assert name.endswith(suf), name
            name, section, note = name[:-len(suf)], 'Sandwiches', 'made on default bread'
        elif sec == 'Wraps':
            serving, note = 'wrap', 'made on the default wrap'
        elif sec == 'Sandwich - Bread':
            kind, section, used_in = 'component', 'Sandwich Bread', 'Sandwiches and wraps'
            if name == 'Bread - FLAT':
                name, serving = 'FLAT', 'flatbread'
            elif name.startswith('Bread - '):
                p = name[8:].split(', '); name = p[0]
                size = 'Skinny' if 'Skinny' in p else 'BIGS' if 'BIGS' in p else 'Originals'
                serving = size + (' thin-cut' if 'Thin-Cut' in p else '') + ' bread'
            else:
                serving = 'wrap'
        elif t:
            kind = 'component'; section = ('Premium Toppings - ' if t.group(1) else 'Toppings - ') + t.group(2)
            serving, used_in = ON[t.group(2)]
        elif sec == 'Extra Cheese':
            kind, used_in, serving = 'component', 'Sandwiches and salads', 'extra portion'
            name = name.replace(' - Extra', '')
        elif sec in ('Salads', 'Salads - Half Sizes'):
            section, note = 'Salads', 'with default dressing'
            if name.endswith(', Half'): name, serving = name[:-6], 'half salad'
            else: serving = 'full salad'
        elif sec in ('Salad Dressings', 'Salad Dressings - Half Sizes'):
            kind, section, used_in = 'component', 'Salad Dressings', 'Salads'
            serving = 'portion for a half salad' if 'Half' in sec else 'portion for a full salad'
        elif sec == 'Soups & Macs':
            m = re.match(r'^(.*), (Bowl|Cup)( \(at Select Locations\))?$', name); assert m, name
            name, serving = m.group(1), m.group(2).lower()
            if m.group(3): note = 'at select locations'
        elif sec in ('Mac - Extras', 'Soup - Extras'):
            kind, used_in, serving = 'component', 'Macs' if sec.startswith('Mac') else 'Soups', 'add-on portion'
        elif sec == 'Sides & Chips':
            serving = '1 bag' if any(k in name for k in ("Lay's", 'Utz', 'Zapp')) else '1 pickle' if 'Pickle' in name else '1 serving'
        elif sec == 'Kids':
            serving, note = "1 kids' combo", "half white Originals sandwich or cup of mac, with applesauce, a mini oatmeal chocolate chip cookie and a bottle of water"
        elif sec == 'Bread - Kids':
            kind, used_in = 'component', "Kids' combos"
            p = name[8:].split(', '); name = p[0]
            serving = "kids' sandwich bread" + (', thin-cut' if 'Thin-Cut' in p else '')
        elif sec == 'Sides - Kids':
            kind, used_in = 'component', "Kids' combos"
        elif sec == 'Beverages - Kids':
            serving = '1 bottle' if 'Water' in name else "1 kids' milk"
        elif sec in ('Shakes - Second Flavor Addition', 'Shakes - Extras'):
            kind, used_in, serving = 'component', 'Shakes', 'add-on portion'
            name = name.replace(' - Second Flavor', '')
        elif sec.startswith('Beverages - '):
            m = re.match(r'^Beverages - (\d+) fl oz (Fountain|Craft Refreshers)$', sec); assert m, sec
            section, serving = 'Fountain Drinks' if m.group(2) == 'Fountain' else 'Craft Refreshers', m.group(1) + ' fl oz cup'
            if m.group(2) != 'Fountain': note = 'selection varies by location'
        elif sec == 'Bottled Beverages':
            serving = '1 bottle'
        elif sec == 'Catering':
            assert name.endswith(', Catering Portion'), name
            name, serving = name[:-18], '1 catering portion'
        elif sec == 'Catering - Individual Lunch Box':
            assert name.endswith(', Individual Lunch Box'), name
            name, serving, note = name[:-22], '1 individual lunch box', 'sandwich only, as printed'
        key = (section, name, serving); assert key not in seen, key; seen.add(key)
        rows.append([section, name, serving, '', kind, used_in, note] + vals)
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows)
    print(len(rows), sum(r[4]=='item' for r in rows), sum(r[4]=='component' for r in rows))
if __name__ == '__main__': main(*sys.argv[1:])
