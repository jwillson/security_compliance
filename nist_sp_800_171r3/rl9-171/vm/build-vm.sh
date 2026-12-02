#!/usr/bin/env bash
#
# Build a kickstart-lab guest: the Rocky Linux 9 CUI reference VM, or the log
# collector. Installed exactly as a bare-metal machine is - from its own
# install ISO (install/iso.sh), booted as a plain CD-ROM - so the lab proves
# the media an operator puts on a BMC (TASKS C5). The install-time controls
# come with it (partition layout, FIPS, minimal package set); the role is
# applied afterwards by make apply.
#
#   ./build-vm.sh                 build the CUI reference VM
#   ./build-vm.sh --role log      build the log collector (03.03.05c)
#   ./build-vm.sh --name rl9-cui-02 --disk-gb 60
#   ./build-vm.sh --destroy       remove the VM and everything it left in libvirt
#
# It runs in the control-plane container, through the host's libvirt socket:
# the ISO goes into the lab's pool (vol-upload), the disk is a pool volume
# with a serial the kickstart names it by (/dev/disk/by-id/virtio-NAME), and
# the console is recorded by tools/console-record.sh - no sudo, no host file.
# The ISO carries the admin password's hash, so it is ejected and its volume
# deleted once the guest has installed.
#
# The install is watched, not waited on forever (DEFECTS 7.17): if the
# console prints nothing new for NIST_INSTALL_STALL_MIN minutes (default 20),
# or the installer halts itself (7.30), or the install passes
# NIST_INSTALL_TIMEOUT_MIN (default 120), the build stops with what the
# installer said (tools/install-log.sh) and leaves the VM up to inspect.
# NIST_ROCKY_MIRROR replaces the mirror. The lab network is created if
# missing (vm/lab-network.sh).
#
# Hosts are added to the kickstart lab's inventory, inventory/kickstart.yml,
# rather than replacing it, so a second VM does not evict the first.
# tools/inventory.py owns that file and points the CUI hosts at the
# collector once one exists.
#
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib/container.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
cd "$ROOT"
# The lab's network and pool, and on a shared hypervisor the prefix its
# guests carry (sc-rl9-cui-01): lib/lab-env.sh.
. "$ROOT/lib/lab-env.sh"
. "$ROOT/lib/known-hosts.sh"          # nist_wait_record_host_key, nist_forget_host

VM_NAME=""
VM_ROLE="cui"
# Install-time memory, not steady-state. A collector needs far less RAM than
# this to run, but the Rocky 9 installer does not: it unpacks a large initrd
# and the stage-2 squashfs into RAM before it writes anything. At virt-install's
# computed minimum (3072) the install hung at firmware with an idle CPU, zero
# disk writes and a silent serial console. 4096 is the value that installs.
# A collector is trimmed back to VM_RUNTIME_RAM_MB once the install is done.
VM_RAM_MB=4096
# Steady-state allocation for a collector, applied after the install. maxmem
# is left alone, so `virsh setmem` can raise it again.
VM_RUNTIME_RAM_MB=2048
VM_VCPUS=2
VM_DISK_GB=40
ADMIN_USER="cuiadmin"
VM_NETWORK=$LAB_NET
POOL=$LAB_POOL
SECRETS="$ROOT/.secrets"
# Every guest this builds is a kickstart-lab host: its inventory is that
# lab's own, whoever runs this - make or a person (DEFECTS 7.33).
export NIST_INVENTORY="${NIST_INVENTORY:-inventory/kickstart.yml}"
DESTROY=0
V=(virsh -c "$NIST_LIBVIRT_URI")

die() { echo "error: $*" >&2; exit 1; }
log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)     VM_NAME="$2"; shift 2 ;;
    --role)     VM_ROLE="$2"; shift 2 ;;
    --ram-mb)   VM_RAM_MB="$2"; shift 2 ;;
    --vcpus)    VM_VCPUS="$2"; shift 2 ;;
    --disk-gb)  VM_DISK_GB="$2"; shift 2 ;;
    --mirror)   export NIST_ROCKY_MIRROR="$2"; shift 2 ;;
    --destroy)  DESTROY=1; shift ;;
    -h|--help)  sed -n '2,33p' "$0"; exit 0 ;;
    *)          die "unknown argument: $1" ;;
  esac
