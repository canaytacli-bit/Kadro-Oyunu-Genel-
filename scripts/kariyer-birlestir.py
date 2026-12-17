# Wikidata kulüp geçmişini İngilizce Vikipedi kariyer tablosuyla (data/careers.json) tamamlar.
# - Wikidata'da olmayan kulüp dönemleri eklenir (ör. son transferler).
# - Aynı kulüpteki dönemin yılları Vikipedi'ye göre düzeltilir.
# Girdi: data/players.json, data/careers.json, data/raw-extra.json(.gz)
# Çıktı: data/players.json (güncellenir) + data/stints-extra.json (scripts/etiketle.py için)
import json, gzip, os, re, unicodedata
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
P = os.path.join(ROOT, 'data/players.json')
D = json.load(open(P))
C = json.load(open(os.path.join(ROOT, 'data/careers.json')))
rp = os.path.join(ROOT, 'data/raw-extra.json')
R = json.load(open(rp)) if os.path.exists(rp) else json.load(gzip.open(rp + '.gz'))
def n(s):
  s = s.lower().replace('ı', 'i').replace('ø', 'o').replace('ß', 'ss')
  s = ''.join(c for c in unicodedata.normalize('NFD', s) if unicodedata.category(c) != 'Mn')
  return re.sub(r'[^a-z0-9]+', ' ', s).strip()
qlab = {c[0]: c[1] for c in R['clubs'] if c[1]}
lab2q = {}
for q, l in qlab.items(): lab2q.setdefault(l, q)
# oyuncunun Wikidata dönemlerinin kulüp Q'ları (aynı adı taşıyan farklı kulüpleri ayırmak için)
pst = {}
for pq, cq, *_ in R['stints']: pst.setdefault(pq, set()).add(cq)
cidx = {name: i for i, name in enumerate(D['clubs'])}
def club_index(name):
  if name not in cidx: cidx[name] = len(D['clubs']); D['clubs'].append(name)
  return cidx[name]
def nice(t): return re.sub(r'\s*\((?:football|soccer|association football|football club|men)[^)]*\)$', '', t).strip()
extra = []; added = updated = 0
for r in D['p']:
  pq = 'Q' + str(r[0]); car = C.get(pq)
  if not car: continue
  cl = [[r[6][i], r[6][i + 1], r[6][i + 2]] for i in range(0, len(r[6]), 3)]
  def cq_of(ci):
    nm = D['clubs'][ci]; q = lab2q.get(nm)
    return q
  for cq, t, s, e in car:
    name = qlab.get(cq) or nice(t)
    if not name or re.search(r'national|under-\d|\bU\d\d\b', name, re.I): continue
    keyn = n(name)
    hit = None
    for x in cl:
      xq = cq_of(x[0])
      same = (cq and xq == cq) or n(D['clubs'][x[0]]) == keyn
      if same and (not x[1] or abs((x[1] or 0) - s) <= 1): hit = x; break
    if hit:
      if (hit[1], hit[2]) != (s, e): hit[1], hit[2] = s, e; updated += 1
    else:
      cl.append([club_index(name), s, e]); added += 1
    if cq: extra.append([pq, cq, '%d-07-01T00:00:00Z' % s if s else '', '%d-07-01T00:00:00Z' % e if e else ''])
  r[6] = [v for x in cl for v in x]
json.dump(D, open(P, 'w'), ensure_ascii=False, separators=(',', ':'))
json.dump(extra, open(os.path.join(ROOT, 'data/stints-extra.json'), 'w'), separators=(',', ':'))
print('added', added, 'updated', updated, 'extra stints', len(extra))
