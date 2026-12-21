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
    status: i32, // title=1, unshared=2, unavailable server=3, world=4, public server=5
    open: bool,
    reserve: bool,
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

// Swift supplies a 64 byte buffer on every call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pe_party(op: i32, buf: *mut u8) -> i32 {
    if buf.is_null() {
        return -1;
    }
    let data = unsafe { std::slice::from_raw_parts_mut(buf, 64) };
    PARTY.with_borrow_mut(|p| match op {
        0 => p.status,
        1 if p.status == 4 && p.route.is_empty() => {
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
        let port = self.lan_port();
        if let Some(sharing) = self.friends.as_mut() {
            if revoke
                || port.is_none()
                || sharing.party.as_ref().is_some_and(|l| {
                    Instant::now() >= l.until || l.host.as_ref().is_some_and(|h| h.sessions() > 0)
                })
            {
                sharing.party = None;
            }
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
        let (Some(port), Some(sharing), Some(relay)) =
            (port, self.friends.as_mut(), RELAY.filter(|r| !r.is_empty()))
        else {
            return;
        };
        if sharing.code.is_none() {
            return;
        }
        p.status = 4;
        if reserve && sharing.party.is_none() {
            let until = Instant::now() + Duration::from_secs(60);
            if let Ok(host) = Host::start_once(
                HostConfig {
                    lan: std::net::SocketAddr::from(([127, 0, 0, 1], port)),
                    protocol: PROTOCOL_VERSION,
                    game: GAME_VERSION.to_owned(),
                    relay: Some(relay.to_owned()),
                    path: PathMode::RelayOnly,
                    port: 0,
                    reach: reach::Options {
                        map_port: false,
                        stun: Vec::new(),
                        loopback: false,
                    },
                },
                until,
            ) {
                sharing.party = Some(Lease {
                    host: Some(host),
                    until,
                });
            }
        }
        if let Some(host) = sharing.party.as_ref().and_then(|l| l.host.as_ref()) {
            let state = host.state();
            if state.relay_problem.is_none()
                && let Some(c) = state.short
            {
                p.route = c.to_string();
            }
        }
    }
}
