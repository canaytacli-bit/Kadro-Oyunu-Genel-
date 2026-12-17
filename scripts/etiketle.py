# Kısıt kontrolü için oyuncu etiketleri: hangi büyük liglerde oynadı, kaç ülkede kulüp futbolu oynadı,
# Şampiyonlar Ligi kazandığı / finalde olduğu kulüp sezonu var mı, Ajax'ta (altyapı dahil) bulundu mu.
# Girdi: data/players.json + data/raw-extra.json(.gz)  Çıktı: data/tags.json
import json, gzip, os, re, collections
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
D = json.load(open(os.path.join(ROOT, 'data/players.json')))
rp = os.path.join(ROOT, 'data/raw-extra.json')
R = json.load(open(rp)) if os.path.exists(rp) else json.load(gzip.open(rp + '.gz'))
NOW = 2026
LIGS = {'Q9448': 1, 'Q324867': 2, 'Q15804': 4, 'Q929124': 4, 'Q82595': 8, 'Q13394': 16, 'Q485568': 32}  # EN ES IT DE FR TR (1. lig)
clubLg = collections.defaultdict(int)
for c, lg in R['clubLeague']:
  if lg in LIGS: clubLg[c] |= LIGS[lg]
clubCo, clubLab = {}, {}
for c, lab, csl, co in R['clubs']: clubCo[c] = co; clubLab[c] = lab
NT_T = {'Q6979593', 'Q135408445'}
clubTy = collections.defaultdict(set)
for c, t in R['clubType']: clubTy[c].add(t)
YOUTH = re.compile(r'under-\d|U-?\d\d|\bU\d\d\b|youth|juvenil|primavera|reserve|\bB\b|\bII\b|Castilla|Atlètic|Next Gen|Jong |academy|Olympic|amateur|women|vrouwen', re.I)
# Şampiyonlar Ligi finalleri (final yılı: kazanan, kaybeden)
CLQ = {'real': 'Q8682', 'barca': 'Q7156', 'bayern': 'Q15789', 'manu': 'Q18656', 'city': 'Q50602', 'liv': 'Q1130849', 'che': 'Q9616',
       'juve': 'Q1422', 'milan': 'Q1543', 'inter': 'Q631', 'ars': 'Q9617', 'psg': 'Q483020', 'atm': 'Q8701', 'bvb': 'Q41420', 'tot': 'Q18741',
       'porto': 'Q128446', 'monaco': 'Q180305', 'val': 'Q10333', 'lev': 'Q104761', 'om': 'Q132885', 'ajax': 'Q81888'}
FIN = {1993: ('om', 'milan'), 1994: ('milan', 'barca'), 1995: ('ajax', 'milan'), 1996: ('juve', 'ajax'), 1997: ('bvb', 'juve'), 1998: ('real', 'juve'),
       1999: ('manu', 'bayern'), 2000: ('real', 'val'), 2001: ('bayern', 'val'), 2002: ('real', 'lev'), 2003: ('milan', 'juve'), 2004: ('porto', 'monaco'),
       2005: ('liv', 'milan'), 2006: ('barca', 'ars'), 2007: ('milan', 'liv'), 2008: ('manu', 'che'), 2009: ('barca', 'manu'), 2010: ('inter', 'bayern'),
       2011: ('barca', 'manu'), 2012: ('che', 'bayern'), 2013: ('bayern', 'bvb'), 2014: ('real', 'atm'), 2015: ('barca', 'juve'), 2016: ('real', 'atm'),
       2017: ('real', 'juve'), 2018: ('real', 'liv'), 2019: ('liv', 'tot'), 2020: ('bayern', 'psg'), 2021: ('che', 'city'), 2022: ('real', 'liv'),
       2023: ('city', 'inter'), 2024: ('real', 'bvb'), 2025: ('psg', 'inter')}
WIN = collections.defaultdict(set); FINAL = collections.defaultdict(set)
# 1993 öncesi Avrupa Kupası şampiyonları (2000 sonrası da oynayanlar için)
for y, q in {1985: 'Q1422', 1986: 'Q179658', 1987: 'Q128446', 1988: 'Q11938', 1989: 'Q1543', 1990: 'Q1543', 1991: 'Q173009', 1992: 'Q7156'}.items(): WIN[q].add(y)
for y, (w, l) in FIN.items():
  WIN[CLQ[w]].add(y); FINAL[CLQ[w]].add(y); FINAL[CLQ[l]].add(y)
def ymd(s):
  if not s: return None
  try: return int(s[:4]) + (int(s[5:7]) - 1) / 12
  except: return None
def inSeason(s, e, y):  # final sezonu (y-1/y) boyunca kulüpte mi: sezon başında gelmiş, finalden sonra ayrılmış
  if s is None: return False
  e = e if e is not None else NOW + 1
  return s <= y - 1 + 8 / 12 and e >= y + 4 / 12
ids = {r[0] for r in D['p']}
COB = {'Q145': 1, 'Q29': 2, 'Q38': 4, 'Q183': 8, 'Q142': 16, 'Q43': 32}  # kulübün ülkesi: İngiltere İspanya İtalya Almanya Fransa Türkiye
WC = json.load(open(os.path.join(ROOT, 'data/wc.json')))  # scripts/dunya-kupasi.py
T = {}
SX = os.path.join(ROOT, 'data/stints-extra.json')  # scripts/kariyer-birlestir.py (Vikipedi kariyerleri)
STINTS = R['stints'] + (json.load(open(SX)) if os.path.exists(SX) else [])
for pq, cq, s0, e0, *_ in STINTS:
  pid = int(pq[1:])
  if pid not in ids: continue
  s, e = ymd(s0), ymd(e0)
  t = T.setdefault(pid, [0, set(), 0, 0, 0, 0, 0])
  lab = clubLab.get(cq, '')
  if cq == 'Q81888' or cq in ('Q1770361', 'Q15178660', 'Q65588801') or lab.startswith('AFC Ajax') or lab == 'Jong Ajax': t[4] = 1
  isNT = bool(clubTy.get(cq, set()) & NT_T) or ' national ' in ' ' + lab + ' '
  if isNT and not YOUTH.search(lab) and 'national' in lab: t[6] = 1
  if isNT or YOUTH.search(lab): continue
  end = e if e is not None else (NOW if s is not None else None)
  if end is None or end < 2000: 
    pass
  else:
    t[0] |= clubLg.get(cq, 0)
    if clubCo.get(cq): t[1].add(clubCo[cq]); t[5] |= COB.get(clubCo[cq], 0)
  if any(inSeason(s, e, y) for y in WIN.get(cq, ())): t[2] = 1
  if any(inSeason(s, e, y) and y >= 2000 for y in FINAL.get(cq, ())): t[3] = 1
out = {str(k): [v[0], len(v[1]), v[2], v[3], v[4], v[5], WC.get(str(k), 0), v[6]] for k, v in T.items()}
for k, y in WC.items():
  if k not in out: out[k] = [0, 0, 0, 0, 0, 0, y, 1]
json.dump({'v': 1, 'k': 'id: [lig bitleri EN1 ES2 IT4 DE8 FR16 TR32, ülke sayısı, ŞL kazandı, ŞL finali (2000+), Ajax, ülke bitleri (aynı sıra), Dünya Kupası kazandığı yıl, A milli]', 't': out},
          open(os.path.join(ROOT, 'data/tags.json'), 'w'), separators=(',', ':'), ensure_ascii=False)
print(len(out))
