"""Diagnostic-only Git tree metadata/sparse checkout. No omitted media blob is requested.
The signed verifier is materialized by content-verified directory-source replacement,
so Cargo cannot re-fetch its excluded documentation through a full Git checkout.
"""
import os,sys,stat,subprocess,re,shutil,json,tomllib,hashlib,posixpath
from pathlib import Path,PurePosixPath
PINS={
'host':('MEDA898/XorizonePE-ios-rust','49af54e1509336fb5d1b164261fa2b548943307c'),
'engine':('meehandaniel4/horizon-iOS','69462f01ee04c2d1040eb553fdbfc70217f71ff3'),
'orbital':('Stink-O/horizon','89b6c6720bf7cfa7eea402fa401ebb297a299f5e'),
'sdk':('horizon-rust/horizon','7ec3f5b46c2cd06bff377e8080bffef3e7edff19'),
'signer':('horizon-rust/horizon','aa3b2806e9b0b857774d1360fae760c90649a315')}
# Both filename and location are screened. A novel media member in a needed
# source directory is an error, not a silently replaced fixture.
MEDIA=set('.ogg .oga .ogv .opus .mp3 .wav .mid .midi .m4a .m4b .m4p .flac .aac .aiff .aif .au .wma .amr .ape .alac .mka .mp4 .webm .mov .avi .mkv .wmv .mpg .mpeg .m4v .m2ts .ts .3gp .flv .vob .rm .rmvb .asf .swf .caf .voc .snd .ac3 .dts .mxf .mts .f4v .m1v .m2v .divx .mp2 .kar'.split())
ARCH=set('.hmod .zip .jar .ipa .apk .7z .rar .tar .gz .xz .bz2 .zst .wasm .rlib .so .dylib .dll .a'.split())
OPENING='launcher/docs/opening.webm';OPENING_SHA='ed57ee24af542a8091d1c2fdfe9f08ec7104a703'
COMMON=('crates/','third_party/','tools/','xtask/','mods/','docs/modding/examples/','LICENSES/','packaging/','benchmarks/','tests/','.cargo/')
COMMON_ROOT={'Cargo.toml','Cargo.lock','LICENSE','THIRD_PARTY_NOTICES.md','README.md','.gitignore','.gitattributes','native-hooks.json','clippy.toml','rust-toolchain.toml','rust-toolchain','research-lock.json'}
HOST=('scripts/','patches/','ios/','tests/','supabase/','experiments/','src/','docs/','licenses/')
HOST_ROOT={'Cargo.toml','Cargo.lock','LICENSE','.gitignore','.gitattributes','.github/workflows/horizon-pe-rc40.yml'}
SIGNER='crates/horizon-release-sign/'
# Build-time documentation-data is text, not an external media/archive payload.
DOC_TEXT={'.csv','.tsv','.json','.jsonl','.md','.txt','.rs','.toml','.yaml','.yml'}
DOC_CSV='docs/modpacks/atm10-mods.csv'
DOC_PINS={
 'engine':{DOC_CSV:'ceee3e5d7ad797fc992f396de822ba7c36cbd850'},
 'orbital':{DOC_CSV:'ceee3e5d7ad797fc992f396de822ba7c36cbd850'},
 'sdk':{DOC_CSV:'dc631d0a0fc5825e80913574ff1fe91c68bfa108','docs/anticheat.md':'ec6ae116f79dc242ca379155858b3795323a71aa','docs/parity/random-chance-seeded.jsonl':'077a93b2d93d8c2a10ba71e0e4b02b2a3fbad39d'}}
# Exact pre-existing archive fixtures referenced only by cfg(test) modules.
TEST_ONLY_OMISSIONS={
 ('crates/cargo-horizon-mod/src/sdk_fetch/tests.rs','crates/horizon-mod-package/src/sdk/fixture.tar.xz'),
 *(('crates/horizon-mod-package/src/sdk/tests.rs','crates/horizon-mod-package/src/sdk/'+n+'.tar.xz') for n in ('fixture','bomb','link','escape'))}

def check(ok,why):
 if not ok:raise RuntimeError(why)
def git(tree,*args):
 return subprocess.check_output(['git','-C',str(tree),*args],env=os.environ|{'GIT_NO_LAZY_FETCH':'1','GIT_LFS_SKIP_SMUDGE':'1','GIT_TERMINAL_PROMPT':'0'})
