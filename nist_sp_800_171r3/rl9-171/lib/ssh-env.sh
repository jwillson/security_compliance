# shellcheck shell=bash
# Sourced by apply.sh and verify.sh.
#
# 03.05.03 Multi-factor authentication: a hardened host requires
# `AuthenticationMethods publickey,password`. The key is the possession factor;
# the knowledge factor is the account's password, which ansible answers
# itself from ansible_password - the lab's .secrets/admin_password, or the
# inventory's vault (TASKS C3) - handing it to ssh through shared memory. So
# the automation authenticates with two factors like any other operator, and
# no askpass script or environment variable carries the password.
#
# OpenSSH refuses to send a password to a host whose key it has not verified
# ("Password authentication is disabled to avoid man-in-the-middle attacks"),
# so known_hosts must be populated first. That is a protection, not an
# obstacle - it stops the knowledge factor leaking to an impostor - but only
# if what populates it checks the key: a key taken from whatever answered
# first is trusted all the same (DEFECTS 7.56). So the key is recorded only
# when its fingerprint is the one the inventory holds for the host
# (tools/inventory.py add --host-key, read at the host's console), and a host
# with neither a recorded key nor a fingerprint is not connected to at all.
#
# Both follow the inventory selected by NIST_INVENTORY (lib/inventory-env.sh),
# not the existence of .secrets/. They used to: once .secrets/ existed, every
# host - including one you brought, with its own password - was offered the
# kickstart lab's password as its second factor, a failed authentication and
# a faillock strike (03.01.08) on every connection.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT_DIR/lib/inventory-env.sh" || return 1 2>/dev/null || exit 1
. "$ROOT_DIR/lib/known-hosts.sh"      # nist_record_host_key, nist_forget_host

# A direct ssh (tools/lab-ssh.sh) has no ansible to answer for it: this writes
# the password ansible_password gives HOST into a 0600 file in the
# container's own /dev/shm - gone when the container exits - and echoes its
# path, for lib/askpass.sh to print (NIST_ASKPASS_FILE). The file is only
# read: /dev/shm is noexec in a container (DEFECTS 7.44).
nist_askpass_for() {
  local f pw
  # Rendered by ansible (a lab host's is a lookup, a vault's is encrypted);
  # debug runs on the controller and connects to nothing.
  pw=$(ansible "$1" -m ansible.builtin.debug -a 'msg={{ ansible_password | default("") }}' -o 2>/dev/null \
       | python3 -c 'import json,sys; l=sys.stdin.read(); print(json.loads(l.split("=>",1)[1]).get("msg",""), end="")') || return 1
  [ -n "$pw" ] || return 1
  f=$(umask 077; mktemp -p /dev/shm nist-askpass.XXXXXX)
  printf '%s\n' "$pw" > "$f"
  echo "$f"
}

# "name<TAB>address<TAB>known_hosts file<TAB>fingerprint" for every cui_hosts
# member: the file its own connection names (UserKnownHostsFile in
# ansible_ssh_common_args - the lab's .secrets/known_hosts), else the
# operator's ~/.ssh/known_hosts; the fingerprint is nist_host_key_fingerprint,
# which tools/inventory.py add --host-key wrote (empty for a host added
# before it, DEFECTS 7.56).
nist_host_known_hosts() {
  ansible-inventory --list 2>/dev/null | ROOT_DIR="$ROOT_DIR" python3 -c '
import json, os, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
hv = d.get("_meta", {}).get("hostvars", {})
for h in d.get("cui_hosts", {}).get("hosts", []):
    v = hv.get(h, {})
    # The inventory holds the unrendered template, spaces included, so it is
    # rendered before the path is read.
    args = str(v.get("ansible_ssh_common_args", "")).replace("{{ playbook_dir }}", os.environ["ROOT_DIR"])
    m = re.search(r"UserKnownHostsFile=(\S+)", args)
    f = m.group(1) if m else os.path.expanduser("~/.ssh/known_hosts")
    addr = v.get("ansible_host", h)
    fp = v.get("nist_host_key_fingerprint", "")
    print(f"{h}\t{addr}\t{f}\t{fp}")
'

}

# Record the host key of every inventory host that has none recorded yet: the
# RSA key whose fingerprint the inventory holds, and nothing else. A host with
# neither is not connected to - said here, refused by ssh (StrictHostKeyChecking
# =yes, ansible.cfg) - and the others go on. A key already recorded is left
# alone: a changed key stays an error, never silently re-accepted. Nothing is
# recorded again after apply: the role keeps the RSA key (03.05.04), so the
# key recorded before it is the host's after it.
nist_seed_known_hosts() {
  local n h kh fp rc
  while IFS=$'\t' read -r n h kh fp; do
    [ -n "$h" ] || continue
    mkdir -p "$(dirname "$kh")"; touch "$kh"; chmod 600 "$kh"
    if ssh-keygen -F "$h" -f "$kh" >/dev/null 2>&1; then
      [ -n "$fp" ] || echo "note: $n ($h): its host key in $kh was recorded unchecked, before the inventory held fingerprints (DEFECTS 7.56). Read the RSA key's at its console - ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub - and add $n again with --host-key." >&2
      continue
    fi
    if [ -z "$fp" ]; then
      echo "error: $n ($h): no host key is recorded in $kh, and the inventory holds no fingerprint to check one against, so nothing connects to it. Read the RSA key's at its console - ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub - and add $n again with --host-key." >&2
      continue
    fi
    rc=0; nist_record_host_key "$h" "$kh" "$fp" || rc=$?
    [ "$rc" -ne 2 ] || echo "error: $n ($h) gave no SSH host key: is it up?" >&2
  done < <(nist_host_known_hosts)
  return 0
}
