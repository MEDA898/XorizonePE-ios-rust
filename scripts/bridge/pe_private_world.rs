// The port belongs to this particular integrated server. Dropping a pending
// reply (even before the world thread answers) also closes a late listener.
pub(super) struct PartyPort {
    pub port: u16,
    tasks: Sender<Task>,
    flags: Arc<Flags>,
}
impl Drop for PartyPort {
    fn drop(&mut self) {
        let port = self.port;
        let _ = self.tasks.send(Box::new(move |g| {
            if g.published_port() == Some(port) {
                g.unpublish();
            }
        }));
    }
}

impl Integrated {
    pub(super) fn pe_private_world(&self) -> std::sync::mpsc::Receiver<PartyPort> {
        let (tx, rx) = sync_channel(1);
        let tasks = self.tasks.clone();
        let flags = self.flags.clone();
        let _ = self.tasks.send(Box::new(move |g| {
            let settings = LanSettings {
                port: 0,
                guest_commands: false,
                force_game_mode: true,
            };
            if let Ok(port) = g.publish_at(settings, true) {
                let _ = tx.send(PartyPort { port, tasks, flags });
            }
        }));
        rx
    }
    pub(super) fn owns_party_port(&self, port: &PartyPort) -> bool {
        self.published() == Some(port.port) && Arc::ptr_eq(&self.flags, &port.flags)
    }
}
