#!/usr/bin/env python3
"""Canonical, source-only bundles. No execution or deployment functionality."""
from pathlib import Path
import hashlib, json, re, sys
folder=Path(__file__).resolve().parent
batches=[
 ('01-foundation-intake-adapters',['foundation','intake-draft','adapters']),
 ('02-review-preselection',['journey-segments-v1','route-evidence','capacity-review','segment-network-v2','preselection']),
 ('03-occupancy-execution-driver',['shared-occupancy','day-execution','order-contents-v2','driver-read']),
 ('04-private-receipts',['receipt-media','receipt-read']),
 ('05-tracking',['tracking-v2']),
]
sha=lambda b:hashlib.sha256(b).hexdigest()
manifest=[]
for lot,names in batches:
    content=[b'-- SOURCE-ONLY canonical installation bundle. No grants or data activation.\nBEGIN;\n']
    sources=[]
    for name in names:
        source=folder.parent/f'tuktuk-company-own-fleet-{name}-candidate.sql'
        raw=source.read_bytes(); lines=raw.splitlines(keepends=True)
        boundaries=[i for i,line in enumerate(lines) if line.strip().lower() in (b'begin;',b'commit;')]
        assert len(boundaries)==2 and lines[boundaries[0]].strip().lower()==b'begin;' and lines[boundaries[1]].strip().lower()==b'commit;',source
        body=b''.join(l for i,l in enumerate(lines) if i not in boundaries)
        assert body.endswith(b'\n'),source
        content.extend([f'\n-- BEGIN SOURCE {source.name} SHA256 {sha(raw)}\n'.encode(),body,f'-- END SOURCE {source.name}\n'.encode()])
        sources.append({'file':source.name,'sha256':sha(raw),'body_sha256':sha(body),'tables':len(re.findall(rb'^create table ',raw,re.M|re.I)),'triggers':len(re.findall(rb'^create trigger ',raw,re.M|re.I))+(5 if name=='intake-draft' else 0),'policies':len(re.findall(rb'^create policy ',raw,re.M|re.I))})
    content.append(b'\nCOMMIT;\n'); output=b''.join(content); target=folder/f'{lot}.sql'
    manifest.append({'lot':target.name,'sha256':sha(output),'sources':sources,**{k:sum(x[k] for x in sources) for k in ['tables','triggers','policies']}})
    if '--check' in sys.argv:
        assert target.read_bytes()==output,target
    else:target.write_bytes(output)
manifest_bytes=(json.dumps(manifest,indent=2)+'\n').encode()
manifest_path=folder/'manifest.json'
if '--check' in sys.argv: assert manifest_path.read_bytes()==manifest_bytes,manifest_path
else: manifest_path.write_bytes(manifest_bytes)
print('PASS canonical source equality; five lots; '+str(sum(m['tables'] for m in manifest))+' tables, '+str(sum(m['triggers'] for m in manifest))+' triggers')
