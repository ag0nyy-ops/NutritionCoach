"""Famous Dave's: chain CSV from raw/famousdaves.txt (pdftotext -enc UTF-8 -raw of the official nutrition guide, version 07.07.2020).
A row is a name and ten values; a name that wraps is joined from the lines above the values. Choice lists ("Served with your
choice of ...", the build-your-own burger) become components of the dish above them."""
import csv, re, sys

COLS = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
N = r'\d+(?:\.\d+)?'
ROW = re.compile(r'^(?:(.*?) )?((?:%s ){9}%s)$' % (N, N))
CHOICE = re.compile(r'^(Buffalo Sauce|Rich & Sassy|Devil’s Spit|Wilbur’s Revenge|Celery Sticks|[A-Za-z ]+ Dressing|'
                    r'Georgia Chopped Pork|Texas Beef Brisket|BBQ Pulled Chicken|Hand-Breaded Chicken|Grilled Chicken|'
                    r'Grilled Shrimp Skewers|Grilled Skirt Steak)$')
SECTIONS = {'SMOKIN’ Starters': 'Starters', 'SALADS & PASTA & POTATOES': 'Salads, Pasta & Potatoes', 'AWARD-WINNING RIBS': 'Ribs',
            'THE MEATS': 'The Meats', 'The FARMHOUSE': 'The Farmhouse', 'FAMOUS FEASTS': 'Famous Feasts',
            'BURGERS & SANDWICHES': 'Burgers & Sandwiches', 'SIDES': 'Sides', 'LUNCH / EARLY DINERS': 'Lunch & Early Diners',
            'LIL’ WILBUR MEALS': 'Kids', 'DESSERTS': 'Desserts', 'BEVERAGES': 'Beverages', 'SAUCE & DRESSINGS': 'Sauces & Dressings'}

def fix(s):
    return s.replace('®', '').replace('ﬁ', 'fi').replace('ﬂ', 'fl').replace('ﬀ', 'ff').strip(' .')

def main(src, out):
    rows, sec, buf, parent, choosing, build = [], None, [], '', False, ''
    for line in open(src, encoding='utf-8'):
        t = re.sub(r'\s+', ' ', line).strip()
        head = next((v for k, v in SECTIONS.items() if t == k or t.startswith(k + ' The ')), None)
        if head:
            sec, buf, choosing, build = head, [], False, ''
            continue
        if t.startswith(('Served with', 'Sauced with', 'Naked', 'Original-style', 'Memphis-style with')):
            choosing, buf = t.startswith('Served with'), []
            if not choosing: build = t.rstrip(':')
            continue
        if t.startswith('Choose your'):
            build, buf = t.rstrip(':'), []
            continue
        m = ROW.match(t)
        if not m:
            if re.match(r'^(\*See|\(|SAT|TRANS|FAT|CHOLEST|SODIUM|CARB|TOTAL|FIBER|SUG|PROTEIN|Version|Table|NUTRITION|It is|offerings|oﬀerings|If you)', t) \
                    or t in ('Meat Platters / Combos', 'St. Louis-Style Spareribs', 'Baby Back Ribs', 'Build Your Own Burger or Sandwich'):
                buf = []
                if t.endswith(('Spareribs', 'Ribs')): parent = t
            else:
                buf.append(t)
            continue
        name = m.group(1) or ''
        if not name or (buf and (name[0].islower() or buf[-1].endswith((' with', ' and', '(available at select')))):
            name = ' '.join(buf + [name])
        buf = []
        name = fix(name.split(':')[0]).replace(' (available at select locations)', '')
        if name in ('Cajun Chicken Sandwich',): build = ''
        if choosing and not CHOICE.match(name): choosing = False
        comp, used, note = choosing or name.startswith('Add '), '', ''
        if name.startswith('Add '): used = 'add-on'
        if choosing: used = 'choice with ' + parent
        elif build.startswith('Choose your'): comp, used = True, 'build your own: ' + build.replace('Choose your ', '')
        elif sec == 'Sauces & Dressings': comp, used = True, 'sauces and dressings'
        elif build and re.match(r'^(\d+ bones?$|Half Baby|Big Baby)', name):
            name = '%s, %s, %s' % (parent, re.sub(r' with.*|Sauced with ', '', build.replace('Sauced with ', '')), name)
        if not comp:
            parent = name if not re.search(r', (\d+ bones?|Half|Big)', name) else parent
            if sec in ('Salads, Pasta & Potatoes', 'Ribs', 'The Meats'): note = 'sides and corn bread muffin not included'
            if sec == 'Burgers & Sandwiches': note = 'sides not included'
        serving = re.search(r'\((\d[^)]*)\)$', name)
        rows.append([sec, name, serving.group(1) if serving else '1 serving', 'component' if comp else 'item', used, note] + m.group(2).split())
    # the same choice is printed with different amounts on different dishes: keep the dish name on those
    values = {}
    for r in rows: values.setdefault((r[0], r[1], r[2]), set()).add(tuple(r[6:]))
    for r in rows:
        if len(values[(r[0], r[1], r[2])]) > 1:
            r[1] = '%s (%s)' % (r[1], r[4].replace('choice with ', 'with ') if r[4] else 'on its own')
    with open(out, 'w', encoding='utf-8', newline='') as f:
        w = csv.writer(f); w.writerow(['section', 'name', 'serving', 'kind', 'used_in', 'note'] + COLS); w.writerows(rows)
    print(len(rows), 'rows')

if __name__ == '__main__': main(*sys.argv[1:])
