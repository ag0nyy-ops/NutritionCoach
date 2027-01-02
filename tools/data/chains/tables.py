"""Chains whose official guide is a plain table: raw/<chain>.txt -> csv/<chain>.csv. raw is the chain's own nutrition
PDF (read with pdftotext) copied row by row: a '## col,col,...' line naming the value columns, '# Section' lines, then
'name|value|...'. Wrapped names are joined and the g / mg unit printed after a number is dropped; values otherwise stay
as printed ('<1' kept, '--' left blank). '{n}' in a name is a printed calories-per-serving figure, moved to the note. Usage: tables.py raw.txt out.csv"""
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
    'cheesecake': ({'ADDITIONS': 'add-on', 'SALAD DRESSINGS & CONDIMENTS (Per Tbl.)': 'dressing or condiment, per tablespoon',
                    'SIDE DISHES': 'side', 'GLUTEN FREE SIDE DISHES': 'side', 'BREAKFAST ACCOMPANIMENTS': 'breakfast side',
                    'FACTORY CREATE AN OMELETTE': 'omelette part'},
                   {'GLUTEN FREE GLAMBURGERS®': 'gluten free'}),
    'seasons52': ({'ENTRÉE & SALAD ACCOMPANIMENTS': 'side or add-on', 'CATERING SALAD ADD-ONS (SERVES 4-6)': 'catering salad add-on'},
                  {'HAPPY HOUR SMALL PLATES': 'happy hour', 'HAPPY HOUR': 'happy hour', 'LUNCH FEATURES': 'lunch', 'KIDS': 'kids'}),
    'friendlys': ({'Sides': 'side', 'Breakfast Side Items': 'breakfast side'}, {'Senior Meals': 'senior', 'Kids Menu Items': 'kids'}),
    'krystal': ({'SIDES': 'side', 'BREAKFAST SIDES': 'breakfast side'}, {}),
    'logans': ({'dressings': 'salad dressing', 'sides': 'side', 'steak toppers': 'steak topper'}, {"kids' meals": 'kids'}),
    'schlotzskys': ({'Dressings': 'salad dressing', 'Sides': 'side', 'Buns Tortillas': 'bread'}, {'Catering': 'catering', "Kids' Menu": 'kids'}),
    'ljs': ({'ADD A PIECE': 'add a piece to a meal', 'SAUCES & CONDIMENTS': 'sauce or condiment', 'SIDES': 'side', 'A&W Sides': 'side'}, {}),
    'cinnabon': ({'Add Ons': 'add-on'}, {}),
    'auntieannes': ({'Dips': 'dip'}, {}),
    'mcalisters': ({**{n: 'soup garnish or cracker' for n in ('Soup Garnishes - Cup', 'Soup Crackers - Cup', 'Soup Garnishes - Bowl', 'Soup Bread & Crackers - Bowl')},
                    **{f'Sandwich {p}{h}': 'sandwich or spud part' for p in ('Bread', 'Cheeses', 'Condiments', 'Meats', 'Toppings') for h in ('', ' (Choose 2 Portion)')},
                    'Salad Dressings - 2 oz': 'salad dressing', 'Salad Dressings - 3 oz': 'salad dressing', 'Flavor Shots': 'drink flavor shot',
                    'For the Family - Add Ons': 'add-on'}, {}),
    'bahamabreeze': ({'Sides Choices for Handhelds': 'side for a handheld', 'Side Choices for Combos': 'side for a combo',
                      "Kid's Side & Beverage Choices": "kids meal side or drink"}, {"KID'S MENU": 'kids'}),
}
def title(s):
    if s.islower(): return s.title().replace("'S", "'s")
    if not (s.isupper()): return s
    return ' '.join(w.lower() if w in ('&', 'OF', 'AND', 'THE') else w if re.fullmatch(r'\([A-Z]{2,3}\)', w) else w.capitalize() for w in s.split()).replace('Gf ', 'GF ').replace('Ltos', 'Limited Time')
def main(src, out):
    comp, suffix = CHAINS[os.path.splitext(os.path.basename(src))[0]]
    rows, sec, cols, seen, names = [], None, None, set(), set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('## '): cols = line[3:].split(','); continue
        if line.startswith('# '): sec = line[2:]; continue
        c = line.split('|'); assert len(c) in (len(cols) + 1, len(cols) + 2), line
        printed = c[1].strip() if len(c) == len(cols) + 2 else ''          # raw rows with a serving column: name|serving|values
        name, v = c[0].strip(), dict(zip(cols, ('' if x in ('--', '-') else x for x in c[1 + bool(printed):])))
        servings = v.pop('servings', '1')
        if name.startswith('- '): name = '3 Egg Breakfast Plate: ' + name[2:]          # Krystal prints these as dash rows under that dish
        if sec in ('DRINKS', 'ICEES'): name = re.sub(r' (small|medium|large|roadie)$', r', \1', name, flags=re.I)
        serving = '1 fl oz' if sec and re.search(r'1 fl\. oz', sec, re.I) else '1 tbsp' if sec and 'Per Tbl' in sec else ('1 serving' if servings == '1' else f'1 of {servings} servings')
        cheese = name in ('American', 'Cheddar', 'Swiss', 'Pepper-Jack', 'Goat Cheese')  # burger cheese choices (Bahama Breeze)
        if printed: serving = re.sub(r'^(Regular \d+)$', r'\1 oz.', printed)          # the unit wraps to the next line
        kind, used, note = 'item', '', ''
        if re.match(r'(Toast|Egg|Jam and Jelly|Mix In) Choice ', name): kind, used = 'component', 'choice within a dish'
        m = re.match(r'^(.*?) \{(\S+)\}(.*)$', name)   # a shared dish: the guide also prints calories per serving
        if m: name, note = (m.group(1) + m.group(3)).strip(), f'{m.group(2)} calories per serving as printed; values are for the whole dish'
        if cheese and 'bahamabreeze' in src: kind, used, name = 'component', 'cheese choice for a burger', name + ('' if 'Cheese' in name else ' cheese')
        if sec in comp: kind, used = 'component', comp[sec]
        label = title(sec)
        if sec.startswith('GLUTEN FREE') and 'gluten' not in name.lower(): name += ' (gluten free)'
        key = (name.lower(), serving, tuple(v.values()))
        if key in seen: continue
        seen.add(key)
        if (name.lower(), serving) in names: name += f' ({suffix.get(sec) or label})'
        base, n = name, 2
        while (name.lower(), serving) in names: name = f'{base} #{n}'; n += 1   # printed more than once with different values
        names.add((name.lower(), serving))
        rows.append(dict(section=label, name=name, serving=serving, kind=kind, used_in=used, note=note, **v))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + [c for c in cols if c != 'servings']
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
