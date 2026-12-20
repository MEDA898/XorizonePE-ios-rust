//! Original ground birds and marmots. Each group wanders, avoids ledges and runs
//! from the nearer player. Bodies and wings are drawn as instanced boxes.
pub(crate) mod streamed;
use crate::{Pose, World, SIDE};
use serde::{Deserialize, Serialize};
use std::f32::consts::{PI, TAU};

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub(crate) struct Bird {
    x: f32,
    z: f32,
    height: f32,
    yaw: f32,
    phase: f32,
    turn: f32,
}
impl Bird {
    pub fn spawn(x: f32, z: f32, yaw: f32) -> Self {
        Self {
            x,
            z,
            height: 31.,
            yaw,
            phase: yaw,
            turn: 2. + yaw,
        }
    }

    pub fn valid(self) -> bool {
        (0.0..SIDE as f32).contains(&self.x)
            && (0.0..SIDE as f32).contains(&self.z)
            && (0.0..=256.0).contains(&self.height)
            && (0.0..=TAU).contains(&self.yaw)
            && (0.0..=TAU).contains(&self.phase)
            && (0.0..=10.).contains(&self.turn)
    }

    fn advance(&mut self, world: &impl Habitat, dt: f32) {
        let distance = |p: Pose| (self.x - p.x).hypot(self.z - p.z);
        let mut nearest = world.player();
        if let Some(guest) = world.guest() {
            if distance(guest) < distance(nearest) {
                nearest = guest;
            }
        }
        let fleeing = distance(nearest) < 3.6 && (nearest.y - self.height).abs() < 4.;
        if fleeing {
            self.yaw = (self.x - nearest.x)
                .atan2(self.z - nearest.z)
                .rem_euclid(TAU);
            self.turn = 1.6;
        } else if self.turn <= dt {
            self.yaw = (self.yaw + 1.6 + 0.7 * self.phase.sin()).rem_euclid(TAU);
            self.turn = 2.8 + 0.7 * self.yaw.cos();
        } else {
            self.turn -= dt;
        }
        let speed = if fleeing {
            2.9
        } else if self.turn > 0.8 {
            0.72
        } else {
            0.0
        };
        let (s, c) = self.yaw.sin_cos();
        let x = self.x + dt * s * speed;
        let z = self.z + dt * c * speed;
        self.height = world.settle(self.x, self.z, self.height, dt);
        if let Some(ground) = world.step_height(x, z, self.height) {
            self.x = x;
            self.z = z;
            self.height = self.height.max(ground);
        } else {
            self.yaw = (self.yaw + PI * 0.75).rem_euclid(TAU);
        }
        self.phase = (self.phase + dt * (1.9 + speed * 5.)).rem_euclid(TAU);
    }
}

/// A small grazing animal. Its search timer, direction and movement are
/// included in the same commit as the terrain. It never modifies the ground.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub(crate) struct Marmot {
    x: f32,
    z: f32,
    height: f32,
    yaw: f32,
    phase: f32,
    forage: f32,
}

impl Marmot {
    pub(crate) fn spawn(x: f32, z: f32, yaw: f32) -> Self {
        Self {
            x,
            z,
            height: 31.,
            yaw,
            phase: yaw,
            forage: 0.,
        }
    }

    pub(crate) fn valid(self) -> bool {
        (0.0..SIDE as f32).contains(&self.x)
            && (0.0..SIDE as f32).contains(&self.z)
            && (0.0..=256.0).contains(&self.height)
            && (0.0..=TAU).contains(&self.yaw)
            && (0.0..=TAU).contains(&self.phase)
            && (-5.0..=5.0).contains(&self.forage)
    }

    fn advance(&mut self, w: &impl Habitat, dt: f32) {
        let dist = |p: Pose| (self.x - p.x).hypot(self.z - p.z);
        let p = w.guest().filter(|&p| dist(p) < dist(w.player())).unwrap_or(w.player());
        let alert = dist(p) < 3.4 && (p.y - self.height).abs() < 3.;
        let mut speed = 0.;
        if alert {
            self.yaw = (self.x - p.x).atan2(self.z - p.z).rem_euclid(TAU);
            self.forage = 0.;
            speed = 3.1;
        } else if self.forage < 0. {
            self.forage = (self.forage + dt).min(0.);
        } else {
            if self.forage <= 0. {
                // Prefer grass in a ring around the animal. If none is reachable,
                // change heading and try again after a short walk.
                let heading = self.yaw + 1.5 + self.phase.cos();
                let choice = (0..8).map(|n| heading + n as f32 * PI / 4.).find(|&angle| {
                    let (s, c) = angle.sin_cos();
                    let x = self.x + 2. * s;
                    let z = self.z + 2. * c;
                    w.step_height(x, z, self.height).is_some_and(|y| {
                        w.block(x.floor() as i32, y as i32 - 1, z.floor() as i32) == Some(2)
                    })
                });
                self.yaw = choice.unwrap_or(heading).rem_euclid(TAU);
                self.forage = if choice.is_some() { 2. } else { 1. };
            }
            self.forage -= dt;
            if self.forage <= 0. {
                let on_grass =
                    w.block(self.x as i32, self.height as i32 - 1, self.z as i32) == Some(2);
                self.forage = if on_grass { -2.4 } else { 0. };
            }
            speed = 1.;
        }
        self.height = w.settle(self.x, self.z, self.height, dt);
        let (s, c) = self.yaw.sin_cos();
        let (x, z) = (self.x + s * speed * dt, self.z + c * speed * dt);
        if let Some(h) = w.step_height(x, z, self.height) {
            self.x = x;
            self.z = z;
            self.height = h.max(self.height - dt * 7.);
        } else {
            self.yaw = (self.yaw + PI * 0.66).rem_euclid(TAU);
            self.forage = 0.;
        }
        self.phase = (self.phase + dt * (2.2 + speed * 7.)).rem_euclid(TAU);
    }
}

