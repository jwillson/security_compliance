# NIST SP 800-171r3 → Rocky Linux 9

A repeatable toolchain that extracts the security requirements from NIST
SP 800-171r3, maps the ones a Linux host can enforce onto Rocky Linux 9,
applies them, and then independently verifies that they are actually in place.

```
  PDF ──extract──▶ catalog ──overlay──▶ Ansible role ──apply──▶ hardened host
                      │                                              │
                      └──────────────▶ checks ──assess───────────────┘
                                                     │
                                          JSON + HTML + POA&M
```

Four artifacts, each with one job:

| Artifact | Purpose |
|---|---|
| `catalog/requirements.json` | All 130 requirements parsed from the PDF (97 active, 33 withdrawn) |
| `catalog/overlay-rocky9.yml` | What Rocky 9 can enforce for each, and what it cannot |
| `roles/` | `nist_800_171/` applies the overlay to every CUI host; `nist_log_collector/` adds the receiving half of 03.03.05c on a log host |
| `audit/` | An assessor that verifies the host, written independently of the role |

> **A report with nothing failed is not compliance, and not authorization.**
> Of the 97 requirements, 28 have no host control at all and 32 more are only
> partly a host's to enforce, so on about 60 of them a clean host proves
> little. The tool measures host configuration, read from effective state, on
> each host it is pointed at. *Compliant* means all 97 satisfied with
> evidence, a System Security Plan and a POA&M; *authorized* means a person
> with the authority accepted the residual risk. The tool produces evidence
> for part of the first and drafts of the other two. It does neither.

Day-to-day procedure — building, applying, assessing, and getting back in when
a control locks you out — is in [docs/RUNBOOK.md](docs/RUNBOOK.md). The labs
that prove the tool, and the scripts that build and probe them, are in
[docs/LAB.md](docs/LAB.md). This README is the design: what the tool does and
why.

---

## Quick start

```bash
./nist make all        # host check → catalog → secrets → ISO → CUI VM + collector → PKI → apply → verify
```

**`./nist` is the one command you run on the host.** The workstation needs
bash and podman or docker, and nothing of this project: `./nist COMMAND`
runs the toolkit inside its control-plane container - a pinned Ubuntu 26.04
image with the Ansible, the libvirt client and the ISO tools this project
uses (`container/Containerfile`). `./nist help` lists the commands (`apply`,
`verify`, `inventory`, `vault`, `iso`, `lab-ssh`, ...); `./nist make TARGET`
runs any make target; `./nist bash` is a shell inside it. It runs as you, on
the host network, with the repository, `~/.ssh`, your SSH agent and the BYO
lab directory available where they are.

For the lab, the host also needs the hypervisor - KVM, libvirt, qemu, swtpm,
UEFI firmware, dnsmasq - and 8 GiB of memory free. The tool drives libvirt
through its socket, as you, without sudo: `./nist make host-check` asks libvirt
what is missing and names the packages, and the lab network is created if
missing. The lab, getting into a hardened guest, and removing everything
again (`./nist make teardown`) are [docs/LAB.md](docs/LAB.md), *On any host*.

Or step by step:

```bash
./nist make catalog    # parse the PDF into a machine-readable catalog
./nist make validate   # confirm catalog, overlay and checks agree
./nist make secrets    # generate the automation key and credentials
./nist make iso        # download and checksum the Rocky 9 boot ISO
./nist make vm         # unattended install of the hardened reference VM
./nist make vm-log     # log collector, so record forwarding can be verified
./nist make pki        # lab CA + a certificate per host, for TLS forwarding
./nist make apply      # apply the overlay via Ansible
./nist make verify     # assess all 97 requirements, write JSON + HTML
make report     # open the newest HTML report
```

---

## How the requirements were divided

800-171r3 has **97 active requirements**. Most published "800-171 hardening
scripts" quietly cover only the technical subset and report 100%. This overlay
classifies every requirement explicitly, and the assessor reports the
organizational ones as `NOT_APPLICABLE(host)` rather than `PASS`:

