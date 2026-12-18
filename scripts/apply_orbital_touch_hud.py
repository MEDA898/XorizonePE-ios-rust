from pathlib import Path
import sys
root = Path(sys.argv[1]) / "crates"
def edit(file, old, new):
    p = root/file
    s = p.read_text()
    assert s.count(old)==1, (p,old,s.count(old))
    p.write_text(s.replace(old,new,1))
t = "horizon-client-input/src/touch/controls.rs"
edit(t,"    /// Held while the stick","    /// Opens the active Orbital Laser wheel; never a virtual gamepad button.\n    OrbitalWheel,\n    /// Held while the stick")
edit(t,"PLACED: [TouchButton; 11]","PLACED: [TouchButton; 12]")
edit(t,"        Self::Inventory,\n    ];","        Self::Inventory,\n        Self::OrbitalWheel,\n    ];")
edit(t,"Self::Pause | Self::Edit | Self::Debug => return None,","Self::Pause | Self::Edit | Self::Debug | Self::OrbitalWheel => return None,")
edit(t,'            Self::Sprint => "sprint",','            Self::Sprint => "sprint",\n            Self::OrbitalWheel => "orbital_wheel",')
edit(t,'            Self::Button(TouchButton::Sprint) => "key.sprint",','            Self::Button(TouchButton::Sprint) => "key.sprint",\n            Self::Button(TouchButton::OrbitalWheel) => "key.keyboard.r",')
edit(t,'            Control::Button(TouchButton::Debug) => top(4.0),','            Control::Button(TouchButton::Debug) => top(4.0),\n            Control::Button(TouchButton::OrbitalWheel) => top(5.0),')
edit(t,'    slot: Option<usize>,\n}','    slot: Option<usize>,\n    orbital_wheel_tap: bool,\n}')
edit(t,'    /// A finger came down, moved, lifted or was cancelled at ','    /// Takes a completed tap on the Orbital Laser control, once.\n    pub fn take_orbital_wheel_tap(&mut self) -> bool {\n        std::mem::take(&mut self.orbital_wheel_tap)\n    }\n\n    /// A finger came down, moved, lifted or was cancelled at ')
edit(t,'                        _ => self.pulse(button, now),','                        TouchButton::OrbitalWheel => {}\n                        _ => self.pulse(button, now),')
edit(t,'''            Ended | Cancelled => {
                if let Some(Role::Look {''','''            Ended | Cancelled => {
                let role = self.fingers.remove(&id);
                if phase == Ended && matches!(role, Some(Role::Button(TouchButton::OrbitalWheel)))
                    && layout.button_at(at) == Some(TouchButton::OrbitalWheel)
                {
                    self.orbital_wheel_tap = true;
                }
                if let Some(Role::Look {''')
edit(t,'                }) = self.fingers.remove(&id)','                }) = role')
edit(t,'        self.slot = None;\n','        self.slot = None;\n        self.orbital_wheel_tap = false;\n')
edit(t,'                    if *b != TouchButton::Edit && (*b != TouchButton::Sneak || self.sneak_taps) =>','                    if !matches!(*b, TouchButton::Edit | TouchButton::OrbitalWheel)\n                        && (*b != TouchButton::Sneak || self.sneak_taps) =>')
i="horizon-client-input/src/touch/icons.rs"
edit(i,'        TouchButton::Sprint => &SPRINT,','        TouchButton::Sprint => &SPRINT,\n        TouchButton::OrbitalWheel => &ORBITAL_R,')
with (root/i).open("a") as out:
    out.write('''
const ORBITAL_R: Icon = [
    "............",
    "..######....",
    "..##...##...",
    "..##...##...",
    "..##...##...",
    "..######....",
    "..##.##.....",
    "..##..##....",
    "..##...##...",
    "..##....##..",
    "............",
    "............",
];
''')
g="horizon-client/src/game/touch.rs"
edit(g,'''    /// The controls' layout on this window, in GUI units, and the GUI scale.''','''    #[cfg(feature = "pe-orbital-preview")]
    fn can_open_orbital_wheel(&self) -> bool {
        TOUCH_CONTROLS
            && self.touch_playing()
            && self.native_playing()
            && self.integrated.as_ref().is_some_and(|s| s.published().is_none())
            && self.mods.orbital.session.as_ref().is_some_and(|s| s.runtime_ref().is_running())
            && self.stack_in(self.selected).is_some_and(|s| {
                s.count > 0 && &*s.item == "orbital:laser_designator"
            })
    }

    fn touch_controls_layout(&self, width: f32, height: f32, safe: Area) -> Layout {
        let mut layout = self.pad.touch.layout(width, height, safe);
        #[cfg(feature = "pe-orbital-preview")]
        let show_orbital = self.pad.touch.editing() || self.can_open_orbital_wheel();
        #[cfg(not(feature = "pe-orbital-preview"))]
        let show_orbital = false;
        if !show_orbital {
            layout.items.retain(|i| i.control != Control::Button(TouchButton::OrbitalWheel));
        }
        layout
    }

    /// The controls' layout on this window, in GUI units, and the GUI scale.''')
