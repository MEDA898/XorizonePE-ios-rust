"""Actual Rust parser/CPU regressions and GPU host tests on the staged production engine.

A hosted Mac may have no Metal adapter, or lack a specific shader storage capability.
A skipped GPU branch is explicitly marked and requires real-device validation.
Rust compilation failures, device initialization failures and failed assertions always fail CI.
"""
from pathlib import Path
import os,re,subprocess,sys
def need(ok,msg):
    if not ok:raise RuntimeError(msg)
root=Path(sys.argv[1]).resolve()
stage=Path(__file__).resolve().with_name('stage_shader.py')
subprocess.run([sys.executable,str(stage),str(root),'verify'],check=True)
engine=root/'engine'
host=subprocess.check_output(['rustc','-Vv'],text=True).split('host: ',1)[1].splitlines()[0]
env=dict(os.environ)
env['CARGO_TARGET_DIR']=str(Path(env['RUNNER_TEMP'])/'hpe-b114-shader-tests')
def cargo(pkg,case,required=()):
    args=['cargo','test','--locked','--target',host,'-p',pkg,'--lib',case,'--','--nocapture','--test-threads=1']
    p=subprocess.Popen(args,cwd=engine,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1)
    lines=[]
    for line in p.stdout:
        print(line,end='',flush=True);lines.append(line)
    need(p.wait()==0,'shader cargo test failed: '+case)
    s=''.join(lines)
    need(re.search(r'test result: ok\. [1-9][0-9]* passed; 0 failed',s),'shader nonempty tests required: '+case)
    for x in required:need(x in s,'shader test lacks '+x+': '+case)
    return s
for case in ('buffer_size_options_reach_post_without_changing_other_properties','buffer_sizes_are_bounded'):
    cargo('horizon-shaders',case,['1 passed; 0 failed'])
cargo('horizon-client-render','memory_pressure_can_take_every_retired_handle_once',['1 passed; 0 failed'])
print('HPE_SHADER_CPU_PARSER_AND_ARENA_TESTS_PASS')

# Fixture::new has an explicit no-adapter return, but request_device errors panic.
# Thus this regression doubles as a genuine availability check without swallowing
# device failures, shader compilation, validation or pixel/resource assertions.
live=cargo('horizon-client-render','only_live_shader_images_and_storage_buffers_get_backing',['1 passed; 0 failed'])
no_gpu='Post destination test skipped: no GPU adapter' in live
has_gpu='Post destination adapter:' in live
need(no_gpu != has_gpu,'shader GPU availability verdict must be explicit and unambiguous')
if no_gpu:
    print('HPE_SHADER_HOST_GPU_UNAVAILABLE_NO_ADAPTER; GPU TESTS NOT VALIDATED; PHYSICAL IPHONE TEST REQUIRED')
else:
    # The legacy world target fixtures returned silently on device failure.
    # After an adapter has actually been obtained above, temporarily make only
    # their TEST harness fail-closed and log each of its 7 real GPU invocations.
    # Do not change any production code or the released source; check the staged
    # immutable SHA again after restoring exact bytes, even on a test failure.
    world=engine/'crates/horizon-client-render/src/gfx/pack_post/world_target_tests.rs'
    raw=world.read_bytes()
    old=b'''    let Ok(adapter) = pollster::block_on(instance.request_adapter(&Default::default())) else {
        return;
    };
    let Ok((device, queue)) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
        required_limits: adapter.limits(),
        ..Default::default()
    })) else {
        return;
    };'''
    strict=b'''    let adapter = pollster::block_on(instance.request_adapter(&Default::default()))
        .expect("world target adapter was available in host probe");
    let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
        required_limits: adapter.limits(),
        ..Default::default()
    })).expect("world target GPU request_device");
    eprintln!("HPE_SHADER_WORLD_GPU_REAL: {:?}", adapter.get_info());'''
    need(raw.count(old)==2,'unexpected world fixture adapter guard')
    try:
        world.write_bytes(raw.replace(old,strict))
        w=cargo('horizon-client-render','world_target_tests',['7 passed; 0 failed'])
        need(w.count('HPE_SHADER_WORLD_GPU_REAL:')==7,'all 7 world target GPU tests must actually get a GPU')
        print('HPE_SHADER_SEVEN_REAL_WORLD_TARGET_GPU_TESTS_PASS')
    finally:
        world.write_bytes(raw)
        subprocess.run([sys.executable,str(stage),str(root),'verify'],check=True)
    no_rgba='shader resource liveness test skipped: RGBA8 storage unavailable' in live
    no_ssbo='shader resource liveness: SSBO branch skipped without fragment storage' in live
    need(not (no_rgba and no_ssbo),'inconsistent shader capability result')
    actual_metal='backend: Metal' in live
    if no_rgba:
        print('HPE_SHADER_LIVENESS_GPU_UNAVAILABLE_RGBA8; IMAGE AND SSBO UNVALIDATED; PHYSICAL IPHONE TEST REQUIRED')
    elif no_ssbo:
        print('HPE_SHADER_LIVENESS_GPU_IMAGE_PASS_SSBO_UNAVAILABLE; PHYSICAL IPHONE TEST REQUIRED')
    else:
        print('HPE_SHADER_LIVENESS_REAL_IMAGE_AND_SSBO_GPU_PASS')
    # Existing GPU regressions may have device-feature-specific skips of their
    # own. Preserve every test and show original output, never mask failures;
    # don't report feature-specific results as a real test if the source skipped.
    for case in ('a_buffer_is_at_least_its_shaders_block','higher_shadowcolor_tests','shadow_faces_tests','single_side_tests','destination_tests'):
        out=cargo('horizon-client-render',case)
        need('Post destination test skipped: no GPU adapter' not in out,'GPU unexpectedly disappeared during shader regression: '+case)
        if re.search(r'(?im)^.*(?:test )?skipped.*(?:GPU|adapter|storage|feature|support).*$' ,out):
            print('HPE_SHADER_EXISTING_TEST_CAPABILITY_SKIP',case,'PHYSICAL IPHONE TEST REQUIRED')
    if actual_metal:
        print('HPE_SHADER_HOST_BACKEND_METAL')
    else:
        print('HPE_SHADER_HOST_BACKEND_NOT_METAL; PHYSICAL IPHONE TEST REQUIRED')
subprocess.run([sys.executable,str(stage),str(root),'verify'],check=True)
print('HPE_SHADER_REQUIRED_TESTS_COMPLETED; SEE EXPLICIT GPU VERDICT ABOVE')
