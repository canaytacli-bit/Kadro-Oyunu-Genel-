# Her futbolcuya genel güç (40-99), rol, hücum ve savunma puanı verir.
# Girdi: data/players.json + data/raw-extra.json(.gz)  Çıktı: data/ratings.json
# Kaynak sadece açık veri (Wikidata). Oyun şirketlerinin puanları kullanılmaz.
import json, gzip, math, re, sys, collections, os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
D = json.load(open(os.path.join(ROOT, 'data/players.json')))
rp = os.path.join(ROOT, 'data/raw-extra.json')
R = json.load(open(rp)) if os.path.exists(rp) else json.load(gzip.open(rp + '.gz'))
NOW = 2026

# ---------------- lig seviyesi: o ligde düzenli oynayan ortalama bir oyuncunun gücü
LIG = {
 'Premier League|United Kingdom': 76, 'La Liga': 76, 'Q15804': 75, 'Bundesliga|Germany': 75, 'Ligue 1': 72,
 'Primeira Liga': 68, 'Eredivisie': 67, 'Süper Lig': 67, 'Russian Premier League': 66, 'Campeonato Brasileiro Série A': 67,
 'Belgian Pro League': 65, 'Argentine Primera División': 65, 'Premier League|Ukraine': 63, 'Saudi Pro League': 63,
 'EFL Championship': 64, 'Serie B': 62, 'LaLiga 2': 62, '2. Bundesliga': 63, 'Ligue 2': 60, 'Liga MX': 63,
 'Major League Soccer': 61, 'Scottish Premiership': 61, 'Super League Greece': 62, 'Bundesliga|Austria': 61,
 'Swiss Super League': 61, 'Danish Superliga': 60, 'Czech First League': 60, 'Croatian Football League': 60,
 'Serbian SuperLiga': 58, 'Ekstraklasa': 58, 'Liga I': 57, 'Allsvenskan': 58, 'Eliteserien': 58, 'J1 League': 60,
 'K League 1': 57, 'Chinese Super League': 58, 'Israeli Premier League': 56, 'Cypriot First Division': 56,
 'Qatar Stars League': 57, 'UAE Pro League': 56, 'Chilean Primera División': 59, 'Categoría Primera A': 59,
 'Uruguayan Primera División': 59, 'Ecuador Serie A': 57, 'Paraguayan Primera División': 56, 'Peruvian Primera División': 55,
 'First Professional Football League': 55, 'Nemzeti Bajnokság I': 56, 'Slovak First Football League': 55,
 'Slovenian PrvaLiga': 54, 'Kazakhstan Premier League': 54, 'Azerbaijan Premier League': 54, 'Belarusian Premier League': 53,
 'Persian Gulf Pro League': 56, 'Egyptian Premier League': 55, 'Botola Pro 1': 55, 'Tunisian Ligue Professionnelle 1': 54,
 'Algerian Ligue Professionnelle 1': 53, 'A-League Men': 56, 'EFL League One': 58, 'EFL League Two': 54, 'National League': 50,
 'TFF First League': 58, 'Serie C': 55, 'Primera Federación': 55, '3. Liga': 57, 'Championnat National 1': 54,
 'Eerste Divisie': 56, 'Liga Portugal 2': 56, 'Campeonato Brasileiro Série B': 59, 'Primera Nacional': 56,
 'Russian First League': 57, 'Scottish Championship': 54, 'Super League Greece 2': 51, 'Challenge League': 53,
 'Superettan': 52, 'Ukrainian First League': 53, 'J2 League': 55, 'K League 2': 52, 'Danish 1st Division': 52,
 'Austrian Football Second League': 52, 'Czech FNL': 51, 'I liga': 51, 'Liga II': 50, 'TFF Second League': 52,
 'TFF Third League': 47, 'Segunda División B': 52, 'Serie C1': 55, 'Serie C2': 50, 'Serie D': 46, 'Albanian Superliga': 51,
 'League of Ireland Premier Division': 51, 'Veikkausliiga': 51, 'Premier League of Bosnia and Herzegovina': 52,
 'Moldovan National Division': 50, 'Uzbekistan Super League': 52, 'Thai League 1': 52, 'Malaysia Super League': 50,
 'Indian Super League': 50, 'Liga FPD': 52, 'Liga Nacional de Fútbol de Honduras': 50, 'Venezuelan Primera División': 52,
 'Primera División de Bolivia': 51, 'South African Premier Division': 52, 'Premier Soccer League': 52,
 'USL Championship': 52, 'Campeonato Brasileiro Série C': 53, 'Liga Leumit': 49, 'Scottish Football League': 52,
}
# büyük kulüpler: zirve döneminde düzenli oynayan bir oyuncunun beklenen gücü (lig tablosunu ezer)
ELIT = {
 'Real Madrid Club de Fútbol': 88, 'FC Barcelona': 88, 'FC Bayern Munich': 87, 'Manchester United F.C.': 85,
 'Manchester City F.C.': 85, 'Liverpool F.C.': 85, 'Chelsea F.C.': 85, 'Juventus FC': 85, 'AC Milan': 85, 'Inter Milan': 84,
 'Arsenal F.C.': 84, 'Paris Saint-Germain FC': 83, 'Atlético Madrid': 82, 'Borussia Dortmund': 81, 'Tottenham Hotspur F.C.': 80,
 'SSC Napoli': 80, 'AS Roma': 80, 'SS Lazio': 78, 'Valencia CF': 79, 'Sevilla FC': 77, 'Bayer 04 Leverkusen': 79, 'RB Leipzig': 79,
 'FC Porto': 78, 'S.L. Benfica': 78, 'Sporting CP': 75, 'AFC Ajax': 77, 'PSV Eindhoven': 74, 'Feyenoord Rotterdam': 73,
 'Schalke 04': 76, 'Olympique de Marseille': 76, 'Olympique Lyonnais': 77, 'AS Monaco FC': 76, 'ACF Fiorentina': 76,
 'Parma Calcio 1913': 76, 'Atalanta BC': 78, 'U.C. Sampdoria': 74, 'Udinese Calcio': 74, 'Galatasaray S.K.': 76,
 'Fenerbahçe Istanbul': 76, 'Beşiktaş J.K.': 75, 'Trabzonspor': 71, 'İstanbul Başakşehir F.K.': 69, 'Celtic F.C.': 70, 'Rangers F.C.': 69,
 'FC Zenit Saint Petersburg': 74, 'PFC CSKA Moscow': 71, 'Spartak Moscow': 70, 'FC Lokomotiv Moscow': 69,
 'FC Shakhtar Donetsk': 73, 'FC Dynamo Kyiv': 72, 'Olympiacos F.C.': 70, 'Panathinaikos F.C.': 67, 'Boca Juniors': 73,
 'Club Atlético River Plate': 73, 'Clube de Regatas do Flamengo': 72, 'Sociedade Esportiva Palmeiras': 72, 'Santos F.C.': 71,
 'S.C. Corinthians Paulista': 71, 'São Paulo FC': 72, 'Al Hilal SFC': 68, 'Al-Nassr': 69, 'Al-Ittihad Club': 67,
 'Newcastle United F.C.': 78, 'Aston Villa F.C.': 77, 'Everton F.C.': 76, 'West Ham United F.C.': 75, 'Leicester City F.C.': 75,
 'VfL Wolfsburg': 75, 'VfB Stuttgart': 75, 'SV Werder Bremen': 76, 'Hamburger SV': 75, 'Borussia Mönchengladbach': 76,
 'Eintracht Frankfurt': 76, 'Villarreal CF': 77, 'Real Sociedad': 76, 'Athletic Club': 76, 'Real Betis Balompié': 75,
 'Deportivo de La Coruña': 76, 'FC Girondins de Bordeaux': 75, 'Lille OSC': 76, 'R.S.C. Anderlecht': 70, 'Club Brugge K.V.': 71,
 'GNK Dinamo Zagreb': 68, 'FK Crvena zvezda': 67, 'FC Basel': 69, 'FC Red Bull Salzburg': 72, 'Inter Miami CF': 66,
}
NATG = {  # milli takım gücü (0-1)
 1.0: 'Brazil Argentina France Germany Spain England Italy Portugal Netherlands',
 .93: 'Belgium Croatia Uruguay',
 .85: 'Colombia Mexico Denmark Switzerland Sweden Russia Chile Turkey Poland Serbia Ukraine Czechia Czech Japan Senegal Morocco Nigeria Ivory Coast Ghana Cameroon Austria Greece United States South Korea Scotland Norway Ecuador Peru Paraguay Wales Republic of Ireland Romania Algeria Egypt Iran Australia Tunisia Yugoslavia Soviet Union Hungary Slovakia Bosnia Slovenia Bulgaria',
}
def natg(lbl):
  for g, s in NATG.items():
    for n in sorted(s.replace('Ivory Coast', 'Ivory_Coast').replace('United States', 'United_States').replace('South Korea', 'South_Korea').replace('Republic of Ireland', 'Republic_of_Ireland').replace('Soviet Union', 'Soviet_Union').split(), key=len, reverse=True):
      if lbl.startswith(n.replace('_', ' ') + ' ') or lbl.startswith(n.replace('_', ' ') + "'"): return g
  return .7