| Disposition | Count | Meaning |
|---|---|---|
| **technical** | 36 | The host enforces it. A failing check is a real finding. `./nist make validate` refuses a technical entry that carries a `residual`. |
| **partial** | 33 | The host enforces part of it; `residual` names what the organization still owes, and the assessor reports it as partial even when every check passes. |
| **organizational** | 28 | Policy, process, personnel, physical. No host setting satisfies it. |

Assessment result for a host on which every check passes, such as the
kickstart-built reference lab:

```
 36 satisfied            (technical requirements fully enforced and verified)
 33 partially satisfied  (host controls verified; organizational evidence still required)
  0 not satisfied
 28 organizational       (no host control exists; policy/process/physical)
 ----------------------------------------
 97 requirements assessed, 354 checks run, 0 failed
```

That is the CUI host, with Wazuh standalone as the reference lab runs it
(TASKS W1). The collector reads 35 / 34 / 0 / 28: it forwards
nowhere, so `sc-08-forward-encrypted` reports MANUAL there and 03.13.08
counts as partial - the single-node case, reported as such.

03.14.02 (Malicious Code Protection) is partial: fapolicyd blocks untrusted
code as it is executed, but statement c.1 also asks for real-time scanning of
files as they are downloaded or opened - an endpoint product or the
organization's mail and web gateways - which no host setting here provides.
Signature scanning (ClamAV) is an opt-in from EPEL, scoped to ClamAV's
packages, and on these FIPS hosts it needs ClamAV 1.5 or later, which EPEL 9
does not yet ship; until it does, the role refuses the opt-in and says why
(DEFECTS 7.43).

A requirement marked `partial` can never report `PASS`, only `MANUAL` — every
host-side check passed, but organizational evidence is still required. That is
deliberate: a green report must never imply the system is authorized.

The full breakdown, including the residual obligation for each partial
requirement, is generated onto the host at
`/etc/nist-800-171/organizational-requirements.md`.

---

## Why verification is separate from remediation

The assessor (`audit/nist-assess` + `audit/checks.yml`) never reads the role's
variables or task files, and never trusts Ansible's own `changed=0`. It
inspects **effective** system state, preferring the runtime view over the file
the role wrote:

| Checked via | Instead of |
|---|---|
| `sshd -T` | reading `sshd_config` |
| `sysctl -n` | reading `/etc/sysctl.d/` |
| `auditctl -l` | reading `/etc/audit/rules.d/` |
| `systemctl is-enabled` | reading unit files |
| `firewall-cmd --list-services` | reading firewalld XML |

So a setting that was written but never took effect — a typo'd sysctl, a rule
rejected by the kernel, a service that failed to start — is caught.

346 checks cover the 69 enforceable requirements (a run counts 351: a few
checks serve two requirements). Each declares exactly one
assertion (`expect_output`, `expect_match`, `expect_int`, …) and reports the
expected value alongside what was actually observed.

A command that could not look is never read as a clean result. A check that
passes on the absence of something (`expect_empty`, `expect_no_match`) also
needs an exit status it declares normal (`ok_rc`, default `[0]`), so `sshd -T`
refusing a broken config or `dnf` unable to reach its repositories reports
`ERROR`, not `PASS`; a tool that is not installed is `ERROR` whatever its
output. The assessor refuses to run unprivileged or off the RHEL 9 family unless told
`--allow-unsupported`, and then marks the report. `./nist make test` covers these
rules, and `./nist make catalog-check` proves the catalog still reproduces from the
PDF.

```
FAIL  03.13.11  Cryptographic Protection
        FAIL   sc-11-fips-proc: kernel crypto subsystem reports FIPS mode active
               expected: output == '1'
               observed: 0
```

### Policy values live in one place

Organization-defined parameters (ODPs) — lockout thresholds, password
composition, retention periods, timeouts — are defined once in the `odp:` block
of `catalog/overlay-rocky9.yml`. The role applies them and the checks assert
against them via `{odp.name}` substitution, so the two can never drift. Change
the lockout threshold there and both sides follow.

