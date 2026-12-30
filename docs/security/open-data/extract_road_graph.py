import osmium,json,math,hashlib,pathlib,sys,re
bbox=(-82.60,22.87,-82.10,23.23)
def inside(lon,lat):return bbox[0]<=lon<=bbox[2] and bbox[1]<=lat<=bbox[3]
speed={'motorway':60,'motorway_link':30,'trunk':50,'trunk_link':25,'primary':40,'primary_link':25,'secondary':35,'secondary_link':20,'tertiary':30,'tertiary_link':20,'unclassified':25,'residential':20,'living_street':10,'service':10,'road':15}
def meters(a,b):
 y,x=map(math.radians,a); yy,xx=map(math.radians,b)
 h=math.sin((y-yy)/2)**2+math.cos(y)*math.cos(yy)*math.sin((x-xx)/2)**2
 return max(1,round(12742000*math.asin(min(1,math.sqrt(h)))))
class R(osmium.SimpleHandler):
 def __init__(self):
  super().__init__();self.nodes={};self.edges=[];self.restrictions=[];self.via_ways=set();self.idx={};self.roadtypes={}
 def way(self,w):
  t=w.tags;typ=t.get('highway','')
  if typ not in speed or t.get('area')=='yes' or t.get('access') in ('private','no') or t.get('motor_vehicle') in ('private','no') or t.get('motorcar') in ('private','no') or t.get('construction') or t.get('service') in ('driveway','parking_aisle') or t.get('motorroad')=='yes' or t.get('toll')=='yes':return
  limit=speed[typ]
  m=re.fullmatch(r'([0-9]{1,3})(?: km/h)?',t.get('maxspeed',''))
  if m:limit=min(limit,max(5,int(m.group(1))))
  # Conservative schedule estimate for cargo: cap speed.
  limit=min(limit,30)
  direction=t.get('oneway','')
  if not direction and (t.get('junction')=='roundabout' or typ=='motorway'):direction='yes'
  previous=None
  for n in w.nodes:
   if not n.location.valid() or not inside(n.location.lon,n.location.lat):
    previous=None;continue
   pt=(n.location.lat,n.location.lon)
   i=self.idx.setdefault(n.ref,len(self.idx));self.nodes[i]=(round(pt[0]*1e6),round(pt[1]*1e6))
   if previous and previous[0]!=i:
    j,p=previous;d=meters(p,pt);sec=max(1,math.ceil(d*3.6/limit))
    if direction!='-1':self.edges.append((j,i,d,sec,w.id))
    if direction not in ('yes','1','true'):self.edges.append((i,j,d,sec,w.id))
    self.roadtypes[w.id]=typ
   previous=(i,pt)
 def relation(self,r):
  if r.tags.get('type')!='restriction':return
  # Only unconditional no/only road turns, approximate route not navigation certification.
  rt=r.tags.get('restriction:motorcar',r.tags.get('restriction',''))
  f=[m.ref for m in r.members if m.role=='from' and m.type=='w']
  t=[m.ref for m in r.members if m.role=='to' and m.type=='w']
  v=[m.ref for m in r.members if m.role=='via' and m.type=='n']
  vw=[m.ref for m in r.members if m.role=='via' and m.type=='w']
  if vw:self.via_ways.update(vw);return
  if len(f)==len(t)==len(v)==1 and rt.startswith(('no_','only_')):self.restrictions.append((f[0],v[0],t[0],rt))
r=R();r.apply_file(sys.argv[1],locations=True,idx='flex_mem')
edges=sorted(set(e for e in r.edges if e[4] not in r.via_ways))
ways={e[4] for e in edges};rules=sorted({(f,r.idx[v],t,0 if rt.startswith('no_') else 1) for f,v,t,rt in r.restrictions if v in r.idx and f in ways and t in ways})
nodes=[r.nodes[i] for i in range(len(r.nodes))]
data={'source':'OpenStreetMap contributors, Geofabrik Cuba extract','license':'ODbL-1.0','snapshot':'2026-12-29T21:22:51Z','bbox':bbox,'nodes':nodes,'edges':edges,'turn_restrictions':rules,'excluded_via_way_count':len(r.via_ways),'scope':'Mapped roads only. Conservative time estimates, not live navigation or traffic.'}
p=pathlib.Path(sys.argv[2]);p.write_text(json.dumps(data,separators=(',',':')))
print(json.dumps({'nodes':len(nodes),'directed_edges':len(edges),'turn_restrictions':len(rules),'excluded_via':len(r.via_ways),'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}))