lgs = {x[0]: x for x in R['leagues']}
cou = {x[0]: x[1] for x in R['countries']}
clubLg = collections.defaultdict(list)
for c, lg in R['clubLeague']: clubLg[c].append(lg)
clubTy = collections.defaultdict(set)
for c, t in R['clubType']: clubTy[c].add(t)
FOOT_T = {'Q476028', 'Q847017', 'Q15944511', 'Q94579592', 'Q6979593', 'Q14752149', 'Q103229495', 'Q13580678', 'Q2412834', 'Q17270000', 'Q12973014', 'Q135408445', 'Q23759293', 'Q2367225', 'Q18558301'}
NT_T = {'Q6979593', 'Q135408445'}
WOMEN_T = {'Q28140340', 'Q51481377', 'Q23905105', 'Q67608976'}

def lig_value(lg):
  x = lgs.get(lg)
  if not x: return None
  lab, sl, co, lev = x[1], int(x[2] or 0), cou.get(x[3], ''), x[4]
  for k in (lab + '|' + co, lab, lg):
    if k in LIG: return LIG[k]
  if 'women' in lab.lower(): return None
  v = 44 + min(14, 0.3 * sl)
  if lev:
    try: v = min(v, 62 - 5 * float(lev))
    except: pass
  return v

YOUTH = re.compile(r'under-\d|U-?\d\d|\bU\d\d\b|youth|juvenil|primavera|reserve|\bB\b|\bII\b|Castilla|Atlètic|Next Gen|Jong |academy|Olympic|amateur', re.I)
CLUB = {}  # q -> dict(kind, lvl, lbl)
WOMEN_C = set()
elitq = {}
for c, lab, csl, co in R['clubs']:
  if lab in ELIT and (lab not in elitq or int(csl or 0) > elitq[lab][1]): elitq[lab] = (c, int(csl or 0))
