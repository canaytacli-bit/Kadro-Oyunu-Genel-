# Dünya Kupası kazanan kadrolar (1990-2022) -> data/wc.json {oyuncu id: yıl}. Elle yazılmış liste.
import json,unicodedata,re,sys,os
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
d=json.load(open(os.path.join(ROOT,'data','players.json')))
def n(s):
  s=s.lower().replace('ı','i').replace('ø','o').replace('ß','ss').replace('ł','l')
  s=''.join(c for c in unicodedata.normalize('NFD',s) if unicodedata.category(c)!='Mn')
  return re.sub(r'[^a-z0-9 ]',' ',s).split()
W={
'Germany|1990':"Bodo Illgner;Raimond Aumann;Andreas Kopke;Klaus Augenthaler;Andreas Brehme;Guido Buchwald;Jurgen Kohler;Stefan Reuter;Thomas Berthold;Paul Steiner;Hans Pflugler;Lothar Matthaus;Thomas Hassler;Pierre Littbarski;Andreas Moller;Olaf Thon;Uwe Bein;Gunter Hermann;Jurgen Klinsmann;Rudi Voller;Karl-Heinz Riedle;Frank Mill",
'Brazil|1994':"Taffarel;Zetti;Gilmar Rinaldi;Jorginho|1964;Cafu;Ricardo Rocha;Aldair;Marcio Santos;Ronaldao;Branco;Leonardo|1969;Mauro Silva;Dunga;Mazinho|1966;Rai|1965;Zinho;Paulo Sergio|1969;Muller|1966;Bebeto;Romario;Viola|1969;Ronaldo|1976",
'France|1998':"Fabien Barthez;Bernard Lama;Lionel Charbonnier;Lilian Thuram;Bixente Lizarazu;Laurent Blanc;Marcel Desailly;Frank Leboeuf;Vincent Candela;Didier Deschamps;Emmanuel Petit;Christian Karembeu;Patrick Vieira;Zinedine Zidane;Youri Djorkaeff;Alain Boghossian;Robert Pires;Thierry Henry;David Trezeguet;Christophe Dugarry;Stephane Guivarc h;Bernard Diomede",
'Brazil|2002':"Marcos|1973;Dida|1973;Rogerio Ceni;Cafu;Belletti;Lucio|1978;Roque Junior;Edmilson|1976;Anderson Polga;Roberto Carlos|1973;Junior|1973;Gilberto Silva;Kleberson;Vampeta;Ricardinho|1976;Juninho Paulista;Kaka|1982;Rivaldo|1972;Ronaldinho;Denilson|1977;Ronaldo|1976;Edilson|1971;Luizao",
'Italy|2006':"Gianluigi Buffon;Angelo Peruzzi;Marco Amelia;Cristian Zaccardo;Fabio Cannavaro;Alessandro Nesta;Marco Materazzi;Andrea Barzagli;Fabio Grosso;Gianluca Zambrotta;Massimo Oddo;Andrea Pirlo;Gennaro Gattuso;Daniele De Rossi;Simone Perrotta;Mauro Camoranesi;Simone Barone;Francesco Totti;Alessandro Del Piero;Luca Toni;Alberto Gilardino;Filippo Inzaghi;Vincenzo Iaquinta",
'Spain|2010':"Iker Casillas;Victor Valdes;Pepe Reina;Sergio Ramos;Gerard Pique;Carles Puyol;Joan Capdevila;Raul Albiol;Carlos Marchena;Alvaro Arbeloa;Xavi|1980;Andres Iniesta;Sergio Busquets;Xabi Alonso;Cesc Fabregas;David Silva;Javi Martinez;Jesus Navas;Juan Mata;David Villa;Fernando Torres;Pedro|1987;Fernando Llorente",
'Germany|2014':"Manuel Neuer;Roman Weidenfeller;Ron-Robert Zieler;Philipp Lahm;Jerome Boateng;Mats Hummels;Per Mertesacker;Benedikt Howedes;Erik Durm;Kevin Grosskreutz;Matthias Ginter;Bastian Schweinsteiger;Sami Khedira;Toni Kroos;Mesut Ozil;Thomas Muller|1989;Mario Gotze;Andre Schurrle;Julian Draxler;Lukas Podolski;Christoph Kramer;Miroslav Klose",
'France|2018':"Hugo Lloris;Steve Mandanda;Alphonse Areola;Benjamin Pavard;Raphael Varane;Samuel Umtiti;Lucas Hernandez;Presnel Kimpembe;Adil Rami;Benjamin Mendy;Djibril Sidibe;N Golo Kante;Paul Pogba;Blaise Matuidi;Corentin Tolisso;Steven Nzonzi;Thomas Lemar;Kylian Mbappe;Antoine Griezmann;Olivier Giroud;Ousmane Dembele;Nabil Fekir;Florian Thauvin",
'Argentina|2022':"Emiliano Martinez;Franco Armani;Geronimo Rulli;Nahuel Molina;Gonzalo Montiel;Cristian Romero;Nicolas Otamendi;Lisandro Martinez;German Pezzella;Nicolas Tagliafico;Marcos Acuna;Juan Foyth;Rodrigo De Paul;Enzo Fernandez;Alexis Mac Allister;Leandro Paredes;Guido Rodriguez;Exequiel Palacios;Thiago Almada;Lionel Messi;Angel Di Maria;Julian Alvarez;Lautaro Martinez;Paulo Dybala;Alejandro Gomez|1988;Angel Correa",
}
FIX={'Marcio Santos':1526974,'Paulo Sergio':316229,'Ricardinho':72886,'Belletti':237561,'Edilson':535429,'Leonardo':46741,'Vampeta':1982869,'Djibril Sidibe':66737676,'Mauro Silva':342457,'Gilberto Silva':190142}
NAT={}
for i,x in enumerate(d['nat']):NAT[i]=x
out={}
for k,v in W.items():
  nat,y=k.split('|');y=int(y)
  for e in v.split(';'):
    nm,_,b=e.partition('|');kt=n(nm)
    hits=[];lab=[]
    for r in d['p']:
      if not r[3] or not (y-40<=r[3]<=y-17):continue
      if b and r[3]!=int(b):continue
      if nat not in [d['nat'][i] for i in r[5]]:continue
      if n(r[1])==kt:lab.append((r[0],r[1],r[3]))
      for a in [r[1]]+r[2]:
        at=n(a)
        if (len(kt)==1 and at==kt) or (len(kt)>1 and all(t in at for t in kt)):hits.append((r[0],r[1],r[3]));break
    if len(lab)==1:hits=lab
    if nm in FIX:hits=[(FIX[nm],nm,0)]
    if len(hits)!=1:print(k,nm,hits[:4])
    for h in hits[:1]:out[h[0]]=y
print(len(out));json.dump(out,open(os.path.join(ROOT,'data','wc.json'),'w'))