The publication leaves 62 more parameters, across 49 requirements, to the organization that no host
setting can satisfy: review frequencies, notification periods, named
authorities, policy statements. Those live in the same file, under
`odp_organizational:`, keyed to the requirement that asks for them. Nothing
reads them to configure anything and no check asserts them — they are rendered
into `/etc/nist-800-171/organizational-requirements.md` so that each residual
obligation carries the organization's decision instead of a blank, and so the
SSP has one place to cite.

The distinction is the point. `lockout_attempts: 3` is evidence, because the
assessor observes it on every run. "Report suspected incidents within 1 hour"
is a commitment, and nothing on the host can demonstrate it was kept. Both
still have to be written down somewhere.

Both blocks ship with defaults drawn from common DoD CUI practice, each
reviewed and accepted for the lab by its owner (`docs/ODP-REVIEW.md`).
**They are not your organization's values.** `./nist make validate` will not tell you whether
they are right — only that nothing references a parameter that does not exist.

---

## Usage

```bash
./nist apply                       # apply everything
./nist apply --tags 03.03          # one family
./nist apply --tags 03.05.07       # one requirement
./nist apply --check --diff        # report drift, change nothing

./nist verify                      # assess every host
./nist verify --failed-only        # only deviations
./nist verify --family 03.13       # one family
./nist verify --requirement 03.05.07
```

Every task carries its requirement ID as a tag, so `--tags 03.05.07` applies
exactly the tasks implementing Password Management and nothing else.

### Applying to an existing host

The role is not VM-specific, and neither the VM targets nor `.secrets/` are
prerequisites. Point the inventory at any Rocky 9 host reachable over SSH
with sudo, and put its secrets in the inventory's vault - asked for without
echo, encrypted with ansible-vault, never exported or typed on a command line:

```bash
# at the host's console, not over the network: its RSA host key's fingerprint
ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub
./nist inventory add HOST --ip ADDRESS --user ADMIN --connection byo --key ~/.ssh/id_rsa \
    --host-key SHA256:...    # that fingerprint
./nist vault                 # admin password, GRUB password, LUKS passphrase
./nist apply --check --diff        # dry run; completes on a host never applied
./nist apply && ./nist verify        # each asks for the vault password once
```

The vault, `inventory/hosts.vault.yml`, holds the admin account's password
(sudo, and the SSH password factor, which Ansible answers itself), the GRUB
superuser's (03.10.07) and the LUKS passphrase (03.08.09). Leave the
passphrase empty and, on a host with room for the CUI volumes, 03.08.09 and
03.13.08 are skipped and reported; neither aborts the run. For automation,
`NIST_VAULT_PASSWORD_FILE` names a file or a password-manager script that
prints the vault password. The lab build supplies its own from `.secrets/`
(`./nist make secrets`).

**What a retrofit reports.** Proven against a stock Rocky 9.8 GenericCloud
guest (UEFI, one root partition, no LVM, FIPS off, no firewalld) driven from
an Ubuntu workstation with no `.secrets/`: the dry run completes on the
never-applied host, the apply completes with one reboot, and the assessment
reports **34 satisfied, 30 partial, 5 not satisfied, 28 organizational** —
351 checks, 9 failed — against 36 / 33 / 0 / 28 for a host on which every
check passes. The same on Rocky 9.9, the image the mirror serves now
(2026-11-17, on a second Ubuntu host): 34 / 30 / 5 / 28, 9 of 354 checks
failed.
Every failure is an install-time limit the role records rather than hides:

| Requirement | Check | Why a retrofit cannot satisfy it |
|---|---|---|
| 03.04.06 | `cm-06-mount-options`, `cm-06-tmp-separate` | `/home`, `/tmp`, `/var/tmp`, `/var/log`, `/var/log/audit` are not separate filesystems; the role writes `unretrofittable-mounts` naming them |
| 03.01.18, 03.08.03, 03.08.09, 03.13.08 | the LUKS checks (`ac-18-luks-root-or-data`, `mp-03-luks-present`, `mp-09-luks-cipher`, `mp-09-luks-tpm-bound`, `sc-08-luks-cipher`, `sc-08-luks-encrypted`) | the encrypted CUI and backup volumes need free space in `vg_sys`; this host has no volume group |

