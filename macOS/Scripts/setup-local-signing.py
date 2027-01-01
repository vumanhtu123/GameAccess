#!/usr/bin/env python3
"""Create one persistent, local-only Mac signing identity after user consent.

Private key material is generated in a 0700 temporary folder, imported as
non-extractable into the user's login Keychain, then removed from the folder.
Only /usr/bin/codesign is allowed to use the imported key without an extra ACL
prompt. No existing identities/ACLs, TLS trust, system trust or Gatekeeper
settings are changed. The optional trust action is limited to this new
certificate, codeSign policy, the current user and /usr/bin/codesign.
"""
import argparse,hashlib,json,os,pathlib,shutil,subprocess,tempfile

def run(args,**kwargs):
    r=subprocess.run(args,capture_output=True,**kwargs)
    if r.returncode:
        raise RuntimeError((r.stderr or r.stdout).decode(errors='replace')[-1800:])
    return r.stdout

def atomic(path,value):
    data=json.dumps(value,indent=2).encode();fd,tmp=tempfile.mkstemp(dir=path.parent)
    try:
        os.fchmod(fd,0o600)
        with os.fdopen(fd,'wb') as out:out.write(data)
        os.replace(tmp,path)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--create',action='store_true');parser.add_argument('--trust-codesign',action='store_true');args=parser.parse_args()
    root=pathlib.Path.home()/'Library/Application Support/GameAccess Studio/Signing';root.mkdir(parents=True,exist_ok=True,mode=0o700)
    config=root/'identity.json';cert=root/'GameAccess-Local-Signing.cer';name='GameAccess Studio Local Signing'
    openssl=next((p for p in ['/opt/homebrew/opt/openssl@4/bin/openssl','/opt/homebrew/opt/openssl@3/bin/openssl','/usr/bin/openssl'] if pathlib.Path(p).is_file()),None)
    if config.exists():
        settings=json.loads(config.read_text());assert hashlib.sha256(cert.read_bytes()).hexdigest()==settings['sha256'],'Certificate/config mismatch; do not regenerate automatically'
    else:
        if not args.create:raise RuntimeError('No identity configured. Use --create only after consent.')
        existing=subprocess.run(['/usr/bin/security','find-certificate','-c',name],capture_output=True)
        if existing.returncode==0:raise RuntimeError('A certificate with this name already exists; select it explicitly instead of generating another identity.')
        keychain=pathlib.Path.home()/'Library/Keychains/login.keychain-db'
        if not keychain.exists():raise RuntimeError('Expected login Keychain not found; stopped.')
        with tempfile.TemporaryDirectory(prefix='private-signing-',dir=root) as folder:
            os.chmod(folder,0o700);folder=pathlib.Path(folder);key=folder/'private.pem';pem=folder/'certificate.pem';p12=folder/'identity.p12'
            old=os.umask(0o077)
            try:
                run([openssl,'req','-x509','-newkey','rsa:3072','-sha256','-nodes','-days','3650','-subj','/CN='+name+'/OU=GameAccess Local Mac','-addext','basicConstraints=critical,CA:FALSE','-addext','keyUsage=critical,digitalSignature','-addext','extendedKeyUsage=critical,codeSigning','-keyout',str(key),'-out',str(pem)])
                run([openssl,'x509','-in',str(pem),'-outform','DER','-out',str(cert)]);cert.chmod(0o600)
                der=cert.read_bytes();settings={'kind':'local','name':name,'sha1':hashlib.sha1(der).hexdigest().upper(),'sha256':hashlib.sha256(der).hexdigest(),'certificate':str(cert)}
                # Import PEM key + public DER separately, avoiding PKCS#12
                # password/MAC compatibility differences across OpenSSL/macOS.
                rsa=folder/'private-rsa.pem'
                run([openssl,'rsa','-in',str(key),'-traditional','-out',str(rsa)])
                run(['/usr/bin/security','import',str(rsa),'-k',str(keychain),'-f','openssl','-t','priv','-x','-T','/usr/bin/codesign'])
                run(['/usr/bin/security','import',str(cert),'-k',str(keychain)])
                atomic(config,settings)
            finally:os.umask(old)
    if args.trust_codesign:
        # No -d: user domain only. No ssl/basic/swUpdate/pkgSign trust.
        run(['/usr/bin/security','add-trusted-cert','-r','trustRoot','-p','codeSign','-a','/usr/bin/codesign','-k',str(pathlib.Path.home()/'Library/Keychains/login.keychain-db'),str(cert)])
    print('Local signing identity configured:',settings['name'])
    print('Certificate SHA-256:',settings['sha256'])
    print('Private key remains in the login Keychain; future builds reuse this identity.')
if __name__=='__main__':main()
