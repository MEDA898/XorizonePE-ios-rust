# Resource package release checklist

This branch is for review. It does not change download behavior, permissions, or published releases.

## Package inventory

Record each asset or group of assets with the same origin: path or pattern, author, source/version, applicable license, redistribution permission, and required notice. Status values: original and owned; third party and redistribution verified; unverified. Keep unverified entries out of the distributable package. Apply project terms only to project-owned entries, and preserve third-party terms and notices separately.

## Launcher integration

- Confirm the package has every file the launcher and engine need. Verify the archive structure and launch with a clean test profile.
- Review both primary and fallback resource download URLs in `ios/GameResources.swift`. Do not switch either to an unverified package.
- Keep the in-app Download action pointed only to an approved package. If none is available, review an import-only release rather than substituting an unverified archive.
- Do not put repository credentials in the client or the package. Keep source-code access and resource distribution separate.
- Validate a clean download, cancellation/retry, local import and world launch on an iPhone before replacing public downloads.

## Engine and release notices

Record the exact engine and dependency revisions used for the candidate. Confirm all required notices are included inside the IPA; a repository README does not replace them. Check the pinned engine implementations of `jmath.rs` and `java_hash_map.rs` against upstream's third-party notices before release. See https://github.com/horizon-rust/horizon/blob/main/THIRD_PARTY_NOTICES.md#code-removed-for-its-license.
