//! Frame execution for native chunk worlds, separate from the fixed preview.
use crate::{
    chunk_window::{Block, ChunkPos, ColumnGenerator, ColumnStore},
    native_session::{BlockAccess, NativeWorldSession, Position},
};
use std::io;
pub(crate) mod bag;

#[derive(Clone, Copy)]
pub enum NativeEdit {
    Mine,
    Place(Block),
}

#[derive(Clone, Copy)]
pub struct NativeFrame {
    pub dt: f64,
    pub right: f64,
    pub forward: f64,
    pub yaw_delta: f64,
    pub pitch_delta: f64,
    pub jump: bool,
    pub edit: Option<NativeEdit>,
    pub save: bool,
}

pub struct NativeFrameOutput {
    pub position: Position,
    pub yaw: f64,
    pub pitch: f64,
    pub resident: Vec<ChunkPos>,
    pub edited: bool,
    pub(crate) change: Option<([i32; 3], Block)>,
}

pub struct NativePlayer<S, G> {
    world: NativeWorldSession<S, G>,
    pub(crate) bag: bag::Bag,
    yaw: f64,
    pitch: f64,
    vertical_speed: f64,
}

impl<S: ColumnStore, G: ColumnGenerator> NativePlayer<S, G> {
    pub fn new(world: NativeWorldSession<S, G>) -> Self {
        Self { world, bag: bag::Bag::default(), yaw: 0.0, pitch: 0.0, vertical_speed: 0.0 }
    }

    pub(crate) fn restore_view(&mut self,yaw:f64,pitch:f64)->bool{
        if !clear(self.position(),self.blocks()){return false}
        self.yaw=yaw;
        self.pitch=pitch;
        true
    }

    /// Access for render chunk builders; None means the cell is not resident.
    pub fn blocks(&self) -> &dyn BlockAccess {
        self.world.blocks()
    }

    pub fn position(&self) -> Position {
        self.world.position()
    }
}

fn body(p: Position) -> [(i32, i32); 3] {
    [
        ((p.x - 0.29).floor() as i32, (p.x + 0.29).floor() as i32),
        (p.y.floor() as i32, (p.y + 1.79).floor() as i32),
        ((p.z - 0.29).floor() as i32, (p.z + 0.29).floor() as i32),
    ]
}

fn air(block: Block) -> bool {
    block.parts().0 == 0
}

fn clear(p: Position, cells: &dyn BlockAccess) -> bool {
    let [(x0,x1),(y0,y1),(z0,z1)] = body(p);
    (x0..=x1).all(|x| (y0..=y1).all(|y| (z0..=z1).all(|z| {
        cells.block(x, y, z).is_some_and(air)
    })))
}

/// Short signed voxel DDA for action targeting. Unloaded space blocks the ray.
fn target(p: Position, yaw: f64, pitch: f64, cells: &dyn BlockAccess) -> Option<([i32; 3], [i32; 3])> {
    let origin = [p.x, p.y + 1.6, p.z];
    let (sin, cos) = yaw.sin_cos();
    let dir = [sin * pitch.cos(), pitch.sin(), -cos * pitch.cos()];
    let mut at = origin.map(|x| x.floor() as i32);
    let step = dir.map(|x| if x < 0.0 { -1 } else { 1 });
    let stride = dir.map(|x| 1.0 / x.abs());
    let mut edge = [f64::INFINITY; 3];
    for i in 0..3 {
        if dir[i] != 0.0 {
            edge[i] = (f64::from(at[i]) + f64::from(i32::from(step[i] > 0)) - origin[i]) / dir[i];
        }
    }
    for _ in 0..20 {
        let axis = if edge[0] <= edge[1] && edge[0] <= edge[2] { 0 }
            else if edge[1] <= edge[2] { 1 } else { 2 };
        if edge[axis] > 5.5 { break; }
        let previous = at;
        at[axis] = at[axis].checked_add(step[axis])?;
        edge[axis] += stride[axis];
        if !air(cells.block(at[0], at[1], at[2])?) { return Some((at, previous)); }
    }
    None
}

