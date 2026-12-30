#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077
case "$(uname -s)-$(uname -m)" in
 Darwin-arm64) arch=darwin-arm64; digest=cf79875bd5970dc2dac60c87fa50cee1ff1f9a41b0eb273f65e174aff37c367a;;
 Darwin-x86_64) arch=darwin-amd64; digest=424e1d64438a730626540b2e01e98d132a64214442ca9465b3e82336d12e633e;;
 Linux-x86_64) arch=linux-amd64; digest=7df45a6cc87d4da11cc03a539a7470c15b1041ab2b396af088fe9990f7c79d50;;
 *) echo 'STOP unsupported age runner';exit 2;;
esac
version=v1.2.1
work=$(mktemp -d);trap 'rm -rf -- "$work"' EXIT
archive="$work/age-$version-$arch.tar.gz"
# Child downloader/tar must not inherit the one-use key in its environment.
env -u HPE_PRIVATE_COMPANION_INPUT_KEY curl -fsSL --retry 2 --max-time 120 --proto '=https' --tlsv1.2 -o "$archive" "https://github.com/FiloSottile/age/releases/download/$version/age-$version-$arch.tar.gz"
printf '%s  %s\n' "$digest" "$archive" | env -u HPE_PRIVATE_COMPANION_INPUT_KEY shasum -a 256 -c -
env -u HPE_PRIVATE_COMPANION_INPUT_KEY tar -xzf "$archive" -C "$work" age/age
[[ "$(env -u HPE_PRIVATE_COMPANION_INPUT_KEY "$work/age/age" --version)" == "$version" ]]
python3 scripts/original-runtime/build102-private-companion/private_stage.py prepare "$work/age/age"
python3 "$RUNNER_TEMP/hpe104-input/stage104.py" prepare "$work/age/age"
unset HPE_PRIVATE_COMPANION_INPUT_KEY
