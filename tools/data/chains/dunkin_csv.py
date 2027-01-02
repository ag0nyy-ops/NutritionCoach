"""Read Dunkin's official US Nutrition Guide PDF and write csv/dunkin.csv for build.py.

usage: python dunkin_csv.py <guide.pdf> <out.csv>      (needs PyMuPDF: pip install pymupdf)

The guide is a set of tables with the same 15 nutrient columns. Each row is one product in one size.
Product names wrap onto a second or third line under the row, so rows are rebuilt from word positions:
numbers are matched to columns by x position, the size cell sits between the name and the first number,
and any name-only line just under a row is that row's name continuing.
Values are kept as printed; thousands commas are dropped ('1,260' -> 1260).
"""
import csv, re, sys
import pymupdf

COLS = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g',
        'added_sugar_g', 'protein_g', 'vit_d_mcg', 'potassium_mg', 'calcium_mg', 'iron_mg']
NUM = re.compile(r'^<?\d[\d,]*(\.\d+)?$')
TOL = 3.6          # words whose vertical centres are this close share a line
CONT_GAP = 15.0    # a name-only line this close under a row continues that row's name
GROUPS = ('Limited Time Products', 'Permanent Products')


def lines_of(words):
    """Cluster words into lines by vertical centre; returns [(yc, [(x0, x1, text), ...])] top to bottom."""
    ws = sorted(((w[1] + w[3]) / 2, w[0], w[2], w[4]) for w in words)
    out = []
    for yc, x0, x1, t in ws:
        if out and abs(out[-1][0] - yc) <= TOL:
            out[-1][1].append((x0, x1, t))
            n = len(out[-1][1])
            out[-1][0] = (out[-1][0] * (n - 1) + yc) / n
        else:
            out.append([yc, [(x0, x1, t)]])
    for o in out:
        o[1].sort()
    return out


def clean(s):
    return re.sub(r'\s+', ' ', s).strip()


def parse_page(page, group):
    words = page.get_text('words')
    heads = sorted((w[1], w[0]) for w in words if w[4] == 'Serving')          # (y, x) of every table header
    lines = lines_of(words)
    rows, title_parts, cur_title, last = [], [], '', None
    for yc, toks in lines:
        text = clean(' '.join(t for _, _, t in toks))
        if text in GROUPS:
            group = text
            continue
        above = [h for h in heads if h[0] <= yc + 40]                         # header words are staggered tall
        size_x = above[-1][1] if above else 185.0
        right = [t for t in toks if t[0] >= size_x + 40 and NUM.match(t[2])]
        if len(right) >= 11:                                                  # a data row
            first_num_x = right[0][0]
            name = clean(' '.join(t for x0, x1, t in toks if x0 < size_x - 12))
            size = clean(' '.join(t for x0, x1, t in toks if size_x - 12 <= x0 < first_num_x - 3))
            vals = [t[2].replace(',', '') for t in right]
            xs = [t[0] for t in right]
            rows.append({'section': cur_title, 'name': name, 'serving': size, 'vals': vals, 'xs': xs, 'y': yc,
                         'group': group, 'cont': []})
            last = rows[-1]
            continue
        name_only = [t for t in toks if t[0] < size_x - 12]
        has_header = any(t[2] in ('Serving', 'Calories', 'Size') for t in toks)
        if has_header:
            title_parts = []
            cur_title = ''
        if last is not None and not has_header and yc - last['y'] <= CONT_GAP and len(name_only) == len(toks):
            last['cont'].append(clean(' '.join(t for _, _, t in name_only)))
            last['y'] = yc
            continue
        if name_only and not has_header:
            # table title or note, only keep it as a title when it sits in or just above the header band
            if heads and any(abs(h[0] - yc) <= 60 for h in heads):
                title_parts.append(clean(' '.join(t for _, _, t in name_only)))
                cur_title = clean(' '.join(title_parts))
            last = None
        elif has_header and name_only:
            title_parts.append(clean(' '.join(t for _, _, t in name_only)))
            cur_title = clean(' '.join(title_parts))
    return rows, group


def main(pdf, out):
    doc = pymupdf.open(pdf)
    allrows, group = [], ''
    for pn, page in enumerate(doc, 1):
        rows, group = parse_page(page, group)
        for r in rows:
            r['page'] = pn
        allrows += rows
    # column anchors per page from the full rows, so rows with a blank cell still land in the right column
    per_page = {}
    for r in allrows:
        if len(r['vals']) == len(COLS):
            per_page.setdefault(r['page'], []).append(r['xs'])
    anchors = {p: [sorted(c)[len(c) // 2] for c in zip(*xs)] for p, xs in per_page.items()}
    skipped, seen = [], set()
    with open(out, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f)
        w.writerow(['section', 'name', 'serving'] + COLS + ['kind', 'note'])
        for r in allrows:
            name = clean(' '.join([r['name']] + r['cont']))
            if len(r['vals']) == len(COLS):
                vals = r['vals']
            else:
                a = anchors.get(r['page'])
                if not a:
                    skipped.append((r['page'], name, r['vals']))
                    continue
                vals = [''] * len(COLS)
                for x, v in zip(r['xs'], r['vals']):
                    vals[min(range(len(a)), key=lambda i: abs(a[i] - x))] = v
            key = (r['section'], name, r['serving'], tuple(vals))
            if key in seen:    # the guide prints a few rows twice, same values both times
                continue
            seen.add(key)
            note = 'limited time product' if r['group'] == 'Limited Time Products' else ''
            w.writerow([r['section'], name, r['serving']] + vals + ['item', note])
    print(len(allrows), 'rows read;', len(skipped), 'skipped', skipped[:5])


if __name__ == '__main__':
    main(*sys.argv[1:])