done

case "$VM_ROLE" in
  cui) : "${VM_NAME:=${LAB_PREFIX}rl9-cui-01}" ;;
  log) : "${VM_NAME:=${LAB_PREFIX}rl9-log-01}" ;;
  *)   die "unknown role: $VM_ROLE (expected cui or log)" ;;
esac
[[ "$VM_NAME" =~ ^[a-z0-9][a-z0-9-]{0,19}$ ]] || die "'$VM_NAME' is not a guest name (letters, digits, hyphens; 20 at most - it is the disk's serial)"
lab_name_ok "$VM_NAME" || exit 1
ISO_VOL="$VM_NAME-install.iso"

if [[ $DESTROY -eq 1 ]]; then
  # Only a lab guest: a domain attached to the lab network, or one already
  # gone (its inventory entry and host key are still cleaned up). `--name`
  # took any libvirt domain - a typo, a personal VM - and removed it with all
  # its storage (issue #6).
  if "${V[@]}" dominfo "$VM_NAME" >/dev/null 2>&1 &&
     ! "${V[@]}" domiflist "$VM_NAME" 2>/dev/null | awk -v n="$VM_NETWORK" '$3==n {f=1} END {exit !f}'; then
    die "'$VM_NAME' is not attached to $VM_NETWORK, so it is not a lab guest; refusing to destroy it"
  fi
  log "destroying $VM_NAME"
  # Everything the guest has in libvirt (DEFECTS 7.18): the domain, its disk
  # and install ISO volumes, UEFI variables and TPM state; then its host key
  # and inventory entry. (libvirt's own per-domain log in /var/log/libvirt
  # stays with libvirt, rotated by it.)
  ip=$("$ROOT/tools/inventory.py" show 2>/dev/null | awk -v n="$VM_NAME" '$1==n {print $2}')
  "${V[@]}" destroy "$VM_NAME" >/dev/null 2>&1 || true
  "${V[@]}" undefine "$VM_NAME" --nvram --tpm --remove-all-storage >/dev/null 2>&1 \
    || "${V[@]}" undefine "$VM_NAME" --nvram --remove-all-storage >/dev/null 2>&1 || true
  "${V[@]}" vol-delete --pool "$POOL" "$VM_NAME.qcow2" >/dev/null 2>&1 || true
  "${V[@]}" vol-delete --pool "$POOL" "$ISO_VOL" >/dev/null 2>&1 || true
  [[ -n "$ip" ]] && nist_forget_host "$ip" "$SECRETS/known_hosts"
  "$ROOT/tools/inventory.py" remove "$VM_NAME" >/dev/null 2>&1 || true
  log "destroyed"
  exit 0
fi

# --- preflight ---------------------------------------------------------------
[[ -d "$SECRETS" ]] || die "missing $SECRETS (./nist make secrets)"
for f in admin_password_hash id_rsa id_rsa.pub; do
  [[ -f "$SECRETS/$f" ]] || die "missing $SECRETS/$f"
done
[[ -f iso/Rocky-9.9-x86_64-boot.iso ]] || die "boot ISO not found: iso/Rocky-9.9-x86_64-boot.iso (./nist make iso)"
# The lab network: nothing created it on a new host, so the build failed or
# hung there (DEFECTS 7.17). Only what is missing is done.
"$HERE/lab-network.sh" ensure
# The inventory takes this host before the install, not after it (DEFECTS 7.31).
"$ROOT/tools/inventory.py" check "$VM_NAME" || die "nothing installed: $NIST_INVENTORY is not this lab's - \
the kickstart lab's own is inventory/kickstart.yml, used unless NIST_INVENTORY names another"
"${V[@]}" dominfo "$VM_NAME" >/dev/null 2>&1 && die "domain $VM_NAME already exists - run './nist build-vm --name $VM_NAME --destroy' first"
lab_pool_ensure || exit 1
pool_path=$("${V[@]}" pool-dumpxml "$POOL" 2>/dev/null | sed -n 's:.*<path>\(.*\)</path>.*:\1:p' | head -1)
[[ -n "$pool_path" ]] || die "no storage pool '$POOL' in $NIST_LIBVIRT_URI"

