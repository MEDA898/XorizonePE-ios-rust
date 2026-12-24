#!/usr/bin/env python3
"""Check exact AOT Rust compiler command for the Pulley host interpreter.
No logs/paths/commands emitted, no guest execution or changed deadline."""
import pathlib,re,sys

def has_pulley_opt3(lines):
    found=False
    for line in lines:
        if not re.search(r"^\s*Running `.*\s--crate-name pulley_interpreter(?:\s|$)",line):
            continue
        levels=re.findall(r"(?:^|\s)-C(?:\s+|)opt-level=([0-3sz])(?=\s|`|$)",line)
        if levels!=["3"]:
            return False
        found=True
    return found

def main():
    with pathlib.Path(sys.argv[1]).open(errors="replace") as f:
        ok=has_pulley_opt3(f)
    print("PULLEY_AOT_PROFILE_VERIFIED opt_level=3" if ok else "PULLEY_AOT_PROFILE_REFUSED",flush=True)
    return 0 if ok else 1

if __name__=="__main__":raise SystemExit(main())