/// This is the native counterpart of fixed-preview hpelab_step/edit/save.
/// The native host calls it after open_native_world/NativePlayer::new; the
/// existing Swift/FFI still calls the separate fixed preview.
pub fn run_native_frame<S: ColumnStore, G: ColumnGenerator>(
    player: &mut NativePlayer<S, G>,
    frame: NativeFrame,
) -> io::Result<NativeFrameOutput> {
    use std::f64::consts::TAU;
    let valid = [frame.dt, frame.right, frame.forward, frame.yaw_delta, frame.pitch_delta]
        .into_iter().all(f64::is_finite);
    if !valid || frame.dt < 0.0 {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "invalid native frame"));
    }
    player.yaw = (player.yaw + frame.yaw_delta.clamp(-3.0, 3.0)).rem_euclid(TAU);
    player.pitch = (player.pitch + frame.pitch_delta.clamp(-3.0, 3.0)).clamp(-1.54, 1.54);
    if frame.dt > 0.0 {
        let dt = frame.dt.min(0.1);
        let steps = (dt * 120.0).ceil().max(1.0) as usize;
        let h = dt / steps as f64;
        let (sin, cos) = player.yaw.sin_cos();
        let right = frame.right.clamp(-1.0, 1.0);
        let forward = frame.forward.clamp(-1.0, 1.0);
        let speed = 4.5 / right.hypot(forward).max(1.0) * h;
        let dx = (right * cos + forward * sin) * speed;
        let dz = (right * sin - forward * cos) * speed;
        let p = player.position();
        if frame.jump && player.vertical_speed <= 0.0
            && !clear(Position { y: p.y - 0.02, ..p }, player.blocks())
        {
            player.vertical_speed = 7.8;
        }
        for _ in 0..steps {
            for (dx, dz) in [(dx, 0.0), (0.0, dz)] {
                if dx == 0.0 && dz == 0.0 { continue; }
                let p = player.position();
                player.world.try_step(Position { x: p.x + dx, z: p.z + dz, ..p },
                    |_, next, cells| clear(next, cells))?;
            }
            player.vertical_speed = (player.vertical_speed - 20.0 * h).max(-32.0);
            let p = player.position();
            let next = Position { y: p.y + player.vertical_speed * h, ..p };
            let stepped = if (0.0..256.0).contains(&next.y) {
                player.world.try_step(next, |_, next, cells| clear(next, cells))?
            } else { false };
            if !stepped {
                if player.vertical_speed<0. {
                    let at=player.position();
                    player.world.try_step(Position{y:at.y.floor(),..at},|_,p,cells|clear(p,cells))?;
                }
                player.vertical_speed = 0.0;
            }
        }
    }

    let mut change = None;
    if let Some(action) = frame.edit {
        let position = player.position();
        if let Some((hit, face)) = target(position, player.yaw, player.pitch, player.blocks()) {
            match action {
                NativeEdit::Mine if hit[1] > 0 => {
                    if let Some(old) = player.blocks().block(hit[0], hit[1], hit[2]) {
                        if let Some(next) = player.bag.after_edit(true, hit, old) {
                            if player.world.put(hit[0], hit[1], hit[2], Block::default()) {
                                player.bag = next;
                                change = Some((hit, old));
                            }
                        }
                    }
                }
                NativeEdit::Place(block) if !air(block) && face[1] > 0 => {
                    let hit_body = body(position).into_iter().zip(face)
                        .all(|((lo, hi), at)| (lo..=hi).contains(&at));
                    if !hit_body && player.blocks().block(face[0], face[1], face[2]).is_some_and(air) {
                        if let Some(next) = player.bag.after_edit(false, face, block) {
                            if player.world.put(face[0], face[1], face[2], block) {
                                player.bag = next;
                                change = Some((face, block));
                            }
                        }
                    }
                }
                _ => {}
            }
        }
    }
    if frame.save { player.world.save()?; }
    Ok(NativeFrameOutput {
        position: player.position(),
        yaw: player.yaw,
        pitch: player.pitch,
        resident: player.world.resident_chunks().collect(),
        edited: change.is_some(),
        change,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{chunk_window::Column, native_session::open_native_world};
    use std::{fs, path::PathBuf, sync::atomic::{AtomicU64, Ordering}};

    struct Floor;
    impl ColumnGenerator for Floor {
        fn generate(&mut self, _: ChunkPos) -> io::Result<Column> {
            Ok(Column::from_fn(|_,y,_| if y == 63 { Block::new(1,0).unwrap() } else { Block::default() }))
        }
    }

    struct Temp(PathBuf);
    impl Drop for Temp {
        fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
    }

    #[test]
    fn native_frame_moves_across_zero_targets_places_and_saves() -> io::Result<()> {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let root = loop {
            let at = NEXT.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir().join(format!("hpe-native-frame-{}-{at}", std::process::id()));
            match fs::create_dir(&path) {
                Ok(()) => break Temp(path),
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => (),
                Err(e) => return Err(e),
            }
        };
        let start = Position { x: -0.15, y: 64.0, z: -0.5 };
        let frame = NativeFrame {
            dt: 0.1, right: 1.0, forward: 0.0, yaw_delta: 0.0, pitch_delta: 0.0, jump: false,
            edit: None, save: false,
        };
        let placed = Block::new(17, 3).unwrap();
        {
            let world = open_native_world(&root.0, 1, -2, 1, start, Floor)?;
            let mut player = NativePlayer::new(world);
            let result = run_native_frame(&mut player, frame)?;
            assert!(result.position.x > 0.0);
            assert!(result.resident.contains(&ChunkPos(1, -1)));
            let result = run_native_frame(&mut player, NativeFrame {
                dt: 0.0, pitch_delta: -0.70, edit: Some(NativeEdit::Place(placed)), save: true, ..frame
            })?;
            assert!(result.edited);
        }
        let world = open_native_world(&root.0, 1, -2, 1, start, Floor)?;
        assert!((-6..=-2).any(|z| world.blocks().block(0, 64, z) == Some(placed)));
        Ok(())
    }
}
