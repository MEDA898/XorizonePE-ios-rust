"""Derive Build104 packaging helpers from exact reviewed Build102 scripts.
No change to the historical gates, keys, or private companion input.
"""
from pathlib import Path
import hashlib
root=Path.cwd()
pack=root/'scripts/original-runtime/build102/packaging.py'
private=root/'scripts/original-runtime/build102-private-companion/private_stage.py'
def adapt(p,digest,edits,out):
    data=p.read_bytes()
    if hashlib.sha256(data).hexdigest()!=digest: raise RuntimeError('historical script hash mismatch')
    for a,b in edits:
        if data.count(a)!=1: raise RuntimeError('exact version adaptation anchor missing')
        data=data.replace(a,b,1)
    q=p.with_name(out)
    if q.exists(): raise RuntimeError('unexpected helper already present')
    compile(data,str(q),'exec')
    q.write_bytes(data)
adapt(pack,'c9b30a1c7bd3254069bddda34a488cf28b253b6351c8d7ee767ecde1519e366d',[(b"get('HPE_RELEASE_BUILD')=='102'",b"get('HPE_RELEASE_BUILD')=='104'"),(b'internal_test_build=102)',b'internal_test_build=104)')],'packaging104.py')
adapt(private,'f0c17ac409d20f8f1293e05c713f3c3b371c93fe9bc498ecdd06614def353689',[(b"scripts/original-runtime/build102/packaging.py",b"scripts/original-runtime/build102/packaging104.py"),(b"Horizon-PE-0.24.38-build102.ipa.age",b"Horizon-PE-0.24.38-build104.ipa.age")],'private_stage104.py')
print('HPE_B104_VERSION_ADAPTATION_FROM_EXACT_B102_PASS')