# --- the install media: this guest's own ISO ----------------------------------
OUT="$ROOT/reports/runs/build-$VM_NAME-$(date -u +%Y%m%dT%H%M%SZ)"; mkdir -p "$OUT"
"$ROOT/install/iso.sh" "$VM_NAME" --disk "/dev/disk/by-id/virtio-$VM_NAME" --console ttyS0 \
  --user "$ADMIN_USER" --key "$SECRETS/id_rsa.pub" --hash-file "$SECRETS/admin_password_hash" \
  --out "$OUT/install.iso" || die "the install ISO was not built"
size=$(stat -c %s "$OUT/install.iso")
"${V[@]}" vol-delete --pool "$POOL" "$ISO_VOL" >/dev/null 2>&1 || true
"${V[@]}" vol-create-as "$POOL" "$ISO_VOL" "$size" --format raw >/dev/null \
  && "${V[@]}" vol-upload --pool "$POOL" "$ISO_VOL" "$OUT/install.iso" \
  || die "could not upload the install ISO into pool $POOL"
rm -f "$OUT/install.iso"
log "install ISO in pool $POOL as $ISO_VOL"

# --- install ---------------------------------------------------------------------
OSINFO=rhel9.0
virt-install --osinfo list 2>/dev/null | grep -qw rocky9 && OSINFO=rocky9
log "creating $VM_NAME: ${VM_VCPUS} vCPU, ${VM_RAM_MB} MB RAM, ${VM_DISK_GB} GB disk"
log "installing from ${NIST_ROCKY_MIRROR:-https://dl.rockylinux.org/pub/rocky/9} (unattended, expect 15-25 min)"
CONSOLE="$OUT/console.log"
STALL_MIN="${NIST_INSTALL_STALL_MIN:-20}"
LIMIT_MIN="${NIST_INSTALL_TIMEOUT_MIN:-120}"
# The install ISO is a CD-ROM on virtio-scsi, not virt-install's default SATA:
# qemu 10.2.1 (Ubuntu 1:10.2.1+ds-1ubuntu3.2) segfaulted in its SATA ATAPI
# emulation (ide_atapi_cmd_reply_end) on 3 of 7 builds, while the firmware
# read the ISO (DEFECTS 7.42; tools/test-cdrom-boot.sh). --xml addresses the
# CD-ROM by position - disk[2], after the --disk above - since virt-install's
# XPath does not select by attribute.
"$ROOT/tools/console-record.sh" "$VM_NAME" "$CONSOLE" $(( LIMIT_MIN * 60 + 600 )) 2> "$OUT/console-record.err" &
rec=$!
install_attempt() {
virt-install --connect "$NIST_LIBVIRT_URI" --name "$VM_NAME" \
  --memory "$VM_RAM_MB" --vcpus "$VM_VCPUS" --cpu host-passthrough --machine q35 \
  --boot "uefi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=yes,firmware.feature1.name=enrolled-keys,firmware.feature1.enabled=yes" \
  --tpm backend.type=emulator,backend.version=2.0,model=tpm-crb \
  --disk "pool=$POOL,size=$VM_DISK_GB,format=qcow2,bus=virtio,serial=$VM_NAME,cache=none,discard=unmap" \
  --cdrom "$pool_path/$ISO_VOL" \
  --controller type=scsi,model=virtio-scsi --xml './devices/disk[2]/target/@bus=scsi' \
  --network "network=$VM_NETWORK,model=virtio" --graphics none \
  --console pty,target_type=serial --os-variant "$OSINFO" \
  --noautoconsole --wait -1 >> "$OUT/virt-install.log" 2>&1 &
vi_pid=$!
}
install_attempt
log "watching the install: the console is recorded in $CONSOLE"
# The firmware's first boot (DEFECTS 7.42). Under Ubuntu 26.04's qemu 10.2.1
# a new guest with an emulated TPM often stalls in its firmware, printing
# nothing: a TPM command waits for qemu's main loop - the first one for the
# thread that carries it - and in a firmware's first seconds nothing else
# wakes that loop (qemu 10.2.2 has upstream's fix for such a missed wake-up;
# not tried here). A question put to qemu's monitor does wake it, and a
# boot takes two to four of them (tools/test-cdrom-boot.sh --kick: asked
# every 2 s, 8 of 8 new guests reached GRUB in 9 to 12 s where 8 of 8 left
# alone never did). So while the console has no BdsDxe - the firmware's boot
# manager - this asks libvirt for the guest's block statistics every two
# seconds, which changes nothing in the guest.
# Should 45 s pass without BdsDxe all the same, the guest is stopped, its
# definition removed with its firmware variables kept and its empty disk
# deleted, and virt-install runs again under the same name - libvirt reuses
# a variable store that exists. Nothing has been installed: each attempt is a
# fresh install. At most three.
attempt=1 fw_from=0 fw_start=$SECONDS woken=0
started=$SECONDS last_size=-1 last_change=$SECONDS why=""
while kill -0 "$vi_pid" 2>/dev/null; do
  sleep $(( fw_start ? 2 : 5 ))
  size=$(stat -c %s "$CONSOLE" 2>/dev/null || echo 0)
  if [[ "$size" != "$last_size" ]]; then last_size=$size; last_change=$SECONDS; fi
  if (( fw_start )); then
    if tail -c +$(( fw_from + 1 )) "$CONSOLE" 2>/dev/null | grep -aq 'BdsDxe'; then
      if (( woken )); then log "the firmware reached its boot manager within $(( SECONDS - fw_start )) s, after qemu was asked $woken time(s) (DEFECTS 7.42)"
      else log "the firmware reached its boot manager within $(( SECONDS - fw_start )) s"; fi
      fw_start=0
    elif (( SECONDS - fw_start > 45 )); then
      if (( attempt == 3 )); then why="the firmware did not reach its boot manager on 3 attempts (DEFECTS 7.42)"; break; fi
      attempt=$(( attempt + 1 ))
      log "the firmware hung on this guest's first boot (DEFECTS 7.42); again, on the variables it has now: attempt $attempt of 3"
      "${V[@]}" destroy "$VM_NAME" >/dev/null 2>&1; wait "$vi_pid" 2>/dev/null
      "${V[@]}" undefine "$VM_NAME" --keep-nvram >/dev/null 2>&1
      "${V[@]}" vol-delete --pool "$POOL" "$VM_NAME.qcow2" >/dev/null 2>&1
      fw_from=$(stat -c %s "$CONSOLE" 2>/dev/null || echo 0) fw_start=$SECONDS last_change=$SECONDS woken=0
      install_attempt
      continue
    elif "${V[@]}" domstats --block "$VM_NAME" >/dev/null 2>&1; then
      woken=$(( woken + 1 ))
    fi
  fi
  # The kickstart ends with `reboot`; an installer that halts or powers off
  # has given up, and qemu stays up with nothing more to say (DEFECTS 7.30).
  if grep -aqE 'reboot: (System halted|Power down)' "$CONSOLE" 2>/dev/null; then
    why="the installer halted itself after $(( (SECONDS - started) / 60 )) minutes, before installing: anaconda gave up"; break
  fi
  if (( SECONDS - last_change > STALL_MIN * 60 )); then
    why="the installer's console printed nothing for ${STALL_MIN} minutes"; break
  fi
  if (( SECONDS - started > LIMIT_MIN * 60 )); then
    why="the install has run for more than ${LIMIT_MIN} minutes"; break
  fi