A second stock guest given what the first lacks — a volume group with free
space, a TPM 2.0, and a second interactive account (`byo-rl9-02`) — reports
**35 / 33 / 1 / 28**: the LUKS volumes are created and their keys sealed to
the TPM, and only the separate filesystems remain.

FIPS (03.13.11) is *not* on that list: it retrofits with one reboot. A host
with an LVM root and 3 GB free passes the LUKS checks too, given
`NIST_LUKS_PASSPHRASE`. The apply after the reboot records the kernel the
security updates installed and changes two or three things only a boot
settles; `./nist apply --check` after it reports `changed=0` on every lab host,
which is what makes the dry run a drift detector.

```yaml
# inventory/hosts.yml
cui_hosts:
  hosts:
    server-01:
      ansible_host: 10.0.0.10
      ansible_user: admin
      ansible_become: true
```

Install-time controls the role cannot retrofit (separate filesystems such as
`/var/log/audit`) are reported as deviations rather than silently skipped.
FIPS mode is not one of them: the role enables it and asks for the reboot.

The example inventory documents the connection consequences in full — they are
the same ones listed below, and each looks like a broken tool the first time.

---

## The reference VM

`vm/build-vm.sh` performs an unattended kickstart install establishing what
cannot be applied afterwards:

- **Separate filesystems** for `/home`, `/tmp`, `/var`, `/var/log`,
  `/var/log/audit`, `/var/tmp`, each with `nodev`/`nosuid`/`noexec` as
  appropriate (03.04.06). A full `/var` cannot starve audit logging.
- **FIPS mode from first boot** (03.13.11) via `fips-mode-setup` in `%post`.
- **Minimal package set** — no GUI, no legacy network services (03.04.06).
- **Locked root account**; access via a named admin account and sudo (03.01.06).
- **UEFI + vTPM 2.0**, so LUKS keys can be sealed to platform state (03.13.10).

The VM runs on an isolated libvirt network (`nist-lab`, `virbr17`) rather than
the shared `default` bridge, which keeps lab traffic separated (03.13.01). On
a hypervisor that carries other people's guests, a namespace in `lab.conf`
puts the lab under names of its own, and its tools touch nothing else
(docs/LAB.md, *A shared hypervisor*).

```bash
./nist build-vm                      # build the CUI host (15-25 min, unattended)
./nist build-vm --role log           # build the collector
./nist build-vm --name rl9-cui-02 --disk-gb 60
./nist build-vm --destroy            # remove the CUI VM and its disk
./nist build-vm --role log --destroy # remove the collector
./nist make destroy                          # both
```

`--destroy` resolves the name from `--role`, so the plain form leaves a
collector running.

The kickstart is validated with the real `pykickstart` parser (in a Rocky 9
container) before any VM is created, because a syntax error otherwise costs a
full install cycle to discover.

### The log collector

One host cannot demonstrate audit-record forwarding. 03.03.05c asks for
records to be correlated *across repositories*, and on a single VM there is no
second repository — the role writes the forwarding rule, nothing receives it,
and the assessor reports MANUAL because nothing was observed.

```bash
./nist make vm-log        # or ./nist build-vm --role log
./nist apply         # the CUI hosts now forward; the collector now receives
```

The collector is a CUI host too — it stores other systems' audit records — so
the same overlay hardens it, and `roles/nist_log_collector` adds only the
receiving half: rsyslog on 6514/tcp under TLS with mutual x509
authentication (03.13.08), one directory per sending host (named by the address the record came from,
not the hostname it claims) at mode 0700, and
rotation at the same `audit_retention_days` the records had at origin.
`tools/inventory.py` owns the lab inventories - `inventory/kickstart.yml`
for the kickstart lab (`make`), `inventory/hosts.yml` for the BYO lab - and
points the forwarders at the collector; adding or removing a log host
rewires them.

