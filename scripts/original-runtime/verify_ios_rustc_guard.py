#!/usr/bin/env python3
"""Assert actual Cargo invoked the guard for the native target Game crate."""
from ios_rustc_guard import FORBIDDEN
from pathlib import Path
import argparse,re
p=argparse.ArgumentParser();p.add_argument('log',type=Path);p.add_argument('phase',choices=['check','package']);a=p.parse_args()
assert a.log.is_file() and not a.log.is_symlink() and 0<a.log.stat().st_size<=4*1024*1024
lines=a.log.read_text().splitlines();seen=set()
for line in lines:
 m=re.fullmatch(r'(check|package) ([A-Za-z0-9_]{1,128})',line);assert m and m[2] not in FORBIDDEN
 if m[1]==a.phase:seen.add(m[2])
assert 'horizon_client' in seen,'actual iOS target Game compiler guard invocation absent'
print('HPE_IOS_TARGET_RUSTC_GUARD_VERIFIED phase='+a.phase+' target_crate_count='+str(len(seen)))
