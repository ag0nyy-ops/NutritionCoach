"""Texas Roadhouse US: raw/texasroadhouse.txt -> csv/texasroadhouse.csv. raw is the official Interactive Nutrition Menu
(nutritionix.com/texas-roadhouse/menu/premium, linked as 'Nutrition & Allergens' from the texasroadhouse.com footer;
last updated 12/17/2026) copied table row by row: '# Section' lines, then
'name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'. Entrées are shown without sides;
sauces, smothers, toppings, dressings and sides are their own rows (components)."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
# section -> (name suffix or '', used_in)
COMP = {
    'Just for Starters - Dipping Sauces (2 oz)': ('wing dip', 'dipping sauce for Boneless Buffalo Wings'),
    'Just for Starters - Sauces (3 oz) & Toppings (6 oz)': ('appetizer', 'sauce (3 oz) or topping (6 oz) for Cactus Blossom, Cheese Fries, Fried Pickles or Rattlesnake Bites'),
    'Just for Starters - Combo Appetizer Options': ('combo appetizer pick', 'Combo Appetizer: choose 3'),
    'Just for Starters - Combo Appetizer Sauces (3 oz)': ('combo appetizer sauce', 'sauce for the Combo Appetizer'),
    'Salads - Made-from-Scratch Dressings (3 oz)': ('entrée salad', 'dressing for an entrée salad'),
    'Salads - Add Toppings': ('salad topping', 'salad add-on'),
    'Hand-Cut Steaks - Filet Medallions Sauces (4 oz)': ('Filet Medallions', 'sauce for Filet Medallions'),
    'Hand-Cut Steaks - Prime Rib Options (2 oz)': ('Prime Rib', 'side for Prime Rib'),
    'Smother Options for Steaks Less Than 11 oz.': ('smother, steak under 11 oz', 'smother for a steak under 11 oz'),
    'Smother Options for Steaks 11 oz. & Larger': ('smother, steak 11 oz+', 'smother for a steak of 11 oz or more'),
    'Chicken Specialties - Dipping Sauces (2 oz)': ('Chicken Critters dip', 'dipping sauce for Chicken Critters'),
    'Country Fried Chicken & Sirloin - Gravy Options (6 oz)': ('country fried gravy', 'gravy for Country Fried Chicken or Sirloin'),
    'Smother Options for Chicken Specialties & Single Pork Chop': ('smother, chicken or single chop', 'smother for chicken specialties or a single pork chop'),
    'Smother Options for Double Pork Chop': ('smother, double chop', 'smother for the double pork chop'),
    'Smother Options for Country Fried Chicken & Country Fried Sirloin': ('smother, country fried', 'smother for Country Fried Chicken or Sirloin'),
    'Dockside Favorites - Creole Mustard Sauce (3 oz) & Tartar Sauce (2 oz)': ('', 'sauce for Dockside Favorites'),
    'Kids & Ranger Meals - Toppings': ('kids topping', 'topping for a kids meal'),
    'Kids & Ranger Meals - Legendary Sides': ('kids side', 'side for a kids meal'),
    'Burgers - Add Bacon': ('', 'add-on for a burger'),
    'Legendary Sides & Extras': ('', 'side choice for an entrée'),
    'Legendary Sides - Baked Potato Toppings': ('baked potato topping', 'topping for a baked potato'),
    'Legendary Sides - House Salad Made-from-Scratch Dressings (2 oz)': ('side salad', 'dressing for a side salad'),
    'Legendary Sides - Mac and Cheese Toppings': ('mac topping', 'topping for mac and cheese'),
    'Legendary Sides - Mashed Potato Toppings': ('mashed potato topping', 'topping for mashed potatoes'),
    'Legendary Sides - Steak Fries Toppings': ('steak fries topping', 'topping for steak fries'),
    'Legendary Sides - Sweet Potato Toppings': ('sweet potato topping', 'topping for a sweet potato'),
    'Soups & Chilis - Add Saltine Crackers': ('', 'cup of soup or chili comes with 1 packet, a bowl with 2'),
    'Sidekicks': ('', 'add to any entrée'),
    'Margarita Kickers': ('', 'add to a margarita'),
    'Signature Cocktails - Kicker': ('', 'add to a signature cocktail'),
}
SIZE = re.compile(r'^(.*?) - (\d+ oz\.?(?: Thick Cut| Traditional Cut)?|Bowl|Cup|Full Slab|Half Slab|\d Piece|Regular|Small|Double Chop|Single Chop)$')
DRINK = {'Kids Beverages', 'Soft Drinks', 'Flavored Lemonades', 'Iced Tea', 'Other Beverages', 'Margaritas', 'Signature Cocktails', 'Wine'}
def main(src, out):
    rows, sec, seen = [], None, set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '): sec = line[2:]; continue
        c = line.split('|'); assert len(c) == 12, line
        name, v = c[0], c[1:]
        note, serving = '', '1 order'
        if '(in selected stores only)' in name:
            name = name.replace(' (in selected stores only)', ''); note = 'in selected stores only'
        m = SIZE.match(name)
        if m: name, serving = m.group(1), m.group(2).rstrip('.').replace('oz.', 'oz')
        m = re.match(r'^(.*?) \((\d+) oz\)$', name)
        if m: name, serving = m.group(1), m.group(2) + ' oz'
        m = re.search(r'\((\d+) oz\)', sec) if sec in COMP else None
        if m: serving = m.group(1) + ' oz'
        if sec == 'Just for Starters - Sauces (3 oz) & Toppings (6 oz)': serving = '6 oz' if 'Chili' in name else '3 oz'
        if sec.startswith('Dockside Favorites - '): serving = '3 oz' if 'Creole' in name else '2 oz'
        if sec.startswith('Soups & Chilis'): serving = '1 packet'
        if sec in DRINK and serving == '1 order': serving = '1 drink'
        if sec in COMP:
            kind, (suf, used) = 'component', COMP[sec]
            if suf: name = f'{name} ({suf})'
        else:
            kind, used = 'item', ''
            if sec.startswith('Kids') and not re.match(r"Kid|Jr\.|Ranger|Lil'", name): name += ' (kids)'
        key = (name, serving, tuple(v))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