done
if [[ -n "$why" ]]; then
  kill "$vi_pid" 2>/dev/null || true; kill "$rec" 2>/dev/null || true
  echo "error: $why. What the installer said (./nist install-log $VM_NAME):" >&2
  "$ROOT/tools/install-log.sh" "$CONSOLE" 2>&1 | sed 's/^/  /' >&2
  cat >&2 <<EOF
If an error above names the kickstart, a disk or a package, that is the
cause. Otherwise run sudo ./nist diagnose: it tests each layer between a
guest and the mirror and names the one that fails.
The VM is left running to inspect:  ./nist lab-console $VM_NAME
Remove it afterwards:               ./nist build-vm --name $VM_NAME --destroy
EOF
  exit 1
fi
wait "$vi_pid" || { cat "$OUT/virt-install.log" >&2; kill "$rec" 2>/dev/null; die "virt-install failed (its log: $OUT/virt-install.log)"; }
# virt-install reports any stop of the guest as the end of the install. A
# guest the firmware reset before it booted the ISO stops too, a minute in,
# with nothing installed; that was taken for an install and the build then
# waited five minutes for an address that could not come (DEFECTS 7.42).
# The installer names itself on the console; without it, nothing ran.
if ! grep -aqi anaconda "$CONSOLE" 2>/dev/null; then
  kill "$rec" 2>/dev/null || true
  echo "error: the guest stopped after $(( (SECONDS - started) / 60 )) minutes and the installer never started:" >&2
  echo "its console shows no anaconda. The console's last lines:" >&2
  "$ROOT/tools/install-log.sh" "$CONSOLE" 2>&1 | tail -8 | sed 's/^/  /' >&2
  cat >&2 <<EOF