elitq = {v[0]: ELIT[k] for k, v in elitq.items()}
for c, lab, csl, co in R['clubs']:
  ty = clubTy.get(c, set()); csl = int(csl or 0)
  if ty & WOMEN_T or 'women' in lab.lower(): WOMEN_C.add(c); continue
  if ty and not (ty & FOOT_T): continue           # şehir, basketbol takımı gibi hatalı kayıtlar
  if ty & NT_T or ' national ' in ' ' + lab + ' ':
    if YOUTH.search(lab) or 'national' not in lab: CLUB[c] = dict(kind='y', lvl=0, lbl=lab); continue
    CLUB[c] = dict(kind='nt', lvl=natg(lab), lbl=lab); continue
  if YOUTH.search(lab): CLUB[c] = dict(kind='res', lvl=50, lbl=lab); continue
  if c in elitq: CLUB[c] = dict(kind='c', lvl=elitq[c], lbl=lab); continue
  vals = [v for v in (lig_value(l) for l in clubLg.get(c, [])) if v]
  base = max(vals) if vals else 50 + min(6, 0.08 * csl)
  adj = max(-3, min(5, 2.2 * math.log2(max(csl, 3) / 25)))   # ligi içinde bilinen kulüp biraz yukarı
  CLUB[c] = dict(kind='c', lvl=base + adj, lbl=lab)

def yr(s):
  m = re.match(r'^-?(\d{4})', s or ''); return int(m.group(1)) if m else None
def num(v):
  try: return float(v)
  except: return None
ST = collections.defaultdict(list)
for p, c, s, e, a, g in R['stints']:
  ST[p].append((c, yr(s), yr(e), num(a), num(g)))
AW = collections.defaultdict(set)
BIG_AW = {'Q166177': 4, 'Q182529': 4, 'Q233454': 2}  # Ballon d'Or, FIFA yılın oyuncusu, Altın Ayakkabı
for p, aw, n in R['awards']:
  if aw in BIG_AW: AW[p].add(aw)

