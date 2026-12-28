"""Private internal-test packaging helper. Never invoke for a public/unprotected IPA.
The secret is read only from the compile step environment; never printed or accepted as argv.
The caller must immediately unset HPE_DIAGNOSTICS_TEST_TOKEN and upload only encrypted IPA.
"""
import os, plistlib, re, sys
from pathlib import Path

def main():
    if len(sys.argv)!=2: raise SystemExit('Expected output plist path only')
    path=Path(sys.argv[1])
    if path.name!='HPEInternalDiagnosticsTest.plist' or not path.parent.is_dir() or path.parent.is_symlink():
        raise SystemExit('Invalid diagnostics resource destination')
    if path.exists() or path.is_symlink(): raise SystemExit('Stale diagnostics resource present')
    token=os.environ.pop('HPE_DIAGNOSTICS_TEST_TOKEN','')
    if os.environ.get('HPE_INTERNAL_DIAGNOSTICS_TEST')!='1' or os.environ.get('HPE_OWNER_ENCRYPTED_INTERNAL_TEST')!='1':
        raise SystemExit('Refusing diagnostics config outside authorized owner-encrypted internal build')
    version=os.environ.get('HPE_RELEASE_VERSION','');raw=os.environ.get('HPE_RELEASE_BUILD','')
    if version!='0.24.38' or not re.fullmatch(r'[0-9]{1,9}',raw) or int(raw)<=0:
        raise SystemExit('Diagnostics config identity mismatch')
    if not token:
        print('HPE_DIAGNOSTICS_TEST_NOT_CONFIGURED')
        return
    if not 24<=len(token)<=256 or not re.fullmatch(r'[A-Za-z0-9._~+/-]+=*',token):
        print('HPE_DIAGNOSTICS_TEST_NOT_CONFIGURED')
        return
    data=plistlib.dumps({'build':int(raw),'token':token},fmt=plistlib.FMT_BINARY)
    fd=os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
    with os.fdopen(fd,'wb') as f:f.write(data)
    print('HPE_DIAGNOSTICS_TEST_CONFIG_PRESENT')
if __name__=='__main__':main()
