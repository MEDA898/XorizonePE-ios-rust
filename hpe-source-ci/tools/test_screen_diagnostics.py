#!/usr/bin/env python3
"""Offline source guards and synthetic log gate tests, not a Game/JEI run."""
import pathlib,runpy,subprocess,sys,tempfile,tomllib,unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
TOOLS=ROOT/"tools"
profile=runpy.run_path(str(TOOLS/"check-pulley-profile.py"))["has_pulley_opt3"]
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
        self.assertIn('match screen_wire::real_screen_closing(&screen)',probe)
    def test_performance_profile_only_interpreter_aot(self):
        cargo=tomllib.loads((ROOT/"world-lab"/"Cargo.toml").read_text())
        self.assertEqual(cargo["profile"],{"dev":{"package":{"pulley-interpreter":{"opt-level":3}}}})
        lock=tomllib.loads((ROOT/"world-lab"/"Cargo.lock").read_text())
        self.assertEqual([x["version"] for x in lock["package"] if x["name"]=="pulley-interpreter"],["50.0.4"])
        runtime=(ROOT/"bridge-lab"/"patches"/"runtime.rs.patch").read_text()
        self.assertIn('config.target("pulley64")',runtime)
        self.assertIn('.cranelift_opt_level(wasmtime::OptLevel::None)',runtime)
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
    def test_screen_log_fixed_milestones_no_private_paths_or_body(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"process.log"
            p.write_text("https://example.test/PRIVATE_TOKEN\nHPE_SCREEN_CLOSE_REQUESTED bytes=12345\nHPE_SCREEN_CLOSE_KEY_RETURN playing=true\nHPE_SCREEN_CLOSING_OBSERVED\nHPE_SCREEN_CLOSING_DISPATCHED\nHPE_SCREEN_PROCESS_RESULT mode=fixture code=0 screenshot=true lifecycle=true\nActual screenshot markers: size=800x600, magenta=1536, green=256\nHPE_SCREEN_ABORT code=PRIVATE_TOKEN\nHPE_SCREEN_PROCESS_RESULT mode=PRIVATE_TOKEN code=0 screenshot=true lifecycle=true\n")
            s=subprocess.check_output([sys.executable,str(TOOLS/"report.py"),"screen-independent-fixture",str(p),"0"],text=True)
            self.assertIn("HPE_SCREEN_CLOSE_REQUESTED bytes=12345",s)
            self.assertIn("HPE_SCREEN_CLOSING_DISPATCHED",s)
            self.assertIn("HPE_SCREEN_PROCESS_RESULT mode=fixture code=0 screenshot=true lifecycle=true",s)
            self.assertIn("size=800x600, magenta=1536, green=256",s)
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
            p.write_text("PULLEY_AOT_PROFILE_REFUSED\nPULLEY_AOT_PROFILE_VERIFIED opt_level=PRIVATE_TOKEN\n")
            s=subprocess.check_output([sys.executable,str(TOOLS/"report.py"),"pulley-profile",str(p),"1"],text=True)
            self.assertIn("PULLEY_AOT_PROFILE_REFUSED",s)
            self.assertNotIn("PRIVATE_TOKEN",s)
if __name__=="__main__":unittest.main(verbosity=2)
