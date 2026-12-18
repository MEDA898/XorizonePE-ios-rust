//! Keep borrowed collision/motion tables alive exactly as long as this game.
//! Split drops before its Arc, including on an unsuccessful loading handoff.
use super::{Arc, Resources, split};

type Session<'a> = Option<split::Split<'a>>;

self_cell::self_cell! {
    pub(super) struct GameSession {
        owner: Arc<Resources>,
        #[not_covariant]
        dependent: Session,
    }
}

impl GameSession {
    pub(super) fn ready(self) -> Option<Self> {
        self.with_dependent(|_, game| game.is_some()).then_some(self)
    }

    pub(super) fn game<R>(&mut self, f: impl FnOnce(&mut split::Split<'_>) -> R) -> R {
        self.with_dependent_mut(|_, game| f(game.as_mut().expect("ready session")))
    }
}