Every host needs `ca.crt` and its own `HOST.crt`/`HOST.key` in
`NIST_PKI_DIR` (default `.secrets/pki`), where `HOST` is its inventory name:
`./nist make pki` mints a lab authority for the inventory; a real deployment drops
its own PKI's files there. A forwarder without a certificate forwards
nothing, records `tls-certificate-missing`, and is reported by the assessor;
nothing falls back to plaintext. `nist_log_tls: false` is the explicit
opt-out (514 plain), and `sc-08-forward-encrypted` reports it.

Proven on both labs: the forwarder logs "TLS Connection initiated", both ends
hold the established 6514 socket, auditd records land in the collector's
per-host directory, and the checks below pass on the side where each is
meaningful. Proven too against a receiver this toolkit did not build —
syslog-ng in a container, with a peer name no lab host has
(the foreign-receiver proof, (retired 2026-10-07; at commit 1195ace, DEFECTS 7.36)): the records arrive legible, a client
without a certificate is refused, and a forwarder told to expect another name
sends nothing. A production SIEM, with a certificate the lab did not mint, is
the deployer's to prove the same way. To forward to one, set
`nist_log_collector: HOST:PORT` and `nist_log_collector_name` to the name its
certificate carries, and put its CA in `NIST_PKI_DIR` as `ca.crt`.

Two checks then assert the path rather than the configuration:

| Check | Asserts |
|---|---|
| `au-05-forward-established` | rsyslog holds a live TCP connection to the collector. It queues to disk when the collector is unreachable, so a host can look configured and be forwarding nothing. |
| `au-05-audit-trail-forwarded` | auditd's syslog plugin is running, so the audit trail itself is forwarded, not only syslog. |
| `au-05-collector-receiving` | The collector holds auditd records from a host other than itself. |

Both degrade to MANUAL on a single-node lab rather than failing it: no
collector configured is the one-VM case, not a deviation.

---

## Things the hardened baseline changes about how you connect

These are consequences of controls working, not workarounds. They are listed
because each one looks like a broken tool the first time you hit it.

**Ed25519 keys stop working.** The FIPS crypto policy (03.13.11) excludes
`ssh-ed25519` from `PubkeyAcceptedAlgorithms`, so such a key is rejected at
preauth with `signature algorithm ssh-ed25519 not in PubkeyAcceptedAlgorithms`.
The toolchain generates **RSA-3072**. Bring your own key only if it is RSA
≥3072 or ECDSA P-256/384.

**Key-only automation stops working.** 03.05.03 sets
`AuthenticationMethods publickey,password`, so one factor is not enough.
Ansible answers the password factor itself, from the host's
`ansible_password` (the vault, or the lab's `.secrets/`), handing it to ssh
through shared memory - the automation authenticates with two factors like
any operator, rather than the control being switched off for it. Set `nist_mfa_enforce_pubkey: false` only if
your operators have not enrolled keys.

**Host key checking cannot be disabled.** OpenSSH refuses to send a password to
an unverified host (`Password authentication is disabled to avoid
man-in-the-middle attacks`), so `host_key_checking = False` would break
authentication rather than relax it. `known_hosts` is seeded before connecting.

**A host's key is the one whose fingerprint you gave.** `inventory add`
takes `--host-key`, the fingerprint of the host's RSA host key, read at its
console - `ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub` - where no network
can forge it; a host installed from this project's kickstart or ISO shows it
at the console's login prompt. The tools record a key only when its
fingerprint is that one, and connect to nothing whose key they could not
check: they used to take whatever answered at the address first, so the
first apply could hand the admin password, then the LUKS passphrase and the
GRUB password, to whatever answered there (DEFECTS 7.56). RSA, because it is
the one host key the role keeps: 03.05.04 removes the DSA, ECDSA and ed25519
keys, which the FIPS policy cannot load. So the key recorded before the
first apply is still the host's after it, and an unexpected key change is
an error for `apply` and `verify` alike.

**Idle SSH sessions are closed at 15 minutes** (03.01.11, the
`session_timeout_seconds` ODP), whether or not they sit at a prompt. A
session with no traffic at all is closed by sshd's `ChannelTimeout` (OpenSSH
9.2 or later); a terminal session with no *input* is stopped by logind
(`StopIdleSessionSec`) even while it prints — a `tail -f` nobody is typing
into is idle. A single Ansible task silent for longer than that would be cut
off too, which is why long-running tasks in the role run asynchronously.
The automation account is exempt from password expiry instead of being
locked out by it; see the RUNBOOK, *Rotating the automation account's
password*.

