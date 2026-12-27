"""Audit C15 direct link to the already pinned Wasmi, in addition to the complete unchanged B80 graph proof."""
import hashlib,json,subprocess,sys,tomllib
from pathlib import Path
root=Path.cwd()
here=Path(__file__).resolve().parent
def need(test,why):
 if not test:raise RuntimeError(why)
def digest(b):return hashlib.sha256(b).hexdigest()
raw=(root/'engine/Cargo.lock').read_bytes()
old=(here.parent/'engine.Cargo.lock').read_bytes() if (here.parent/'engine.Cargo.lock').is_file() else Path(sys.argv[-1]).read_bytes()
need(digest(old)=='7b309ee4f9cb8486b8f6fdc5dc481a1aea9d71126ed264f7dcca60d319d2b36c','exact B80 lock')
need(digest(raw)=='ac0837a04bc0334e8458ec8b6f1a50a7f0b2959d94bafb4add6f15da95506e39','exact C15 lock')
base=tomllib.loads(old.decode());new=tomllib.loads(raw.decode())
p=[v for v in base['package'] if v['name']=='horizon-client']
need(len(p)==1 and 'wasmi' not in p[0]['dependencies'],'exact prior client dependency')
p[0]['dependencies'].append('wasmi');p[0]['dependencies'].sort()
need(base==new,'lock changes beyond one existing Wasmi edge')
wasm=root/'engine/crates/horizon-client/src/game/visuals/scripts/lua.wasm'
need(digest(wasm.read_bytes())=='f74349f822b1feab2ef6a32689bc3059a6e3419d6e9e2e5c865aece5ab366f2d','exact reviewed Lua Wasm')
if sys.argv[1]=='lock':print('HPE_C15_EXACT_LUA_LOCK_PASS');sys.exit(0)
need(sys.argv[1]=='active' and len(sys.argv)==3,'args')
prior=json.loads(Path(sys.argv[2]).read_text())
cmd=['cargo','metadata','--locked','--manifest-path','engine/Cargo.toml','--format-version','1','--filter-platform','aarch64-apple-ios','--features','horizon-client/pe-orbital-preview,horizon-client/pe-original-code-runtime']
actual=json.loads(subprocess.check_output(cmd,timeout=120))
a={n['id']:n for n in prior['resolve']['nodes']};b={n['id']:n for n in actual['resolve']['nodes']}
need(a.keys()==b.keys(),'active package identity drift')
packages={p['id']:p for p in actual['packages']}
client=[i for i in a if packages[i]['name']=='horizon-client' and Path(packages[i]['manifest_path']).resolve()==(root/'engine/crates/horizon-client/Cargo.toml').resolve()]
need(len(client)==1,'active client identity')
client=client[0]
interp=[i for i in a if packages[i]['name']=='wasmi' and packages[i]['version']=='2.0.6']
need(len(interp)==1,'Wasmi version/pin')
interp=interp[0]
for k in a:
 x,y=a[k],b[k]
 if k==client:
  need(set(y['dependencies'])==set(x['dependencies'])|{interp},'unexpected client dependency IDs')
  added=[d for d in y['deps'] if d not in x['deps']]
  need(len(added)==1 and added[0]['pkg']==interp and added[0]['name']=='wasmi' and all(t['kind'] is None for t in added[0]['dep_kinds']),'wrong direct Wasmi dependency')
  y=dict(y);y['deps']=[d for d in y['deps'] if d not in added];y['dependencies']=[i for i in y['dependencies'] if i!=interp]
 need(set(x['features'])==set(y['features']),'feature drift '+k)
 need(set(x['dependencies'])==set(y['dependencies']) and {json.dumps(d,sort_keys=True) for d in x['deps']}=={json.dumps(d,sort_keys=True) for d in y['deps']},'dependency drift '+k)
print('HPE_C15_ACTUAL_APPLE_GRAPH_PASS same selected package identities, features and dependency edges plus exact client->Wasmi')