def blob(raw):return hashlib.sha1(f'blob {len(raw)}\0'.encode()+raw).hexdigest()
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def metadata(tree,ref):
 rows={}
 for line in git(tree,'ls-tree','-r','--full-tree','-z',ref).split(b'\0'):
  if not line:continue
  desc,name=line.split(b'\t',1);mode,typ,digest=desc.decode().split();n=name.decode()
  check(PurePosixPath(n).as_posix()==n and not n.startswith('/') and '\\' not in n and all(c not in ('','.','..') for c in n.split('/')) and not any(ord(c)<32 for c in n),'unsafe source metadata path')
  check(re.fullmatch('[a-f0-9]{40}',digest) and n not in rows,'source metadata identity')
  rows[n]=[mode,typ,digest]
 return rows
def selected(kind,n):
 parts=PurePosixPath(n).parts;suffix=PurePosixPath(n).suffix.lower()
 if kind=='signer':return n=='Cargo.toml' or n.startswith(SIGNER)
 if kind=='host':return n in HOST_ROOT or n.startswith(HOST)
 return n in COMMON_ROOT or n.startswith(COMMON) or (n.startswith('docs/') and suffix in DOC_TEXT)
def plan(kind,rows):
 wanted={}
 for n,(mode,typ,digest) in rows.items():
  suffix=PurePosixPath(n).suffix.lower();needed=selected(kind,n)
  if suffix in MEDIA:
   if n==OPENING:check(not needed and digest==OPENING_SHA,'unexpected launcher doc identity')
   else:check(not needed,'unexpected media inside needed source; stop: '+n)
   print('EXCLUDED_MEDIA_METADATA',kind,n,digest)
   continue
  if suffix in ARCH:
   if needed:print('EXCLUDED_ARCHIVE_METADATA',kind,n,digest)
   continue
  if not needed:continue
  check(mode in ('100644','100755') and typ=='blob','required source not regular blob: '+n)
  wanted[n]=[mode,digest]
 if kind!='host' and kind!='signer':
  check('Cargo.toml' in wanted and 'Cargo.lock' in wanted and any(n.startswith('crates/') for n in wanted) and 'tools/ci/rust-version' in wanted if kind=='sdk' else 'Cargo.toml' in wanted and 'Cargo.lock' in wanted and any(n.startswith('crates/') for n in wanted),'missing required source root')
 if kind=='signer':check('Cargo.toml' in wanted and SIGNER+'src/lib.rs' in wanted,'missing signed verifier source')
 for n,d in DOC_PINS.get(kind,{}).items():
  check(n in wanted and wanted[n][1]==d,'required text-data Git blob mismatch: '+n)
 return wanted
def checkout(tree,kind,receipt):
 repo,rev=PINS[kind];check(not tree.exists() and not receipt.exists(),'fresh source-only checkout required')
 tree.mkdir()
 git(tree,'init','-q');git(tree,'remote','add','origin','https://github.com/'+repo+'.git');git(tree,'config','remote.origin.promisor','true');git(tree,'config','remote.origin.partialclonefilter','blob:none');git(tree,'config','core.autocrlf','false')
 # Tree-only request, then exact metadata planning before any blob checkout.
 git(tree,'fetch','--no-tags','--filter=blob:none','--depth=1','origin',rev)
 check(git(tree,'rev-parse','FETCH_HEAD').decode().strip()==rev,'upstream ref mismatch')
 rows=metadata(tree,rev);wanted=plan(kind,rows)
 # Exact literal allowlist; no checkout of a parent directory by implication.
 def pat(n):return '/'+''.join('\\'+c if c in '*?[]!#\\' else c for c in n)
 rules='\n'.join(pat(n) for n in sorted(wanted))+'\n'
 git(tree,'sparse-checkout','init','--no-cone')
 subprocess.run(['git','-C',str(tree),'sparse-checkout','set','--no-cone','--stdin'],input=rules.encode(),check=True,env=os.environ|{'GIT_NO_LAZY_FETCH':'1','GIT_LFS_SKIP_SMUDGE':'1'})
 # Intentional lazy acquisition occurs ONLY for the selected blobs.
 subprocess.run(['git','-C',str(tree),'checkout','-q','--detach','FETCH_HEAD'],check=True,env=os.environ|{'GIT_LFS_SKIP_SMUDGE':'1'})
 verify(tree,wanted)
 if kind in ('engine','orbital','sdk','signer'):audit_includes(tree,kind,rows,wanted)
 receipt.write_text(json.dumps({'rev':rev,'kind':kind,'files':wanted},sort_keys=True))
 print('SPARSE_SOURCE_GIT_BLOBS_VERIFIED',kind,len(wanted),rev)
