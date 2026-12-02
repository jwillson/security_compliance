# shellcheck shell=bash
# Sourced by lib/ssh-env.sh, the builders and the rehearsals: how a host's key
# is recorded in a known_hosts file, and forgotten.
#
# A key is recorded only when its fingerprint is the one the operator gave
# (./nist inventory add --host-key, read at the host's console). The tools
# used to take whatever answered at the address the first time - ssh-keyscan
# as it came, or StrictHostKeyChecking=accept-new - so whatever answered there
# first was trusted, and the first apply sent it the admin password, then the
# LUKS passphrase and the GRUB password (DEFECTS 7.56). Only the RSA key is
# recorded: it is the one host key the role keeps (03.05.04 - the FIPS policy
# cannot load ed25519, and ECDSA and DSA go), so the key recorded before the
# first apply is still the host's after it.
#
# ssh-keyscan prints a comment line for every key type it asks a host for
# ("# 192.168.171.101:22 SSH-2.0-OpenSSH_9.9"), and ssh-keygen -R removes a
# host's keys and leaves those lines. Appended as they came, they piled up:
# 2 430 of the 2 720 lines of one workstation's ~/.ssh/known_hosts, and after
# a teardown 230 lines in a file with no key left in it (DEFECTS 7.53).

# A fingerprint as ssh-keygen -lf prints it, and as --host-key takes it.
NIST_FP_RE='^SHA256:[A-Za-z0-9+/]{43}$'

# HOST FILE FINGERPRINT: append HOST's RSA key to FILE, hashed, if its
# fingerprint is FINGERPRINT, and nothing else. Returns 0 once it is recorded;
# 2 when HOST gave no key at all - not up yet, so a caller waiting for it tries
# again; 1 when it is refused, the reason on stderr: HOST answered with no key
# of that fingerprint, or with it on a key type hardening removes, or
# FINGERPRINT is not one.
nist_record_host_key() {
  local host=$1 file=$2 want=$3 scan line out fp kind seen=""
  if [[ ! "$want" =~ $NIST_FP_RE ]]; then
    echo "error: '$want' is not a host key fingerprint: SHA256: and 43 more characters, as ssh-keygen -lf prints it" >&2
    return 1
  fi
  scan=$(ssh-keyscan -H -t rsa,ecdsa,ed25519 "$host" 2>/dev/null | grep -v '^#') || true
  [[ -n "$scan" ]] || return 2
  while IFS= read -r line; do
    out=$(ssh-keygen -lf - <<<"$line" 2>/dev/null) || continue
    fp=$(awk '{print $2}' <<<"$out")
    kind=$(awk '{gsub(/[()]/, "", $NF); print $NF}' <<<"$out")
    if [[ "$fp" == "$want" ]]; then
      if [[ "$kind" == RSA ]]; then
        [[ -e "$file" ]] || { mkdir -p "$(dirname "$file")"; (umask 077; : > "$file"); }
        printf '%s\n' "$line" >> "$file"
        return 0
      fi
      echo "error: $host: $want is its $kind host key, which hardening removes (03.05.04 keeps only RSA): give its RSA key's fingerprint - at its console, ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub" >&2
      return 1
    fi
    if [[ "$kind" == RSA ]]; then seen=$fp; fi
  done <<<"$scan"
  # (An apostrophe inside ${seen:+...} would open a quote in bash.)
  if [[ -n "$seen" ]]; then seen=" (its RSA key is $seen)"; fi
  echo "error: $host answers with no host key of fingerprint $want$seen. If the machine was reinstalled, read the new one at its console (ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub) and add the host again; if it was not, something else answers at $host" >&2
  return 1
}

# HOST FILE: forget HOST in FILE - its keys, and the comment lines that scans
# of it left there. No other line is touched.
nist_forget_host() {
  [ -f "$2" ] || return 0
  if ssh-keygen -F "$1" -f "$2" >/dev/null 2>&1; then
    ssh-keygen -R "$1" -f "$2" >/dev/null 2>&1 || true
    rm -f "$2.old"            # ssh-keygen's copy, the forgotten key in it
  fi
  if grep -qF "# $1:" "$2" 2>/dev/null; then
    # Rewritten in place: the file keeps its owner and mode.
    awk -v p="# $1:" 'index($0, p) != 1' "$2" > "$2.nist-tmp" && cat "$2.nist-tmp" > "$2"
    rm -f "$2.nist-tmp"
  fi
  return 0
}

# CONSOLE_LOG: the fingerprint a host installed from this project's kickstart
# shows at its console's login prompt ("SSH host key (RSA): SHA256:...",
# install/kickstart), the last one the log holds; nothing if none yet.
nist_console_fingerprint() {
  { grep -aoE 'SSH host key \(RSA\): SHA256:[A-Za-z0-9+/]{43}' "$1" 2>/dev/null || true; } | tail -n 1 | sed 's/.*: //'
}

# Waits for HOST to answer, then records its RSA key as nist_record_host_key
# does: HOST FILE FINGERPRINT [TRIES, every 5 s; default 60]. A refusal ends
# the wait at once - waiting longer would not change the key.
nist_wait_record_host_key() {
  local i rc tries=${4:-60}
  for ((i = 1; ; i++)); do
    rc=0; nist_record_host_key "$1" "$2" "$3" || rc=$?
    (( rc == 2 )) || return "$rc"
    (( i < tries )) || break
    sleep 5
  done
  echo "error: $1 gave no SSH host key in $(( tries * 5 )) s" >&2
  return 2
}
