// Included inside game/friends.rs. All access is on the iOS event loop.
// The operator pins destinations at build time. Never accept a network
// address or a long invite from the social service.
const RELAY: Option<&str> = option_env!("HPE_SOCIAL_RELAY");
fn servers() -> impl Iterator<Item = (&'static str, &'static str)> {
    option_env!("HPE_SOCIAL_SERVERS")
        .unwrap_or("")
        .split(';')
        .filter_map(|s| s.split_once('='))
        .filter(|(id, addr)| {
            id.len() == 36 && !addr.is_empty() && !addr.starts_with(horizon_client::net::FRIEND)
        })
}

struct Lease {
    host: Option<Host>,
    until: Instant,
    admitted: bool,
    port: u16,
}
impl Drop for Lease {
    fn drop(&mut self) {
        if let Some(mut h) = self.host.take() {
            h.revoke();
            // The relay control thread can be waiting on a network timeout.
            std::thread::spawn(move || h.stop());
        }
    }
}

#[derive(Default)]
struct Party {
    status: i32, // title=1, unshared=2, unavailable server=3, world=4, public server=5, connected=6
    open: bool,
    reserve: bool,
    lease: Option<Lease>,
    pending: Option<std::sync::mpsc::Receiver<super::integrated::PartyPort>>,
    private: Option<super::integrated::PartyPort>,
    revoke: bool,
    route: String,
    queued: Option<String>,
    entering: Option<String>,
    result: i32,
    cancel: bool,
}
thread_local! { static PARTY: std::cell::RefCell<Party> = Default::default(); }
pub(super) fn reset_party() {
    PARTY.with_borrow_mut(|p| *p = Party::default());
}
pub(super) fn show_party() {
    PARTY.with_borrow_mut(|p| p.open = true);
}

/// Handle one invitation operation on the iOS event loop.
pub fn pe_party(op: i32, data: &mut [u8; 64]) -> i32 {
    PARTY.with_borrow_mut(|p| match op {
        0 => p.status,
        1 if p.status == 4
            && !p.revoke
            && !p.reserve
            && p.lease.is_none()
            && p.pending.is_none() =>
        {
            p.reserve = true;
            1
        }
        2 if !p.route.is_empty() && p.route.len() < 64 => {
            data[..p.route.len()].copy_from_slice(p.route.as_bytes());
            data[p.route.len()] = 0;
            1
        }
        3 | 4 if p.status == 1 && p.queued.is_none() && p.entering.is_none() => {
            let Ok(s) = std::str::from_utf8(data.split(|b| *b == 0).next().unwrap_or_default())
            else {
                return -1;
            };
            let address = if op == 3
                && RELAY.is_some_and(|r| !r.is_empty())
                && matches!(
                    horizon_friends::invite::parse(s),
                    Some(horizon_friends::invite::Parsed::Short(_))
                ) {
                format!("{}pe@{s}", horizon_client::net::FRIEND)
            } else if op == 4
                && let Some((_, addr)) = servers().find(|(id, _)| *id == s)
            {
                addr.to_owned()
            } else {
                return -1;
            };
            p.queued = Some(address);
            p.result = 0;
            p.cancel = false;
            1
        }
        5 => p.result,
        6 => {
            p.cancel = true;
            p.queued = None;
            1
        }
        7 => {
            p.revoke = true;
            if let Some(h) = p.lease.as_ref().and_then(|l| l.host.as_ref()) {
                h.revoke();
            }
            p.reserve = false;
            p.route.clear();
            1
        }
        8 => i32::from(std::mem::take(&mut p.open)),
        9 => {
            i32::from(RELAY.is_some_and(|r| !r.is_empty()))
                + 2 * i32::from(servers().next().is_some())
        }
        _ => -1,
    })
}

