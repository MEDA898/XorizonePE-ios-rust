#![forbid(unsafe_code)]
use std::sync::Arc;
struct Resources;
mod split {
    pub(super) struct Split<'a>(pub(super) &'a std::sync::Arc<super::Resources>);
}
#[path="../scripts/bridge/session.rs"]
mod session;
use session::GameSession;
type Result<T> = std::result::Result<T,Box<dyn std::error::Error>>;
fn load(arc:Arc<Resources>) -> Result<Option<GameSession>> {
    let owned = GameSession::try_new(arc, |res| -> Result<_> {
        Ok(Some(split::Split(res)))
    })?;
    Ok(owned.ready())
}
#[test]
fn resources_released_after_each_play() {
    for _ in 0..100 {
        let arc = Arc::new(Resources);
        let mut game=load(arc.clone()).unwrap().unwrap();
        game.game(|split| assert_eq!(Arc::strong_count(split.0),2));
        drop(game);
        assert_eq!(Arc::strong_count(&arc),1);
    }

}