def verify(tree,wanted):
 got={}
 for d,dirs,files in os.walk(tree,followlinks=False):
  if Path(d)==tree:dirs[:]=[x for x in dirs if x!='.git']
  for x in dirs:
   check(not (Path(d)/x).is_symlink(),'unexpected source directory symlink')
  for x in files:
   p=Path(d)/x;n=p.relative_to(tree).as_posix();check(n in wanted and p.is_file() and not p.is_symlink(),'unplanned checkout materialized: '+n)
   check(wanted[n][1]==blob(p.read_bytes()),'source Git blob mismatch: '+n);got[n]=wanted[n]
 check(got==wanted,'checkout missing source files')
def audit_includes(tree,kind,rows,wanted):
 # Scan all selected Rust files, including build scripts. Verify every
 # static tracked include plus CARGO_MANIFEST_DIR concatenation. Generated
 # OUT_DIR and macro/template references are logged; no fake files injected.
 counts={'static':0,'generated':0,'macro_or_template':0,'test_archive':0,'unresolved_template':0,'build_scripts':0,'path_attributes':0}
 calls=re.compile(r'\binclude(?:_bytes|_str)?!\s*[({\[]')
 direct=re.compile(r'\s*"([^"\n]+)"')
 manifest=re.compile(r'\s*concat!\s*\(\s*env!\s*\(\s*"CARGO_MANIFEST_DIR"\s*\)\s*,\s*"([^"\n]+)"\s*\)',re.S)
 def require_path(src,dst):
  if dst not in rows:
   # Generated source templates in string literals/tests can name paths
   # generated only at run/build time. Do not fetch anything on this evidence.
   counts['unresolved_template']+=1
   print('QA_INCLUDE_UNTRACKED_TEMPLATE_OR_GENERATED',kind,src,dst)
   return
  counts['static']+=1
  if (src,dst) in TEST_ONLY_OMISSIONS:
   check(dst not in wanted,'test archive unexpectedly materialized')
   counts['test_archive']+=1;return
  check(dst in wanted and (tree/dst).is_file(),'tracked compile include missing from safe plan: '+src+' -> '+dst)
 for n in sorted(wanted):
  p=tree/n
  if p.suffix!='.rs':continue
  if p.name=='build.rs':counts['build_scripts']+=1
  text=p.read_text()
  for m in re.finditer(r'#\s*\[\s*path\s*=\s*"([^"\n]+)"\s*\]',text):
   target=posixpath.normpath(posixpath.join(posixpath.dirname(n),m[1]))
   if target in rows:
    check(target in wanted and (tree/target).is_file(),'tracked path attribute omitted: '+n+' -> '+target)
    counts['path_attributes']+=1
  for m in calls.finditer(text):
   line_start=text.rfind('\n',0,m.start())+1
   if re.match(r'^\s*//',text[line_start:m.start()]):continue
   expr=text[m.end():m.end()+1024]
   a=direct.match(expr)
   if a:
    require_path(n,posixpath.normpath(posixpath.join(posixpath.dirname(n),a[1])));continue
   a=manifest.match(expr)
   if a:
    cur=PurePosixPath(n).parent
    while str(cur)!='.' and str(cur/'Cargo.toml') not in wanted:cur=cur.parent
    require_path(n,posixpath.normpath(posixpath.join(str(cur),a[1].lstrip('/'))));continue
   if re.match(r'\s*concat!\s*\(\s*env!\s*\(\s*"OUT_DIR"',expr):counts['generated']+=1
   else:counts['macro_or_template']+=1
 print('QA_TRACKED_COMPILE_INPUTS_VERIFIED',kind,json.dumps(counts,sort_keys=True))
def copy_std(tree,receipt,dst):
 r=json.loads(receipt.read_text());check(r['rev']==PINS['sdk'][1] and r['kind']=='sdk' and git(tree,'rev-parse','HEAD').decode().strip()==r['rev'],'wrong std source')
 wanted=r['files'];verify(tree,wanted);check(dst.is_dir() and not any(dst.iterdir()),'private std tree not empty')
 for n,(mode,dig) in sorted(wanted.items()):
  s=tree/n;p=dst/n;p.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(s,p);p.chmod(0o755 if mode=='100755' else 0o644)
 verify(dst,wanted);print('STD_PRISTINE_SELECTED_SOURCE_COPY',len(wanted))
