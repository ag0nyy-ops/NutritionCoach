"""IHOP: raw/ihop.txt -> csv/ihop.csv. raw is the interactive nutrition menu embedded at ihop.com/en/nutrition/calculator
(Nutritionix data file), in nix.py's format. Every value is the menu's own computed default build ('~'), shown to 1 decimal.
'# Modifier: <group>' sections (renamed 'Drinks: ' for drink groups, kept as items, else 'Choices: ', components) are the menu's visible choice groups (eggs, meats, breads, drinks by size, syrups...): each
row is the modifier at the portion that group uses, so the grams are the serving. Rows repeating an earlier name and
values are dropped. Then nix.py does the rest (label rounding, sizes, components)."""
import os, re, sys, tempfile
sys.path.insert(0, os.path.dirname(__file__))
import nix
DRINKS = r'Fountain Drinks|Fruit Juices|Hot Chocolate|Lemonade|Milk$|Splashers|Tea$|Coffee|Beverage Choice'
def main(src, out):
    lines, seen, sec = [], set(), ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('# '):
            sec = line
            g = line[len('# Modifier: '):] if line.startswith('# Modifier: ') else None
            if g is not None: line = ('# Drinks: ' if re.match(DRINKS, g) else '# Choices: ') + g
            lines.append(line); continue
        c = line.split('|')
        if sec.startswith('# Modifier:'):
            c[0] = re.sub(r' \((?:[^()]|\([^()]*\))* portion\)$', '', c[0])
            g = float(c[2] or 0)
            if g: c[1] = f'{round(g)} g'
        key = (c[0].lower(), tuple(c[3:]))
        if key in seen: continue
        seen.add(key); lines.append('|'.join(c))
    # drop section headers left with no rows
    keep = [l for i, l in enumerate(lines) if not (l.startswith('# ') and (i + 1 == len(lines) or lines[i + 1].startswith('# ')))]
    with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as f:
        f.write('\n'.join(keep) + '\n'); tmp = f.name
    nix.main(tmp, out, r'^Choices|^Sides$|Syrup Caddy', '1')
    os.unlink(tmp)
if __name__ == '__main__': main(*sys.argv[1:])
