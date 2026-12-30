import json,sys,hashlib,gzip, pathlib
g=json.load(open(sys.argv[1]));nodes=g['nodes'];old_order=sorted(range(len(nodes)),key=lambda i:(nodes[i][0]//1000,nodes[i][1]//1000,nodes[i][0],nodes[i][1]))
ix={old:new for new,old in enumerate(old_order)}
ways=sorted({e[4] for e in g['edges']});wid={w:i for i,w in enumerate(ways)}
edges=sorted((ix[a],ix[b],m,s,wid[w]) for a,b,m,s,w in g['edges'])
rules=sorted((wid[f],ix[n],wid[t],only) for f,n,t,only in g['turn_restrictions'])
out=bytearray(b'HRG1')
def u(x):
 assert 0<=x<2**53
 while x>=128:out.append((x&127)|128);x>>=7
 out.append(x)
def z(x):u(x*2 if x>=0 else -2*x-1)
for x in (len(nodes),len(edges),len(rules)):u(x)
lat=lon=0
for i in old_order:
 a,b=nodes[i];z(a-lat);z(b-lon);lat,lon=a,b
old=way=0
for a,b,m,s,w in edges:
 u(a-old);z(b-a);u(m);u(s);z(w-way);old=a;way=w
for f,n,t,o in rules:u(f);u(n);u(t);u(o)
raw=bytes(out);pathlib.Path(sys.argv[2]).write_bytes(raw)
with open(sys.argv[2]+'.gz','wb') as f:
 with gzip.GzipFile(filename='',mode='wb',fileobj=f,mtime=0,compresslevel=9) as zf:zf.write(raw)
p=pathlib.Path(sys.argv[2]+'.gz')
print({'nodes':len(nodes),'edges':len(edges),'rules':len(rules),'bytes':len(raw),'gzip':p.stat().st_size,'raw_sha':hashlib.sha256(raw).hexdigest(),'gzip_sha':hashlib.sha256(p.read_bytes()).hexdigest()})