def vendor(tree,receipt,cargo_home):
 r=json.loads(receipt.read_text());rev=PINS['signer'][1]
 check(r['rev']==rev and r['kind']=='signer' and git(tree,'rev-parse','HEAD').decode().strip()==rev,'wrong signed verifier identity')
 verify(tree,r['files']);source=tree/SIGNER;root=tomllib.loads((tree/'Cargo.toml').read_text());original=(source/'Cargo.toml').read_text()
 pkg=tomllib.loads(original);inherit=root['workspace']['package'];lints=root['workspace']['lints']
 check([k for k,v in pkg['package'].items() if v=={'workspace':True}]==['edition','license','rust-version'] and pkg['lints']=={'workspace':True},'unexpected workspace inheritance')
 # Same Cargo semantics as original workspace; Rust files and public keys are
 # copied byte-for-byte, source remains the exact original Git revision in Cargo.lock.
 normalized=original
 for k in ('edition','license','rust-version'):
  a=k+'.workspace = true';check(normalized.count(a)==1,'manifest inheritance anchor');normalized=normalized.replace(a,k+' = '+json.dumps(inherit[k]))
 check(normalized.count('[lints]\nworkspace = true')==1,'lints anchor')
 normalized=normalized.replace('[lints]\nworkspace = true','\n'.join('[lints.'+k+']\n'+'\n'.join(n+' = '+json.dumps(v) for n,v in rows.items()) for k,rows in lints.items()))
 out=tomllib.loads(normalized);check(out['dependencies']==pkg['dependencies'] and out['target']==pkg['target'] and out['lints']==lints,'verifier Cargo semantics drift')
 d=cargo_home/'hpe-verified-git';p=d/'horizon-release-sign-0.1.0';p.mkdir(parents=True,exist_ok=False)
 files={}
 for n,(mode,dig) in r['files'].items():
  if not n.startswith(SIGNER):continue
  rel=n[len(SIGNER):];f=p/rel;f.parent.mkdir(parents=True,exist_ok=True)
  raw=(tree/n).read_bytes();check(blob(raw)==dig,'verifier source changed: '+rel);f.write_bytes(normalized.encode() if rel=='Cargo.toml' else raw);files[rel]=sha(f)
 (p/'.cargo-checksum.json').write_text(json.dumps({'package':None,'files':files},sort_keys=True))
 config=cargo_home/'config.toml';check(not config.exists(),'ambient cargo source replacement')
 config.write_text('[source.hpe-reviewed-verifier]\ngit = "https://github.com/horizon-rust/horizon.git"\nrev = "'+rev+'"\nreplace-with = "hpe-reviewed-source-dir"\n[source.hpe-reviewed-source-dir]\ndirectory = '+json.dumps(str(d))+'\n')
 print('SIGNED_VERIFIER_EXACT_GIT_SOURCE_REPLACEMENT',rev,len(files))
def std_script(original,out):
 check(sha(original)=='b243e22f69dba498f7bad056cbd197cc06f18bf404a46af5be248097ed9db91d','exact Build71 std shell drift')
 old='git -C "$sdk" archive --format=tar 7ec3f5b46c2cd06bff377e8080bffef3e7edff19 | tar -xf - -C "$W/source"'
 new='python3 "$HPE_QA_SOURCES" copy-std "$sdk" "$HPE_QA_SDK_MANIFEST" "$W/source"'
 src=original.read_text();check(src.count(old)==1 and out.parent==original.parent and not out.exists(),'unexpected isolated std copy stage')
 out.write_text(src.replace(old,new,1))
 print('STD_SOURCE_ACQUISITION_ONLY_REPLACED; native ABI and official member SHA gates unchanged')
if __name__=='__main__':
 op=sys.argv[1]
 if op=='checkout':checkout(Path(sys.argv[2]),sys.argv[3],Path(sys.argv[4]))
 elif op=='copy-std':copy_std(*(Path(x) for x in sys.argv[2:]))
 elif op=='std-script':std_script(*(Path(x) for x in sys.argv[2:]))
 elif op=='vendor':vendor(*(Path(x) for x in sys.argv[2:]))
 else:raise ValueError('unknown source operation')
