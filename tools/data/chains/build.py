"""Turn a chain's CSV component table + a small meta JSON into the chain JSON file.
CSV header line names the nutrient columns. Values stay as printed (strings like "<1" kept).
Numbers are official (copied from the chain) unless flagged: meta "estimate": true flags the whole file, a CSV column
"estimate" (1 or empty) flags single rows. Anything flagged needs meta "estimate_method" saying how it was worked out."""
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
    comps, seen = [], {}
    for r in body:
        r = r + [''] * (len(head) - len(r))
        d = dict(zip(head, r))
        key = (d['section'], d['name'], d['serving'])
        META = ('section','name','serving','serving_g','kind','used_in','note','estimate')
        nut = {k: val(d[k]) for k in head if k not in META}
        if key in seen:
            # Same row listed again: identical values -> merge where it's used; different values -> keep it, flagged.
            prev = seen[key]
            if prev['nutrients'] == nut:
                u = d.get('used_in', '').strip()
                if u and u not in (prev.get('used_in') or '').split('; '):
                    prev['used_in'] = (prev['used_in'] + '; ' + u) if prev.get('used_in') else u
                continue
            d['note'] = '; '.join(x for x in (d.get('note', ''), 'listed again in the source with different values') if x)
        comps.append({'section': d['section'], 'name': d['name'], 'kind': d.get('kind') or meta.get('default_kind','component'),
                      'serving': d['serving'] or None, 'nutrients': nut})
        for k in ('serving_g','used_in','note'):
            if d.get(k): comps[-1][k] = val(d[k])
        seen.setdefault(key, comps[-1])
        flag = d.get('estimate', '').strip()
        if flag not in ('', '0', '1'): sys.exit('%s: estimate must be 1, 0 or empty, not %r' % (csv_path, flag))
        if flag == '1' or meta.get('estimate'): comps[-1]['estimate'] = True
    if not isinstance(meta.get('estimate', False), bool): sys.exit('%s: "estimate" must be true or false' % meta_path)
    if any(c.get('estimate') for c in comps) and not str(meta.get('estimate_method', '')).strip():
        sys.exit('%s: estimated values need "estimate_method"' % meta_path)
    meta['rows'] = comps
    meta['counts'] = {'items': sum(1 for c in comps if c['kind']=='item'), 'components': sum(1 for c in comps if c['kind']=='component')}
    json.dump(meta, open(out_path,'w'), indent=1, ensure_ascii=False)
    print(out_path, meta['counts'])
if __name__ == '__main__': main(*sys.argv[1:])