# ---------------- rol: Wikidata mevki etiketlerinden (genelde kaba: 'defans', 'orta saha', 'forvet')
POSMAP = [('goalkeeper', 'KL'), ('goaltender', 'KL'), ('portero', 'KL'), ('arquer', 'KL'),
  ('defensive midfielder', 'ÖL'), ('attacking midfielder', '10'), ('playmaker', 'OK'), ('central midfielder', 'BB'),
  ('left midfielder', 'YOS'), ('right midfielder', 'YOS'), ('wide midfielder', 'YOS'),
  ('wing-back', 'BK'), ('full-back', 'BK'), ('fullback', 'BK'), ('left-back', 'BK'), ('right-back', 'BK'), ('left back', 'BK'), ('right back', 'BK'),
  ('centre-back', 'STP'), ('stopper', 'STP'), ('sweeper', 'STP'), ('libero', 'STP'), ('centerhalf', 'STP'),
  ('winger', 'KNT'), ('second striker', 'FVK'), ('inside forward', 'FVK'), ('centre-forward', 'FV'), ('striker', 'FV'),
  ('forward', 'FVK'), ('attacker', 'FVK'), ('wing half', 'BB'), ('midfielder', 'BB'), ('defender', 'STP'), ('defensa', 'STP')]
SPEC = ['KL', 'ÖL', '10', 'OK', 'YOS', 'BK', 'KNT', 'FV', 'FVK', 'STP', 'BB']
def role_of(pos):
  found = []
  for p in pos:
    pl = p.lower()
    for k, r in POSMAP:
      if k in pl: found.append((r, k)); break
  if not found: return None, None, False
  generic = all(k in ('midfielder', 'defender', 'forward', 'attacker', 'wing half', 'defensa') for _, k in found)
  rs = [r for r, _ in found]
  side = None
  for p in pos:
    pl = p.lower()
    if pl.startswith('left'): side = 'L'
    if pl.startswith('right'): side = 'R' if side is None else None
  if 'KL' in rs: return 'KL', side, generic
  if 'KNT' in rs and ('FVK' in rs or 'FV' in rs): return 'FVK', side, False
  if 'STP' in rs and 'BB' in rs and generic: return 'ÖL', side, True   # defans + orta saha: ön libero
  if 'BB' in rs and 'FVK' in rs and generic: return '10', side, True   # orta saha + forvet: hücumcu orta saha
  for r in SPEC:
    if r in rs: return r, side, generic
  return rs[0], side, generic


# ---------------- Vikipedi bilgi kutusundaki ayrıntılı mevki (varsa Wikidata'dan önce gelir)
pp = os.path.join(ROOT, 'data/positions.json')
WPOS = json.load(open(pp)) if os.path.exists(pp) else {}
WMAP = [('goalkeeper', 'KL'), ('keeper', 'KL'),
  ('centre-back', 'STP'), ('center-back', 'STP'), ('centre back', 'STP'), ('center back', 'STP'), ('central defender', 'STP'), ('sweeper', 'STP'), ('libero', 'STP'), ('stopper', 'STP'), ('wing-back', 'OBK'), ('wingback', 'OBK'), ('wing back', 'OBK'),
  ('full-back', 'BK'), ('fullback', 'BK'), ('full back', 'BK'), ('-back', 'BK'), (' back', 'BK'), ('right defender', 'BK'), ('left defender', 'BK'),
  ('defensive midfield', 'ÖL'), ('holding midfield', 'ÖL'), ('anchor', 'ÖL'), ('pivot', 'ÖL'),
  ('deep-lying playmaker', 'OK'), ('regista', 'OK'), ('playmaker', 'OK'), ('attacking midfield', '10'), ('number 10', '10'), ('trequartista', '10'),
  ('box-to-box', 'BB'), ('central midfield', 'BB'), ('centre midfield', 'BB'), ('center midfield', 'BB'),
  ('left midfield', 'YOS'), ('right midfield', 'YOS'), ('wide midfield', 'YOS'), ('winger', 'KNT'), ('wing', 'KNT'),
  ('second striker', 'FVK'), ('inside forward', 'FVK'), ('false 9', 'FVK'), ('centre-forward', 'FV'), ('centre forward', 'FV'), ('center forward', 'FV'), ('striker', 'FV'), ('target man', 'FV'),
  ('forward', 'FVK'), ('attacker', 'FVK'), ('midfield', 'BB'), ('defender', 'STP'), ('defence', 'STP')]