**Ping stops working.** The firewall default zone target is `DROP` (03.13.06),
so ICMP echo is dropped. The host is still reachable on its permitted services.

**`last`, `lastlog` and `w` require root.** `wtmp`, `btmp` and `lastlog` are
audit information under 03.03.08a and are mode 0600.

**`Defaults requiretty` is deliberately NOT set.** It blocks configuration
management without adding protection beyond `use_pty`, which the role does set.

---

## Evidence the verifier actually verifies

A checker that only agrees with its own remediator is worthless. This one was
tested by deliberately breaking three controls on a passing host:

| Regression introduced | Result |
|---|---|
| `minlen` 14 → 6 in `pwquality.conf` | **caught** — `ia-07-minlen`, expected ≥14, observed 6 |
| `setenforce 0` | **caught** — `ac-02-selinux-enforcing`, expected Enforcing, observed Permissive |
| `PermitRootLogin yes` drop-in added | **correctly reported as still compliant** |

The third is worth explaining. The role's config is `00-nist-800-171.conf`;
sshd honours the *first* occurrence of a keyword and reads the drop-in
directory in sorted order, so a later file cannot weaken the baseline.
`sshd -T` confirmed `permitrootlogin no` remained in effect. The check reported
the host's true state — which is the point of reading effective state rather
than config files.

The role is also idempotent: once a host has been applied and rebooted and
applied again, `./nist apply --check` reports `changed=0` (every host of the
release run), so the dry run is a meaningful drift detector rather than
permanent noise.

---

## Layout

```
rl9-171/
├── NIST.SP.800-171r3.pdf        the publication; `./nist make catalog` reads it
├── catalog/
│   ├── requirements.json        parsed from the PDF (generated)
│   └── overlay-rocky9.yml       the mapping + ODP values  ← edit policy here
│                                 (`odp:` enforced, `odp_organizational:` not)
├── extract/
│   └── extract_requirements.py  PDF → JSON
├── inventory/
│   └── hosts.yml.example        copy to hosts.yml to target your own host
├── docs/
│   ├── RUNBOOK.md               operator procedure: build, apply, verify, recover
│   ├── LAB.md                   the two labs, and every script that builds or probes them
│   ├── ODP-REVIEW.md            the owner's decision on every ODP value
│   └── DEFECTS.md               closed phases: what was proven, and the defects found
├── roles/
│   ├── nist_800_171/            the overlay
│   │   ├── tasks/               one file per family, per-requirement tags
│   │   ├── templates/           auditd rules, sshd, banner, helper scripts
│   │   └── defaults/main.yml    implementation detail (not policy)
│   └── nist_log_collector/      the receiving half of 03.03.05c
├── audit/
│   ├── nist-assess              the assessor
│   └── checks.yml               346 check definitions
├── tests/                       unit tests for the assessor and validate.py
├── install/                     how Rocky 9 gets onto a machine, lab guest or bare metal
│   ├── kickstart/rl9-cui.ks.j2  install-time controls
│   ├── render-kickstart.sh      the one renderer: host name, the disk it may wipe, the admin
│   └── iso.sh                   a bare-metal install ISO, kickstart inside (BMC virtual media)
├── vm/                          the lab
│   ├── build-vm.sh              unattended kickstart VM build (the reference lab)
│   ├── byo-guest.sh             stock GenericCloud guest: the "host you already have" lab
│   ├── byo-lab-init.sh          the BYO lab directory: its secrets, its vault, env.sh
│   ├── host-check.sh            can this host run the lab, and what to install
│   ├── lab-network.sh           the lab network: created if missing, removed when unused
│   ├── lab-teardown.sh          ./nist make teardown: both labs and all they left
│   └── nist-lab-network.xml     isolated lab network
├── tools/
│   ├── validate.py              catalog ↔ overlay ↔ checks consistency
│   ├── inventory.py             owns the lab inventories across VMs
│   ├── lab-pki.sh               lab CA + per-host certificates for TLS forwarding
│   ├── probe.sh, probes/        evidence probes and self-cleaning experiments run on hosts
│   ├── harden-cycle.sh          one recorded apply/reboot/apply/verify cycle on a host
│   ├── release-run.sh           the release gate: a whole lab from clean, every host cycled
│   ├── rehearse-*.py, *.sh      recovery and behaviour rehearsals (GRUB, PCR 7, the plans)
│   ├── console.py               the guest's serial console, scripted
│   ├── lab-ssh.sh, lab-console.sh  into a hardened guest: SSH with both factors, or its console
│   ├── lab-residue.sh, lab-from-scratch.sh  what the labs left; both rebuilt from nothing
│   └── secret-scan.sh           gitleaks over the whole history (also in CI)
├── lib/                         inventory-env.sh picks the lab; ssh-env.sh adds the MFA factor; dnsq.py asks a DNS server;
│                                 lab-env.sh names the lab in libvirt (a namespace, on a shared hypervisor)
├── site.yml                     two plays: cui_hosts, then log_hosts
├── apply.sh  verify.sh  Makefile
└── reports/                     assessment output (generated)
```

