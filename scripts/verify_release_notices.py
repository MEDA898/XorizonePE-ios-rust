"""Verify selected notice files in a packaged release, not overall license compliance."""

import argparse
import io
from pathlib import Path
import sys
import zipfile


REPO = Path(__file__).resolve().parents[1]
APP = "Payload/HorizonPE.app/"
ORBITAL = APP + "OrbitalPreview/"
ORBITAL_NOTICE = "Horizon-PE-THIRD-PARTY-NOTICE.txt"
MAX_NOTICE_BYTES = 1024 * 1024
MAX_RUNTIME_BYTES = 256 * 1024 * 1024
SUN_NOTICE = b"\n".join((
    b"Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.",
    b"",
    b"Developed at SunSoft, a Sun Microsystems, Inc. business.",
    b"Permission to use, copy, modify, and distribute this",
    b"software is freely granted, provided that this notice",
    b"is preserved.",
))


class VerificationError(Exception):
    """Raised when an expected artifact notice does not match."""


def archive_member(archive, name, label, max_size=MAX_NOTICE_BYTES):
    matches = [entry for entry in archive.infolist() if entry.filename == name]
    if len(matches) != 1:
        raise VerificationError(f"{label}: expected exactly one {name}, found {len(matches)}")
    entry = matches[0]
    if entry.is_dir() or not 0 < entry.file_size <= max_size:
        raise VerificationError(f"{label}: invalid size for {name}: {entry.file_size}")
    return archive.read(entry)


def reference_bytes(path):
    if not 0 < path.stat().st_size <= MAX_NOTICE_BYTES:
        raise VerificationError(f"{path}: invalid reference notice size")
    return path.read_bytes()


def compare_member(archive, name, expected, label):
    actual = archive_member(archive, name, label)
    if actual != expected:
        raise VerificationError(f"{label}: {name} differs from its supplied reference")
    return actual


def verify(args):
    with zipfile.ZipFile(args.ipa) as ipa:
        for name, reference in (
            ("HorizonPE-LICENSE.txt", args.launcher_license),
            ("self_cell-LICENSE.txt", args.self_cell_license),
            ("Horizon-LICENSE.txt", args.engine_license),
        ):
            compare_member(ipa, APP + name, reference_bytes(reference), "IPA")
        notices = compare_member(
            ipa, APP + "THIRD_PARTY_NOTICES.md", reference_bytes(args.engine_notices), "IPA"
        )
        if args.require_sun_notice and SUN_NOTICE not in notices.replace(b"\r\n", b"\n"):
            raise VerificationError("IPA: patched engine notices lack the complete fdlibm/Sun grant")
        if args.wasmtime_license:
            compare_member(
                ipa, APP + "Wasmtime-LICENSE.txt", reference_bytes(args.wasmtime_license), "IPA"
            )

        has_orbital = any(
            item.filename.startswith(ORBITAL) and not item.is_dir() for item in ipa.infolist()
        )
        if not has_orbital and (
            args.expect_orbital or args.orbital_runtime_license or args.orbital_content
        ):
            raise VerificationError("IPA: expected Orbital package is absent")
        if has_orbital:
            if not args.orbital_mod_license or not args.orbital_runtime_license:
                raise VerificationError(
                    "IPA: Orbital is present; supply --orbital-mod-license and --orbital-runtime-license"
                )
            archive_member(ipa, ORBITAL + "package.json", "IPA")
            compare_member(
                ipa, APP + "Horizon-Orbital-Runtime-LICENSE.txt",
                reference_bytes(args.orbital_runtime_license), "IPA",
            )
            expected_mod_notice = reference_bytes(args.orbital_mod_license)
            runtime = archive_member(ipa, ORBITAL + "runtime/orbital.hmod", "IPA", MAX_RUNTIME_BYTES)
            with zipfile.ZipFile(io.BytesIO(runtime)) as mod:
                compare_member(mod, ORBITAL_NOTICE, expected_mod_notice, "bundled runtime .hmod")
            if args.orbital_content:
                with zipfile.ZipFile(args.orbital_content) as content:
                    compare_member(content, ORBITAL_NOTICE, expected_mod_notice, "content .hmod")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--launcher-license", type=Path, default=REPO / "LICENSE")
    parser.add_argument("--self-cell-license", type=Path, default=REPO / "licenses/self_cell.txt")
    parser.add_argument("--engine-license", type=Path, default=REPO / "engine/LICENSE")
    parser.add_argument("--engine-notices", type=Path, default=REPO / "engine/THIRD_PARTY_NOTICES.md")
    parser.add_argument("--require-sun-notice", action="store_true")
    parser.add_argument("--expect-orbital", action="store_true")
    parser.add_argument("--orbital-mod-license", type=Path, help="pinned Orbital Laser LICENSE")
    parser.add_argument("--orbital-runtime-license", type=Path, help="pinned Horizon runtime fork LICENSE")
    parser.add_argument("--orbital-content", type=Path, help="optional separately distributed .hmod")
    parser.add_argument("--wasmtime-license", type=Path, help="exact source LICENSE, when packaged")
    args = parser.parse_args(argv)
    try:
        verify(args)
    except (VerificationError, OSError, zipfile.BadZipFile, RuntimeError) as exc:
        print(f"Release notice check failed: {exc}", file=sys.stderr)
        return 1
    print("Selected packaged release notices match their supplied references.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
