use horizon_scripts_tests::host::Vm;
#[test]
fn measure(){
    let src=include_str!("first-orbit.lua");
    for mask in 0..=7 {
        let mut base=String::new();
        for line in src.lines(){
            if (mask&1==1 && line.contains("hv.arc("))||(mask&2==2 && line.contains("hv.text("))||(mask&4==4 && line.contains("hv.panel(")){continue}
            base.push_str(line);base.push('\n');
        }
        let mut vm=Vm::new(&base).unwrap();
        let value=vm.event([1.,0.,0.,0.5,0.01,20.,60.,2.,0.,0.]);
        println!("mask={} draw={:?}",mask,value.map(|ops|ops.len()));
    }
    for n in 1..=12{
        let mut vm=Vm::new(&format!("local a=hv.module('A');local h=hv.hud(a,'H',0,0);hv.on(a,'draw',function() for i=1,{n} do hv.text(h,2,30,'Word',16,0xffffffff) end end)")).unwrap();
        let v=vm.event([1.,0.,0.,0.5,0.01,20.,60.,2.,0.,0.]);
        if let Err(e)=v {println!("n={n} {e}");break}
    }
}
