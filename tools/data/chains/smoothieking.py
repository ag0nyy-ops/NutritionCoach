"""Smoothie King: product pages' nutrition (per size) plus the site customizer's ingredient table.
Input raw/smoothieking.txt (compact dump of each product page's __NEXT_DATA__):
  D <ingredient titles joined by |>
  P <path>|title|category|allergens|footnote|ingredient indexes joined by '.'|ingredient text when it differs
    size,cal,fat,sat,chol,sodium,carbs,fiber,sugar,added_sugar,protein,caffeine   (one line per size)
  G <i>|<group name>|<slug>   C slug|title|kind|by_size|has_data   then 'a' (same at every size), 'n' (no by-size data)
    or '<size>' rows: cal,fat,sat,chol,sodium,carbs,fiber,sugar,added_sugar,protein,caffeine.   R slug = repeat."""
import csv, html, sys
SEC = {'be-well': 'Smoothies: Be Well', 'feel-energized': 'Smoothies: Feel Energized', 'fruit-classics': 'Smoothies: Fruit Classics',
       'get-fit': 'Smoothies: Get Fit', 'glp-1': 'Smoothies: GLP-1', 'kids': 'Smoothies: Kids', 'manage-weight': 'Smoothies: Manage Weight'}
COMP_SEC = {'0': 'Smoothie Extras', '1': 'Fruits & Veggies', '2': 'Smoothie Bowl Bases & Toppings', '3': 'Other Smoothie Ingredients',
            '4': 'Juice Blends', '5': 'Enhancers', '6': 'Bowl Customizations', '7': 'Food & Snack Parts'}
USED = {'0': 'smoothies', '1': 'smoothies', '3': 'smoothies', '4': 'smoothies', '5': 'smoothies', '2': 'bowls', '6': 'bowls'}
SKIP = {'egg-cloud-turkey-bacon', 'egg-cloud-turkey-sausage', 'egg-clouds-veggie'}  # same as the Food items (bacon row prints 81 g sat fat)
HEAD = ['section','name','serving','serving_g','kind','used_in','note','cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g',
        'chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
def rnd(v):
    if v == '': return ''
    f = float(v); r = round(f, 1)
    return str(int(r)) if r == int(r) else str(r)
def row(sec, name, serving, kind, used, note, v):  # v = cal,fat,sat,chol,sodium,carbs,fiber,sugar,added,protein,caffeine
    return [sec, name, serving, '', kind, used, note, v[0], '', v[1], v[2], '', v[3], v[4], v[5], v[6], v[7], v[9]]
def extras(added, caf):
    n = []
    if added not in ('', '0'): n.append(f'added sugars {added} g')
    if caf not in ('', '0'): n.append(f'caffeine {caf} mg')
    return n
def main(src, out):
    L = [l.rstrip('\n') for l in open(src, encoding='utf-8')]
    rows, i, dic = [], 0, []
    cur = None; group = None; comps = False
    for l in L:
        if l.startswith('D '): dic = l[2:].split('|'); continue
        if l.startswith('P '):
            path, title, cat, allerg, foot, idx, itext = l[2:].split('|')
            parts = path.split('/')
            if parts[0] == 'bowls': sec, serv = 'Smoothie Bowls', '1 bowl'
            elif parts[0] == 'food': sec, serv = 'Food', '1 item'
            elif parts[0] == 'grab-and-go': sec, serv = 'Snack Boxes', '1 box'
            else: sec, serv = SEC[parts[1]], None
            ing = itext or ', '.join(dic[int(x)] for x in idx.split('.') if x != '')
            cur = (sec, html.unescape(title), serv, ing.replace('–', '-'), foot); continue
        if l.startswith('G '):
            comps = True; g = l[2:].split('|'); group = g[0]; continue
        if l.startswith('C '):
            slug, title, kind, bys, has = l[2:].split('|'); cur = (slug, html.unescape(title).replace('–', '-'), has); continue
        if l.startswith('R ') or not l: continue
        if not comps:
            f = l.split(',')
            sec, title, serv, ing, foot = cur
            if serv is None: serv = f'{f[0]} fl oz'
            note = extras(f[9], f[11])
            if ing: note.append('ingredients: ' + ing)
            if foot: note.append(foot)
            rows.append(row(sec, title, serv, 'item', '', '; '.join(note), f[1:]))
        else:
            tag, vals = l.split(' ', 1)
            slug, title, has = cur
            if group == '8' or has == '0' or slug in SKIP or slug.startswith('nutrition-information'): continue
            v = vals.split(',')
            v = [rnd(x) for x in v]
            calonly = all(x == '' for x in v[1:])
            serv = {'a': '1 portion (same in every size)', 'n': '1 portion'}.get(tag, f'portion in a {tag} fl oz cup')
            note = extras(v[8], v[10])
            if tag in ('20', '32', '40'): note.append('site lists 20/32/40 fl oz cups for add-ins')
            if calonly: note.append('site gives calories only')
            rows.append(row(COMP_SEC[group], title, serv, 'component', USED.get(group, ''), '; '.join(note), v))
    w = csv.writer(open(out, 'w', newline='', encoding='utf-8'))
    w.writerow(HEAD); w.writerows(rows)
    print(len(rows), 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