---

## What gets installed on the host

The role leaves working artifacts behind, not just settings:

| Path | Purpose |
|---|---|
| `/etc/nist-800-171/system-security-plan.md` | SSP, regenerated from live state after every assessment (03.15.02); the owner's sections, in `ssp.d/`, are spliced in and kept |
| `/etc/nist-800-171/ssp.d/` | The SSP sections only the owner can write; see RUNBOOK, *Writing the SSP and working the POA&M* |
| `/etc/nist-800-171/poam.csv` | The POA&M register: every failed requirement and every partial one's residual, merged at each assessment; the owner's columns are carried forward and resolved items closed with a date, never deleted (03.12.02) |
| `/etc/nist-800-171/organizational-requirements.md` | What the host cannot enforce |
| `/etc/nist-800-171/component-inventory.json` | Component inventory (03.04.10) |
| `/usr/local/sbin/nist-assess` | On-host assessment (03.12.01) |
| `/usr/local/sbin/nist-generate-poam` | Merges the newest assessment into `poam.csv` (03.12.02) |
| `/usr/local/sbin/nist-offboard-user` | One-action offboarding (03.09.02) |
| `/usr/local/sbin/nist-sanitize-media` | Media sanitization (03.08.03) |
| `/usr/local/sbin/nist-privilege-report` | Privilege review evidence (03.01.05c) |
| `/etc/nist-800-171/authorized-ports.d/` | Per-role declaration of authorized listening ports; the port checks read it |
| `/etc/nist-800-171/log-forwarding-status` | Whether records are forwarded, or local-only (03.03.05c) |
| `/etc/nist-800-171/log-collector-status` | On a collector: port, record directory, retention |
| `/var/log/nist-800-171/` | Assessment, scan and review output |

Seven systemd timers provide the continuous monitoring strategy (03.12.03):
integrity check, audit review, vulnerability scan, assessment, inventory
refresh, malware scan, and security errata (`dnf-automatic`).

---

## Supported platforms

