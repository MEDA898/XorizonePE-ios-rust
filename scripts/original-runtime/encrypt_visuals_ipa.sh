#!/usr/bin/env bash
# Private test delivery only. The repository/runner never receives the identity.
set -euo pipefail
umask 077
[[ $# -eq 2 ]] || { echo 'usage: encrypt_visuals_ipa.sh exact.ipa exact.ipa.age';exit 2; }
raw="$1";out="$2"
[[ "$raw" == *.ipa && "$out" == "$raw.age" && -f "$raw" && ! -L "$raw" && ! -e "$out" && ! -L "$out" ]] || { echo 'STOP invalid internal IPA paths';exit 2; }
recipient="${HPE_VISUALS_AGE_RECIPIENT:-}"
[[ "$recipient" =~ ^age1[023456789acdefghjklmnpqrstuvwxyz]{58}$ ]] || { echo 'STOP missing or malformed owner age X25519 recipient';exit 2; }
# Pin official upstream release bytes (checked independently per supported runner).
case "$(uname -s)-$(uname -m)" in
 Darwin-arm64) arch=darwin-arm64; digest=cf79875bd5970dc2dac60c87fa50cee1ff1f9a41b0eb273f65e174aff37c367a;;
 Darwin-x86_64) arch=darwin-amd64; digest=424e1d64438a730626540b2e01e98d132a64214442ca9465b3e82336d12e633e;;
 Linux-x86_64) arch=linux-amd64; digest=7df45a6cc87d4da11cc03a539a7470c15b1041ab2b396af088fe9990f7c79d50;;
 *) echo 'STOP unsupported age runner';exit 2;;
esac
version=v1.2.1
work=$(mktemp -d); partial="$out.partial"
cleanup(){ rm -f -- "$partial";rm -rf -- "$work"; };trap cleanup EXIT
archive="$work/age-$version-$arch.tar.gz"
curl -fsSL --retry 2 --max-time 120 --proto '=https' --tlsv1.2 -o "$archive" "https://github.com/FiloSottile/age/releases/download/$version/age-$version-$arch.tar.gz"
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$work" age/age
[[ "$("$work/age/age" --version)" == "$version" ]] || { echo 'STOP age binary identity';exit 2; }
# Never print the recipient or put the private key in CI. The age parser verifies
# the Bech32 recipient. Stream authenticated encryption; no reusable password.
"$work/age/age" -r "$recipient" -o "$partial" "$raw"
[[ -s "$partial" && "$(head -n 1 "$partial")" == 'age-encryption.org/v1' ]] || { echo 'STOP invalid encrypted output';exit 2; }
mv -- "$partial" "$out"
# Record only public integrity metadata; owner verifies this after decryption.
printf 'HPE_VISUALS_PLAINTEXT_SHA256=%s\n' "$(shasum -a 256 "$raw"|awk '{print $1}')"
printf 'HPE_VISUALS_PLAINTEXT_BYTES=%s\n' "$(wc -c < "$raw"|tr -d ' ')"
printf 'HPE_VISUALS_ENCRYPTED_SHA256=%s\n' "$(shasum -a 256 "$out"|awk '{print $1}')"
rm -f -- "$raw"
[[ ! -e "$raw" && -s "$out" ]] || { echo 'STOP encrypted delivery not isolated';exit 2; }
echo 'HPE_VISUALS_ENCRYPTED_ARTIFACT_ONLY'
