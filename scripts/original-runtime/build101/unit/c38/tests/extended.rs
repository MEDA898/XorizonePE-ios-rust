use horizon_scripts_tests::{host::Vm, session::*};
use std::time::{Duration, Instant};
fn read(s: &mut Session, id: u32) -> Update {
    let start = Instant::now();
    loop {
        if let Some(v) = s.poll(id) {
            return v;
        }
        assert!(start.elapsed().as_secs() < 8);
        std::thread::sleep(Duration::from_millis(3))
    }
}
fn create(src: &str) -> (Session, u32) {
    let mut s = Session::default();
    let id = s.install(Package::raw("Test", src).unwrap()).unwrap();
    s.enable(id).unwrap();
    if let Update::Stopped(e) = read(&mut s, id) {
        panic!("{e}")
    }
    (s, id)
}
fn ping(s: &mut Session, id: u32, ev: Event, f: Frame) -> Update {
    s.send(id, ev, f).unwrap();
    read(s, id)
}
fn step(s: &mut Session, id: u32, ev: Event, f: Frame) {
    match ping(s, id, ev, f) {
        Update::Applied => {}
        Update::Stopped(e) => panic!("{e}"),
        _ => panic!("unexpected"),
    }
}
fn text(s: &mut Session, id: u32, f: Frame) -> String {
    let Update::Frame(ops) = ping(s, id, Event::Draw, f) else {
        panic!("draw expected")
    };
    ops[0].text.clone()
}
#[test]
fn local_pose_and_edges() {
    let (mut s, id) = create(
        r#"
        assert(hv.version==1 and hv.minor>=1)
        local m=hv.module('Reader')
        local h=hv.hud(m,'XYZ',0,0)
        local lands,slots,heals=0,0,0
        hv.on(m,'land',function(e) assert(not e.airborne) lands=lands+1 end)
        hv.on(m,'slot',function(e) assert(e.slot==8 and e.id==8 and e.value==1) slots=slots+1 end)
        hv.on(m,'heal',function(e) heals=heals+e.value end)
        hv.on(m,'draw',function(e)
          hv.text(h,0,0,string.format('%.3f %.2f %.3f %.1f %.1f %.2f %d/%d/%d',e.x,e.y,e.z,e.yaw,e.pitch,e.vy,lands,slots,heals),13,0xffffffff)
        end)"#,
    );
    let mut f = Frame {
        position: [29_000_004.125, -62.25, -29_000_002.375],
        heading: [-0.5, 123.],
        health: 12.,
        airborne: true,
        velocity_y: -0.9,
        ..Default::default()
    };
    step(&mut s, id, Event::Join, f);
    f.selected = 7;
    f.health = 16.;
    f.airborne = false;
    for k in 1..6 {
        f.elapsed = 0.05 * k as f32;
        step(&mut s, id, Event::Tick, f)
    }
    assert_eq!(
        text(&mut s, id, f),
        "29000004.125 -62.25 -29000002.375 359.5 90.0 -0.90 1/1/4"
    );
}
#[test]
fn bad_state_is_rejected() {
    for f in [
        Frame {
            selected: 9,
            ..Default::default()
        },
        Frame {
            position: [0., 0., f64::NAN],
            ..Default::default()
        },
        Frame {
            heading: [f32::INFINITY, 0.],
            ..Default::default()
        },
        Frame {
            velocity_y: f32::NAN,
            ..Default::default()
        },
    ] {
        assert!(f.snapshot().is_err())
    }
}
#[test]
fn timers_stay_owned_and_never_catch_up() {
    let (mut s, id) = create(
        r#"
        local a,b=hv.module("Clock"), hv.module("Display")
        local h=hv.hud(b,"H",0,0)
        local n,z=0,0
        local token=hv.every(a,0.1,function(e)
          n=n+1
          if n==3 then assert(hv.cancel(e.id)) end
        end)
        hv.after(a,0.1,function(e)
          z=z+1
          hv.after(a,0.05,function()z=z+1 end)
        end)
        hv.on(b,"tick",function() assert(not hv.cancel(token)) end)
        hv.on(b,"draw",function()hv.text(h,1,1,n..'/'..z,16,0xffffffff)end)"#,
    );
    let mut f = Frame::default();
    step(&mut s, id, Event::Join, f);
    for (now, expect) in [(0.05, "0/0"), (0.10, "1/1"), (0.15, "1/2"), (16.0, "2/2")] {
        f.elapsed = now;
        step(&mut s, id, Event::Tick, f);
        assert_eq!(text(&mut s, id, f), expect);
    }
    step(&mut s, id, Event::Enable(1, false), f);
    f.elapsed += 2.;
    step(&mut s, id, Event::Tick, f);
    assert_eq!(text(&mut s, id, f), "2/2");
    step(&mut s, id, Event::Enable(1, true), f);
    for _ in 0..7 {
        f.elapsed += 0.1;
        step(&mut s, id, Event::Tick, f)
    }
    assert_eq!(text(&mut s, id, f), "3/2");
    s.disable(id);
    s.enable(id).unwrap();
    assert!(matches!(read(&mut s, id), Update::Ready(_)));
    assert_eq!(text(&mut s, id, f), "0/0");
}
#[test]
fn timer_privilege_and_fuel() {
    for body in ["hv.flight()", "while true do end"] {
        let (mut s, id) = create(&format!(
            "local m=hv.module('M');hv.button(m,'B',0,0);hv.after(m,0.1,function(){body} end)"
        ));
        let mut f = Frame {
            local_flight: true,
            ..Default::default()
        };
        step(&mut s, id, Event::Join, f);
        f.elapsed = 0.2;
        assert!(matches!(
            ping(&mut s, id, Event::Tick, f),
            Update::Stopped(_)
        ));
        assert!(!s.packages().next().unwrap().2);
    }
}
#[test]
fn quotas_and_arc() {
    for body in [
        "hv.after(m,0.01,function()end)",
        "for i=1,17 do hv.every(m,0.2,function()end)end",
    ] {
        assert!(Vm::new(&format!("local m=hv.module('M');{body}")).is_err())
    }
    let (mut s, id) = create(
        "local m=hv.module('M');local h=hv.hud(m,'Clock',0,0);hv.on(m,'draw',function() hv.arc(h,10,10,5,-90,180,0xff99ffff) end)",
    );
    let ops = match ping(&mut s, id, Event::Draw, Frame::default()) {
        Update::Frame(ops) => ops,
        Update::Stopped(e) => panic!("{e}"),
        _ => panic!(),
    };
    assert_eq!(ops.len(), 12);
    assert!(ops.iter().all(|o| o.kind == 11));
    assert_eq!(&ops[0].v[..2], &[10., 5.]);
    assert_eq!(&ops[11].v[2..], &[10., 15.]);
}

