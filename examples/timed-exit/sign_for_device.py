#!/usr/bin/env python3
import argparse,fnmatch,hashlib,json,plistlib,shutil,subprocess,time,zipfile
from datetime import timezone
from pathlib import Path
import prepare_ipa as packer

def compatible(value,allowed):
    if isinstance(value,str):
        return fnmatch.fnmatchcase(value,allowed) if isinstance(allowed,str) else isinstance(allowed,list) and any(compatible(value,a) for a in allowed)
    if isinstance(value,list):return all(compatible(v,allowed) for v in value)
    if isinstance(value,bool):return isinstance(allowed,bool) and (not value or allowed)
    if isinstance(value,dict):return isinstance(allowed,dict) and all(k in allowed and compatible(v,allowed[k]) for k,v in value.items())
    return value==allowed

def sign(source,profile_path,identity,mode,work,output,udid):
    if work.exists():raise ValueError('Signing work directory already exists')
    work.mkdir(parents=True);root=work/'ipa';root.mkdir();packer.extract(source,root)
    app=next((root/'Payload').glob('*.app'));info,main=packer.executable(app);bundle=info['CFBundleIdentifier']
    if list(app.rglob('*.appex')) or list(app.rglob('*.app')):raise ValueError('Additional app/extension profiles required')
    profile=plistlib.loads(packer.run(['/usr/bin/security','cms','-D','-i',profile_path]).stdout)
    allowed=profile['Entitlements'];appid=allowed['application-identifier'];prefix=appid.split('.',1)[0]
    if not fnmatch.fnmatchcase(bundle,appid.split('.',1)[1]):raise ValueError('Profile does not match bundle')
    if udid not in profile.get('ProvisionedDevices',[]) and not profile.get('ProvisionsAllDevices'):raise ValueError('Device is not in profile')
    if identity not in [hashlib.sha1(c).hexdigest().upper() for c in profile['DeveloperCertificates']]:raise ValueError('Certificate not in profile')
    if profile['ExpirationDate'].replace(tzinfo=timezone.utc).timestamp()<=time.time():raise ValueError('Profile expired')
    original=plistlib.loads(source.with_suffix('.original-entitlements.plist').read_bytes())
    ent={'application-identifier':prefix+'.'+bundle,'com.apple.developer.team-identifier':allowed['com.apple.developer.team-identifier'],'get-task-allow':bool(allowed.get('get-task-allow')),'keychain-access-groups':[prefix+'.'+bundle]}
    omit={'application-identifier','com.apple.developer.team-identifier','get-task-allow','keychain-access-groups','beta-reports-active'}
    for key,value in original.items():
        if key in omit:continue
        if key=='aps-environment' and key in allowed:ent[key]=allowed[key]
        elif key in allowed and compatible(value,allowed[key]):ent[key]=value
        else:raise ValueError('Profile lacks entitlement: '+key)
    cfg_path=app/'GACTimedExitTest.plist';cfg=plistlib.loads(cfg_path.read_bytes())
    if mode=='smoke':
        cfg['ExpiresAtUnix']=time.time()+90
        cfg['TestID']='cnow-device-smoke-'+str(int(time.time()))
        cfg['DeadlineDescription']='Temporary device smoke test; final noon build is separate'
        cfg_path.write_bytes(plistlib.dumps(cfg))
    shutil.copyfile(profile_path,app/'embedded.mobileprovision')
    ent_path=work/'entitlements.plist';ent_path.write_bytes(plistlib.dumps(ent))
    bundles=[];wrapped={main}
    for node in app.rglob('*'):
        if node.is_dir() and node.suffix in ('.framework','.bundle') and (node/'Info.plist').is_file():
            _,exe=packer.executable(node)
            if exe and exe.is_file():bundles.append(node);wrapped.add(exe)
    loose=[]
    for node in app.rglob('*'):
        if node.is_file() and node not in wrapped:
            with node.open('rb') as f:magic=f.read(4)
            if magic in packer.MAGICS:loose.append(node)
    for node in sorted(loose+bundles,key=lambda p:len(p.parts),reverse=True):
        packer.run(['/usr/bin/codesign','--force','--sign',identity,'--timestamp=none','--generate-entitlement-der',node])
    packer.run(['/usr/bin/codesign','--force','--sign',identity,'--timestamp=none','--generate-entitlement-der','--entitlements',ent_path,app])
    packer.run(['/usr/bin/codesign','--verify','--deep','--strict',app])
    assert packer.inspect(main.read_bytes())['signed']
    result={'mode':mode,'app_path':str(app.resolve()),'bundle_id':bundle,'identity':identity,'profile':profile.get('Name'),'expires_at_unix':cfg['ExpiresAtUnix'],'test_id':cfg['TestID'],'signature_verified':True,'push_environment':ent.get('aps-environment')}
    if output:
        if output.exists():raise ValueError('Output already exists')
        with zipfile.ZipFile(output,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
            for p in sorted(root.rglob('*')):
                if p.is_file():z.write(p,p.relative_to(root).as_posix())
        result['signed_ipa']=str(output.resolve());result['sha256']=packer.digest(output)
    (work/'signing-report.json').write_text(json.dumps(result,indent=2)+'\n');return result

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--ipa',type=Path,required=True);p.add_argument('--profile',type=Path,required=True);p.add_argument('--identity',required=True);p.add_argument('--udid',required=True);p.add_argument('--mode',choices=['smoke','final'],required=True);p.add_argument('--work',type=Path,required=True);p.add_argument('--out',type=Path);a=p.parse_args()
    print(json.dumps(sign(a.ipa,a.profile,a.identity,a.mode,a.work,a.out,a.udid),indent=2))