The firmware did not boot the install ISO. qemu's side is in
/var/log/libvirt/qemu/$VM_NAME.log (root only). Remove the guest and build
again:  ./nist build-vm --name $VM_NAME --destroy
EOF
  exit 1
fi
log "install finished; waiting for the VM to boot"

# virt-install restarts the guest after its install; start it if it did not.
for _ in $(seq 1 30); do
  state="$("${V[@]}" domstate "$VM_NAME" 2>/dev/null || echo unknown)"
  [[ "$state" == "running" ]] && break
  "${V[@]}" start "$VM_NAME" >/dev/null 2>&1 || true
  sleep 5
done
# The install media holds the admin password's hash: out, and gone. (The awk
# here, as everywhere a virsh listing is read under pipefail, reads to the end:
# one that exited at its match left virsh writing into a closed pipe, and its
# SIGPIPE ended this script without a word, the guest installed but never
# registered.)
cd_dev=$("${V[@]}" domblklist "$VM_NAME" --details 2>/dev/null | awk '$2=="cdrom" && !f {print $3; f=1}')
[[ -n "$cd_dev" ]] && "${V[@]}" change-media "$VM_NAME" "$cd_dev" --eject --live --config >/dev/null 2>&1 || true
"${V[@]}" vol-delete --pool "$POOL" "$ISO_VOL" >/dev/null 2>&1 && log "install ISO ejected and deleted"

log "resolving guest address"
IP=""
for _ in $(seq 1 60); do
  IP="$("${V[@]}" domifaddr "$VM_NAME" --source lease 2>/dev/null | awk '/ipv4/ && !f {split($4,a,"/"); print a[1]; f=1}')"
  [[ -n "$IP" ]] && break
  sleep 5
done
[[ -n "$IP" ]] || die "could not determine the guest IP (./nist lab-console $VM_NAME)"
log "guest is at $IP"

# Its host key's fingerprint, read as an operator reads it: at the console's
# login prompt, which the kickstart makes show it (DEFECTS 7.56), in the
# console this build records. The network gives no key that is not this one.
log "reading its host key's fingerprint at the console's login prompt"
FP=""
for _ in $(seq 1 120); do
  FP=$(nist_console_fingerprint "$CONSOLE")
  [[ -n "$FP" ]] && break
  sleep 5
