"""Generate exact reviewed B102 packager for the new version and build only.
All historical checks run in 0.24.38 mode; this late wrapper checks actual
0.25.0 Release metadata and preserves the pinned link/IPA verifier."""
from pathlib import Path
import hashlib,sys,ast
root=Path(sys.argv[1]).resolve();p=root/'scripts/original-runtime/build102/packaging.py'
data=p.read_bytes()
assert hashlib.sha256(data).hexdigest()=='c9b30a1c7bd3254069bddda34a488cf28b253b6351c8d7ee767ecde1519e366d'
s=data.decode()
def replace(a,b):
 global s
 assert s.count(a)==1,a
 s=s.replace(a,b,1)
replace("get('HPE_RELEASE_VERSION')=='0.24.38'","get('HPE_RELEASE_VERSION')=='0.25.0'")
replace("get('HPE_RELEASE_BUILD')=='102'","get('HPE_RELEASE_BUILD')=='119'")
a=next(l for l in s.splitlines() if l.startswith(" b='expected_identity(dict("))
assert 'internal_test_build=102' in a
replace(a,' b="candidate_identity(json.loads((HERE/\'production-lock.json\').read_text()),os.environ)"')
anchor="def need(test,why):\n if not test: raise RuntimeError(why)\n"
helper='''def candidate_identity(lock,env):
 need(lock.get("internal_test_build")==80,"reviewed historical B80 lock identity")
 need((env.get("HPE_RELEASE_VERSION"),env.get("HPE_RELEASE_BUILD"))==("0.25.0","119"),"exact candidate identity")
 return ("0.25.0","119")
'''
replace(anchor,anchor+helper)
replace("exec(compile(source.replace(a,b,1),str(old),'exec'),{'__file__':str(old),'__name__':'__main__'})",
        "exec(compile(source.replace(a,b,1),str(old),'exec'),{'__file__':str(old),'__name__':'__main__','candidate_identity':candidate_identity})")
q=p.with_name('packaging119.py');assert not q.exists()
tree=ast.parse(s,str(q))
nodes=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in {'need','candidate_identity'}]
ns={};exec(compile(ast.Module(body=nodes,type_ignores=[]),str(q),'exec'),ns)
check=ns['candidate_identity']
assert check({'internal_test_build':80},{'HPE_RELEASE_VERSION':'0.25.0','HPE_RELEASE_BUILD':'119'})==('0.25.0','119')
for lock,env in [
 ({'internal_test_build':80},{'HPE_RELEASE_VERSION':'0.24.38','HPE_RELEASE_BUILD':'119'}),
 ({'internal_test_build':80},{'HPE_RELEASE_VERSION':'0.25.0','HPE_RELEASE_BUILD':'118'}),
 ({'internal_test_build':80},{'HPE_RELEASE_VERSION':'0.25.0','HPE_RELEASE_BUILD':'0119'}),
 ({'internal_test_build':81},{'HPE_RELEASE_VERSION':'0.25.0','HPE_RELEASE_BUILD':'119'})]:
 try:check(lock,env)
 except RuntimeError:pass
 else:raise AssertionError('wrong candidate identity accepted')
compile(s,str(q),'exec');q.write_text(s)
assert p.read_bytes()==data
print('HPE119_RELEASE_0250_PACKAGE_IDENTITY_PASS')
