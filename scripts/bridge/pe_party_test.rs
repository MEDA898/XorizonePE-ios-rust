// Test-only game shell. Use the shipping party state machine and server task queue.
// The actual network exchange is covered separately by pe_tunnel_test.rs.
#[allow(dead_code)]
mod pe_fixture {
    use std::sync::{
        Arc,
        atomic::{AtomicU16, Ordering},
        mpsc::{Sender, channel, sync_channel},
    };
    use std::time::{Duration, Instant};
    enum PendingWorldEntry {
        Server { address: String },
    }
    #[derive(PartialEq)]
    enum Screen {
        Playing,
    }
    struct Options;
    impl Options {
        fn player_name(&self) -> String {
            "Fixture".into()
        }
    }
    struct Session {
        address: String,
    }
    struct Remote {
        session: Session,
        joined: bool,
    }
    struct Game<'a> {
        title: Option<()>,
        remote: Option<Remote>,
        pending_entry: Option<PendingWorldEntry>,
        pending_save: Option<()>,
        integrated_starting: Option<()>,
        player: Option<()>,
        integrated: Option<integrated::Integrated>,
        options: Options,
        screen: Screen,
        port: &'a AtomicU16,
    }
    impl Game<'_> {
        fn lan_port(&self) -> Option<u16> {
            self.published_port()
        }
        fn published_port(&self) -> Option<u16> {
            Some(self.port.load(Ordering::SeqCst)).filter(|p| *p != 0)
        }
        fn unpublish(&mut self) {
            self.port.store(0, Ordering::SeqCst)
        }
        fn publish_at(&mut self, s: integrated::LanSettings, private: bool) -> Result<u16, ()> {
            assert!(private && s.port == 0 && !s.guest_commands && s.force_game_mode);
            let port = super::echo_server().port();
            self.port.store(port, Ordering::SeqCst);
            Ok(port)
        }
        fn connect_server(&mut self, addr: &str, _: &str) -> Result<(), ()> {
            self.remote = Some(Remote {
                session: Session {
                    address: addr.into(),
                },
                joined: false,
            });
            Ok(())
        }
        fn leave_server(&mut self, _: Option<()>) {
            self.remote = None
        }
        fn remote_loading(&self) -> bool {
            false
        }
    }
    mod integrated {
        use super::*;
        pub(super) struct LanSettings {
            pub port: u16,
            pub guest_commands: bool,
            pub force_game_mode: bool,
        }
        pub(super) type Task = Box<dyn FnOnce(&mut Game<'_>) + Send>;
        pub(super) struct Flags(pub Arc<AtomicU16>);
        pub(super) struct Integrated {
            pub tasks: Sender<Task>,
            pub flags: Arc<Flags>,
        }
        impl Integrated {
            fn published(&self) -> Option<u16> {
                Some(self.flags.0.load(Ordering::SeqCst)).filter(|p| *p != 0)
            }
        }
        include!("pe_private_world.rs");
    }
    mod friends {
        use super::*;
        use horizon_friends::{Host, HostConfig, PathMode, reach};
        mod horizon_client {
            pub mod net {
                pub const FRIEND: &str = horizon_friends::ADDRESS_PREFIX;
            }
        }
        const GAME_VERSION: &str = "26.3";
        const PROTOCOL_VERSION: i32 = super::super::PROTOCOL;
        static RELAY_ADDR: std::sync::OnceLock<String> = std::sync::OnceLock::new();
        include!("pe_invites.rs");
        #[test]
        fn pe_menu_to_private_session() {
            let (_r, addr) = super::super::relay(super::super::generous());
            RELAY_ADDR.set(addr).ok().unwrap();
            let port = Arc::new(AtomicU16::new(0));
            let (tasks, queue) = channel();
            let server = integrated::Integrated {
                tasks,
                flags: Arc::new(integrated::Flags(port.clone())),
            };
            let mut g = Game {
                player: Some(()),
                title: None,
                remote: None,
                pending_entry: None,
                pending_save: None,
                integrated_starting: None,
                integrated: Some(server),
                options: Options,
                screen: Screen::Playing,
                port: &port,
            };
            let mut buf = [0; 64];
            g.pe_party_tick();
            assert_eq!(pe_party(0, &mut buf), 4);
            for attempt in 0..3 {
                let early = attempt == 0;
                assert_eq!(pe_party(1, &mut buf), 1);
                assert_eq!(pe_party(1, &mut buf), -1);
                g.pe_party_tick();
                if early {
                    pe_party(7, &mut buf);
                    g.pe_party_tick();
                }
                queue.recv_timeout(Duration::from_secs(1)).unwrap()(&mut g);
                if !early {
                    let start = Instant::now();
                    loop {
                        g.pe_party_tick();
                        if pe_party(2, &mut buf) == 1 {
                            break;
                        }
                        assert!(start.elapsed() < Duration::from_secs(8));
                        std::thread::sleep(Duration::from_millis(10));
                    }
                    assert_eq!(buf[9], 0);
                    if attempt == 1 {
                        pe_party(7, &mut buf);
                        g.pe_party_tick();
                    } else {
                        let ticket = std::str::from_utf8(&buf[..9]).unwrap();
                        let tunnel = super::super::join(
                            ticket,
                            RELAY_ADDR.get().map(String::as_str),
                            PathMode::Auto,
                        )
                        .unwrap();
                        while pe_party(0, &mut buf) != 6 {
                            assert!(start.elapsed() < Duration::from_secs(12));
                            g.pe_party_tick();
                            std::thread::sleep(Duration::from_millis(10));
                        }
                        assert_eq!(pe_party(2, &mut buf), -1);
                        pe_party(7, &mut buf);
                        g.pe_party_tick();
                        super::super::round_trip(tunnel, b"world fixture");
                        while pe_party(0, &mut buf) == 6 {
                            assert!(start.elapsed() < Duration::from_secs(15));
                            g.pe_party_tick();
                            std::thread::sleep(Duration::from_millis(10));
                        }
                    }
                }
                queue.recv_timeout(Duration::from_secs(1)).unwrap()(&mut g);
                assert_eq!(g.lan_port(), None);
                assert_eq!(pe_party(2, &mut buf), -1);
            }
            g.integrated = None;
            g.title = Some(());
            g.player = None;
            g.pe_party_tick();
            assert_eq!(pe_party(3, &mut [0; 64]), -1);
            assert_eq!(pe_party(3, &mut buf), 1);
            pe_party(6, &mut buf);
            g.pe_party_tick();
            assert!(g.remote.is_none());
            assert_eq!(pe_party(3, &mut buf), 1);
            g.pe_party_tick();
            assert_eq!(pe_party(5, &mut buf), 0);
            g.remote.as_mut().unwrap().joined = true;
            g.player = Some(());
            g.pe_party_tick();
            assert_eq!(pe_party(5, &mut buf), 1);
            reset_party();
        }
    }
}
