"""B115 launcher UI only: conceal unavailable Bedrock settings while retaining code/data."""
from pathlib import Path
import hashlib,json,re,subprocess,sys
HERE=Path(__file__).resolve().parent
M=json.loads((HERE/'bedrock-manifest.json').read_text())
TARGETS={'ios/App.swift','ios/PanoramaWorkspace.swift'}
RETAINED={'ios/HPEBedrockDiagnostic.html','ios/HPEBedrockDiagnostic.swift','ios/HPEBedrockMenuState.swift','ios/HPEBedrockSettingsSection.swift'}
def need(ok,msg):
    if not ok: raise RuntimeError(msg)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def scoped(root,n):
    p=root/n
    need(n in TARGETS|RETAINED and p.resolve()==p and p.is_relative_to(root) and p.is_file() and not p.is_symlink(),'Bedrock file scope: '+n)
    return p
def verify(root,side):
    for n,r in M['files'].items():need(sha(scoped(root,n))==r[side],'Bedrock exact '+side+' image: '+n)
    for n,h in M['retained'].items():need(sha(scoped(root,n))==h,'Bedrock unchanged implementation/data: '+n)
def main():
    need(len(sys.argv)==3,'usage: stage_bedrock.py <root> apply|verify|reverse')
    root=Path(sys.argv[1]).resolve();mode=sys.argv[2]
    need(M['schema']==1 and M['base_commit']=='d50da63848eb16f4d4df6f93c74ce4b65acf803d' and M['historical_b112']=='a331ad78226a3b7104a17140623b2ae5fab52269' and set(M['files'])==TARGETS and set(M['retained'])==RETAINED,'Bedrock stage manifest identity')
    p=HERE/M['patch']
    need(M['patch']=='hide-bedrock-settings.patch' and p.resolve()==p and p.parent==HERE and sha(p)==M['patch_sha256'],'Bedrock patch digest')
    data=p.read_bytes()
    need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode)\b',data),'Bedrock patch modes')
    rows=subprocess.check_output(['git','apply','--numstat','-z',str(p)],cwd=root).split(b'\0')
    seen=set()
    for row in rows:
        if not row:continue
        a,b,n=row.decode().split('\t',2)
        need(a.isdecimal() and b.isdecimal() and n in TARGETS and n not in seen,'Bedrock patch scope')
        seen.add(n)
    need(seen==TARGETS,'Bedrock exact source paths')
    if mode=='verify':verify(root,'after')
    elif mode in ('apply','reverse'):
        back=mode=='reverse';verify(root,'after' if back else 'before')
        args=['git','apply','--whitespace=error-all']+(['--reverse'] if back else [])
        subprocess.run(args+['--check',str(p)],cwd=root,check=True)
        subprocess.run(args+[str(p)],cwd=root,check=True)
        verify(root,'before' if back else 'after')
    else:raise SystemExit('invalid Bedrock stage mode')
    print('HPE_B115_HIDE_BEDROCK_'+mode.upper()+'_PASS')
if __name__=='__main__':main()
