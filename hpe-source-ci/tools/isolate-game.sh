#!/usr/bin/env bash
# Run only within new network namespace; credentials absent; root solely
# enables loopback then drops UID/groups and disables privilege escalation.
set -euo pipefail
[[ $# -ge 5 ]] || exit 2
uid="$1"; gid="$2"; home="$3"; shift 3
[[ "$EUID" == 0 && "$uid" =~ ^[0-9]+$ && "$uid" != 0 && "$gid" =~ ^[0-9]+$ && -d "$home" ]] || exit 2
ip link set lo up
[[ "$(ip -o link show | wc -l)" == 1 ]] || { echo "ISOLATION_REFUSED"; exit 2; }
[[ -z "$(ip route show default)" && -z "$(ip -6 route show default)" ]] || exit 2
exec setpriv --reuid "$uid" --regid "$gid" --clear-groups --no-new-privs \
  env -i HOME="$home" PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 LC_ALL=C.UTF-8 "$@"

