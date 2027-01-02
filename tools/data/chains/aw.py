"""A&W Restaurants (US): raw/aw.txt -> csv/aw.csv. raw is the interactive nutrition menu on awrestaurants.com/nutrition/
(Nutritionix data file menu-latest.json.gz for 'aw-restaurants', generated 2026-11-09), in nix.py's format, copied by the
categories the menu shows (its 'tags': Limited Time Offers ... Kid's, Dipping Sauces). Every value is the menu's own computed
default build ('~', shown to 1 decimal); the menu's settings say it uses FDA rounding, so nix.py rounds with US label rules.
Serving units read 'N Order' (the build's summed quantity); they become '1 order'. Kid's/Small/Regular/Large sizes are moved
into the serving, and drink sizes get their fluid ounces from the build weight (grams / 28.35). Items listed again under
Kid's are kept once (nix.py drops repeats)."""
import csv, os, re, sys, tempfile
sys.path.insert(0, os.path.dirname(__file__))
import nix
def main(src, out):
    lines = []
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if not line.startswith('# '):
            c = line.split('|'); c[1] = re.sub(r' Order$', ' order', c[1]); line = '|'.join(c)
        lines.append(line)
    with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as f:
        f.write('\n'.join(lines) + '\n'); tmp = f.name
    nix.main(tmp, out, r'Dipping Sauces')
    os.unlink(tmp)
    rows = list(csv.DictReader(open(out, encoding='utf-8')))
    head = list(rows[0].keys())
    for r in rows:
        m = re.match(r"(.*), (Kid's)$", r['name'])
        if m: r['name'], r['serving'] = m.group(1), "kid's"
        if r['section'] == 'Drinks' and r['serving'] in ("kid's", 'small', 'regular', 'large', 'Small', 'Regular', 'Large') and r['serving_g']:
            r['serving'] = f"{r['serving'].lower()} ({round(float(r['serving_g']) / 28.35)} oz)"
        if re.match(r'^(Regular|Large|Small|\d+ Piece|\d+ oz)$', r['serving']): r['serving'] = r['serving'].lower()
        if r['section'] == 'Dipping Sauces': r['used_in'] = 'dipping sauce for tenders, curds, onion rings or fries'
        r['name'] = r['name'].replace('(R)', '').strip()
    head.insert(head.index('kind') + 1, 'used_in') if 'used_in' not in head else None
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
