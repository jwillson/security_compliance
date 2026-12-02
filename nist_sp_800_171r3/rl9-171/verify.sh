#!/usr/bin/env bash
#
# Assess the inventory against all 97 active requirements of SP 800-171r3.
#
# The assessment runs ON the target using audit/nist-assess, which is written
# independently of the Ansible role: it inspects live system state rather than
# trusting the role's own report. Results come back as JSON and HTML.
#
#   ./verify.sh                         assess every host
#   ./verify.sh --failed-only           show only deviations
#   ./verify.sh --family 03.13          one family
#   ./verify.sh --requirement 03.05.07  one requirement
#   ./verify.sh --host rl9-cui-01       one host
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/container.sh"
cd "$(dirname "${BASH_SOURCE[0]}")"

HOST_FILTER=""
ASSESS_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST_FILTER="$2"; shift 2 ;;
    *)      ASSESS_ARGS+=("$1"); shift ;;
  esac
done

# The arguments are pasted into a root shell on each target. They are flags
# and requirement IDs, so anything outside that alphabet is refused rather
# than quoted.
for a in ${ASSESS_ARGS[@]+"${ASSESS_ARGS[@]}"}; do
  [[ "$a" =~ ^[A-Za-z0-9._=-]+$ ]] || { echo "error: unsupported argument: $a" >&2; exit 2; }
done

. lib/inventory-env.sh || exit 1
[[ -f "$NIST_INVENTORY" ]] || {
  echo "error: no inventory at $NIST_INVENTORY." >&2
  echo "  existing host:  ./nist inventory add HOST --ip ADDRESS --user ADMIN --connection byo --key agent|~/.ssh/KEY \\" >&2
  echo "                    --host-key SHA256:...   (at its console: ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub)" >&2
  echo "                  ./nist vault    (its passwords, encrypted)" >&2
  if [[ -f inventory/kickstart.yml ]]; then
    echo "  the kickstart lab is in inventory/kickstart.yml: ./nist make apply / ./nist make verify" >&2
  else
    echo "  new lab VM:     ./nist make vm" >&2
  fi
  exit 1
}

. "$(dirname "${BASH_SOURCE[0]}")/lib/ssh-env.sh"
nist_seed_known_hosts

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p reports
rc=0

# Resolve hosts from the inventory rather than assuming a single target.
mapfile -t HOSTS < <(ansible-inventory --list 2>/dev/null \
  | python3 -c "
import json,sys
d=json.load(sys.stdin)
for h in d.get('cui_hosts',{}).get('hosts',[]):
    print(h)
")

[[ ${#HOSTS[@]} -gt 0 ]] || { echo "error: no hosts in group cui_hosts" >&2; exit 1; }

# A mistyped --host must not assess nothing and then report success.
if [[ -n "$HOST_FILTER" ]] && ! printf '%s\n' "${HOSTS[@]}" | grep -qxF -- "$HOST_FILTER"; then
  echo "error: $HOST_FILTER is not in group cui_hosts (${HOSTS[*]})" >&2
  exit 1
fi

# Reports are written inside the assessor's own 0700 directory, not /tmp,
# and removed before each run, so a run that dies cannot hand back the
# previous run's results under a new timestamp.
# Run a setup step quietly; on failure show ansible's own message and stop,
# rather than letting set -e end the run with no word of why.
quiet() {
  local out
  out=$("$@" 2>&1) && return 0
  echo "    setup failed: ${*:1:4}" >&2
  sed 's/^/    /' <<<"$out" | tail -20 >&2
  exit 1
}

REMOTE_JSON=/opt/nist-assess/assessment.json
REMOTE_HTML=/opt/nist-assess/assessment.html

for host in "${HOSTS[@]}"; do
  [[ -n "$HOST_FILTER" && "$host" != "$HOST_FILTER" ]] && continue

  echo "==> assessing $host"

  # Push the assessor and the policy it reads. Copying every time means the
  # host is always assessed against the current catalog, not a stale copy.
  quiet ansible "$host" -m file -a "path=/opt/nist-assess state=directory mode=0700" -b
  for f in audit/nist-assess audit/checks.yml \
           catalog/overlay-rocky9.yml catalog/requirements.json; do
    quiet ansible "$host" -m copy \
      -a "src=$f dest=/opt/nist-assess/$(basename "$f") mode=0700" -b
  done

  # PyYAML is the assessor's only dependency.
  ansible "$host" -m dnf -a "name=python3-pyyaml state=present" -b >/dev/null 2>&1 || true

  json="reports/${host}-${STAMP}.json"
  html="reports/${host}-${STAMP}.html"

  set +e
  ansible "$host" -m shell -b -a \
    "rm -f $REMOTE_JSON $REMOTE_HTML; \
     /opt/nist-assess/nist-assess \
       --checks   /opt/nist-assess/checks.yml \
       --overlay  /opt/nist-assess/overlay-rocky9.yml \
       --catalog  /opt/nist-assess/requirements.json \
       --json     $REMOTE_JSON \
       --html     $REMOTE_HTML \
       ${ASSESS_ARGS[*]:-}" 2>&1 | sed '1d;s/^/    /'
  host_rc=${PIPESTATUS[0]}
  set -e

  ansible "$host" -m fetch -b \
    -a "src=$REMOTE_JSON dest=$json flat=yes" >/dev/null 2>&1 || true
  ansible "$host" -m fetch -b \
    -a "src=$REMOTE_HTML dest=$html flat=yes" >/dev/null 2>&1 || true

  [[ -f "$json" ]] && echo "    results: $json"
  [[ -f "$html" ]] && echo "    report:  $html"
  [[ -f "$json" ]] || { echo "    no results came back from $host"; host_rc=1; }
  [[ $host_rc -ne 0 ]] && rc=1
done

echo
if [[ $rc -eq 0 ]]; then
  echo "All host-enforceable requirements satisfied on every host."
else
  echo "Deviations found. See the reports above, or re-run with --failed-only."
fi
exit $rc
