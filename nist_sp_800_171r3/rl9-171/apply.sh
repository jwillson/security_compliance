#!/usr/bin/env bash
#
# Apply the NIST SP 800-171r3 overlay to the inventory.
#
#   ./apply.sh                      apply everything
#   ./apply.sh --tags 03.03         one family
#   ./apply.sh --tags 03.05.07      one requirement
#   ./apply.sh --check --diff       report drift without changing anything
#   ./apply.sh --limit rl9-cui-01   one host
#   ./apply.sh --reboot             apply, reboot the hosts that then report
#                                   "Reboot required: True" (a new kernel,
#                                   FIPS, audit rules), and apply again - what
#                                   `make all` does, so it ends settled
#                                   rather than with the kernel check failing
#
# NIST_INVENTORY picks the inventory (default inventory/hosts.yml): one per
# lab, see lib/inventory-env.sh. Its secrets come from its vault,
# inventory/NAME.vault.yml (tools/vault.sh); the vault password is asked for
# once. It runs in the control-plane container, entering it by itself.
#
# Any additional arguments are passed through to ansible-playbook.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/container.sh"
cd "$(dirname "${BASH_SOURCE[0]}")"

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

# The collections the role needs are in the image, at requirements.yml's pins.
. "$(dirname "${BASH_SOURCE[0]}")/lib/ssh-env.sh"
nist_seed_known_hosts

reboot=0 args=()
for a in "$@"; do if [[ "$a" == --reboot ]]; then reboot=1; else args+=("$a"); fi; done
log=$(mktemp); trap 'rm -f "$log"' EXIT
play() {
  echo "==> applying overlay $(awk '/^  version:/ {gsub(/"/,"",$2); print $2; exit}' catalog/overlay-rocky9.yml)"
  set +e; ansible-playbook site.yml ${args[@]+"${args[@]}"} 2>&1 | tee "$log"; rc=${PIPESTATUS[0]}; set -e
}
play
if (( reboot && rc == 0 )); then
  owed=$(awk '/^ok: \[/ {h=$2; gsub(/[][]/, "", h)} /Reboot required: True/ {print h}' "$log" | sort -u | paste -sd, -)
  if [[ -n "$owed" ]]; then
    echo "==> rebooting $owed, which reported a reboot owed, then applying again"
    ansible "$owed" -b -m ansible.builtin.reboot -a "reboot_timeout=900" </dev/null
    play
  fi
fi

# Nothing is recorded again here. The role removes every host key but RSA
# (03.05.04), and RSA is the key recorded before the run (lib/known-hosts.sh),
# so the host is the same one afterwards. This used to forget the host's key
# after every run and take whatever answered next, unchecked (DEFECTS 7.56).
exit $rc
