import base64,hashlib,struct,subprocess,sys,re
from pathlib import Path
def run(*a,**kw):
    return subprocess.check_output(a,**kw)
# Extract the system Apple roots offline for environments without securityd.
roots=Path('/System/Library/Keychains/SystemRootCertificates.keychain').read_bytes()
pem=b''
for m in re.finditer(rb'\x30\x82..\x30\x82',roots,re.S):
    i=m.start()
    cert=roots[i:i+4+int.from_bytes(roots[i+2:i+4],'big')]
    if b'Apple Root' in cert and len(cert)<5000:
        try: pem+=run('openssl','x509','-inform','DER',input=cert,stderr=subprocess.DEVNULL)
        except subprocess.CalledProcessError: pass
Path('build/Apple.pem').write_bytes(pem)
data=Path(sys.argv[1]).read_bytes()
def fields(fmt,pos): return struct.unpack_from(fmt,data,pos)
pos=32
for _ in range(fields('<I',16)[0]):
    load,size=fields('<II',pos)
    if load==29: sig=fields('<I',pos+8)[0]
    pos+=size
blobs={}
for idx in range(fields('>I',sig+8)[0]):
    tag,offset=fields('>II',sig+12+8*idx)
    start=sig+offset
    blobs[tag]=data[start:start+fields('>I',start+4)[0]]
directory=blobs[0]
table,_,_,n,limit=struct.unpack_from('>5I',directory,16)
assert directory[36:38]==bytes([32,2]) and limit==sig
page=1<<directory[39]
assert n==(sig+page-1)//page
for j in range(n):
    assert hashlib.sha256(data[page*j:min(sig,page*(j+1))]).digest()==directory[table+32*j:table+32*j+32]
Path('build/code.dir').write_bytes(directory)
Path('build/sig.der').write_bytes(blobs[65536][8:])
info=run('openssl','pkcs7','-in','build/sig.der','-inform','DER','-print_certs','-text')
assert b'1.2.840.113635.100.6.1.13: critical' in info
assert all(b'X509v3 ' in line or b'1.2.840.113635.100.6.1.13:' in line for line in info.splitlines() if b': critical' in line)
run('openssl','cms','-verify','-binary','-inform','DER','-in','build/sig.der','-content','build/code.dir','-CAfile','build/Apple.pem','-ignore_critical','-purpose','any','-signer','build/signer.pem','-out','/dev/null')
subject=run('openssl','x509','-in','build/signer.pem','-subject','-noout')
assert b'A6NW69KD84' in subject and b'Developer ID Application' in subject
print('Verified',sys.argv[1],n,'code pages, Apple chain and publisher')
