# Compact, sorted ranges from the bundled Xray GeoIP protobuf.
from pathlib import Path
import ipaddress
res=Path('build/Cove.app/Contents/Resources')
def number(data,i):
    v=shift=0
    while True:
        b=data[i];i+=1
        v|=(b&127)<<shift
        if b<128:return v,i
        shift+=7
def fields(data):
    i=0
    while i<len(data):
        tag,i=number(data,i)
        v,i=number(data,i)
        if tag&7==2:
            i+=v
            v=data[i-v:i]
        else: assert tag&7==0
        yield tag>>3,v
rows={4:[],16:[]}
for _,group in fields((res/'geoip.dat').read_bytes()):
    entries=fields(group)
    key,cc=next(entries)
    if key!=1 or len(cc)!=2 or not cc.isalpha():continue
    for key,entry in entries:
        if key!=2:continue
        d=dict(fields(entry))
        a=d[1]; n=len(a)
        end=int.from_bytes(a,'big')|((1<<(8*n-d.get(2,0)))-1)
        rows[n].append(a+end.to_bytes(n,'big')+cc.upper())
for n,items in rows.items():
    items.sort()
    assert items
    (res/f'country{n}').write_bytes(b''.join(items))
    print(n,len(items),sum(a[n:2*n]>=b[:n] for a,b in zip(items,items[1:])))
