#!/usr/bin/env python3
"""Offline source guards and synthetic log gate tests, not a Game/JEI run."""
import pathlib,runpy,subprocess,sys,tempfile,tomllib,unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
TOOLS=ROOT/"tools"
profile_verify=runpy.run_path(str(TOOLS/"check-pulley-profile.py"))
profile=profile_verify["has_pulley_opt3"]
all_profiles=profile_verify["verify_aot_profile"]
EXPECTED=profile_verify["EXPECTED"]
class LabSourceTests(unittest.TestCase):
    def test_exact_native_observer_guard_and_callbacks(self):
        patch=(ROOT/"world-lab"/"patches"/"actual-native-screen-hooks.patch").read_text()
        probe=(ROOT/"world-lab"/"patches"/"hpe_screen_probe.rs").read_text()
        self.assertIn('-        if mod_api::mods().is_empty() {',patch)
        self.assertIn('+        #[cfg(not(feature="hpe-world-probe"))]\n+        let hpe_screen_observer = false;',patch)
        self.assertIn('+        if mod_api::mods().is_empty() && !hpe_screen_observer {',patch)
        self.assertIn('+        self.hpe_actual_screen_closing(screen);',patch)
        self.assertIn('+        self.hpe_actual_screen_post(batch, screen);',patch)
        self.assertIn('pub(super) fn hpe_actual_screen_observation_enabled(&self)->bool',probe)
        self.assertIn('env_enabled()&&self.options.offscreen&&!self.options.headless&&self.options.execution_role.is_client()&&STARTED.load',probe)
        self.assertIn('self.key_pressed(winit::keyboard::KeyCode::KeyE,winit::keyboard::KeyCode::KeyE)',probe)
        self.assertNotIn('self.screen=Screen::Playing',probe)
        self.assertIn('match screen_wire::real_screen_closing(&services,&screen)',probe)
    def test_true_foreground_before_stock_tooltips_not_post_renaming(self):
        patch=(ROOT/"world-lab"/"patches"/"game-world-and-screen-hooks.patch").read_text()
        self.assertIn("let view = self.screen_view(batch, Screen::Inventory);",patch)
        self.assertIn("let view = self.screen_view(batch, Screen::Creative);",patch)
        self.assertEqual(patch.count("self.hpe_actual_screen_foreground(batch, &view);"),2)
        self.assertLess(patch.index("Screen::Inventory"),patch.index("self.draw_carried(batch);"))
        self.assertLess(patch.index("Screen::Creative"),patch.index("for t in tabs.iter()"))
        wire=(ROOT/"recipe-lab"/"src"/"screen_wire.rs").read_text()
        self.assertIn("dispatch_screen_render_foreground(host,draw,view)",wire)
        self.assertIn("dispatch_screen_render_post(host,draw,view)",wire)
        self.assertNotIn("if s.jei{return Err",wire)
        self.assertIn("if refusal.is_some()||denied!=\"none\"",wire)
        fixture=(ROOT/"world-lab"/"screen-fixture.rs").read_text()
        self.assertIn("fn screen_render_foreground(",fixture)
        self.assertIn("fn screen_render_post(",fixture)
        self.assertIn("0xff00ffff",fixture)
        self.assertIn("0xffff00ff",fixture)
        png=(ROOT/"world-lab"/"check-marker-png.py").read_text()
        self.assertIn("magenta>30 and green>10 and cyan>30",png)
    def test_immutable_live_tables_and_exact_allowlist_fail_closed(self):
        wire=(ROOT/"recipe-lab"/"src"/"screen_wire.rs").read_text()
        self.assertIn("verify_actual_tables(&p,&evidence)?;",wire)
        self.assertIn("recipes:BTreeMap<String,Arc<[Recipe]>>",wire)
        self.assertIn("Content::read(installed,pkg)?",wire)
        self.assertIn("canon.starts_with(&self.base)",wire)
        self.assertIn("old_draw_stack(self.live.items,stack)",wire)
        self.assertIn("item_index.by_key.get(&stack.item())",wire)
        self.assertIn("item_index.by_key.get(&k)",wire)
        self.assertIn("item_index.by_id.get(id)",wire)
        self.assertIn("actual SDK item registry order differs",wire)
        self.assertIn("sdk_wasm::hpe_named_gate_probe()?",wire)
        self.assertIn("actual old item hover-name snapshot incomplete",wire)
        self.assertIn("pe_world::nbt::write_network",wire)
        self.assertIn("sdk_core::nbt::read_network",wire)
        self.assertIn("KeysBackend for ScreenReadOnlyHost",wire)
        allow=wire.split("const READ_ONLY_IMPORTS:",1)[1].split("];",1)[0]
        self.assertIn('"Backend::item_key_id"',allow)
        self.assertIn('"Host::recipes_of_type"',allow)
        self.assertIn('"ClientHost::hover_name"',allow)
        for forbidden in ('"ClientHost::give"','"Host::commands"','"ClientHost::send_chat"','"ClientHost::set_setting"','"Host::data_files"','"DrawContext::sprite"'):
            self.assertNotIn(forbidden,allow)
        self.assertNotIn("with_load_budget",wire)
    def test_performance_profile_selective_aot_no_guest_limit_change(self):
        cargo=tomllib.loads((ROOT/"world-lab"/"Cargo.toml").read_text())
        wanted={name:{"opt-level":level} for name,_,level,_ in EXPECTED}
        self.assertEqual(cargo["profile"],{"dev":{"package":wanted}})
        lock=tomllib.loads((ROOT/"world-lab"/"Cargo.lock").read_text())
        self.assertEqual([x["version"] for x in lock["package"] if x["name"]=="pulley-interpreter"],["50.0.4"])
        self.assertEqual([x["version"] for x in lock["package"] if x["name"]=="wasmtime"],["50.0.4"])
        self.assertEqual([x["version"] for x in lock["package"] if x["name"]=="serde_json"],["1.0.157"])
        runtime=(ROOT/"bridge-lab"/"patches"/"runtime.rs.patch").read_text()
        self.assertIn('config.target("pulley64")',runtime)
        self.assertIn('.cranelift_opt_level(wasmtime::OptLevel::Speed)',runtime)
        self.assertIn('config.epoch_interruption(ENGINE_CONFIG.1);',runtime)
        changed=[l for l in runtime.splitlines() if l.startswith(("+","-")) and not l.startswith(("+++","---"))]
        self.assertFalse(any("CALL_BUDGET.load" in l or "0 => 100," in l or "epoch_interruption(" in l for l in changed))
        wire=(ROOT/"recipe-lab"/"src"/"world_wire.rs").read_text()
        self.assertIn('if diagnostic{30_000}else{100}',wire)
        self.assertIn('if small&&diagnostic{return Err',wire)
        runner=(ROOT/"ci-runner.sh").read_text()
        self.assertIn("cargo build --locked --offline --verbose",runner)
        self.assertIn('stage pulley-profile python3',runner)
        self.assertIn('if [[ "$screen" == 0 ]]; then',runner)
    def test_rustc_flags_verified_not_inferred_from_profile_text(self):
        good="     Running `/private/rustc --crate-name pulley_interpreter --edition=2024 -C opt-level=3 -C strip=debuginfo`\n"
        self.assertTrue(profile([good]))
        self.assertTrue(profile([good.replace("-C opt-level", "-Copt-level")]))
        for line in (good.replace("opt-level=3","opt-level=0"),good.replace("-C opt-level=3 ",""),good.replace("pulley_interpreter","other_pulley_interpreter"),good.replace("Running","Compiling"),good.replace("-C strip=debuginfo","-C opt-level=0")):
            with self.subTest(line=line):self.assertFalse(profile([line]))
        self.assertFalse(profile([good,good.replace("opt-level=3","opt-level=2")]))
    def test_full_aot_flags_and_exact_host_origins(self):
        lines=[f"     Running `/private/rustc --crate-name {crate} --edition=2024 /private{origin}src/lib.rs -C opt-level={level} -C strip=debuginfo`\n" for _,crate,level,origin in EXPECTED]
        self.assertEqual(all_profiles(lines),(True,{x[0] for x in EXPECTED}))
        self.assertFalse(all_profiles(lines[:-1])[0])
        for i in range(len(lines)):
            bad=lines.copy();bad[i]=bad[i].replace(f"opt-level={EXPECTED[i][2]}","opt-level=0")
            self.assertFalse(all_profiles(bad)[0])
            wrong_origin=lines.copy();wrong_origin[i]=wrong_origin[i].replace(EXPECTED[i][3],"/untrusted/else/")
            self.assertFalse(all_profiles(wrong_origin)[0])
        old_core="     Running `/private/rustc --crate-name horizon_core /private/old/engine/crates/horizon-core/src/lib.rs -C opt-level=0`\n"
        self.assertTrue(all_profiles(lines+[old_core])[0])
        self.assertFalse(all_profiles(lines+[lines[0].replace("opt-level=3","opt-level=2")])[0])
    def test_prebound_gate_counts_only_attempts_never_bypasses_sdk(self):
        runtime=(ROOT/"bridge-lab"/"patches"/"runtime.rs.patch").read_text()
        self.assertIn("struct HpeBoundImport",runtime)
        self.assertIn("calls: Arc<AtomicU64>",runtime)
        self.assertIn("fetch_update(Ordering::Relaxed, Ordering::Relaxed",runtime)
        self.assertIn("(count!=0).then",runtime)
        self.assertIn("policy.bind(key)",runtime)
        self.assertIn("hpe_named_host(caller,gate.as_ref(),id,ptr,len,out,cap)",runtime)
        self.assertIn("if let Some(gate)=gate { gate.check()?; }",runtime)
        self.assertIn("host(caller,id,ptr,len,out,cap)",runtime)
        self.assertIn("if !self.allowed",runtime)
        self.assertIn("mobile host policy refused import binding",runtime)
        self.assertIn("uninvoked import was counted",runtime)
        self.assertIn("bound imports failed shared attempt/deny audit",runtime)
        hot=runtime.split("impl HpeBoundImport {",1)[1].split("impl HpeHostAccess {",1)[0]
        self.assertNotIn(".lock()",hot)
        self.assertNotIn(".to_owned()",hot)
        self.assertNotIn(".to_string()",hot)
    def test_screen_log_fixed_milestones_no_private_paths_or_body(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"process.log"
            p.write_text("https://example.test/PRIVATE_TOKEN\nHPE_SDK_HOOK_STATS hook=foreground result=stopped elapsed_us=10000 calls=12 unsupported=Host::data_files\nHPE_SDK_HOOK_CALL hook=foreground service=DrawContext::size count=1\nHPE_SDK_HOOK_STATS hook=foreground result=stopped elapsed_us=10000 calls=12 unsupported=PRIVATE/TOKEN\nHPE_BOUND_ACCESS_GATE_VERIFIED\nHPE_ITEM_INDEX_VERIFIED keys=1658 names=1657 registries=127\nHPE_SCREEN_CLOSE_REQUESTED bytes=12345\nHPE_SCREEN_CLOSE_KEY_RETURN playing=true\nHPE_SCREEN_CLOSING_OBSERVED\nHPE_SCREEN_CLOSING_DISPATCHED\nHPE_SCREEN_PROCESS_RESULT mode=fixture code=0 screenshot=true lifecycle=true\nActual screenshot markers: size=800x600, magenta=1536, green=256, cyan=768\nHPE_SCREEN_ABORT code=PRIVATE_TOKEN\nHPE_SCREEN_PROCESS_RESULT mode=PRIVATE_TOKEN code=0 screenshot=true lifecycle=true\n")
            s=subprocess.check_output([sys.executable,str(TOOLS/"report.py"),"screen-independent-fixture",str(p),"0"],text=True)
            self.assertIn("HPE_SCREEN_CLOSE_REQUESTED bytes=12345",s)
            self.assertIn("HPE_BOUND_ACCESS_GATE_VERIFIED",s)
            self.assertIn("HPE_ITEM_INDEX_VERIFIED keys=1658 names=1657 registries=127",s)
            self.assertIn("unsupported=Host::data_files",s)
            self.assertIn("service=DrawContext::size count=1",s)
            self.assertNotIn("PRIVATE/TOKEN",s)
            self.assertIn("HPE_SCREEN_CLOSING_DISPATCHED",s)
            self.assertIn("HPE_SCREEN_PROCESS_RESULT mode=fixture code=0 screenshot=true lifecycle=true",s)
            self.assertIn("size=800x600, magenta=1536, green=256, cyan=768",s)
            self.assertNotIn("PRIVATE_TOKEN",s)
            self.assertNotIn("evidence screen_pixels",s)
    def test_failure_result_not_success_and_profile_gate(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"log"
            p.write_text("HPE_SCREEN_PROCESS_RESULT mode=fixture code=124 screenshot=true lifecycle=false\nHPE_SCREEN_ABORT code=CLOSING_TIMEOUT\n")
            s=subprocess.check_output([sys.executable,str(TOOLS/"report.py"),"screen-independent-fixture",str(p),"4"],text=True)
            self.assertIn("code=124 screenshot=true lifecycle=false",s)
            self.assertIn("code=CLOSING_TIMEOUT",s)
            self.assertNotIn("evidence screen_lifecycle",s)
            p.write_text("PULLEY_AOT_PROFILE_REFUSED\nHPE_AOT_PROFILE_REFUSED matched=2\nHPE_AOT_PROFILE_VERIFIED package=wasmtime opt_level=3\nHPE_AOT_PROFILE_VERIFIED package=horizon-mod-wasm opt_level=2\nHPE_AOT_PROFILE_VERIFIED package=PRIVATE_TOKEN opt_level=3\nHPE_AOT_PROFILE_VERIFIED package=wasmtime opt_level=0\nPULLEY_AOT_PROFILE_VERIFIED opt_level=PRIVATE_TOKEN\n")
            s=subprocess.check_output([sys.executable,str(TOOLS/"report.py"),"pulley-profile",str(p),"1"],text=True)
            self.assertIn("PULLEY_AOT_PROFILE_REFUSED",s)
            self.assertIn("HPE_AOT_PROFILE_REFUSED matched=2",s)
            self.assertIn("package=wasmtime opt_level=3",s)
            self.assertIn("package=horizon-mod-wasm opt_level=2",s)
            self.assertNotIn("package=wasmtime opt_level=0",s)
            self.assertNotIn("PRIVATE_TOKEN",s)
if __name__=="__main__":unittest.main(verbosity=2)