// Animal movement is expressed in local coordinates. Both hosts supply their
// own occupied voxels. A nonresident cell is never interpreted as open air.
trait Habitat {
    fn player(&self) -> Pose;
    fn guest(&self) -> Option<Pose> { None }
    fn block(&self, x: i32, y: i32, z: i32) -> Option<u16>;
    fn width(&self) -> f32;

    // Probe local foot height so an animal below a bridge or roof never snaps
    // to its top. A missing floor can be caused by digging during play.
    fn settle(&self, x: f32, z: f32, h: f32, dt: f32) -> f32 {
        let mut y = h.floor() as i32;
        let (x, z) = (x.floor() as i32, z.floor() as i32);
        while y > 0 && self.block(x, y - 1, z) == Some(0) {
            y -= 1;
        }
        (y as f32).max(h - dt * 7.)
    }

    fn step_height(&self, x: f32, z: f32, h: f32) -> Option<f32> {
        if !(0.5..self.width() - 0.5).contains(&x) || !(0.5..self.width() - 0.5).contains(&z) {
            return None;
        }
        let x = x.floor() as i32;
        let z = z.floor() as i32;
        let y = h.floor() as i32;
        let support = |k| self.block(x, k, z).is_some_and(|id| id != 0);
        if support(y) {
            return (self.block(x, y + 1, z) == Some(0)).then_some((y + 1) as f32);
        }
        if self.block(x, y, z) != Some(0) {
            return None;
        }
        if support(y - 1) {
            return Some(y as f32);
        }
        support(y - 2).then_some((y - 1) as f32)
    }

}

impl Habitat for World {
    fn player(&self) -> Pose { self.pose }
    fn guest(&self) -> Option<Pose> { self.guest.map(|(p,_)|p) }
    fn width(&self) -> f32 { SIDE as f32 }
    fn block(&self, x: i32, y: i32, z: i32) -> Option<u16> {
        World::block(self, x, y, z).map(u16::from)
    }
}

impl World {
    pub(crate) fn animal_at(&self, x: i32, y: i32, z: i32) -> bool {
        let nearby = |a: f32, b: f32, h: f32| {
            (a.floor() as i32, b.floor() as i32, h.floor() as i32) == (x, z, y)
        };
        self.flock.iter().any(|b| nearby(b.x, b.z, b.height))
            || self
                .meadow
                .is_some_and(|pair| pair.iter().any(|m| nearby(m.x, m.z, m.height)))
    }
}

impl World {
    /// Only the owner advances simulation time. Extra input streams do not
    /// speed up autonomous actors.
    pub(crate) fn advance_birds(&mut self, dt: f32) {
        if !dt.is_finite() || dt <= 0.0 {
            return;
        }
        let mut flock = self.flock;
        for bird in &mut flock {
            bird.advance(self, dt.min(0.1));
        }
        self.flock = flock;
        if let Some(mut meadow) = self.meadow {
            for marmot in &mut meadow {
                marmot.advance(self, dt.min(0.1));
            }
            self.meadow = Some(meadow);
        }
    }

    /// Instance layout is three float4 vectors. Centre/yaw, half-size/roll,
    /// then linear RGB and an unused component. No texture files are needed.
    pub(crate) fn instances(&self, guest_view: bool, output: &mut [f32]) -> usize {
        let other = self.guest.map(|(guest, _)| if guest_view { self.pose } else { guest });
        let marmots = self.meadow.as_ref().map(|pair| pair.as_slice()).unwrap_or_default();
        Self::render_animals(&self.flock, marmots, other, output)
    }

