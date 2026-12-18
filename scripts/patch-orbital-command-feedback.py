#!/usr/bin/env python3
"""Patch the pinned Horizon engine after generating game/orbital_world.rs."""
import argparse
from pathlib import Path


def apply(root):
    # Stage every edit in memory so an upstream change cannot leave a partial patch.
    pending = {}

    def edit(path, old, new):
        p = root / path
        text = pending[p] if p in pending else p.read_text(encoding="utf-8")
        if text.count(old) != 1:
            raise SystemExit(f"Unexpected upstream code at {p}: {old!r}")
        pending[p] = text.replace(old, new, 1)

    edit("game.rs", "    chat_capture: Option<Vec<horizon_client::text::Text>>,\n",
         """    chat_capture: Option<Vec<horizon_client::text::Text>>,
    #[cfg(feature = "pe-orbital-preview")]
    pe_orbital_command_active: bool,
""")
    edit("game.rs", "            chat_capture: None,\n",
         """            chat_capture: None,
            #[cfg(feature = "pe-orbital-preview")]
            pe_orbital_command_active: false,
""")
    edit("game/integrated.rs", "    /// Run `f` with the owner's level in place",
         """    /// Only Orbital's validated single-player world-effect router uses this path.
    #[cfg(feature = "pe-orbital-preview")]
    pub(super) fn pe_orbital_owner_command(&mut self, command: &str) {
        let previous = std::mem::replace(&mut self.pe_orbital_command_active, true);
        let _ = self.owner_console_command(command);
        self.pe_orbital_command_active = previous;
    }

    /// Run `f` with the owner's level in place""")
    edit("game/orbital_world.rs", "                    let _ = g.owner_console_command(&command);",
         "                    g.pe_orbital_owner_command(&command);")

    for name in ("feedback", "feedback_unbroadcast"):
        header = f"    pub(super) fn {name}(&mut self, message: Text) {{\n"
        edit("game/commands.rs", header, header + """        #[cfg(feature = "pe-orbital-preview")]
        if self.pe_orbital_command_active
            && pe_orbital_quiet_feedback(message.translation_key())
        {
            return;
        }
""")

    edit("game/commands.rs", """        // FillCommand.fillBlocks: §ServerLevel.isDebug§ fails it.
        if self.world_debug {
            return Err(err("commands.fill.failed", &[]));
        }
""".replace("§", chr(96)), """        // FillCommand.fillBlocks: §ServerLevel.isDebug§ fails it.
        if self.world_debug {
            return Err(err("commands.fill.failed", &[]));
        }
        #[cfg(feature = "pe-orbital-preview")]
        if self.pe_orbital_command_active {
            // The vanilla parser only checks the endpoints. Don't mistake missing
            // interior chunks (which can read as air) for a successful no-op.
            for cz in (min[2] >> 4)..=(max[2] >> 4) {
                for cx in (min[0] >> 4)..=(max[0] >> 4) {
                    if !self.world.chunks.contains_key(&(cx, cz)) {
                        return Err(err("argument.pos.unloaded", &[]));
                    }
                }
            }
        }
""".replace("§", chr(96)))
    edit("game/commands.rs", """        if count == 0 {
            return Err(err("commands.fill.failed", &[]));
        }
""", """        if count == 0 {
            // In a loaded non-debug world, the repeated effect may already
            // have cleared these blocks or its replace filter matches nothing.
            // Treat that as an idempotent internal edit, not a game failure.
            #[cfg(feature = "pe-orbital-preview")]
            if self.pe_orbital_command_active {
                return Ok(0);
            }
            return Err(err("commands.fill.failed", &[]));
        }
""")
    p = root / "game/commands.rs"
    pending[p] += """
#[cfg(feature = "pe-orbital-preview")]
fn pe_orbital_quiet_feedback(key: Option<&str>) -> bool {
    matches!(
        key,
        Some(
            "commands.particle.success"
                | "commands.fill.success"
                | "commands.setblock.success"
                | "commands.forceload.added.single"
                | "commands.forceload.added.multiple"
                | "commands.forceload.removed.single"
                | "commands.forceload.removed.multiple"
                | "commands.forceload.removed.all"
        )
    )
}

#[cfg(all(test, feature = "pe-orbital-preview"))]
#[test]
fn pe_orbital_only_mutes_known_internal_successes() {
    for key in ["commands.particle.success", "commands.fill.success",
                "commands.forceload.added.multiple", "commands.forceload.removed.all"] {
        assert!(pe_orbital_quiet_feedback(Some(key)), "{key}");
    }
    for key in ["commands.fill.failed", "commands.fill.toobig",
                "commands.forceload.toobig", "argument.pos.unloaded",
                "commands.give.success.single"] {
        assert!(!pe_orbital_quiet_feedback(Some(key)), "{key}");
    }
    assert!(!pe_orbital_quiet_feedback(None));
}
"""
    for path, text in pending.items():
        path.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    args = parser.parse_args()
    apply(args.engine / "crates/horizon-client/src")
