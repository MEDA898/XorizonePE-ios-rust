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
