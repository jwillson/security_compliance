#!/usr/bin/env bash
#
# SSH to a hardened lab host the way apply.sh does (DEFECTS 7.20).
#
#   tools/lab-ssh.sh HOST                an interactive shell
#   tools/lab-ssh.sh HOST COMMAND...     run one command and return
#
# A hardened host wants both factors - your key, then the account's password
# (03.05.03) - from a host whose key is already trusted, over an RSA key (the
# FIPS policy refuses ed25519). This reads the address, user, key and
# known_hosts file for HOST from whichever lab's inventory lists it (the
# kickstart lab's or the BYO lab's, lib/inventory-env.sh; NIST_INVENTORY to
# choose another), records the host key if it is new - only the key whose
# fingerprint the inventory holds (DEFECTS 7.56) - and supplies the
# password factor the way lib/ssh-env.sh does for every tool - so nothing is
# typed, and nothing wrong is offered: three failed attempts lock the account
# (03.01.08). `sudo` on the host asks for the same password - in the shell.
# A COMMAND runs without a terminal, where sudo cannot ask: it fails, and
# each try counts as a failed attempt (as root: ansible -b, tools/probe.sh).
#
# The password comes from the host's ansible_password - the kickstart lab's
# .secrets/admin_password, or the inventory's vault (for the BYO lab, source
# $NIST_BYO_LAB/env.sh first: it names the vault password file) - through a
# one-run askpass in the container's own RAM. Runs in the control-plane
# container. When SSH cannot reach the host at all, use tools/lab-console.sh.
#
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/container.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE/.." || exit 2
host=${1:?usage: tools/lab-ssh.sh HOST [COMMAND...]}; shift
NIST_FOR_HOST=$host . lib/ssh-env.sh || exit 2
read -r addr user key kh fp < <(ansible-inventory --host "$host" 2>/dev/null | ROOT="$PWD" python3 -c '
import json, os, re, sys
try:
    v = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
render = lambda s: os.path.expanduser(str(s).replace("{{ playbook_dir }}", os.environ["ROOT"]))
args = render(v.get("ansible_ssh_common_args", ""))
m = re.search(r"UserKnownHostsFile=(\S+)", args)
print(v.get("ansible_host", ""), v.get("ansible_user", ""),
      render(v.get("ansible_ssh_private_key_file", "~/.ssh/id_rsa")),
      m.group(1) if m else os.path.expanduser("~/.ssh/known_hosts"),
      v.get("nist_host_key_fingerprint", ""))')
[[ -n "${addr:-}" ]] || { echo "error: $host is not in $NIST_INVENTORY" >&2; exit 2; }
mkdir -p "$(dirname "$kh")"; touch "$kh"; chmod 600 "$kh"
if ! ssh-keygen -F "$addr" -f "$kh" >/dev/null 2>&1; then
  [[ -n "${fp:-}" ]] || { echo "error: no host key is recorded for $host ($addr) and the inventory holds no fingerprint to check one against: add it again with --host-key (ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub at its console)" >&2; exit 2; }
  nist_record_host_key "$addr" "$kh" "$fp" || exit 2
fi
# The knowledge factor: answered from the inventory, never typed or exported.
if pwfile=$(nist_askpass_for "$host"); then
  export SSH_ASKPASS="$PWD/lib/askpass.sh" SSH_ASKPASS_REQUIRE=force NIST_ASKPASS_FILE="$pwfile"
fi
exec ssh -i "$key" -o UserKnownHostsFile="$kh" -o StrictHostKeyChecking=yes \
  -o PreferredAuthentications=publickey,password -o NumberOfPasswordPrompts=1 \
  "$user@$addr" "$@"
