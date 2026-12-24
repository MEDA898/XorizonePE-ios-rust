#!/usr/bin/env python3
"""Cargo RUSTC_WRAPPER: enforce no *target* native Wasm compiler before rustc.
Independent of Cargo metadata/tree evidence. Host-only build tools are not
target-linked. This guard never modifies compiler arguments or guest files.
"""
from pathlib import Path
import os,re,stat,sys
TARGET='aarch64-apple-ios'
FORBIDDEN=frozenset(('wasmtime_cranelift','wasmtime_internal_cranelift',
 'wasmtime_winch','wasmtime_internal_winch','cranelift_codegen',
 'cranelift_jit','cranelift_native','cranelift_frontend','cranelift_module',
 'cranelift_object','winch_codegen','winch'))
def refuse(code,crate=None):
 print('HPE_IOS_TARGET_RUSTC_REFUSED code='+code+(' crate='+crate if crate else ''),file=sys.stderr)
 raise SystemExit(86)
def single_flag(args,name):
 vals=[]
 for i,a in enumerate(args):
  if a==name:
   if i+1>=len(args) or args[i+1].startswith('-'):refuse('MALFORMED_FLAG')
   vals.append(args[i+1])
  elif a.startswith(name+'='):vals.append(a[len(name)+1:])
 if len(vals)>1:refuse('DUPLICATE_FLAG')
 return vals[0] if vals else None
def record(phase,crate):
 path=os.environ.get('HPE_IOS_TARGET_RUSTC_LOG','')
 if phase not in ('check','package') or not path or not Path(path).is_absolute():refuse('AUDIT_DESTINATION')
 try:
  fd=os.open(path,os.O_WRONLY|os.O_APPEND|os.O_CREAT|os.O_NOFOLLOW,0o600)
  try:
   if not stat.S_ISREG(os.fstat(fd).st_mode):refuse('AUDIT_FILE')
   os.write(fd,(phase+' '+crate+'\n').encode())
  finally:os.close(fd)
 except OSError:refuse('AUDIT_FILE')
def main():
 if len(sys.argv)<2:refuse('COMPILER_MISSING')
 compiler,args=sys.argv[1],sys.argv[2:]
 if single_flag(args,'--target')==TARGET:
  crate=single_flag(args,'--crate-name')
  if crate is None:
   # Rustc version/target queries may lack a crate name; never allow a
   # nameless actual target compilation.
   if not any(a in ('--version','-V','-vV','--print') or a.startswith('--print=') for a in args):refuse('CRATE_MISSING')
  else:
   if not re.fullmatch(r'[A-Za-z0-9_]{1,128}',crate):refuse('CRATE_IDENTITY')
   if crate in FORBIDDEN:refuse('NATIVE_COMPILER',crate)
   record(os.environ.get('HPE_IOS_TARGET_RUSTC_PHASE',''),crate)
 os.execvp(compiler,[compiler,*args])
if __name__=='__main__':main()
