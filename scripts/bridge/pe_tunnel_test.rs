// Appended to the pinned engine's horizon-relay/tests/tunnel.rs in the offline harness.
#[test]
fn pe_once_direct_and_relay() {
    for path in [PathMode::Auto, PathMode::RelayOnly] {
        let (_relay, address) = relay(generous());
        let host = Host::start_once(
            HostConfig {
                lan: echo_server(),
                protocol: PROTOCOL,
                game: "26.3".into(),
                relay: Some(address.clone()),
                path: PathMode::Auto,
                port: 0,
                reach: reach::Options {
                    map_port: false,
                    stun: vec![],
                    loopback: true,
                },
            },
            Instant::now() + Duration::from_secs(30),
        )
        .unwrap();
        let short = invite_of(&host, true).1.unwrap().to_string();
        let tunnel = join(&short, Some(&address), path).unwrap();
        assert_eq!(tunnel.direct, path == PathMode::Auto);
        round_trip(tunnel, &payload(8192));
        // A second handshake can settle but must not reach the integrated port.
        if let Ok(again) = join(&short, Some(&address), path) {
            let (port, _) = again.serve_loopback().unwrap();
            if let Ok(mut stream) = TcpStream::connect(("127.0.0.1", port)) {
                stream
                    .set_read_timeout(Some(Duration::from_secs(3)))
                    .unwrap();
                let _ = stream.write_all(b"x");
                assert!(!matches!(stream.read(&mut [0]), Ok(1)));
            }
        }
    }
}
