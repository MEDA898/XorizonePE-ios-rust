use horizon_scripts_tests::session::*;
use std::time::{Duration, Instant};
fn recv(s: &mut Session, id: u32) -> Update {
    let t = Instant::now();
    loop {
        if let Some(z) = s.poll(id) {
            return z;
        }
        assert!(t.elapsed().as_secs() < 25);
        std::thread::sleep(Duration::from_millis(5));
    }
}
fn ping(s: &mut Session, id: u32, e: Event) -> Update {
    s.send(
        id,
        e,
        Frame {
            speed: 2.25,
            ..Default::default()
        },
    )
    .unwrap();
    recv(s, id)
}
#[test]
fn lifecycle() {
    let mut s = Session::default();
    let p = Package::raw("Lab", include_str!("../examples/compass.lua")).unwrap();
    let id = s
        .install(Package::decode(&p.encode().unwrap()).unwrap())
        .unwrap();
    assert!(!s.packages().next().unwrap().2);
    assert!(s.send(id, Event::Draw, Frame::default()).is_err());
    s.enable(id).unwrap();
    assert!(matches!(recv(&mut s,id), Update::Ready(ref v) if v.len()==7));
    assert!(
        matches!(ping(&mut s,id,Event::Draw),Update::Frame(ref ops) if ops.len()==3 && ops[1].text=="2.25 BPS")
    );
    assert!(matches!(
        ping(&mut s, id, Event::Set(1, 20.)),
        Update::Applied
    ));
    assert!(matches!(
        ping(&mut s, id, Event::Enable(2, false)),
        Update::Applied
    ));
    assert!(
        matches!(ping(&mut s,id,Event::Draw),Update::Frame(ref ops) if ops.len()==2 && ops[1].v[2]==20.)
    );
    s.edit(id, "local x=hv.module('Replaced')", true).unwrap();
    assert!(matches!(recv(&mut s,id),Update::Ready(ref v) if v.len()==1 && v[0].text=="Replaced"));
    s.edit(id, "while true do end", true).unwrap();
    assert!(matches!(recv(&mut s, id), Update::Stopped(_)));
    assert!(!s.packages().next().unwrap().2);
    s.edit(id, "local m=hv.module('Ok')", true).unwrap();
    assert!(!s.packages().next().unwrap().2);
    s.enable(id).unwrap();
    assert!(matches!(recv(&mut s, id), Update::Ready(_)));
    s.send(id, Event::Draw, Frame::default()).unwrap();
    s.clear_world();
    assert!(s.poll(id).is_none());
    s.remove(id);
    assert_eq!(s.packages().count(), 0);
}
#[test]
fn action_requires_local_permission_and_user_event() {
    let mut s = Session::default();
    let id=s.install(Package::raw("Test","local m=hv.module('Fly'); local b=hv.button(m,'Tap',0.8,0.2);hv.on(m,'press',function(e) hv.flight() end)").unwrap()).unwrap();
    for f in [false, true] {
        s.enable(id).unwrap();
        assert!(matches!(recv(&mut s, id), Update::Ready(_)));
        s.send(
            id,
            Event::Button(1),
            Frame {
                local_flight: f,
                ..Default::default()
            },
        )
        .unwrap();
        let v = recv(&mut s, id);
        assert!(if f {
            matches!(v, Update::FlightRequest)
        } else {
            matches!(v, Update::Stopped(_))
        });
    }
    s.disable(id);
}
#[test]
fn package_has_no_autoenable() {
    assert!(
        Package::decode(br#"{"version":1,"title":"auto","source":"return","enabled":true}"#)
            .is_err()
    );
    assert!(Package::decode(br#"{"version":2,"title":"auto","source":"return"}"#).is_err());
    assert!(Package::raw("../outside", "hello").is_err());
}
