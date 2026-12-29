#![allow(dead_code)]
mod config;
mod placement;
use config::{Profile, Store, WidgetLayout};
fn sample() -> WidgetLayout {
    WidgetLayout {
        anchor: [0.45, 0.26],
        zoom: 1.28,
        hidden: true,
    }
}
#[test]
fn layouts_roundtrip_locally_and_old_profiles_have_no_records() {
    let mut p = Profile::default();
    let blank = serde_json::to_string(&p).unwrap();
    assert!(!blank.contains("widget_layout"));
    assert!(
        serde_json::from_str::<Profile>(&blank)
            .unwrap()
            .widget_layout
            .is_empty()
    );
    p.widget_layout.insert("A\u{1f}Раскладка".into(), sample());
    let mut q: Profile = serde_json::from_slice(&serde_json::to_vec(&p).unwrap()).unwrap();
    q.sane();
    assert_eq!(q.widget_layout, p.widget_layout);
    assert!(
        !serde_json::to_string(&q.for_export())
            .unwrap()
            .contains("Раскладка")
    );
    assert_eq!(q.widget_layout.len(), 1);
}
#[test]
fn imported_profiles_cannot_hide_or_reposition_script_controls() {
    let mut p = Profile::default();
    p.widget_layout.insert("safe".into(), sample());
    let mut s = Store {
        active: 0,
        profiles: vec![p.clone()],
    };
    let mut foreign = p.clone();
    foreign.widget_layout.clear();
    foreign.widget_layout.insert("attack".into(), sample());
    assert!(s.import_visual(foreign.clone(), true));
    assert_eq!(s.profiles[0].widget_layout, p.widget_layout);
    assert!(s.import_visual(foreign, false));
    assert_eq!(s.profiles.len(), 2);
    assert!(s.profiles[1].widget_layout.is_empty());
    assert_eq!(s.profiles[0].widget_layout, p.widget_layout);
}
#[test]
fn sanitize_oversize_unsafe_and_nonfinite() {
    let mut p = Profile::default();
    for key in ["", "a", &"A".repeat(241)] {
        p.widget_layout.insert(
            key.into(),
            WidgetLayout {
                anchor: [-2., 10.],
                zoom: 5.,
                hidden: false,
            },
        );
    }
    p.widget_layout.insert(
        "NaN".into(),
        WidgetLayout {
            anchor: [0., f32::NAN],
            ..sample()
        },
    );
    p.widget_layout.insert(
        "Inf".into(),
        WidgetLayout {
            zoom: f32::INFINITY,
            ..sample()
        },
    );
    p.sane();
    assert_eq!(p.widget_layout.len(), 1);
    assert_eq!(
        p.widget_layout["a"],
        WidgetLayout {
            anchor: [0., 1.],
            zoom: 2.,
            hidden: false
        }
    );
    for n in 0..300 {
        p.widget_layout.insert(n.to_string(), sample());
    }
    p.sane();
    assert_eq!(p.widget_layout.len(), 256);
}
#[test]
fn every_draw_primitive_has_bounds_but_never_setting_or_action() {
    let v = [12., 17., 15., 19.];
    for cmd in [3, 10, 11, 12, 13, 14, 15] {
        assert!(placement::Bounds::command(cmd, v, 124.).is_some());
    }
    for cmd in [0, 1, 2, 4, 5, 6, 20, 21, 255] {
        assert!(placement::Bounds::command(cmd, v, 124.).is_none());
    }
}
