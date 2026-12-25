#!/usr/bin/env bash
set -euo pipefail
# Run from any path: bash /path/to/test-macos.sh /path/to/post-overlay-checkout
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${1:-.}" && pwd)"
[[ "$(uname -s)" == Darwin ]] || { echo 'This fixture requires Apple Foundation on macOS' >&2; exit 2; }
xcrun --find swiftc >/dev/null
WORK="$(mktemp -d "${TMPDIR:-/tmp}/hpe-localization.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Fixture.app"
RES="$APP/Contents/Resources"
EXEC="$APP/Contents/MacOS/Fixture"
mkdir -p "$RES" "$(dirname "$EXEC")"
for lang in en ru; do
  cp -R "$ROOT/ios/Localization/$lang.lproj" "$RES/$lang.lproj"
  plutil -lint "$RES/$lang.lproj/InfoPlist.strings"
done
python3 - "$APP/Contents/Info.plist" <<'PY'
import sys, plistlib
with open(sys.argv[1], 'wb') as f:
    plistlib.dump({'CFBundlePackageType':'APPL','CFBundleExecutable':'Fixture','CFBundleIdentifier':'dev.horizonpe.locale-fixture','CFBundleName':'Fixture','CFBundleVersion':'1','CFBundleDevelopmentRegion':'en','CFBundleLocalizations':['en','ru']},f)
PY
# Compile and execute the actual production file first, unchanged. No reliance on
# runner's language for selecting English; test derives the actual preferences.
xcrun --sdk macosx swiftc -swift-version 5 "$ROOT/ios/LauncherLocalization.swift" "$ROOT/ios/ReleasePolicyCore.swift" "$HERE/Fixture.swift" -o "$EXEC"
env -u HPE_FIXTURE_LANGUAGE "$EXEC"
# Compile a temporary test copy with only the language input overridden. This does
# not alter the production file or its hash. The same Apple Bundle resources,
# regex interpolation, fallback, formatting and policy implementation are used.
python3 - "$ROOT/ios/LauncherLocalization.swift" "$WORK/LauncherLocalization.swift" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]).read_text()
old='let requested = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"'
new='let requested = ProcessInfo.processInfo.environment["HPE_FIXTURE_LANGUAGE"] ?? Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"'
assert p.count(old)==1, 'production language selection unexpectedly changed'
pathlib.Path(sys.argv[2]).write_text(p.replace(old,new))
PY
xcrun --sdk macosx swiftc -swift-version 5 "$WORK/LauncherLocalization.swift" "$ROOT/ios/ReleasePolicyCore.swift" "$HERE/Fixture.swift" -o "$EXEC"
for language in 'ru-RU' 'ru' 'en-US' 'en-GB' 'es-MX' 'ar'; do
  HPE_FIXTURE_LANGUAGE="$language" "$EXEC"
done
