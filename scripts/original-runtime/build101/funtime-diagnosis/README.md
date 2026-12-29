# Horizon PE B98 resource pack ZIP rejection: exact diagnostic follow-up
Source only. Base: B98 delivered commit efaa9cec1662f079236573a8d66c5c260eb09acc, tree 4638c0ecf3a42a11a766dccbe3b34f765f8d04e0. Pinned upstream engine 69462f01ee04c2d1040eb553fdbfc70217f71ff3. Verified pre/post SHA256, three files only. The same layer can be rebased to a later fully staged build only if all three exact preimages still match. No compile, push, deployment, live FunTime query or access to credentials. B100 untouched.

## What is actually known
The B98 device log establishes normal server admission, then two validation failures for one server pack and a separate real HTTP 400. The rejected fresh archive bodies start with a ZIP signature and contain an end-of-central-directory marker in the bounded tail. This does not establish a valid ZIP or identify why ZIP open failed. The ZIP open failure happens before pack.mcmeta JSON processing, so editing PNGs/fonts, changing pack format, or removing metadata validation would not address the evidence. The bodies are not available. Earlier B98 HTTP gzip correction remains in place; a normal HTTP 400 still fails. No proof of server-side bug or protected/obfuscated archive, either.

Locally, two different malformed checksummed ZIP fixtures have both markers and exactly the same old unreadable ZIP failure; one has an invalid central-directory location, another a variable-length header field extending beyond the archive. They must not be loaded. A valid stream-written ZIP64 archive with Unicode, data descriptors and long comment, and a valid ZIP with a plain preamble both already work in B98. Existing standard ZIP64, 65k+ entries, maximum comments and other original tests also pass. No valid ordinary archive rejection reproduced; no demonstrated basis to weaken the parser or replace it for this server.

## Change and scope
- Retain the actual ZIP-library failure stage (central-directory parse, entry index or local file IO) and classify recognized errors by safe fixed categories (e.g. footer offset, header/field boundary, extra-field, ZIP64 structure, unsupported archive, encoding). Unknown and dynamic library errors map to generic fixed labels. Never emit raw library error messages, names or content.
- When a fresh HTTP response fails pack validation, add context stating whether its advertised SHA-1 was present and matched or absent, whether Content-Length was present and matched or absent, and declared/handled HTTP coding class. These checks occur before validation. Only category labels, no actual digest, URL, filename, header value, player identity or response body. Existing structural signature-marker label and telemetry numeric categories retained. No automated report behavior change.
- ZIP reading/normalization, SHA-1, metadata, size, strict failure statuses, private cache cleanup, accepted-only local export and HTTP handling unchanged. No new parser fallback, modified archive or workaround.
- This is diagnostic work, not a confirmed FunTime fix.

## Verification
- 51/51 original exact B98 checks; with two new unusual-but-valid fixtures original B98 passes 53/53; corrected diagnostic build passes 58/58 (five new diagnostic/privacy regressions).
- New: invalid EOCD offset distinguished from truncated central-entry field while both stay rejected; known unsupported and unknown/sensitive reader errors map to fixed labels; file IO separate from archive format; real localhost HTTP malformed ZIP with and without an offered matching checksum emits classifications only, no request URL, player data or digest, and no cached file. Additional standard streamed ZIP64/Unicode, relative ZIP offsets after a plain prefix both pass before and after.
- Existing genuine HTTP400 stays failure, cache alias and symlink protection, gzip wire/decoded size limits, truncated transfer, bad hash, invalid metadata, ordinary valid ZIP and all queue/stale state tests pass. No real server queried or physical device/Apple SDK test.

## How to apply
Use a fresh exact fully staged B98-compatible source tree. Run:
  python3 verify_apply.py /path/to/stage --mode apply
  python3 verify_apply.py /path/to/stage --mode verify
  python3 tests/check_harness.py /path/to/stage
  cargo test --manifest-path tests/Cargo.toml --locked --lib -- --test-threads=1
Offline works after locked crates available. Existing full CI signature/privacy/source identity gates remain; no graph/dependency changes. Reverse in private staging with --mode reverse. No public release authorized by this source patch.

## Minimum next device acceptance and the Files folder
On B98, Files → On My iPhone → Horizon PE → server-resourcepacks contains only copies of successfully validated packs. Failed temporary data are removed; invalid derived cache entry is removed; active downloads private. A missing rejected ZIP there is expected, and HTTP 400 yields no accepted archive. Do not copy all user files, attempt inaccessible private iOS directories, ask for a protected URL/credentials, or export rejected content.
After a future build includes this diagnostic overlay, enter FunTime normally once and wait for resource-pack status. Share only lines beginning Horizon: ZIP reader rejected: phase=..., reason=..., Horizon: server pack validation context: offered-sha1=..., content-length=..., coding=... and adjacent download failed status. This should distinguish the relevant subtype without sharing actual pack contents or query secrets. No deliberate malformed packets, no repeated retries or forced deletion. If classified rejection persists, obtain an authorized reproducer from the pack publisher or ask the operator for an explanation of HTTP400 if desired. Only inspect bytes if independently permitted to obtain/share them. If fixed, verify actual successful load and validated export, rather than notification disappearance.