    fn render_animals(flock: &[Bird], meadow: &[Marmot], other: Option<Pose>, output: &mut [f32]) -> usize {
        let expanded = output.len() >= 768;
        let mut count = 0;
        let mut part = |origin: [f32; 3],
                        yaw: f32,
                        local: [f32; 3],
                        size: [f32; 3],
                        roll: f32,
                        rgb: [f32; 3]| {
            let (s, c) = yaw.sin_cos();
            let x = origin[0] + local[0] * c + local[2] * s;
            let y = origin[1] + local[1];
            let z = origin[2] + local[2] * c - local[0] * s;
            output[count * 12..count * 12 + 12].copy_from_slice(&[
                x,
                y,
                z,
                yaw,
                size[0] * 0.5,
                size[1] * 0.5,
                size[2] * 0.5,
                roll,
                rgb[0],
                rgb[1],
                rgb[2],
                0.,
            ]);
            count += 1;
        };
        for b in flock {
            let at = [b.x, b.height + 0.035 * b.phase.sin().abs(), b.z];
            let mut draw = |offset, size, roll, color| part(at, b.yaw, offset, size, roll, color);
            draw([0., 0.28, 0.], [0.38, 0.32, 0.54], 0., [0.15, 0.45, 0.61]);
            draw([0., 0.52, 0.16], [0.29, 0.28, 0.29], 0., [0.21, 0.70, 0.75]);
            draw(
                [0., 0.48, 0.35],
                [0.15, 0.095, 0.15],
                0.,
                [0.99, 0.64, 0.14],
            );
            for side in [-1., 1.] {
                draw(
                    [side * 0.11, 0.56, 0.30],
                    [0.045, 0.048, 0.04],
                    0.,
                    [0.05, 0.1, 0.18],
                );
                draw(
                    [side * 0.25, 0.32, -0.05],
                    [0.20, 0.10, 0.36],
                    side * 0.45 * b.phase.sin(),
                    [0.08, 0.25, 0.42],
                );
                draw(
                    [side * 0.09, 0.08, side * 0.04 * b.phase.cos()],
                    [0.065, 0.16, 0.08],
                    0.,
                    [0.88, 0.5, 0.12],
                );
            }
        }
        if let Some(p) = other {
            let at = [p.x, p.y, p.z];
            let mut draw = |offset, size, color| part(at, PI - p.yaw, offset, size, 0., color);
            draw([0., 1.02, 0.], [0.54, 0.72, 0.36], [0.86, 0.40, 0.18]);
            draw([0., 1.58, 0.], [0.42, 0.42, 0.42], [0.73, 0.76, 0.84]);
            draw([0., 1.61, 0.20], [0.34, 0.14, 0.08], [0.09, 0.22, 0.38]);
            for side in [-1., 1.] {
                draw(
                    [side * 0.15, 0.34, 0.],
                    [0.21, 0.68, 0.24],
                    [0.16, 0.23, 0.34],
                );
            }
        }
        // The previous 32-box ABI remains usable by smaller local guests.
        if expanded {
            for m in meadow {
                let at = [m.x, m.height, m.z];
                let mut draw =
                    |offset, size, roll, color| part(at, m.yaw, offset, size, roll, color);
                let fur = [0.67, 0.33, 0.15];
                let dark = [0.32, 0.17, 0.09];
                let nose = if m.forage < 0. {
                    0.24 + 0.025 * m.phase.sin()
                } else {
                    0.50
                };
                let stride = if m.forage < 0. {
                    0.
                } else {
                    0.065 * m.phase.cos()
                };
                draw([0., 0.30, 0.], [0.43, 0.36, 0.68], 0., fur);
                draw([0., 0.32, -0.44], [0.17, 0.19, 0.32], 0., dark);
                draw([0., nose, 0.34], [0.34, 0.29, 0.33], 0., fur);
                draw(
                    [0., nose - 0.07, 0.52],
                    [0.22, 0.12, 0.10],
                    0.,
                    [0.96, 0.79, 0.48],
                );
                for side in [-1., 1.] {
                    draw(
                        [side * 0.13, nose + 0.16, 0.27],
                        [0.09, 0.12, 0.08],
                        side * 0.26,
                        dark,
                    );
                    draw(
                        [side * 0.12, nose + 0.04, 0.50],
                        [0.05, 0.05, 0.04],
                        0.,
                        [0.05, 0.05, 0.05],
                    );
                    for end in [-1., 1.] {
                        draw(
                            [side * 0.16, 0.09, end * (0.22 + side * stride)],
                            [0.105, 0.18, 0.14],
                            0.,
                            dark,
                        );
                    }
                }
            }
        }
        count
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn birds_flee_persistently_without_escaping_the_level() {
        let mut w = World::generate(92);
        assert!(w.admit_guest());
        let mut data = [0.; 384];
        assert_eq!(w.instances(false, &mut data), 32);
        assert_ne!(data[27 * 12], w.pose.x);
        assert_eq!(w.instances(true, &mut data), 32);
        assert_eq!(data[27 * 12], w.pose.x);
        w.flock[0] = Bird::spawn(32.5, 31.0, 0.);
        w.advance_birds(0.05);
        assert!(w.flock[0].z < 31.0);
        for _ in 0..2000 {
            w.advance_birds(0.1);
            assert!(w.flock.iter().all(|b| b.valid()));
        }
    }
}
