import osmium, json, re, unicodedata, hashlib, sys, collections, pathlib
bbox=(-82.60,22.87,-82.10,23.23)
def inside(lon,lat):return bbox[0]<=lon<=bbox[2] and bbox[1]<=lat<=bbox[3]
def norm(s):
 s=''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if not unicodedata.combining(c))
 return ' '.join(re.findall(r'[a-z0-9]+',s))
def aliases(s):
 n=norm(s); result={n}
 for pre in ('calle ','avenida ','av ','calzada de ','calzada ','paseo de ','paseo '):
  if n.startswith(pre) and len(n)>len(pre):result.add(n[len(pre):])
 return {x for x in result if x and len(x)<=80}
def loc(t):
 return norm(' '.join(t.get(k,'') for k in ('addr:city','addr:suburb','addr:district','addr:place')))[:120]
class H(osmium.SimpleHandler):
 def __init__(self):
  super().__init__(); self.nodes={}; self.addrs=set(); self.places=set();self.ways=0
 def add_addr(self,t,lon,lat,kind):
  if not inside(lon,lat):return
  street=t.get('addr:street',''); num=norm(t.get('addr:housenumber',''))
  if not street or not num or len(num)>20:return
  for a in aliases(street):self.addrs.add((a,num,round(lat*1e6),round(lon*1e6),loc(t),kind))
 def node(self,n):
  if not n.location.valid():return
  lon,lat=n.location.lon,n.location.lat
  if not inside(lon,lat):return
  self.add_addr(n.tags,lon,lat,'point')
  if n.tags.get('place') in ('suburb','neighbourhood','quarter','borough','town','village','city') and n.tags.get('name'):
   self.places.add((norm(n.tags['name']),round(lat*1e6),round(lon*1e6),n.tags['place']))
 def way(self,w):
  t=w.tags
  named=t.get('highway') and t.get('name')
  address=t.get('addr:housenumber') and t.get('addr:street')
  if not named and not address:return
  ps=[]
  if named:
   names=set()
   for k in ('name','alt_name','old_name','official_name'):
    for v in t.get(k,'').split(';'):names.update(aliases(v))
  for n in w.nodes:
   if not n.location.valid():continue
   lon,lat=n.location.lon,n.location.lat
   if not inside(lon,lat):continue
   ps.append((lon,lat))
   if named and names:
    item=self.nodes.setdefault(n.ref,[round(lat*1e6),round(lon*1e6),set()])
    item[2].add(tuple(sorted(names)))
  if named and ps:self.ways+=1
  if address and ps:
   lon=sum(p[0] for p in ps)/len(ps);lat=sum(p[1] for p in ps)/len(ps)
   self.add_addr(t,lon,lat,'building')
h=H();h.apply_file(sys.argv[1],locations=True,idx='flex_mem')
pairs=set()
for lat,lon,groups in h.nodes.values():
 gs=sorted(groups)
 if len(gs)<2 or len(gs)>8:continue
 for i,a in enumerate(gs):
  for b in gs[i+1:]:
   if set(a)&set(b):continue
   for aa in a:
    for bb in b:
     x,y=sorted((aa,bb));pairs.add((x,y,lat,lon))
names=sorted({x for a,b,_,_ in pairs for x in (a,b)}|{a for a,*_ in h.addrs})
idx={s:i for i,s in enumerate(names)}
data={'source':'OpenStreetMap contributors, Geofabrik Cuba extract','license':'ODbL-1.0','source_url':'https://download.geofabrik.de/central-america/cuba.html','bbox':bbox,'names':names,'addresses':[[idx[a],num,lat,lon,local,kind] for a,num,lat,lon,local,kind in sorted(h.addrs)],'crossings':[[idx[a],idx[b],lat,lon] for a,b,lat,lon in sorted(pairs)],'places':[list(x) for x in sorted(h.places)]}
path=pathlib.Path(sys.argv[2]);path.write_text(json.dumps(data,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
print(json.dumps({'road_ways':h.ways,'nodes':len(h.nodes),'address_alias_rows':len(h.addrs),'unique_address_locations':len({(x[2],x[3]) for x in h.addrs}),'crossing_rows':len(pairs),'names':len(names),'places':len(h.places),'bytes':path.stat().st_size,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}))