#[test]
fn arc_limits_include_every_generated_segment() {
    for (line, expected) in [("", true), ("hv.line(h,0,0,40,20,0xffffffff)", false)] {
        let (mut s, id) = create(&format!(
            "local m=hv.module('A');local h=hv.hud(m,'H',0,0);hv.on(m,'draw',function() for i=1,4 do hv.arc(h,100,80,23,-90,-360,0xffffffff) end {line} end)"
        ));
        match ping(&mut s, id, Event::Draw, Frame::default()) {
            Update::Frame(ops) => assert!(expected && ops.len() == 96),
            Update::Stopped(e) => assert!(!expected && e.contains("command quota"), "{e}"),
            _ => panic!(),
        }
    }
}

#[test]
fn actual_demo_package() {
    let (mut s, id) = create(include_str!("../examples/Orbit38.lua"));
    let mut f = Frame {
        position: [2.5, 80., -2.25],
        heading: [185., -10.],
        health: 16.,
        airborne: true,
        ..Default::default()
    };
    step(&mut s, id, Event::Join, f);
    f.selected = 3;
    f.health = 18.;
    f.airborne = false;
    for k in 1..=22 {
        f.elapsed = k as f32 * 0.05;
        step(&mut s, id, Event::Tick, f)
    }
    for k in 0..65 {
        f.elapsed=1.10 + k as f32/200.;
        if k%8==0 {step(&mut s,id,Event::Tick,f)}
        match ping(&mut s,id,Event::Draw,f) {
            Update::Frame(_)=>{},Update::Stopped(e)=>panic!("draw {k}: {e}"),_=>panic!()
        }
    }
    let ops = match ping(&mut s, id, Event::Draw, f) {
        Update::Frame(v) => v,
        Update::Stopped(e) => panic!("{e}"),
        _ => panic!(),
    };
    assert!(ops.len() < 96);
    for label in [
        "Yaw  185    Slot  4",
        "Land  1     Switch  1",
        "Life  +2.0      Beat  2",
    ] {
        assert!(ops.iter().any(|op| op.text == label), "{label}");
    }
    assert_eq!(ops.iter().filter(|op| op.kind == 11).count(), 6);
    assert!(
        ops.iter()
            .any(|op| op.kind == 12 && op.rgba == [133, 255, 197, 255])
    );
}