# Launcher bridge wraps the same layout call to hide all buttons when its HUD is off.
source = (root/g).read_text()
if 'let mut layout = self.pad.touch.layout(batch.width, batch.height, safe);' in source:
    edit(g,'let mut layout = self.pad.touch.layout(batch.width, batch.height, safe);','let mut layout = self.touch_controls_layout(batch.width, batch.height, safe);')
else:
    edit(g,'            self.pad.touch.layout(batch.width, batch.height, safe),','            self.touch_controls_layout(batch.width, batch.height, safe),')
edit(g,'''        let layout = self.pad.touch.layout(batch.width, batch.height, safe);
        if let Some(view) = self.pad.touch.editor()''','''        let layout = self.touch_controls_layout(batch.width, batch.height, safe);
        if let Some(view) = self.pad.touch.editor()''')
edit(g,'''                .touch(&layout, touch.id, touch.phase, at, Instant::now());
            self.last_input''','''                .touch(&layout, touch.id, touch.phase, at, Instant::now());
            #[cfg(feature = "pe-orbital-preview")]
            if self.pad.touch.take_orbital_wheel_tap()
                && self.can_open_orbital_wheel()
                && let Some(s) = self.mods.orbital.session.as_mut()
            {
                s.runtime_mut().push_event("orbital", orbital_runtime::InputEvent::KeyDown("wheel".into()));
            }
            self.last_input''')
edit(g,'                let name = horizon_client::lang::get(control.label());','''                let name = if control == Control::Button(TouchButton::OrbitalWheel) {
                    "R".into()
                } else {
                    horizon_client::lang::get(control.label())
                };''')
with (root/"horizon-client-input/src/touch/controls/tests.rs").open("a") as out:
    out.write('''
#[test]
fn orbital_r_taps_once_only_inside_on_release_and_is_not_a_pad_button() {
    let l = layout();
    let mut t = TouchControls::default();
    let r = TouchButton::OrbitalWheel;
    let at = centre(&l, r);
    let now = Instant::now();
    assert_eq!(l.button_at(at), Some(r));
    assert_eq!(r.action(), None);
    t.touch(&l, 1, Started, at, now);
    assert!(t.pressed(r));
    assert!(!t.take_orbital_wheel_tap());
    assert!(!t.frame(&l, now).held.contains(&r));
    t.touch(&l, 1, Ended, at, after(now, 30));
    assert!(t.take_orbital_wheel_tap());
    assert!(!t.take_orbital_wheel_tap());
    assert!(!t.frame(&l, now).held.contains(&r));
    t.touch(&l, 2, Started, at, now);
    t.touch(&l, 2, Cancelled, at, now);
    t.touch(&l, 3, Started, at, now);
    t.touch(&l, 3, Ended, (0.0, 0.0), now);
    assert!(!t.take_orbital_wheel_tap());
}

#[test]
fn orbital_r_uses_standard_editor_drag_resize_and_save() {
    let mut t = TouchControls::default();
    let now = Instant::now();
    let l = layout();
    let c = Control::Button(TouchButton::OrbitalWheel);
    t.touch(&l, 1, Started, centre(&l, TouchButton::Edit), now);
    assert!(t.editing());
    let start = l.item(c).area.centre();
    let end = (safe().x + safe().w * 0.5, safe().y + safe().h * 0.5);
    t.touch(&l, 2, Started, start, now);
    t.touch(&l, 2, Moved, end, now);
    t.touch(&l, 2, Ended, end, now);
    assert_eq!(t.editor().unwrap().selected, Some(c));
    for action in [EditorButton::Bigger, EditorButton::Done] {
        let (_, area) = EditorButton::toolbar(&l).into_iter().find(|(b,_)| *b == action).unwrap();
        t.touch(&l, 3, Started, area.centre(), now);
    }
    let saved = t.take_saved().unwrap();
    let p = saved.placement(c);
    assert_eq!(p.centre, Some((0.5, 0.5)));
    assert!(p.size > 1.0);
    let text = saved.to_text();
    assert!(text.contains("orbital_wheel="));
    assert_eq!(TouchSettings::parse(&text).placement(c), p);
    assert!(!t.take_orbital_wheel_tap());
}
''')
