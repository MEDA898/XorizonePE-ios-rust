use horizon_scripts_tests::host::*;
fn error(src: &str) -> String {
    Vm::new(src).err().expect("rejected source")
}
fn event(i: u8) -> [f32; 10] {
    [i as f32, 0., 0., 1., 0.016, 20., 60., 3., 0., 0.]
}
#[test]
fn simple() {
    let mut vm = Vm::new(
        r#"local m=hv.module("Hello")
        local h=hv.hud(m,"Stats",0.5,0.4)
        hv.on(m,"draw",function(e)
          hv.text(h,1,2,string.format("FPS %d",e.fps),14,0x11ccffff)
        end)"#,
    )
    .unwrap();
    let ops = vm.event(event(1)).unwrap();
    assert_eq!(ops[0].text, "FPS 60");
    assert_eq!(ops[0].rgba, [17, 204, 255, 255]);
}
#[test]
fn reject() {
    for code in [
        "not lua",
        "while true do end",
        "error('my failure')",
        "local s=string.rep('z',3000000)",
        "require('os')",
        "io.open('a')",
        "os.execute()",
    ] {
        println!("{code} -> {}", error(code));
    }
}
#[test]
fn probes() {
    for body in [
        "",
        "hv.on(m,'draw',function(e) end)",
        "local h=hv.hud(m,'HUD',0.2,0.4);hv.on(m,'draw',function(e) hv.text(h,1,2,'Hello',14) end)",
    ] {
        println!("probe {body}");
        let mut vm = Vm::new(&format!("local m=hv.module('Hi');{body}")).unwrap();
        println!("first {:?}", vm.event(event(1)));
        println!("second {:?}", vm.event(event(1)));
    }
}

#[test]
fn isolated_globals_and_sticky_failure() {
    let mut a = Vm::new(
        "leak='secret'; local x=hv.module('A');hv.on(x,'draw',function(e) while true do end end)",
    )
    .unwrap();
    let mut b=Vm::new("assert(leak==nil and debug==nil and io==nil and os==nil and package==nil and require==nil and dofile==nil and load==nil and loadfile==nil and string.dump==nil);local m=hv.module('B')").unwrap();
    assert!(a.event(event(1)).unwrap_err().contains("quota"));
    assert_eq!(a.event(event(1)).unwrap_err(), "stopped");
    assert!(b.event(event(1)).unwrap().is_empty());
}
#[test]
fn reject_nonlocal_draw_and_oversize() {
    let mut a=Vm::new("local m=hv.module('A');local n=hv.module('B');local h=hv.hud(m,'H',0,0);hv.on(n,'draw',function(e) hv.text(h,0,0,'foreign',10) end)").unwrap();
    assert!(a.event(event(1)).is_err());
    let mut b=Vm::new("local m=hv.module('A');local h=hv.hud(m,'H',0,0);hv.on(m,'draw',function(e) for k=1,97 do hv.disk(h,0,0,5) end end)").unwrap();
    assert!(b.event(event(1)).is_err());
    for code in [
        "\u{1b}Lua",
        "a\0b",
        "local m=hv.module('bad');hv.hud(m,'off',2,2)",
    ] {
        assert!(Vm::new(code).is_err());
    }
}
