pub(super) mod native;
use crate::{Pose, World, MATERIALS};
use std::f32::consts::TAU;

impl Pose {
    pub fn eye(self) -> [f32; 3] {
        [self.x, self.y + 1.6, self.z]
    }
    pub fn direction(self) -> [f32; 3] {
        let (s, c) = self.yaw.sin_cos();
        [
            s * self.pitch.cos(),
            self.pitch.sin(),
            -c * self.pitch.cos(),
        ]
    }
}
impl World {
    // A second player in the same live simulation. Only terrain and the owner
    // are persisted. A guest cannot select a save path or replace the owner.
    pub(crate) fn admit_guest(&mut self) -> bool {
        if self.guest.is_some() {
            return false;
        }
        for (x, z) in [(34, 32), (32, 34), (30, 32), (32, 30)] {
            let pose = Pose {
                x: x as f32 + 0.5,
                z: z as f32 + 0.5,
                y: self.surface(x, z) as f32,
                yaw: 0.0,
                pitch: -0.55,
            };
            if self.clear(pose)
                && ((pose.x - self.pose.x).abs() >= 1.0 || (pose.z - self.pose.z).abs() >= 1.0)
            {
                self.guest = Some((pose, 0.0));
                return true;
            }
        }
        false
    }

    pub(crate) fn swap_players(&mut self) {
        if let Some((pose, vy)) = &mut self.guest {
            std::mem::swap(pose, &mut self.pose);
            std::mem::swap(vy, &mut self.velocity_y);
        }
    }

    fn clear(&self, p: Pose) -> bool {
        for y in p.y.floor() as i32..=(p.y + 1.79).floor() as i32 {
            for x in (p.x - 0.29).floor() as i32..=(p.x + 0.29).floor() as i32 {
                for z in (p.z - 0.29).floor() as i32..=(p.z + 0.29).floor() as i32 {
                    if self.block(x, y, z) != Some(0) {
                        return false;
                    }
                }
            }
        }
        true
    }
    pub(crate) fn valid_pose(&self) -> bool {
        let p = self.pose;
        [p.x, p.y, p.z, p.yaw, p.pitch]
            .iter()
            .all(|v| v.is_finite() && v.abs() <= 256.0)
            && p.pitch.abs() <= 1.54
            && self.clear(p)
    }

    /// Movement is in blocks/sec. Look input is a relative drag in radians.
    /// Split long frames into small steps so a resumed app cannot tunnel through a wall.
    pub fn advance(&mut self, dt: f32, right: f32, forward: f32, yaw: f32, pitch: f32, jump: bool) {
        if ![dt, right, forward, yaw, pitch]
            .iter()
            .all(|v| v.is_finite())
            || dt <= 0.0
        {
            return;
        }
        self.pose.yaw = (self.pose.yaw + yaw.clamp(-3.0, 3.0)).rem_euclid(TAU);
        self.pose.pitch = (self.pose.pitch + pitch.clamp(-3.0, 3.0)).clamp(-1.54, 1.54);
        let dt = dt.min(0.1);
        let steps = (dt * 120.0).ceil().max(1.0) as usize;
        let h = dt / steps as f32;
        let (s, c) = self.pose.yaw.sin_cos();
        let right = right.clamp(-1.0, 1.0);
        let forward = forward.clamp(-1.0, 1.0);
        let speed = 4.5 / right.hypot(forward).max(1.0) * h;
        if jump
            && self.velocity_y <= 0.0
            && !self.clear(Pose {
                y: self.pose.y - 0.02,
                ..self.pose
            })
        {
            self.velocity_y = 7.8;
        }
        for _ in 0..steps {
            let px = Pose {
                x: self.pose.x + (right * c + forward * s) * speed,
                ..self.pose
            };
            if self.clear(px) {
                self.pose = px;
            }
            let pz = Pose {
                z: self.pose.z + (right * s - forward * c) * speed,
                ..self.pose
            };
            if self.clear(pz) {
                self.pose = pz;
            }
            self.velocity_y = (self.velocity_y - 20.0 * h).max(-32.0);
            let py = Pose {
                y: self.pose.y + self.velocity_y * h,
                ..self.pose
            };
            if self.clear(py) {
                self.pose = py;
            } else {
                if self.velocity_y < 0.0 {
                    self.pose.y = self.pose.y.floor();
                }
                self.velocity_y = 0.0;
            }
        }
    }

    /// Amanatides-Woo traversal, retaining the face that the ray crossed.
    fn target(&self) -> Option<([i32; 3], [i32; 3])> {
        let origin = self.pose.eye();
        let dir = self.pose.direction();
        let mut cell = origin.map(|a| a.floor() as i32);
        let step = dir.map(|d| if d >= 0.0 { 1 } else { -1 });
        let stride = dir.map(|d| 1.0 / d.abs());
        let mut next = [f32::INFINITY; 3];
        for i in 0..3 {
            if dir[i] != 0.0 {
                let edge = cell[i] + i32::from(step[i] > 0);
                next[i] = (edge as f32 - origin[i]) / dir[i];
            }
        }
        for _ in 0..20 {
            let axis = if next[0] <= next[1] && next[0] <= next[2] {
                0
            } else if next[1] <= next[2] {
                1
            } else {
                2
            };
            if next[axis] > 5.5 {
                break;
            }
            let previous = cell;
            cell[axis] += step[axis];
            next[axis] += stride[axis];
            if self.block(cell[0], cell[1], cell[2])? != 0 {
                return Some((cell, previous));
            }
        }
        None
    }

    pub(crate) fn targeted_material(&self) -> Option<u8> {
        let ([x, y, z], _) = self.target()?;
        self.block(x, y, z)
    }

    /// Zero mines the hit cell. A material places against the hit face.
    pub fn edit(&mut self, id: u8) -> bool {
        if id != 0 && !MATERIALS.contains(&id) {
            return false;
        }
        let Some((hit, near)) = self.target() else {
            return false;
        };
        let [x, y, z] = if id == 0 { hit } else { near };
        if y <= 0 {
            return false;
        }
        let Some(old) = self.block(x, y, z) else {
            return false;
        };
        if id != 0 && (old != 0 || self.animal_at(x, y, z)) {
            return false;
        }
        let i = Self::idx(x as usize, y as usize, z as usize);
        self.blocks[i] = id;
        if !self.clear(self.pose) || self.guest.is_some_and(|(p, _)| !self.clear(p)) {
            self.blocks[i] = old;
            return false;
        }
        true
    }
}
