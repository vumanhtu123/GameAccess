#!/usr/bin/env python3
"""Sign with the pinned Mac identity; never silently replace it or use ad-hoc."""
import hashlib,json,os,pathlib,subprocess,sys,tempfile
app=pathlib.Path(sys.argv[1]);root=pathlib.Path.home()/'Library/Application Support/GameAccess Studio/Signing';config=root/'identity.json'
if os.environ.get('STUDIO_ALLOW_ADHOC')=='1':
    subprocess.run(['codesign','--force','--deep','--sign','-',str(app)],check=True)
    print('Explicit test-only ad-hoc build; do not deploy as the stable service.');sys.exit(0)
if not config.exists():raise SystemExit('No stable Mac signing identity configured; stopped before replacing artifacts. Configure Developer ID or the approved local identity.')
s=json.loads(config.read_text());fingerprint=s['sha1'];assert len(fingerprint)==40 and all(c in '0123456789abcdefABCDEF' for c in fingerprint)
certificate=pathlib.Path(s['certificate']);assert hashlib.sha256(certificate.read_bytes()).hexdigest()==s['sha256'],'Pinned certificate changed; refusing to sign'
subprocess.run(['codesign','--force','--deep','--timestamp=none','--sign',fingerprint,str(app)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True)
with tempfile.TemporaryDirectory(prefix='gameaccess-cert-check-') as temp:
    prefix=str(pathlib.Path(temp)/'leaf-')
    subprocess.run(['codesign','--display','--extract-certificates='+prefix,str(app)],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
    assert hashlib.sha256(pathlib.Path(prefix+'0').read_bytes()).hexdigest()==s['sha256'],'Signed leaf differs from configured certificate'
r=subprocess.run(['codesign','--display','-r-',str(app)],capture_output=True,text=True,check=True)
requirement=next((line for line in (r.stdout+'\n'+r.stderr).splitlines() if line.startswith('designated => ')),None)
assert requirement and 'identifier "vn.gameaccess.studio"' in requirement and 'cdhash ' not in requirement,'Designated requirement must bind the app identifier to a certificate, not a changing build hash'
assert any(t in requirement for t in ['anchor ','certificate ']),'Certificate anchor missing from designated requirement'
pinned=root/'designated-requirement.txt'
if pinned.exists():assert pinned.read_text().strip()==requirement,'Application identity changed; review signing setup instead of resetting permissions'
else:
    fd=os.open(pinned,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
    with os.fdopen(fd,'w') as out:out.write(requirement+'\n')
print('Stable signature verified:',s['name'])
