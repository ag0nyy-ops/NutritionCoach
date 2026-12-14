"""Firehouse Subs: parse the 4 saved text parts of the Nutritionix premium table into the build CSV."""
import csv, re, sys
COLS = ['cal','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','added_sugar_g','protein_g']
SUBS = {'Hot Specialty Subs','Single Meat Subs','Cold Subs'}
SIZE = re.compile(r'^(.*?) - (Large|Medium|Small)( \*contains gluten)?$')
PART = re.compile(r'^(Large|Medium|Small) Sub (Bread|Cheese|Meats|Toppings|Condiments|Add-On Toppings)$')
BEV = re.compile(r'^(\d+) oz Beverages$')
NOTES = {'Sides & Chips': 'Although these products do not contain tree nuts or peanuts',
         'Boxed Lunches': 'Boxed Lunch nutrition facts'}
def main(out, *parts):
    text = '\n'.join(open(p).read() for p in parts)
    rows, sec, secnote, seen = [], None, '', set()
    for line in text.split('\n'):
        if '|' not in line:
            sec, secnote = line, ''
            for s, start in NOTES.items():
                if line.startswith(s) and start in line:
                    sec, secnote = s, line[len(s):]
            continue
        f = line.split('|'); name, vals = f[0], [v.replace(',', '') for v in f[1:]]
        assert len(vals) == 11, line
        note, serving, kind, section, used_in = '', '1 serving', 'item', sec, ''
        m = PART.match(sec); b = BEV.match(sec)
        if sec in SUBS:
            mm = SIZE.match(name); assert mm, name
            name, serving = mm.group(1), mm.group(2) + ' sub'
            if mm.group(3): note = 'printed as "' + mm.group(2) + ' *contains gluten"'
        elif m:
            kind, section, serving = 'component', 'Sub ' + m.group(2), 'portion on a ' + m.group(1) + ' sub'
            used_in = m.group(1) + ' subs'
            if m.group(1) == 'Small' and m.group(2) == 'Bread':
                note = 'listed under Small Sub Bread with this name as printed'
        elif b:
            section, serving = 'Fountain Drinks', b.group(1) + ' fl oz cup'
        elif sec == 'Kids Beverages':
            serving = "1 kid's drink"
        elif sec == 'Soups':
            mm = re.match(r'^(.*), (\d+) oz$', name); assert mm, name
            name, serving = mm.group(1), mm.group(2) + ' oz'
        elif sec in ('Salad Add-On Toppings', 'Salad Dressings'):
            kind, used_in = 'component', 'Chopped Salads'
            serving = 'portion on a salad' if sec == 'Salad Add-On Toppings' else '1 serving'
        elif sec == 'Sides & Chips':
            mm = SIZE.match(name)
            if mm: name, serving = mm.group(1), mm.group(2)
        if secnote and sec == 'Boxed Lunches': note = (note + '; ' if note else '') + 'section note: ' + secnote.strip()
        key = (section, name, serving); assert key not in seen, key; seen.add(key)
        rows.append([section, name, serving, '', kind, used_in, note] + vals)
    # a plain "Fries"/"Cajun Fries" row next to a "- Large" row is the regular size
    larges = {(r[0], r[1]) for r in rows if r[2] == 'Large'}
    for r in rows:
        if r[0] == 'Sides & Chips' and r[2] == '1 serving' and (r[0], r[1]) in larges: r[2] = 'Regular'
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows)
    print(len(rows), sum(r[4]=='item' for r in rows), sum(r[4]=='component' for r in rows))
if __name__ == '__main__': main(*sys.argv[1:])
