"""Run from a materialized host + engine root; accepts optional explicit rustc and swiftc via env."""
from pathlib import Path
import os,subprocess,re,shutil,tempfile,sys
root=Path(sys.argv[1]).resolve();test=Path(__file__).parent.resolve();legacy=Path(sys.argv[2]).read_text() if len(sys.argv)>2 else (test/'legacy_anchor.rs').read_text()
troot=root/'engine/crates/horizon-client-input/src/touch';src=root/'engine/crates/horizon-client/src/game';t=(src/'touch.rs').read_text()
def seg(start,end):
 assert t.count(start)==1,start
 k=t.index(start);return t[k:t.index(end,k)+len(end)]
def fn(name,indent=0):
 x=' '*indent
 m=re.search(r'^'+x+r'(?:pub\(super\) )?fn '+name+r'\(',t,re.M)
 assert m,name
 return t[m.start():t.index('\n'+x+'}',m.end())+len(x)+2]
with tempfile.TemporaryDirectory() as tmp:
 d=Path(tmp);(d/'touch/controls').mkdir(parents=True)
 for f in ['controls.rs','controls/tests.rs','icons.rs']:shutil.copy(troot/f,d/'touch'/f)
 for f in ['pe_keys.rs','pe_touch.rs']:shutil.copy(src/f,d/f)
 s=(test/'gap.rs').read_text().replace('__PENCIL__',seg('if layout.button_at(at) == Some(TouchButton::Edit) {','\n                }')).replace('__EDITOR_DISPATCH__',seg('if !self.pe_live_touch(&layout, &touch, at) {','if !self.pad.touch.editing() { self.pe_finish_live_editor(); }'))
 s=s.replace('__FRIEND_DISPATCH__',seg('if self.focused && super::voxel::shows_touch_hud()\n                    && self.pe_friend_tile(&layout)', '\n                }'))
 methods='touch_controls_layout pe_friend_tile pe_draw_friends touch_load pe_begin_live_editor pe_finish_live_editor pe_forward_editor_touch pe_capture_undo pe_record_undo pe_live_undo pe_live_touch pe_inspector_selection pe_editor_panel pe_editor_action pe_confirm_reset pe_key_start pe_draw_keys draw_touch_controls draw_touch_editor'
 items='draw_friends_button pe_key_step pe_hud_alpha touch_settings_path pe_atomic_write pe_editor_row faded draw_button draw_icon pe_face outline disc ring'
 s=s.replace('__METHODS__','\n'.join(fn(n,4) for n in methods.split())).replace('__ITEMS__','\n'.join(fn(n) for n in items.split())+'\n'+legacy.replace('fn friend_tile(', 'fn legacy_anchor(')+'\n'+seg('#[derive(Clone, Copy, PartialEq, Eq)]\nenum PeEditAction','    hideable: bool,\n}')+'\n'+ '\n'.join(re.findall(r'^const (?:LOOK_SPEED|FACE|FACE_PRESSED|EDGE|INK|INK_PRESSED|SELECTED|HIDDEN_EDGE|SHADE):.*?;',t,re.M)))
 (d/'harness.rs').write_text(s)
 run=lambda args,**kw:subprocess.run(args,check=True,cwd=d,**kw)
 run([os.getenv('RUSTC','rustc'),'--edition','2024','--test','harness.rs','-o','proof'])
 run([str(d/'proof'),'--test-threads=1'],env={**os.environ,'HPE_TEST_DIR':str(d/'saved')})
 (d/'swift-files').mkdir();run([os.getenv('SWIFTC','swiftc'),'-module-cache-path',str(d/'swift-cache'),str(root/'ios/TouchProfile.swift'),str(test/'Profile.swift'),'-o','host-check'])
 run([str(d/'host-check'),str(d/'swift-files')]);run([os.getenv('SWIFTC','swiftc'),'-frontend','-parse',str(root/'ios/TouchEditor.swift')])