GEN = {'midfield', 'defender', 'forward', 'attacker', 'defence'}
def role_wp(txt):
  toks = [t.strip().lower() for t in re.split(r'[,/;]| and | or |\(|\)', txt) if t.strip()]
  got = []
  for t in toks:
    if t.startswith('|'): continue
    for k, r in WMAP:
      if k in t: got.append((r, k in GEN, 'L' if t.startswith('left') else 'R' if t.startswith('right') else None)); break
  if not got: return None, None
  spec = [g for g in got if not g[1]]
  first = (spec or got)[0][0]
  rs = [g[0] for g in got]
  if first == 'KNT' and any(r in ('FV', 'FVK') for r in rs): first = 'FVK'
  elif first == 'FV' and 'KNT' in rs: first = 'FVK'
  elif first == 'BK' and any(r in ('KNT', 'YOS', 'OBK') for r in rs): first = 'OBK'
  elif first == 'BK' and 'STP' in rs: first = 'DBK'
  elif first == 'BB' and not spec and 'FVK' in rs: first = '10'
  elif first == 'BB' and not spec and 'STP' in rs: first = 'ÖL'
  sides = {g[2] for g in got if g[2]}
  side = sides.pop() if len(sides) == 1 and first in ('BK', 'OBK', 'DBK', 'KNT', 'YOS') else None
  return first, side

ROL = {'KL': (None, None), 'STP': (-35, 0), 'BK': (-12, -6), 'DBK': (-18, -2), 'OBK': (-6, -10), 'ÖL': (-20, 3), 'BB': (-6, -6),
       'OK': (1, -18), '10': (4, -40), 'KNT': (2, -35), 'FV': (4, -45), 'YOS': (-3, -15), 'FVK': (3, -40)}

def rate(row):
  q = 'Q%d' % row[0]; sl = row[7]
  stints = ST.get(q, [])
  clubs, nt_caps, nt_g = [], 0, .7
  goals = apps_att = 0
  for c, s, e, a, g in stints:
    info = CLUB.get(c)
    if not info or info['kind'] == 'y': continue
    if info['kind'] == 'nt':
      if a is None:   # maç sayısı yoksa yıl sayısından tahmin (yılda ~4 maç, en çok 30)
        a = min(30, 4 * ((e or NOW) - s)) if s else 8
      nt_caps += a
      if a >= 5: nt_g = max(nt_g, info['lvl']) if nt_g != .7 else info['lvl']
      continue
    if s and s > NOW: continue
    e2 = e if e else (NOW if s else None)
    yrs = max(1, (e2 - s)) if s and e2 else 1
    if s and e and e - s > 12: yrs = 12
    lvl = info['lvl']
    if a is not None and s:
      share = min(1, a / (yrs * 30))
      w = a
    elif s:
      share = .7 if yrs < 3 else .8; w = yrs * 24
    else:
      share = .6; w = 40                         # tarihsiz kayıt: ~1,5 sezon say
    if a is not None and a < 3: continue      # kayıtlı ama neredeyse hiç oynamamış
    eff = lvl - (1 - share) * 11               # büyük kulüpte yedek kalmak tam sayılmaz
    clubs.append((eff, w, lvl, a, g))
    if a and g is not None and lvl >= 62: goals += g; apps_att += a
  if not clubs: return None
  clubs.sort(key=lambda x: -x[0])
  need, acc, tw = 110, 0, 0
  for eff, w, *_ in clubs:
    take = min(w, need - tw)
    if take <= 0: break
    acc += eff * take; tw += take
  peak = acc / tw
  totw = sum(w for _, w, *_ in clubs)
  if totw < need: peak -= (need - totw) / need * 7     # kısa kariyer / az maç
  # kariyer uzunluğu: üst seviyede çok maç = istikrar
  hi = sum(w for eff, w, *_ in clubs if eff >= peak - 4)
  peak += min(3, hi / 150)
  nt = (nt_g if nt_caps >= 5 else .7) * min(nt_caps, 90) / 90 * 7
  fame = max(-2, min(4, 2.2 * math.log2(max(sl, 2) / 18)))
  aw = min(6, sum(BIG_AW[x] for x in AW.get(q, ())))
  return dict(peak=peak, nt=nt, caps=nt_caps, fame=fame, aw=aw, ga=(goals / apps_att) if apps_att >= 40 else None, apps=totw)

