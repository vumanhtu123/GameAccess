#!/usr/bin/env python3
"""Integrate the local timed self-exit test into an owner-authorized IPA copy.
No decryption or signature bypass. Uses Apple's codesign for unsigned export.
Only thin arm64 iPhoneOS executables with spare zero header padding are supported.
"""
import argparse,hashlib,json,os,plistlib,shutil,stat,struct,subprocess,tempfile,zipfile
from pathlib import Path,PurePosixPath

LOAD='@executable_path/Frameworks/GACTimedExitTest.dylib'
MAGICS={bytes.fromhex(x) for x in ['cffaedfe','cefaedfe','feedfacf','feedface','cafebabe','bebafeca','cafebabf','bfbafeca']}
def run(args,check=True):
    r=subprocess.run([str(a) for a in args],capture_output=True)
    if check and r.returncode:raise ValueError((r.stderr or r.stdout).decode(errors='replace')[-1200:])
    return r
def digest(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def inspect(raw,kind=2):
    if len(raw)<32 or raw[:4]!=bytes.fromhex('cffaedfe'):raise ValueError('Only thin arm64 is supported')
    _,cpu,sub,typ,count,size,_,_=struct.unpack_from('<8I',raw)
    if cpu!=0x100000c or (sub&0xffffff)!=0 or typ!=kind:raise ValueError('Unsupported Mach-O architecture/type')
    end=32+size;cursor=32;first=len(raw);signed=False;encrypted=False;loaded=False;platform=None
    if end>len(raw) or count>size//8:raise ValueError('Invalid Mach-O header')
    for _ in range(count):
        if cursor+8>end:raise ValueError('Truncated command')
        cmd,n=struct.unpack_from('<II',raw,cursor)
        if n<8 or n%8 or cursor+n>end:raise ValueError('Invalid command size')
        if cmd==0x19:
            if n<72:raise ValueError('Invalid segment')
            sections=struct.unpack_from('<I',raw,cursor+64)[0]
            if 72+80*sections>n:raise ValueError('Invalid section table')
            for j in range(sections):
                p=cursor+72+80*j;length=struct.unpack_from('<Q',raw,p+40)[0];offset=struct.unpack_from('<I',raw,p+48)[0];flags=struct.unpack_from('<I',raw,p+64)[0]&255
                if length and offset and flags not in (1,12,18):
                    if offset<end or offset+length>len(raw):raise ValueError('Section out of bounds')
                    first=min(first,offset)
        elif cmd==0x1d:
            if n<16:raise ValueError('Invalid signature command')
            signed|=struct.unpack_from('<I',raw,cursor+12)[0]>0
        elif cmd in (0x21,0x2c):
            if n<20:raise ValueError('Invalid encryption command')
            encrypted|=struct.unpack_from('<I',raw,cursor+16)[0]!=0
        elif cmd in (0xc,0x80000018,0x8000001f,0x80000023):
            if n<24:raise ValueError('Invalid dylib command')
            off=struct.unpack_from('<I',raw,cursor+8)[0]
            if off<24 or off>=n:raise ValueError('Invalid dylib name offset')
            loaded|=raw[cursor+off:cursor+n].split(b'\0',1)[0]==LOAD.encode()
        elif cmd==0x32:
            if n<24:raise ValueError('Invalid platform command')
            platform=struct.unpack_from('<I',raw,cursor+8)[0]
        elif cmd==0x25 and platform is None:platform=2
        cursor+=n
    if cursor!=end or platform!=2 or first==len(raw):raise ValueError('Invalid iPhoneOS layout')
    return dict(signed=signed,encrypted=encrypted,loaded=loaded,count=count,size=size,end=end,slack=first-end)
def extract(source,root):
    with zipfile.ZipFile(source) as z:
        seen=set();total=0
        for i in z.infolist():
            p=PurePosixPath(i.filename);mode=i.external_attr>>16;key=str(p).casefold()
            if not i.filename or p.is_absolute() or '..' in p.parts or '\\' in i.filename or '\0' in i.filename or key in seen:raise ValueError('Unsafe/duplicate ZIP path')
            seen.add(key)
            if stat.S_ISLNK(mode) or (stat.S_IFMT(mode) not in (0,stat.S_IFREG,stat.S_IFDIR)):raise ValueError('Unsupported ZIP file type')
            total+=i.file_size
            if total>2*1024**3:raise ValueError('IPA exceeds extraction limit')
            dst=root.joinpath(*p.parts)
            if i.is_dir():dst.mkdir(parents=True,exist_ok=True)
            else:
                dst.parent.mkdir(parents=True,exist_ok=True)
                with z.open(i) as inp,dst.open('wb') as out:shutil.copyfileobj(inp,out)
                dst.chmod((mode&0o777) or 0o644)
def executable(bundle):
    info=plistlib.loads((bundle/'Info.plist').read_bytes());name=info.get('CFBundleExecutable')
    if name is not None and (not isinstance(name,str) or not name or name in ('.','..') or any(c in name for c in ['/','\\','\0'])):raise ValueError('Unsafe CFBundleExecutable')
    return info,(bundle/name if name else None)
def remove_signature(p):
    if run(['/usr/bin/codesign','-d',p],False).returncode==0:run(['/usr/bin/codesign','--remove-signature',p])
def prepare(source,library,config_path,output):
    source=source.resolve(strict=True);library=library.resolve(strict=True);output=output.resolve()
    if output==source or output.exists():raise ValueError('Output must be a new file')
    config=plistlib.loads(config_path.read_bytes())
    if not config.get('Enabled') or not isinstance(config.get('ExpiresAtUnix'),(int,float)) or config['ExpiresAtUnix']<=0:raise ValueError('Explicit enabled expiry config required')
    if inspect(library.read_bytes(),6)['signed']:raise ValueError('Expected unsigned test dylib')
    original=digest(source)
    work_root=Path(__file__).resolve().parents[2]/'work';work_root.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='timed-exit-package-',dir=work_root) as folder:
        root=Path(folder);extract(source,root)
        apps=list((root/'Payload').glob('*.app'))
        if len(apps)!=1:raise ValueError('Expected one main app')
        app=apps[0];info,main=executable(app)
        if main is None:raise ValueError('No main executable')
        initial=inspect(main.read_bytes())
        if initial['encrypted']:raise ValueError('Encrypted IPA is not supported')
        if initial['loaded']:raise ValueError('Test dylib already integrated')
        bundles=[app]+[p for p in app.rglob('*') if p.is_dir() and p.suffix in ('.app','.appex','.framework','.bundle') and (p/'Info.plist').is_file()]
        for p in bundles:executable(p)
        ent=run(['/usr/bin/codesign','-d','--entitlements',':-',app],False).stdout
        start=ent.find(b'<?xml')
        original_entitlements=plistlib.loads(ent[start:]) if start>=0 else {}
        # Official signing-tool removal on the staging copy only, inside out.
        binaries=[]
        for p in app.rglob('*'):
            if p.is_file():
                with p.open('rb') as f:magic=f.read(4)
                if magic in MAGICS:binaries.append(p)
        for p in sorted(binaries,key=lambda p:len(p.parts),reverse=True):remove_signature(p)
        for p in sorted(bundles,key=lambda p:len(p.parts),reverse=True):remove_signature(p)
        for p in sorted(app.rglob('*'),key=lambda p:len(p.parts),reverse=True):
            if p.name=='_CodeSignature' and p.is_dir():shutil.rmtree(p)
            elif p.name=='embedded.mobileprovision' and p.is_file():p.unlink()
        raw=main.read_bytes();d=inspect(raw)
        if d['signed'] or d['encrypted']:raise ValueError('Main is not unsigned and unencrypted')
        name=LOAD.encode()+b'\0';length=(24+len(name)+7)//8*8
        if d['slack']<length or any(raw[d['end']:d['end']+length]):raise ValueError('Insufficient safe header padding')
        command=struct.pack('<6I',0xc,length,24,0,0x10000,0x10000)+name
        command+=b'\0'*(length-len(command));patched=bytearray(raw);patched[d['end']:d['end']+length]=command
        struct.pack_into('<II',patched,16,d['count']+1,d['size']+length);main.write_bytes(patched);main.chmod(0o755)
        target=app/'Frameworks/GACTimedExitTest.dylib';target.parent.mkdir(exist_ok=True);shutil.copyfile(library,target);target.chmod(0o755)
        (app/'GACTimedExitTest.plist').write_bytes(plistlib.dumps(config))
        final=inspect(main.read_bytes());assert final['loaded'] and not final['signed']
        for p in binaries+[target]:
            if run(['/usr/bin/codesign','-d',p],False).returncode==0:raise ValueError('Code still signed: '+p.name)
        assert digest(source)==original
        output.parent.mkdir(parents=True,exist_ok=True)
        fd,tmp=tempfile.mkstemp(prefix='.cnow-export-',dir=output.parent);os.close(fd)
        try:
            with zipfile.ZipFile(tmp,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
                for p in sorted(root.rglob('*')):
                    if p.is_file():z.write(p,p.relative_to(root).as_posix())
            with zipfile.ZipFile(tmp) as z:
                if z.testzip():raise ValueError('Corrupt output ZIP')
            os.link(tmp,output)
        finally:Path(tmp).unlink(missing_ok=True)
        sidecar=output.with_suffix('.original-entitlements.plist');sidecar.write_bytes(plistlib.dumps(original_entitlements))
        report={'source':str(source),'output':str(output),'source_sha256':original,'output_sha256':digest(output),'source_unchanged':True,'bundle_id':info['CFBundleIdentifier'],'version':info.get('CFBundleShortVersionString'),'build':info.get('CFBundleVersion'),'expires_at_unix':config['ExpiresAtUnix'],'expires_at_local':config.get('DeadlineDescription'),'test_id':config['TestID'],'export':'unsigned_verified','minimum_ios':info.get('MinimumOSVersion'),'original_entitlements':str(sidecar),'device_tested':False}
        output.with_suffix('.report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
        return report
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--ipa',type=Path,required=True);p.add_argument('--dylib',type=Path,required=True);p.add_argument('--config',type=Path,required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args()
    print(json.dumps(prepare(a.ipa,a.dylib,a.config,a.out),ensure_ascii=False,indent=2))