done
[[ -n "$FP" ]] || die "the console showed no host key fingerprint in 10 minutes ($CONSOLE; ./nist lab-console $VM_NAME)"
log "host key (RSA) $FP"

# --- register in the Ansible inventory ---------------------------------------
"$ROOT/tools/inventory.py" add "$VM_NAME" --ip "$IP" --user "$ADMIN_USER" --role "$VM_ROLE" --host-key "$FP"
log "inventory now:"
"$ROOT/tools/inventory.py" show

# A freshly installed guest has a new host key. DHCP hands addresses out
# again, so an entry recorded for this address belongs to a guest that no
# longer exists: forget it, then record this guest's key - the one of the
# fingerprint above - once its sshd answers (DEFECTS 7.24).
touch "$SECRETS/known_hosts"; chmod 600 "$SECRETS/known_hosts"
nist_forget_host "$IP" "$SECRETS/known_hosts"
log "waiting for SSH"
nist_wait_record_host_key "$IP" "$SECRETS/known_hosts" "$FP" 60 \
  || { kill "$rec" 2>/dev/null; die "$IP: no host key of fingerprint $FP recorded (above)"; }
ssh_up=0
for _ in $(seq 1 60); do
  if ssh -i "$SECRETS/id_rsa" -o StrictHostKeyChecking=yes \
         -o UserKnownHostsFile="$SECRETS/known_hosts" -o ConnectTimeout=5 \
         -o BatchMode=yes "$ADMIN_USER@$IP" true 2>/dev/null; then
    log "SSH is up"; ssh_up=1
    break
  fi
  sleep 5
done
kill "$rec" 2>/dev/null || true
(( ssh_up )) || die "no SSH to $ADMIN_USER@$IP after 5 minutes (./nist lab-console $VM_NAME)"

# The forwarding advice only applies when there is no collector yet.
if [[ "$VM_ROLE" == "log" ]]; then
  NEXT_HINT="
  This host receives forwarded audit records. ./nist make pki && ./nist make apply
  configures both halves: every CUI host forwards, and this one listens.
  Then 03.03.05c is verified rather than reported MANUAL:

             ./nist make verify
"
elif "$ROOT/tools/inventory.py" show 2>/dev/null | grep -q ' log '; then
  NEXT_HINT=""
else
  NEXT_HINT="
  A single CUI host cannot exercise audit-record forwarding (03.03.05c):
  there is nowhere to forward to, so the assessor reports it MANUAL.
  ./nist make all builds the collector next; built by hand, close it with:

             ./nist make vm-log && ./nist make pki && ./nist make apply
"
fi

# Give back the memory the installer needed and the guest does not.
if [[ "$VM_ROLE" == "log" && "$VM_RUNTIME_RAM_MB" -lt "$VM_RAM_MB" ]]; then
  log "trimming $VM_NAME to ${VM_RUNTIME_RAM_MB} MB (the installer needed ${VM_RAM_MB})"
  "${V[@]}" setmem "$VM_NAME" "${VM_RUNTIME_RAM_MB}M" --config --live >/dev/null 2>&1 \
    || log "could not trim memory; leaving at ${VM_RAM_MB} MB"
fi

cat <<DONE

  VM:        $VM_NAME  (role: $VM_ROLE)
  Address:   $IP
  User:      $ADMIN_USER  (password in .secrets/admin_password)
  Inventory: $NIST_INVENTORY
  SSH:       ./nist lab-ssh $VM_NAME      (both factors, as apply does)
  Console:   ./nist lab-console $VM_NAME  (when SSH cannot reach it)
  Install:   $OUT (its console, recorded)

  Once hardened, 03.05.03 requires publickey AND password; ./nist lab-ssh
  supplies both, a plain \`ssh\` only the key.

  Next:      ./nist make apply   apply the 800-171r3 overlay
             ./nist make verify  assess the host against all 97 requirements
$NEXT_HINT
DONE
