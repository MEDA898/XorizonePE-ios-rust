# Signed Horizon registry installation on PE

The paired engine integration and Swift packaging enable this feature by default.
Export HORIZON_SIGNED_REGISTRY=0 for both steps to disable it for a diagnostic
build. Do not mix a feature-enabled Swift host with an older Rust bridge. The
pinned upstream verifier is a separate dependency, not an engine upgrade.

- All entry metadata is authenticated through the release-sign distribution store
  and a fresh official envelope matching the accepted record. The exact index
  must match its signed size and digest.
- The PE catalog considers only the target game version, supported formats and
  independent packages. It checks actual package bytes before offering each
  card: resources (ZIP via op 0), shaders (ZIP via op 1 or HSHADER via op 2), and
  content-only API 0.2 mods (HMOD via op 7). The existing upstream artifact
  checker adds signature, revocation, package facts and hash checks. Assets that
  cannot be downloaded and checked are not shown as installable.
- To keep preflight bounded, a query checks at most 12 candidates and 64 MiB total,
  with a per-file limit of 32 MiB and a 30-second budget between attempts.
  Search by name to narrow the results. This is not exhaustive pagination.
- Installation re-resolves the exact version and SHA-256 from the current signed
  index, repeats all checks and atomically links the final file into the game's
  existing resourcepacks, shaderpacks, or horizon-mods folder. A new content mod
  also receives its own enabled entry (with rollback on a settings write error).
  Other settings, including Orbital, are left unchanged. It never silently
  replaces an existing package. If the project has a different earlier Horizon
  file at its reserved path, remove the old one before installing the new one.
- Horizon errors do not hide Modrinth results. Modrinth and the separately curated
  Orbital path are unchanged. Existing media URLs from Horizon package metadata
  are not used in PE cards.

Native iOS validation on a single combined IPA must still exercise each class:
find, install, Installed, relaunch, and enable/load in a disposable world. Use
an actual content-only mod with an observable item, a recognizable texture pack,
and representative ZIP/HSHADER examples if each passes preflight. Verify offline,
untrusted redirects, hash mismatch, revocation, existing-file and Orbital cases.
The preflight is a format/runtime gate, not evidence that any specific package
was tested on a physical iPhone.