FIX = {}
for l in open(os.path.join(ROOT, 'scripts/rol-duzeltme.txt'), encoding='utf8'):
  if '|' in l and not l.startswith('#'): n, r = l.strip().rsplit('|', 1); FIX[n] = r
SFIX = {}
for l in open(os.path.join(ROOT, 'scripts/taraf-duzeltme.txt'), encoding='utf8'):
  if '|' in l and not l.startswith('#'): n, v = l.strip().rsplit('|', 1); SFIX[n] = v
GFIX = {}
for l in open(os.path.join(ROOT, 'scripts/puan-duzeltme.txt'), encoding='utf8'):
  if '|' in l and not l.startswith('#'): n, v = l.strip().rsplit('|', 1); GFIX[n] = int(v)
def HS(g, role):
  if g is None or role is None: return None, None
  if role == 'KL': return 20, g
  a, d = ROL[role]; c = lambda v: max(20, min(99, v)); return c(g + a), c(g + d)

# futbolcu olmayanlar (Wikidata'da yanlışlıkla futbolcu diye işaretli) ve kadın futbolu (ayrı oyun)
BLOCK = {'Usain Bolt'}
NONFOOT = re.compile(r'guard|receiver|quarterback|running back|cornerback|punter|placekicker|lock|fly-half|flanker|ice hockey|shooting|point guard|power forward|outside hitter|lumberjack|stage race', re.I)
def excluded(row):
  if row[1] in BLOCK: return True
  st = ST.get('Q%d' % row[0], [])
  wc = sum(1 for x in st if x[0] in WOMEN_C)
  if wc and not any(CLUB.get(x[0], {}).get('kind') == 'c' and CLUB[x[0]]['lvl'] >= 55 for x in st): return True
  ps = [D['pos'][i] for i in row[4]]
  if ps and all(NONFOOT.search(x) for x in ps): return True
  return False

def main():
  out = []; P = D['pos']
  for row in D['p']:
    if excluded(row): out.append([row[0], 0, None, None, None, None, None, 0, 0, 0, 0, 0]); continue
    f = rate(row)
    role, side, generic = role_of([P[i] for i in row[4]])
    w = WPOS.get('Q%d' % row[0])
    if w:
      r2, s2 = role_wp(w)
      if r2: role, side = r2, s2
    if row[1] in FIX: role = FIX[row[1]]
    if row[1] in SFIX: side = SFIX[row[1]]
    if not f:   # kulüp kaydı yok: sadece bilinirlikten temkinli tahmin (en çok 58)
      g = max(42, min(58, round(48 + 2.2 * math.log2(max(row[7], 2) / 18) * 2)))
      h, sv = HS(g, role or 'BB')
      out.append([row[0], g, role, side, h, sv, None, 0, 0, 0, 0, 0]); continue
    g = f['peak'] + f['nt'] + f['fame'] + f['aw']
    if f['ga'] is not None and role in ('FV', 'FVK', 'KNT', '10'):
      g += max(-2, min(3, (f['ga'] - .3) * 10))
    if g > 74: g = 74 + (g - 74) * .6           # zirvede sıkıştır: 99 sadece efsanelere
    g = max(40, min(99, round(g)))
    if row[1] in GFIX: g = GFIX[row[1]]
    h, sv = HS(g, role)
    out.append([row[0], g, role, side, h, sv, round(f['peak'], 1), round(f['nt'], 1), round(f['fame'], 1), f['aw'], int(f['caps']), int(f['apps'])])
  return out

if __name__ == '__main__':
  res = main()
  json.dump(res, open('/tmp/w/ratings.json', 'w'), ensure_ascii=False)
  # oyunun kullanacağı sade dosya: [id, genel, rol, taraf, hücum, savunma, tahmini mi]
  slim = [[r[0], r[1], r[2] or '', r[3] or '', r[4], r[5], 1 if r[6] is None else 0] for r in res]
  json.dump({'v': 1, 'built': D.get('built'), 'r': slim}, open(os.path.join(ROOT, 'data/ratings.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
  print(sum(1 for r in res if r[1] == 0), 'çıkarıldı;', len(res), 'oyuncu;', sum(1 for r in res if r[6] is not None), 'tanesi kulüp verisiyle puanlandı')
