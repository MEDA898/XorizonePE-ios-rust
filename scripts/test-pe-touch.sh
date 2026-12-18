#!/usr/bin/env bash
# Run after scripts/integrate.py. Use real pinned layout/input code, with
# only the four winit phase names stubbed out for a standalone rustc test.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc ios/TouchProfile.swift tests/ios/TouchProfileTest.swift -o "$tmp/write"
"$tmp/write" "$tmp"
cp -R engine/crates/horizon-client-input/src/touch "$tmp/"
cp engine/crates/horizon-client/src/game/pe_touch.rs "$tmp/"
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
    for (w,h,inset) in [(639.,295.,44.), (427.,240.,0.), (512.,384.,0.)] {
        let safe = Area { x:inset, y:0., w:w-2.*inset, h:h-5. };
        let layout = Layout::new(w,h,safe,&settings);
        for item in &layout.items {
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
    pe_touch::configure("Horizon 100");
    assert_eq!(pe_touch::layout_file(), "touch-controls.txt");
    assert_eq!(pe_touch::speed(2.0), 2.0);
    assert_eq!(pe_touch::glyph(TouchButton::Jump), icons::icon(TouchButton::Jump));
}
RS
rustc --edition 2024 --test "$tmp/check.rs" -o "$tmp/check"
"$tmp/check"
