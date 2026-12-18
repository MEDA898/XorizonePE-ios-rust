#!/usr/bin/env bash
# Run after scripts/integrate.py. Use real pinned layout/input code, with
# only the four winit phase names stubbed out for a standalone rustc test.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc ios/TouchProfile.swift tests/ios/TouchProfileTest.swift -o "$tmp/write"
"$tmp/write" "$tmp"
cp -R engine/crates/horizon-client-input/src/touch "$tmp/"
cp engine/crates/horizon-client/src/game/{pe_touch,pe_keys}.rs "$tmp/"
cat > "$tmp/check.rs" <<'RS'
#![allow(dead_code)]
extern crate self as winit;
extern crate self as horizon_client_input;
pub mod event {
    #[derive(Debug, Copy, Clone, PartialEq, Eq)]
    pub enum TouchPhase { Started, Moved, Ended, Cancelled }
}
mod touch {
    mod controls;
    pub mod icons;
    pub use controls::*;
}
mod pe_touch;
mod pe_keys;

#[test]
fn launcher_to_game() {
    use touch::*;
    pe_touch::configure(include_str!("pe-touch.txt"));
    assert_eq!(pe_touch::layout_file(), "touch-blocks.txt");
    assert_eq!(pe_touch::speed(2.0), 3.0);
    let settings = TouchSettings::parse(include_str!("touch-blocks.txt"));
    let drop = settings.placement(Control::Button(TouchButton::Drop));
    assert!(!drop.hidden && drop.centre == Some((0.72, 0.5)) && drop.size == 0.9);
    for button in TouchButton::PLACED {
        let glyph = pe_touch::glyph(button);
        assert!(glyph.iter().all(|row| row.len() == 12));
        assert!(!icons::runs(glyph).is_empty());
    }
    let bedrock = TouchSettings::parse(include_str!("touch-bedrock.txt"));
    pe_touch::configure("Bedrock 1250.5");
    assert_eq!(pe_touch::layout_file(),"touch-bedrock.txt");
    assert_eq!(pe_touch::keys_file(),"pe-keys-Bedrock.txt");
    assert_eq!(pe_touch::speed(2.),25.01);
    pe_touch::set_speed(0.25);
    assert_eq!(pe_touch::speed(2.),0.005);
    pe_touch::set_speed(f64::INFINITY);
    assert_eq!(pe_touch::speed(2.),2.);
    let keys = pe_keys::parse(include_str!("pe-keys-Bedrock.txt"), |v| Some(v.to_owned()));
    assert_eq!(keys.len(),3);
    assert_eq!(keys[0].key, "key.keyboard.left.control");
    assert_eq!(keys[1].key, "key.keyboard.r");
    assert_eq!(keys[1].label, "Лазер");
    assert_eq!(keys[2].key, "key.keyboard.up");
    for button in TouchButton::PLACED {
        let glyph = pe_touch::glyph(button);
        assert!(glyph.iter().all(|row| row.len()==12));
        assert!(!icons::runs(glyph).is_empty());
    }
    for (index,settings) in [settings,bedrock].into_iter().enumerate() {
    for (w,h,inset) in [(639.,295.,44.), (427.,240.,0.), (512.,384.,0.)] {
        let safe = Area { x:inset, y:0., w:w-2.*inset, h:h-5. };
        let layout = Layout::new(w,h,safe,&settings);
        for item in &layout.items {
            if index == 1 && !item.hidden {
                let (a,c) = (item.area,keys[0].area(safe));
                assert!(a.x+a.w <= c.x || c.x+c.w <= a.x || a.y+a.h <= c.y || c.y+c.h <= a.y,
                        "{w}: sprint overlaps {:?}",item.control);
            }
            if item.hidden { continue; }
            if let Control::Button(b) = item.control {
                assert_eq!(layout.button_at(item.area.centre()), Some(b));
                for other in &layout.items {
                    if other.hidden || other.control == item.control { continue; }
                    let (a,c) = (item.area, other.area);
                    assert!(a.x+a.w <= c.x || c.x+c.w <= a.x || a.y+a.h <= c.y || c.y+c.h <= a.y,
                            "{w}: {b:?} overlaps {:?}",other.control);
                }
            }
        }
    }
    }
    pe_touch::configure("Horizon 100");
    assert_eq!(pe_touch::layout_file(), "touch-controls.txt");
    assert_eq!(pe_touch::speed(2.0), 2.0);
    assert_eq!(pe_touch::glyph(TouchButton::Jump), icons::icon(TouchButton::Jump));
}
RS
rustc --edition 2024 --test "$tmp/check.rs" -o "$tmp/check"
"$tmp/check"
