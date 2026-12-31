"""TGI Fridays US: raw/tgifridays.txt -> csv/tgifridays.csv. raw is Fridays' Nutrition and Allergen Information PDF
'as of 07.26.2026v1' (TGI_Fridays_SYSTEM_ANI_Document_Fall_2026_Rollout_Sent_07_27_2026.pdf), linked as 'Nutrition &
Allergen Information' from tgifridays.com/nutritional-information, read row by row:
'name|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein' (this guide has no calories-from-fat column). Allergen
check marks, the legend and repeated column headers were left out of raw. '--' (not available) is left blank.
Wing sauces are printed once per wing count (combo, 8, 12, 16 pieces); each is kept with its wing count."""
import csv, re, sys
NUT = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SAUCES = {'Al Pastor and Garnish', 'Al Pastor', 'Apple Butter BBQ', 'Championship BBQ', 'Dragon-Glaze', "Frank's RedHot Buffalo",
          'Garlic Parmesan', 'Nashville Hot', 'Whiskey-Glaze', "Mike's Hot Honey"}
def clean(s):
    return re.sub(r'\s+', ' ', s.replace('(R)', '').replace('^TM', '').replace('{e9}', 'é')).strip()
def main(src, out):
    rows, seen, sec, sub = [], set(), None, None
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if l.startswith('## '): continue
        if l.startswith('# '):
            h, fs = l[2:].rsplit(' @', 1); h = clean(h); fs = float(fs)
            if fs >= 7.0 and not h.startswith('NUTRITION AND'):
                if h.startswith(('UPGRADE YOUR PROTEIN', 'SIDES', 'PREMIUM SIDES', 'Choose')) and sec in ('SALADS & BOWLS', 'MAINS', 'HOT OFF THE GRILL', '3 FOR ALL'):
                    sub = h
                else: sec, sub = h, None
            elif fs < 7.0: sub = h
            continue
        c = l.split('|'); assert len(c) == 11, l
        name, v = clean(c[0]), ['' if x.strip() in ('--', '') else x.strip() for x in c[1:]]
        S = (sec or '').split(' Listed')[0].split(' Add Sauce')[0].split(' Each Pick')[0]
        kind, used, note, serving = 'item', '', '', None
        if S == 'APPETIZERS' and sub and sub.startswith(('Wing Sauce', 'Sauce for')) and name not in SAUCES: sub = None
        if sub and sub.startswith('Side of Seasoned') and not name.startswith(('Side - ', 'Sub - ')): sub = None
        if sub == 'Sliders' and not name.startswith(('Cheeseburger with', 'Crispy Fish with', "Mike's Hot Honey Chicken with", 'Whisky-Glazed with')): sub = None
        if name in SAUCES and sub and ('Sauce' in sub):
            pcs = {'Wing Sauce for Classic Fridays Combo': 'combo wings', 'Sauce for Boneless 16 PC Wings': '16 boneless wings',
                   'Sauce for 8 PC Wings': '8 wings', 'Sauce for 12 PC Wings': '12 wings', 'Sauce for 16 PC Wings': '16 wings'}[sub]
            kind, used, serving = 'component', 'wing sauce', f'for {pcs}'
            name = name.replace(' and Garnish', '') + ' wing sauce'
        m = re.match(r'^(.*?) \((\d+(?:\.\d+)?) fl\.\)(.*)$', name)
        if m: name, serving = (m.group(1) + m.group(3)).strip(), f'{m.group(2)} fl oz'
        m = re.match(r'^(.*?) \((Bottle|Split)\)( \(750 ml\.\))?$', name)
        if m: name, serving = m.group(1), m.group(2).lower()
        if sub and sub.startswith('Fountain Drinks'): serving = '12 fl oz'
        if sub and sub.startswith('Red Bull Cans'): serving = '8.4 fl oz can'
        if re.fullmatch(r'\d ct', name):
            base = re.sub(r'^Crispy Chicken Fingers (with )?', '', sub)
            name, serving = f'Crispy Chicken Fingers with {base}', f'{name[0]} fingers'
        if sub and sub.startswith(('Side of Seasoned Fries', 'Customize', 'ADD-ON A PROTEIN', 'UPGRADE YOUR PROTEIN', 'Dressings and Celery', 'DRESSINGS')):
            kind = 'component'
            used = ('dressing (1.25 fl oz)' if sub.startswith('DRESSINGS') else 'wing dressing or celery' if sub.startswith('Dressings and')
                    else 'protein add-on' if 'PROTEIN' in sub else 'burger side, swap or add-on')
            name = re.sub(r'^(Side|Sub) - ', '', name)
        if S.startswith('Fridays Feast'): kind, used = 'component', 'Fridays Feast pick (each listed without sides)'
        if name == 'Ranch Dressing' and sub and 'Table-Tizer' in sub: kind, used = 'component', 'dressing for the Table-Tizer'
        if sub and 'Each Option Listed Separately' in sub: note = sub.replace(' Each Option Listed Separately', '') + ' option'
        if sub == 'Sliders': name = re.sub(r' with side of', ' Sliders with side of', name, count=1)
        if S == "KID'S MENU" and sub and not name.startswith("Kid's"): name = "Kid's " + name
        if S == '3 FOR ALL':
            note = '3 for All pick'
            if (name, tuple(v)) in seen: continue
        if (name, serving, tuple(v)) in seen: continue
        seen.add((name, tuple(v))); seen.add((name, serving, tuple(v)))
        secname = {'POWER POURS': 'Power Pours', 'DRINKS NON-ALCOHOLIC': 'Drinks', "KID'S MENU": "Kids' Menu", '3 FOR ALL': '3 for All',
                   'BURGERS & SANDWICHES': 'Burgers & Sandwiches', 'Fridays Feast': 'Fridays Feast', 'HOT OFF THE GRILL': 'Hot Off the Grill',
                   'SALADS & BOWLS': 'Salads & Bowls', 'CHICKEN WINGS': 'Chicken Wings'}.get(S, S.title())
        if sub in ('Draft', 'Bottles & Cans', 'Seltzers & Cider', 'Wines'): secname = sub if sub != 'Draft' else 'Draft Beer'
        if sub in ('SIDES', 'PREMIUM SIDES'): secname = sub.title()
        rows.append(dict(section=secname, name=name, serving=serving or '1 serving', kind=kind, used_in=used, note=note,
                         cal_from_fat='', **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note', 'cal', 'cal_from_fat'] + NUT[1:]
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
