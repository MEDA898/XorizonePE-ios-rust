"""Compile the actual safe mailbox and exact executable adapters, with native C ABI mocks.
Only the harness fakes iOS cfg on the host; the production Apple target uses real UIKit/C symbols.
"""
import os, subprocess, sys, tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve(); rustc=sys.argv[2] if len(sys.argv)>2 else 'rustc'
base=root/'engine/crates/horizon-client/src'
v=base/'game/visual_text.rs';s=(base/'game/visuals/scripts.rs').read_text();f=(base/'ios_ffi.rs').read_text()
assert '#![forbid(unsafe_code)]' in (base/'lib.rs').read_text()
assert 'unsafe extern' not in v.read_text() and 'unsafe {' not in v.read_text()
assert 'unsafe extern' not in s and 'unsafe {' not in s
assert s.count('crate::game::visual_text::copy_script_source(title, &p.source)')==1
start=f.index('#[cfg(target_os = "ios")]\nfn anchor_visual_field');end=f.index('/// # Safety\n/// The Swift sender keeps a terminated C string alive for this call only.',start)
adapters=f[start:end];assert adapters.count('unsafe extern "C"')==2
start=s.index('#[cfg(target_os="ios")]\nfn save_source_copy');end=s.index('impl Desk {',start);copy=s[start:end]
for x in ['install_anchor(anchor_visual_field)','install_script_copy(copy_visual_script_source)']:assert f.count(x)==1
h=r'''
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::sync::Mutex;
static ANCHORS: Mutex<Vec<(u64,[f32;4],i32)>> = Mutex::new(Vec::new());
static FILE_CALLS: Mutex<Vec<(String,i32,String,Vec<u8>)>>=Mutex::new(Vec::new());
#[unsafe(no_mangle)]
extern "C" fn hpe_visuals_anchor(id:u64,x:f32,y:f32,w:f32,h:f32,world:i32) {
    ANCHORS.lock().unwrap().push((id,[x,y,w,h],world));
}
#[unsafe(no_mangle)]
extern "C" fn hpe_user_files_v1(home:*const c_char,kind:c_int,title:*const c_char,bytes:*const c_void,size:usize)->c_int {
    let (home,title,source)=unsafe {(CStr::from_ptr(home).to_str().unwrap().to_owned(),CStr::from_ptr(title).to_str().unwrap().to_owned(),std::slice::from_raw_parts(bytes.cast::<u8>(),size).to_vec())};
    let result=if title=="reject" { 22 } else { 0 };
    FILE_CALLS.lock().unwrap().push((home,kind,title,source));result
}
mod game {
    #![forbid(unsafe_code)]
    #[path="__VISUAL_TEXT__"] pub mod visual_text;
    struct Package {title:String,source:String}
    __COPY__
    #[test]
    fn c23_ios_host_roundtrip() {
        super::ANCHORS.lock().unwrap().clear();super::FILE_CALLS.lock().unwrap().clear();
        let p=Package{title:"..Луна:Night".into(),source:"return 'Луна'\n".into()};
        assert!(!save_source_copy(&p)); // missing host: fail closed
        visual_text::install(|_,_,_,_|true);
        let id=visual_text::begin("",0,false).unwrap();
        visual_text::anchor(id,[20.,10.,40.,20.],[80.,40.],true);
        assert!(super::ANCHORS.lock().unwrap().is_empty());
        visual_text::install_anchor(super::anchor_visual_field);
        visual_text::install_script_copy(super::copy_visual_script_source);
        visual_text::anchor(id+1,[20.,10.,40.,20.],[80.,40.],true); // stale token
        visual_text::anchor(id,[20.,10.,40.,20.],[0.,40.],true); // invalid size
        visual_text::anchor(id,[20.,10.,40.,20.],[80.,40.],true);
        visual_text::anchor(id,[20.,10.,40.,20.],[80.,40.],false);
        visual_text::close(id);
        visual_text::anchor(id,[20.,10.,40.,20.],[80.,40.],true);
        assert_eq!(*super::ANCHORS.lock().unwrap(),vec![(id,[0.25,0.25,0.5,0.5],1),(id,[0.25,0.25,0.5,0.5],0)]);
        assert!(save_source_copy(&p));
        assert!(save_source_copy(&Package{title:"...".into(),source:"return".into()}));
        assert!(!save_source_copy(&Package{title:"reject".into(),source:"return".into()}));
        assert!(!save_source_copy(&Package{title:"bad\0name".into(),source:"return".into()}));
        let calls=super::FILE_CALLS.lock().unwrap();
        assert_eq!(calls.len(),3);assert_eq!(calls[0],("/hpe-test-home".into(),1,"Луна-Night".into(),p.source.as_bytes().to_vec()));
        assert_eq!(calls[1].2,"Script");assert_eq!(calls[2].2,"reject");
    }
}
__ADAPTERS__
'''.replace('__VISUAL_TEXT__',str(v)).replace('__COPY__',copy).replace('__ADAPTERS__',adapters)
with tempfile.TemporaryDirectory(prefix='hpe-c23-ffi-') as td:
 p=Path(td)/'test.rs';p.write_text(h);exe=Path(td)/'test';subprocess.run([rustc,'--edition=2024','--test','--cfg','target_os="ios"','-Aexplicit_builtin_cfgs_in_flags',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe),'--test-threads=1'],env={**os.environ,'HOME':'/hpe-test-home'},check=True)
print('HPE_C23_SAFE_IOS_FFI_SMOKE_PASS')
