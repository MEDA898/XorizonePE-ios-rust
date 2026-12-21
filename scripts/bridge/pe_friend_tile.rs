// Same safe coordinates for drawing and hit testing, including custom keys.
fn friend_tile(safe: Area, occupied: impl Fn(Area) -> bool) -> Option<Area> {
    for size in [24., 20., 16.] {
        let mut y = safe.y + 2.;
        while y + size <= safe.y + safe.h * 0.48 {
            let mut x = safe.x + safe.w - size - 2.;
            while x >= safe.x + 2. {
                let a = Area {
                    x,
                    y,
                    w: size,
                    h: size,
                };
                if !occupied(a) {
                    return Some(a);
                }
                x -= 4.;
            }
            y += 4.;
        }
    }
    None
}

impl Game<'_> {
    fn pe_friend_tile(&self, layout: &Layout) -> Option<Area> {
        if self.pad.pe_keys.editor
            || self.screen_over_playing()
            || super::voxel::benchmark_running()
        {
            return None;
        }
        friend_tile(layout.safe, |a| {
            let overlaps = |b: Area| {
                a.x < b.x + b.w + 2.
                    && b.x < a.x + a.w + 2.
                    && a.y < b.y + b.h + 2.
                    && b.y < a.y + a.h + 2.
            };
            overlaps(Area {
                x: layout.safe.x + 4.,
                y: layout.safe.y + 4.,
                w: 28.,
                h: 20.,
            }) || layout.items.iter().any(|i| !i.hidden && overlaps(i.area))
                || self
                    .pad
                    .pe_keys
                    .buttons
                    .iter()
                    .any(|b| !b.hidden && overlaps(b.area(layout.safe)))
        })
    }

    fn pe_draw_friends(&self, batch: &mut HudBatch, layout: &Layout) {
        let Some(a) = self.pe_friend_tile(layout) else {
            return;
        };
        let atlas = &self.gui.atlas;
        let ink = pe_face(batch, atlas, a, 0.9, false);
        let u = a.w / 16.;
        for (x, y, w, h) in [
            (3., 4., 4., 4.),
            (9., 4., 4., 4.),
            (2., 9., 6., 4.),
            (9., 9., 5., 4.),
        ] {
            batch.fill(atlas, a.x + x * u, a.y + y * u, w * u, h * u, ink);
        }
    }
}