| | Proven | Expected to work, not run |
|---|---|---|
| **Target** | Rocky Linux 9.9, x86_64, UEFI with Secure Boot, OpenSSH 9.9 — a kickstart install and stock GenericCloud images (9.8 through release 1.0.1; a guest takes its packages from the mirror's `9/`, which became 9.9 - DEFECTS 7.47) | Other Rocky Linux 9 minors. **Not RHEL 9** yet: `site.yml` refuses it, since the role and checks name Rocky's GPG key, release file, repository IDs and EFI path (ODP-REVIEW I3) |
| **Control workstation and lab host** | Ubuntu 26.04 (both labs; and on a second machine, shared with another lab's guests, in a namespace, 2026-11-17 on Rocky 9.9: the reference lab 36/33/0/28 and 35/34/0/28, 0 of 354 failed, `./nist test-wazuh` 7/7, and the BYO release run - docs/LAB.md, *A shared hypervisor*); Rocky Linux 9 (the kickstart lab from nothing: `./nist make all`, 0 of 351 checks failed, natively 2026-10-06 and container-only 2026-10-12; the full reference lab - the CUI host, its collector, Wazuh standalone on both - 2026-10-13: rl9-cui-01 36/33/0/28 and rl9-log-01 35/34/0/28, 0 of 354 failed; `./nist test-wazuh` 5/5, the EICAR file quarantined in 2 s); ubuntu-24.04 in CI for everything that needs no host | Fedora and other Linux with the tools below (`./nist make host-check` names what is missing) |

**OpenSSH before 9.2** — the 8.7p1 of early Rocky 9 minors — has no
`ChannelTimeout`. The role then warns, leaves the idle-session settings out,
and records the gap; 03.01.11 and 03.13.09 report it. That path is not
exercised on a lab host: the role applies security errata, which bring any
host that can reach its repositories to 9.9.

Control workstation: podman or docker - the tool runs in its own image.
For the labs, the host's hypervisor too: KVM, libvirt, qemu, swtpm, UEFI
firmware with Secure Boot, dnsmasq; `./nist make host-check` asks libvirt for each
and names the packages. Target: reachable over SSH, with sudo.

---

## Known limitations

- **Retrofit hosts** cannot get what only an installer creates: a host
  without separate `/tmp`, `/var/tmp`, `/var/log`, `/var/log/audit` and
  `/home` fails 03.04.06, and one without a volume group with 3 GB free
  cannot have the LUKS volumes (03.01.18, 03.08.03, 03.08.09, 03.13.08). The
  role records both.
- **A TPM 2.0 with Secure Boot enforced keeps the LUKS keys off the disk.**
  The keys are sealed to PCR 7, the Secure Boot state; with Secure Boot off
  that seal would open for any boot medium, so the role does not make it.
  Without a TPM, or with Secure Boot off, the key file stays so the host can
  boot, and the assessment reports it. With both, a firmware or Secure Boot
  change stops the TPM releasing the keys; the boot waits for the
  passphrase, and the RUNBOOK's recovery restores Secure Boot and, if
  needed, reseals (rehearsed).
- **Forwarding is proven to lab receivers**: this toolkit's collector and
  syslog-ng, both with lab certificates. Your SIEM is yours to prove.
- **03.14.02 is partial.** Real-time scanning of downloaded and opened files
  is the organization's (an endpoint product or its gateways); ClamAV is an
  opt-in from EPEL that a FIPS host can take only at 1.5 or later.
- **The organizational requirements are the owner's.** The tool lists them
  (`organizational-requirements.md`, the POA&M register) and drafts the SSP
  around them; it cannot satisfy them.

---

## Caveats

- `catalog/requirements.json` is derived from the published PDF. The PDF remains
  authoritative; re-run `./nist make catalog` if you substitute a different revision.
- The overlay's ODP values are defensible defaults drawn from the DoD CUI
  baseline and the SSG RHEL 9 CUI profile. **They are not your organization's
  values** — review the `odp:` and `odp_organizational:` blocks before use.
- `NIST.SP.800-171r3.pdf` is a work of the U.S. Government, not subject to
  copyright in the United States, and is included so the catalog can be
  reproduced from it. Everything else is under the repository's
  Apache-2.0 licence.
- `fapolicyd` enforces deny-by-default execution. On a host with unprofiled
  workloads this can block applications; set `nist_fapolicyd_permissive: true`
  to log instead while profiling.
- Passing every check means the host-enforceable controls are in place. It does
  **not** mean the system is compliant or authorized — 28 requirements are
  purely organizational and 32 more are partial, each with its residual
  obligation named in `organizational-requirements.md`.
