"""Turn a chain's CSV component table + a small meta JSON into the chain JSON file.
CSV header line names the nutrient columns. Values stay as printed (strings like "<1" kept)."""
import csv, json, sys, re
NUM = re.compile(r'^-?\d+(\.\d+)?$')
def val(v):
    v = v.strip()
    if v == '': return None
    return float(v) if '.' in v and NUM.match(v) else (int(v) if NUM.match(v) else v)
def main(meta_path, csv_path, out_path):
    meta = json.load(open(meta_path))
    rows = list(csv.reader(l for l in open(csv_path) if l.strip() and not l.startswith('#')))
    head, body = rows[0], rows[1:]
    comps, seen = [], set()
    for r in body:
        r = r + [''] * (len(head) - len(r))
        d = dict(zip(head, r))
        key = (d['section'], d['name'], d['serving'])
        if key in seen: continue
        seen.add(key)
        META = ('section','name','serving','serving_g','kind','used_in','note')
        nut = {k: val(d[k]) for k in head if k not in META}
        comps.append({'section': d['section'], 'name': d['name'], 'kind': d.get('kind') or meta.get('default_kind','component'),
                      'serving': d['serving'] or None, 'nutrients': nut})
        for k in ('serving_g','used_in','note'):
            if d.get(k): comps[-1][k] = val(d[k])
    meta['rows'] = comps
    meta['counts'] = {'items': sum(1 for c in comps if c['kind']=='item'), 'components': sum(1 for c in comps if c['kind']=='component')}
    json.dump(meta, open(out_path,'w'), indent=1, ensure_ascii=False)
    print(out_path, meta['counts'])
if __name__ == '__main__': main(*sys.argv[1:])
