"""Hardee's: parse the saved text of hardees.com/nutritional-info (8 tables, same layout as Carl's Jr.) into the build CSV.
Rows are name|serving size|calories..protein (allergen column dropped). Beverage serving numbers are fluid ounces."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','fiber_g','sugar_g','protein_g']
SIZE = re.compile(r'(.*) - ((?:Single|Double|Kids|Small|Medium|Large)\b.*)$')
def cell(v): v = v.strip(); return '' if v == '-' else v
def main(raw, out):
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    sec = None; n = 0
    for l in open(raw).read().split('\n'):
        if l.startswith('# '):
            sec = l[2:].split(':')[0].title().replace('^Tm', '^TM').replace('(Includes Fries)', '(includes fries)'); continue
        p = l.split('|'); name = p[0]; note = ''
        if name.endswith('**'): name = name[:-2]; note = 'includes fries, not the drink (page footnote)'
        serving, sg = '1 item', cell(p[1])
        if sec == 'Beverages' and sg: serving, sg = f'{sg} oz', ''
        m = SIZE.match(name)
        if m: name, serving = m[1], m[2]
        m = re.match(r'(.*) \((\d[\d.]* (?:fl\. )?oz)\)$', name)
        if m and serving == '1 item': name, serving = m[1], m[2]
        w.writerow([sec, name, serving, sg, 'item', '', note] + [cell(c) for c in p[2:]]); n += 1
    print(n, 'rows')
if __name__ == '__main__': main(*sys.argv[1:])