impl Game<'_> {
    pub(super) fn pe_party_tick(&mut self) {
        PARTY.with_borrow_mut(|p| self.update_party(p));
    }

    fn update_party(&mut self, p: &mut Party) {
        let ready = self.title.is_some()
            && self.remote.is_none()
            && self.pending_entry.is_none()
            && self.pending_save.is_none()
            && self.integrated_starting.is_none()
            && self.integrated.is_none();
        if let Some(addr) = p.queued.take() {
            let name = self.options.player_name();
            if ready && self.connect_server(&addr, &name).is_ok() {
                p.entering = Some(addr);
            } else {
                p.result = -1;
            }
        }
        if let Some(addr) = p.entering.as_ref() {
            let matches = self
                .remote
                .as_ref()
                .is_some_and(|r| &r.session.address == addr);
            if p.cancel {
                if matches {
                    let _ = self.leave_server(None);
                }
                if matches!(&self.pending_entry,Some(super::PendingWorldEntry::Server{address,..}) if address==addr)
                {
                    self.pending_entry = None;
                }
                p.result = -1;
            } else if !matches && self.pending_entry.is_none() {
                p.result = -1;
            } else if matches
                && self.remote.as_ref().is_some_and(|r| r.joined)
                && self.player.is_some()
                && !self.remote_loading()
                && self.screen == super::Screen::Playing
            {
                p.result = 1;
            }
            if p.result != 0 {
                p.entering = None;
            }
        }
        p.route.clear();
        p.status = 0;
        let reserve = std::mem::take(&mut p.reserve);
        let revoke = std::mem::take(&mut p.revoke);
        let world = self.integrated.as_ref().filter(|_| {
            self.player.is_some() && self.title.is_none() && self.pending_save.is_none()
        });
        if revoke || world.is_none() {
            p.pending = None;
        }
        if let Some(pending) = p.pending.as_ref() {
            match pending.try_recv() {
                Ok(handle) => {
                    p.private = Some(handle);
                    p.pending = None;
                }
                Err(std::sync::mpsc::TryRecvError::Disconnected) => p.pending = None,
                Err(std::sync::mpsc::TryRecvError::Empty) => {}
            }
        }
        let port = self.lan_port();
        let owned = p
            .private
            .as_ref()
            .is_some_and(|h| world.is_some_and(|w| w.owns_party_port(h)));
        if world.is_none() || (p.private.is_some() && !owned) {
            p.lease = None;
            p.private = None;
        }
        if let Some(l) = p.lease.as_mut() {
            let active = l.host.as_ref().is_some_and(|h| h.sessions() != 0);
            if active && !l.admitted {
                l.admitted = true;
                if let Some(h) = &l.host {
                    h.revoke();
                }
            }
            // Retire the invitation, not an already connected player.
            if port != Some(l.port)
                || (!active && (l.admitted || revoke || Instant::now() >= l.until))
            {
                p.lease = None;
                p.private = None;
            }
        }
        if revoke && p.lease.is_none() {
            p.private = None;
        }
        if ready && p.entering.is_none() {
            p.status = 1;
            return;
        }
        if self.player.is_none() || self.title.is_some() || self.pending_save.is_some() {
            return;
        }
        if self.integrated.is_none()
            && let Some(remote) = &self.remote
        {
            p.status = 3;
            if remote.joined
                && let Some((id, _)) = servers().find(|(_, a)| *a == remote.session.address)
            {
                p.status = 5;
                p.route = id.to_owned();
            }
            return;
        }
        p.status = 2;
        let (Some(world), Some(relay)) = (world, RELAY.filter(|r| !r.is_empty())) else {
            return;
        };
        if p.lease.as_ref().is_some_and(|l| l.admitted) {
            p.status = 6;
            return;
        }
        p.status = 4;
        if reserve && port.is_none() {
            p.pending = Some(world.pe_private_world());
            return;
        }
        let Some(port) = port else {
            return;
        };
        if (reserve || p.private.is_some()) && p.lease.is_none() && !revoke {
            let until = Instant::now() + Duration::from_secs(60);
            if let Ok(host) = Host::start_once(
                HostConfig {
                    lan: std::net::SocketAddr::from(([127, 0, 0, 1], port)),
                    protocol: PROTOCOL_VERSION,
                    game: GAME_VERSION.to_owned(),
                    relay: Some(relay.to_owned()),
                    path: PathMode::Auto,
                    port: 0,
                    reach: reach::Options {
                        map_port: false,
                        stun: Vec::new(),
                        loopback: false,
                    },
                },
                until,
            ) {
                p.lease = Some(Lease {
                    port,
                    admitted: false,
                    host: Some(host),
                    until,
                });
            } else {
                p.private = None;
            }
        }
        if let Some(host) = p.lease.as_ref().and_then(|l| l.host.as_ref()) {
            let state = host.state();
            if state.relay_problem.is_none()
                && let Some(c) = state.short
            {
                p.route = c.to_string();
            }
        }
    }
}
