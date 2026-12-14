"""Noodles & Company: parse the saved line dump of the Oct 2026 nutrition PDF (NTR.1026) into the build CSV.
Each data line is 'y x:text x:text ...'; numbers are read in printed order (REG then SM per nutrient)."""
import csv, re, sys
COLS = ['cal','cal_from_fat','fat_g','sat_fat_g','trans_fat_g','chol_mg','sodium_mg','carb_g','net_carb_g','fiber_g','sugar_g','protein_g']
NUM = re.compile(r'^\d+(\.\d+)?$')
TWO = {'Culinary Classics','Chef-Curated with Protein','Mac & Cheese','Ramen'}
def main(src, out):
    rows, sec, seen = [], None, set()
    for line in open(src).read().split('\n'):
        if line.startswith('## page'): continue
        segs = re.findall(r'(\d+):(.*?)(?= \d+:|$)', line.split(' ', 1)[1]) if ' ' in line else []
        if not segs: continue
        first = segs[0][1]
        nums = []
        for x, t in segs[1:]:
            for tok in t.split():
                if NUM.match(tok): nums.append(tok)
        if not nums:
            if int(segs[0][0]) < 25 and first in TWO | {'Salad & Soup','Proteins','Sides','Desserts','Duo Bowls','Duo Sides','Duo Proteins','Kids Meals'}:
                sec = first
            continue
        if sec is None or first.isupper() or ':' in first: continue
        name, note = first, ''
        if name.endswith(' w'):
            name, note = name[:-2], "printed with a trailing 'w' mark after the name (the guide's legend symbols are images, so the mark's meaning is not confirmed)"
        if name.endswith('*'):
            name, note = name[:-1], 'meets Kids LiveWell criteria with organic lowfat milk (per the guide footnote)'
        if name.startswith('Rice Crispy (see'): name = 'Rice Crispy'
        name = name.replace('{e9}', 'é')
        kind, used_in, section = 'item', '', sec
        out_rows = []
        if sec in TWO and len(nums) == 24:
            out_rows = [('Regular bowl', nums[0::2]), ('Small bowl', nums[1::2])]
        elif sec in TWO and len(nums) == 12:
            out_rows = [('Regular bowl', nums)]; note = 'only one size printed'
        elif sec == 'Kids Meals':
            assert len(nums) == 11, line
            out_rows = [("kids' meal portion", nums[:1] + [''] + nums[1:])]
        else:
            assert len(nums) == 12, line
            serving = {'Salad & Soup': 'Regular', 'Proteins': 'portion added to a regular bowl', 'Sides': '1 side',
                       'Desserts': '1 serving', 'Duo Bowls': 'Duo half bowl (small)', 'Duo Sides': 'Duo side',
                       'Duo Proteins': 'portion added to a Duo half bowl'}[sec]
            out_rows = [(serving, nums)]
            if sec in ('Proteins', 'Duo Proteins'):
                kind, section, used_in = 'component', 'Add a Protein', 'Regular bowls' if sec == 'Proteins' else 'Duo bowls'
        for serving, vals in out_rows:
            assert len(vals) == 12, line
            key = (section, name, serving); assert key not in seen, key; seen.add(key)
            rows.append([section, name, serving, '', kind, used_in, note] + vals)
    w = csv.writer(open(out, 'w', newline=''))
    w.writerow(['section','name','serving','serving_g','kind','used_in','note'] + COLS)
    w.writerows(rows)
    print(len(rows), sum(r[4]=='item' for r in rows), sum(r[4]=='component' for r in rows))
if __name__ == '__main__': main(*sys.argv[1:])
