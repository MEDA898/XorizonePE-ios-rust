from pathlib import Path


def install_invites(src, patch):
    bridge = Path(__file__).parent / 'bridge'
    touch = src/'game/touch.rs'
    friends = src/'game/friends.rs'
    patch(src/'game.rs', 'mod friends;\n', 'mod friends;\npub use friends::pe_party;\n')
    patch(touch, '        self.pe_draw_keys(batch, safe);',
          '        self.pe_draw_keys(batch, safe);\n        self.pe_draw_friends(batch, &layout);')
    patch(touch, '                if self.pe_key_start(touch.id, layout.safe, at) { return Vec::new(); }',
          '''                if self.focused && super::voxel::shows_touch_hud()
                    && self.pe_friend_tile(&layout).is_some_and(|a| a.contains(at)) {
                    self.pe_release_keys(false);
                    self.pad.touch.release_all();
                    self.pad.touch_state = PadState::default();
                    super::friends::show_party();
                    return Vec::new();
                }
                if self.pe_key_start(touch.id, layout.safe, at) { return Vec::new(); }''')
    integrated = src/'game/integrated.rs'
    signature = '    pub(super) fn publish(&mut self, settings: LanSettings) -> std::result::Result<u16, String> {'
    patch(integrated, signature, signature + '''
        self.publish_at(settings, false)
    }
    fn publish_at(&mut self, settings: LanSettings, private: bool) -> std::result::Result<u16, String> {''')
    patch(integrated, 'Lan::bind(None, settings.port)',
          'Lan::bind(private.then(|| std::net::IpAddr::from([127,0,0,1])), settings.port)')
    patch(integrated, 'if let Err(e) = host.hub.lan.listen_on(listener, true) {',
          '''let announce = listener.local_addr().is_ok_and(|a| !a.ip().is_loopback());
                if let Err(e) = host.hub.lan.listen_on(listener, announce) {''')
    patch(integrated, 'log::info!("Published LAN server on port {port}");',
          'if !private { log::info!("Published LAN server on port {port}"); }')
    with integrated.open('a') as out:
        out.write('\n' + (bridge/'pe_private_world.rs').read_text())
    for path, name in [(touch,'pe_friend_tile'),(friends,'pe_invites')]:
        with path.open('a') as out:
            out.write('\n' + (bridge/(name+'.rs')).read_text())
    # One temporary host per invitation. Manual hosts retain their normal lifetime.
    host = src.parent.parent/'horizon-friends/src/host.rs'
    patch(host,'struct Shared {','''struct Shared {
    once: Option<(Instant, AtomicBool)>,''')
    patch(host,'        let shared = Arc::new(Shared {','''        let shared = Arc::new(Shared {
            once: until.map(|end| (end, AtomicBool::new(false))),''')
    patch(host,'    pub fn start(config: HostConfig) -> io::Result<Self> {','''    pub fn start(config: HostConfig) -> io::Result<Self> {
        Self::start_inner(config,None)
    }
    pub fn start_once(config: HostConfig, until: Instant) -> io::Result<Self> {
        Self::start_inner(config,Some(until))
    }
    pub fn revoke(&self) { self.shared.stop.store(true, Ordering::SeqCst); }
    fn start_inner(config: HostConfig, until: Option<Instant>) -> io::Result<Self> {''')
    # A direct stream is acceptable only after the short-code rendezvous.
    patch(host, 'Ok(direct::Hello::Code(session)) => {',
          'Ok(direct::Hello::Code(session)) if shared.once.is_none() => {')
    patch(host, '                        Err(_) => {\n                            shared.handshakes.fetch_sub',
          '                        _ => {\n                            shared.handshakes.fetch_sub')
    patch(host,'    if shared.sessions.fetch_add(1, Ordering::Relaxed) >= MAX_SESSIONS {','''    if let Some((end, used)) = &shared.once
        && (shared.stopped() || Instant::now() >= *end || used.swap(true, Ordering::SeqCst)) {
        let _ = r.get_ref().shutdown(Shutdown::Both);
        return;
    }
    if shared.sessions.fetch_add(1, Ordering::Relaxed) >= MAX_SESSIONS {''')
    net = src/'net.rs'
    patch(net,'    let tunnel = guest::join(&GuestConfig {','''    let social = code.strip_prefix("pe@");
    let code = social.unwrap_or(code);
    let tunnel = guest::join(&GuestConfig {''')
    patch(net,'        relay: friends_relay_setting(),','''        relay: if social.is_some() { option_env!("HPE_SOCIAL_RELAY").map(str::to_owned) } else { friends_relay_setting() },''')
    patch(net,'        path: PathMode::from_env(),','''        path: if social.is_some() { PathMode::Auto } else { PathMode::from_env() },''')
