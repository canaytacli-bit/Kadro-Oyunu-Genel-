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
EXACT = set()
# Vikipedi sayfa adı -> Wikidata kulübü (adla eşleme; ek ifadeler atılır, en bilinen kulüp seçilir)
STOP = {'fc', 'f', 'c', 'cf', 'sc', 'sk', 's', 'k', 'j', 'ac', 'afc', 'club', 'football', 'futbol', 'fk', 'sv', 'as', 'ss', 'us', 'cd', 'ud', 'rc', 'sd', 'ca', 'se', 'ec', 'cr', 'kulubu', 'spor', 'istanbul', 'calcio', 'de', 'the'}
def key(t): return frozenset(w for w in n(re.sub(r'\(.*?\)', ' ', t)).split() if w not in STOP)
BADC = re.compile(r'women|national|under-\d|youth|reserve|\bII\b|\bB\b|academy', re.I)
csl = {c[0]: int(c[2] or 0) for c in R['clubs']}
FOOT_T = {'Q476028', 'Q847017', 'Q15944511', 'Q94579592', 'Q14752149', 'Q103229495', 'Q13580678', 'Q2412834', 'Q17270000', 'Q12973014', 'Q23759293', 'Q2367225', 'Q18558301'}
cty = {}
for c, t in R['clubType']: cty.setdefault(c, set()).add(t)
KIDX = {}; EX = {}
for q, l in qlab.items():
  if BADC.search(l) or (cty.get(q) and not cty[q] & FOOT_T): continue
  e0 = n(l).replace(' ', '')
  if e0 not in EX or csl.get(q, 0) > csl.get(EX[e0], 0): EX[e0] = q
  k = key(l)
  if k: KIDX.setdefault(k, []).append(q)
def title_q(t):
  t0 = n(re.sub(r'\(.*?\)', ' ', t)).replace(' ', '')
  if t0 in EX: EXACT.add(t); return EX[t0]
  k = key(t)
  if not k: return ''
  c = KIDX.get(k)
  if not c:
    c = [q for kk, qs in KIDX.items() if (k <= kk or kk <= k) and len(kk & k) >= 1 and min(len(kk), len(k)) >= 1 for q in qs] if len(k) <= 3 else []
  if not c: return ''
  c = sorted(set(c), key=lambda q: -csl.get(q, 0))
  # birden çok aday: en bilinen açık ara öndeyse o, değilse eşleme yapma
  return c[0] if len(c) == 1 or csl.get(c[1], 0) * 2 < csl.get(c[0], 0) else ''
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
extra = []; added = updated = 0; TQ = {}
for r in D['p']:
  pq = 'Q' + str(r[0]); car = C.get(pq)
  if not car: continue
  cl = [[r[6][i], r[6][i + 1], r[6][i + 2]] for i in range(0, len(r[6]), 3)]
  def cq_of(ci):
    nm = D['clubs'][ci]; q = lab2q.get(nm)
    return q
  for cq, t, s, e in car:
    cq = cq or TQ.setdefault(t, title_q(t))
    name = (qlab.get(cq) if t in EXACT else None) or nice(t)  # adla tahmini eşlemede Vikipedi'deki adı koru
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
# A milli takım dönemleri (data/milli.json, build-careers.mjs): Wikidata'da eksik olanlar eklenir
MP = os.path.join(ROOT, 'data/milli.json')
M = json.load(open(MP)) if os.path.exists(MP) else {}
madd = 0
for r in D['p']:
  nts = M.get('Q' + str(r[0]))
  if not nts: continue
  have = {n(D['clubs'][r[6][i]]) for i in range(0, len(r[6]), 3)}
  for t, s, e in nts:
    name = nice(t)
    if not re.search(r'national', name, re.I) or n(name) in have: continue
    r[6] += [club_index(name), s, e]; have.add(n(name)); madd += 1
print('milli added', madd)
json.dump(D, open(P, 'w'), ensure_ascii=False, separators=(',', ':'))
json.dump(extra, open(os.path.join(ROOT, 'data/stints-extra.json'), 'w'), separators=(',', ':'))
print('added', added, 'updated', updated, 'extra stints', len(extra))
