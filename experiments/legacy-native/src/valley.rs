//! Generated only for new Horizon worlds. The bridge spans a dry wash, with a
//! continuous walking surface from the starting terrace. Its banks can be
//! climbed one block at a time down to the entrance of a vaulted hollow.
use crate::World;

pub(super) struct Valley {
    bed: usize,
    crossing: usize,
    hollow: usize,
}

impl Valley {
    pub fn new(sample: impl Fn(usize, usize) -> usize) -> Self {
        Self {
            bed: 49 + sample(83, 56) % 3,
            crossing: 30 + sample(71, 22) % 5,
            hollow: 10 + sample(62, 87) % 7,
        }
    }

    pub fn top(&self, x: usize, z: usize, original: usize) -> usize {
        let d = z.abs_diff(self.bed);
        let approach = self.crossing.abs_diff(x) <= 2 && z >= 38;
        if d <= 7 {
            return 24 + d.saturating_sub(1);
        }
        if approach {
            return 30;
        }
        let mut top = original.clamp(30usize.saturating_sub(d - 7), 30 + d - 7);
        let ridge = (x.abs_diff(self.hollow) + z.abs_diff(self.bed - 14)).saturating_sub(5);
        top = top.max(33usize.saturating_sub(ridge / 2));
        top
    }

    pub fn allows_tree(&self, x: usize, z: usize) -> bool {
        z.abs_diff(self.bed) > 9 && (x.abs_diff(self.crossing) > 4 || z < 36)
    }

    pub fn build(&self, w: &mut World) {
        let (x, z) = (self.crossing, self.bed);
        for j in z - 6..=z + 6 {
            for i in x - 2..=x + 2 {
                w.put(i, 30, j, 5);
                if i.abs_diff(x) == 2 {
                    let post = matches!(j.abs_diff(z), 2 | 6);
                    if post {
                        for h in 25..=32 {
                            w.put(i, h, j, if h < 28 { 4 } else { 17 });
                        }
                    } else {
                        w.put(i, 31, j, 5);
                    }
                }
            }
            if j.abs_diff(z) == 6 {
                for i in x - 2..=x + 2 {
                    w.put(i, 33, j, 17);
                }
            }
        }

        let x = self.hollow;
        // Leave continuous stone above the chamber. No carved column reaches
        // the outer world boundary or the starting terrace.
        for j in z - 19..=z - 2 {
            let dz = (z - 14).abs_diff(j);
            for i in x - 5..=x + 5 {
                let dx = x.abs_diff(i);
                let r2 = dx * dx + dz * dz;
                let vault = if r2 <= 26 {
                    3 + (26 - r2) / 8
                } else if dx <= 1 && j >= z - 14 {
                    4 - dx
                } else {
                    continue;
                };
                w.put(i, 24, j, if dx == 0 { 4 } else { 1 });
                for h in 25..25 + vault {
                    w.put(i, h, j, 0);
                }
            }
        }
        for j in [z - 5, z - 9] {
            for i in x - 2..=x + 2 {
                if i.abs_diff(x) == 2 {
                    for h in 25..=28 {
                        w.put(i, h, j, 17);
                    }
                }
                w.put(i, 29, j, 5);
            }
        }
    }
}
