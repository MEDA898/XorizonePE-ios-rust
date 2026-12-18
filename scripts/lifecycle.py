"""Tie the lifetime of Horizon's borrowed world tables to a single Play session."""
from pathlib import Path
import shutil

def own_session(root, src, s, once):
    # self_cell provides safe dependent borrows. Pin the crate and checksum in
    # the generated engine workspace so the actual build stays --locked.
    manifest = src.parent/'Cargo.toml'
    manifest.write_text(once(manifest.read_text(), '[dependencies]\n',
                              '[dependencies]\nself_cell = "=1.2.1"\n'))
    lockfile = root/'Cargo.lock'
    lock = lockfile.read_text()
    start = lock.index('name = "horizon-client"\n')
    end = lock.index('[[package]]', start)
    lock = lock[:start] + once(lock[start:end], ' "serde",', ' "self_cell",\n "serde",') + lock[end:]
    lockfile.write_text(lock + '''
[[package]]
name = "self_cell"
version = "1.2.1"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "16c2f82143577edb4921b71ede051dac62ca3c16084e918bf7b40c96ae10eb33"
''')
    shutil.copyfile(Path(__file__).parent/'bridge/session.rs',src/'game/session.rs')
    s = once(s, 'mod startup_menu;', 'mod startup_menu;\nmod session;')
    s = once(s, "Result<Option<split::Split<'static>>>", "Result<Option<session::GameSession>>")
    start = s.index("        // The game borrows its shared resources for the process's lifetime,")
    body = s.index("        let game_at = Instant::now();", start)
    end = s.index("        Ok(Some(split::Split::new(game)))", body)
    block = s[body:end] + "        Ok(Some(split::Split::new(game)))"
    s = (s[:start] + "        let session = session::GameSession::try_new(loaded.resources, |res| -> Result<_> {\n"
         + "\n".join("    "+line for line in block.splitlines())
         + "\n        })?;\n        Ok(session.ready())" + s[body+len(block):])
    assert s.count("Ready(Box<split::Split<'static>>)") == 2
    s = s.replace("Ready(Box<split::Split<'static>>)", "Ready(Box<session::GameSession>)")
    start = s.index("impl ApplicationHandler for App {")
    end = s.index("struct BigStack<'a, A>",start)
    callbacks = s[start:end]
    for event in ['resumed(event_loop)', 'window_event(event_loop, id, event)',
                  'device_event(event_loop, id, event)', 'about_to_wait(event_loop)',
                  'exiting(event_loop)']:
        callbacks = once(callbacks, 'game.'+event, 'game.game(|split| split.'+event+')')
    s = s[:start]+callbacks+s[end:]
    s = once(s, 'App::Ready(split) => leave_fullscreen_after(&result, &mut split.host.settings),',
             'App::Ready(split) => split.game(|g| leave_fullscreen_after(&result, &mut g.host.settings)),')
    s = once(s, '''        App::Ready(mut split) => {
            write_report(&split.host)?;
            if let Some(e) = split.host.error.take() {
                return Err(e);
            }
        }''', '''        App::Ready(mut owned) => owned.game(|split| -> Result<()> {
            write_report(&split.host)?;
            if let Some(e) = split.host.error.take() {
                return Err(e);
            }
            Ok(())
        })?,''')
    assert 'Box::leak(Box::new(loaded.resources))' not in s
    return s
