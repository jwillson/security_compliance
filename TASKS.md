# Tasks

The live checklist for `nist_sp_800_171r3/rl9-171/`. Only open work is here.

Phases 1–5 are closed. Their evidence, and the defects found earning it, are
`nist_sp_800_171r3/rl9-171/docs/DEFECTS.md`, cited by the same numbers
(1b.4, 2b.8, 3.2, 4.4). The ODP decisions are `docs/ODP-REVIEW.md`; operator
procedure is `docs/RUNBOOK.md`.

---

## Where the tool stands

As of 2026-10-02, release 1.0.1.

**Consistent** — `make validate`: 97 active requirements (33 withdrawn), 346
checks defined and referenced, 32 machine ODPs each asserted by a check, 62
organizational across 49 requirements. Disposition **37 technical, 32
partial, 28 organizational**. `make catalog-check`: the catalog still
reproduces byte for byte from the PDF.

**Tested** — `make test`: 95 unit tests for the assessor, the validator and
the POA&M register, the shipped checks among them run against the values a
defective host shows; the host-side code also under Python 3.9 in CI.
The assessor never reads a command that could not run as a clean result
(6b.1); every check reads effective state.

**Proven against running hosts** — the 1.0.1 release run: both labs from a
clean state (kickstart VMs reinstalled, BYO guests rebuilt from the stock
image) cycled at `6c609be`, assessed at `733ec8d` (a check corrected; nothing
that hardens a host changed): dry run on the never-applied host, apply,
reboot, apply, dry run at `changed=0`, verify.

| Lab | Result |
| --- | --- |
| Kickstart, built on the laptop (`inventory/kickstart.yml`) | `rl9-cui-01` **36/33/0/28**, `rl9-log-01` **35/34/0/28** — 351 checks run, **0 failed** on both |
| BYO retrofit (`inventory/hosts.yml`) | `byo-rl9-01`, `byo-log-01` **34/30/5/28** — 9 checks failed, all five requirements the documented retrofit limits (no volume group, no separate `/tmp`; DEFECTS 2.2) |
| BYO with a volume group, a TPM and two accounts | `byo-rl9-02` **35/33/1/28** — 2 checks failed, both 03.04.06 (no separate `/tmp`) |

Since then on Rocky 9.9, which the mirror serves now and the lab is on
(DEFECTS 7.47): both labs built from nothing on a second Ubuntu host,
2026-11-17, with the same dispositions - 354 checks run, the reference
hosts 0 failed, the BYO hosts 9, 9 and 2 (DEFECTS 7.45-7.53) - and again
there on 2026-11-30, every host's key now checked against the fingerprint
its inventory holds, the bare-metal rehearsal 0 failed too (DEFECTS
7.56-7.58).

Proven by behaviour, not configuration: an idle SSH session closed at the
ODP limit (`tools/ssh-idle-test.sh`); GRUB demanding its password to edit an
entry (`tools/rehearse-grub-edit.py`); the TPM refusing after a PCR 7 change,
the stale binding reported, resealed, and the next boot unlocking alone
(`tools/rehearse-pcr7-recovery.py`); audit records received legible by
syslog-ng, a certificate-less client refused and a wrong peer name sending
nothing (`tools/prove-foreign-receiver.sh`, 6.2a); every lockout recovery in
the RUNBOOK (DEFECTS Phase 3). The proof scripts named here are retired
and rerun from commit 1195ace (DEFECTS 7.36). The history behind these numbers — and the defects each
run found — is `docs/DEFECTS.md`.

What is open is below. Every release blocker is closed; going public is the
owner's step in the repository settings. After it: forwarding to a
deployer's own SIEM (6.2b) and a cross-host review report (6.2c), and the
owner's authoring (6.3, 6.4).

---

## Release 1.0.1 — the review after 1.0.0

**Done 2026-10-02** - every issue closed, the release run green on both
labs (the status above), `v1.0.1` tagged; going public is the owner's step
(*Going public*, below). A cloud review on 2026-09-26 filed issues
#3-#15 and pushed fixes for #3-#7 to `claude/dazzling-archimedes-kus9kd`
(two commits, no PR). Verified against `main` on 2026-10-01, every claim read
in the code and the worst proven on a lab host: most hold, and 1.0.0 carries
false PASSes on technical requirements and two lockout paths — R1 was not
met after all. The owner's decisions are `docs/ODP-REVIEW.md` I1-I4.

*The branch is a source, not a merge* (deleted 2026-10-02 at the owner's
request, its useful parts taken; DEFECTS.md, Phase 7). Taken, each re-proven here: the bind
fix (#3 — `tools/probes/bind-script-experiment.sh` on `byo-rl9-02`: main's
script prints `bound` and exits 0 after a failed bind, the branch's exits 1;
first bind and re-run work), the POA&M hardening and its tests (#5), the
`byo-*` lab-guest guards (#6). Not taken as they stand: the Secure Boot
refusal stops the play (I1 says keep going); the authored-plans guard refuses
every host (`ls` fails on a clean host and ansible's minimal callback prints
"non-zero return code", so the result is never empty); `harden-cycle
--snapshot` would refuse kickstart guests; `site.yml` admits RHEL the role
does not support (I3); the workstation guard covers only the first play; its
TASKS.md says the repository went public, which it has not.

**P1 — lockout, data loss, or a false PASS on a `technical` requirement**
- [x] #3 a failed TPM bind reported success, then the key was deleted.
- [x] #4 sealing with Secure Boot off (I1: refuse, keep going, report);
      `mp-09-luks-tpm-bound` widened to partitions and disks, PCR 7 in the
      sha256 bank, no pass on a host with no LUKS device.
- [x] #9 03.01.11: `ClientAliveInterval 0` passes three checks; `TMOUT=0`
      can pass (a file grep, not effective state); an idle session that
      produces output is never ended, and the overlay says it is.
- [x] #12 aging cuts the automation account off on day 60 (I2: exempt, and
      a rotation runbook); the inactivity check passes 99999.
- [x] #10 a full disk from the unbounded forwarding queue drops the host to
      single-user (`SINGLE`); the collector files by the sender-claimed
      hostname; `au-05-collector-receiving` matches a forged line.
- [x] #8 no pre-flight keeps the boot entries `--unrestricted` before the
      GRUB password goes on.
- [x] #11 the LUKS passphrase written to unencrypted disk and only unlinked;
      the key-on-disk check ignores `/etc/cryptsetup-keys.d`.
- [x] #6 lab tools act on any libvirt domain (`destroy` deletes its disks).

**P2 — checks that cannot fail, and correctness**
- [x] #13 a refused assessment looks like a successful service run; the SSP
      skips ERROR; six checks cannot fail (`ac-12-sshd-crypto-policy`,
      `ir-02-journald-retention`, `mp-02-umask-profile`,
      `pe-07-single-user-auth`, the MAC deny lists, the repository prefix
      match).
- [x] #5 the POA&M register: an Excel re-save erases every ID; a scoped
      assessment merged by hand closes what it never examined.
- [x] #12 the last-change loop swallows `chage` failures; `--skip-tags
      03.01.01` breaks `ia.yml`.
- [x] #7 a workstation guard on both plays; the documents say Rocky (I3).

- [x] #11, the rest: LUKS passphrase rotation (`luksChangeKey`, a RUNBOOK
      procedure, per-host passphrases). Boot behaviour when the TPM refuses
      is decided: the boot waits for the passphrase, no `nofail`
      (ODP-REVIEW I4).

**P3 — CI, tooling, documents**
- [x] #14 CI's syntax check runs on an empty inventory (the example does
      not parse — R6 claimed more than it did); unpinned installs; code that
      parses only on Python 3.12. ("apply.sh exits silently" is wrong; the
      misleading message is `verify.sh`'s.)
- [x] #15 SECURITY.md's only channel does not exist while private — add a
      fallback; LAB.md's six hand-made lab files get a script or a template;
      the CHANGELOG's "every host passed" means the release gate.

Done so far (DEFECTS.md, Phase 7): 7.1 (#3), 7.2 (#4), 7.3 (#9), 7.4 (#12), 7.5 (#10), 7.6 (#8), 7.7 (#11), 7.8 (#6). P1 is complete. Then 7.9 (log rotation, found on the way) 7.10 and 7.11 (#13), 7.12 (#5), 7.13 (#7), 7.14 (#11, rotation). P2 is complete. 7.15 (#14), 7.16 (#15): P3 is complete.

*Done when:* each fix is check-first where a check is involved (the check
fails on the defect first), the release run passes on both labs at the fixed
commit, and `docs/DEFECTS.md` records each issue with its proof — then 1.0.1
is tagged and the repository can go public. *Met 2026-10-02:* cycled at
`6c609be`, where the run found one more defect - `si-08-logrotate-clean`
failed every freshly built host (DEFECTS 7.9, corrected) - and assessed at
`733ec8d` with `release-run.sh --reverify`, since nothing that hardens a host
changed.

---

## Release 1.0 — what a public release needs

Goal set 2026-09-25: a public release. The repository stays private until
every blocker below is closed. The bar follows from what the tool is: a
compliance assessor that reports a false PASS is worse than none, because it
is believed.

**Blockers**

- [x] **R1 No known false PASS.** *Met 2026-09-26:* 6b.2–6b.6 fixed and
      proven, 6b.5 by the owner's choice (TPM), each with its check changed
      first so it failed on the defect (DEFECTS.md Phase 6b).
- [x] **R2 No data loss in what the tool generates.** *Met 2026-09-26* (6.6):
      the SSP and the POA&M keep what the owner writes, proven by rehearsal.
- [x] **R3 A full lab cycle green on the release commit.** *Met 2026-09-26
      at `8c332c5`:* `tools/release-run.sh byo --rebuild` and
      `tools/release-run.sh kickstart`, every host from a clean state, every
      host PASS (the table above; CHANGELOG, *Proven at this release*). The
      two attempts before it stopped on 6b.11-6b.14, fixed and proven by this
      run (DEFECTS.md, Phase 6b). The tag is on the documentation commit
      after it; `git diff --stat 8c332c5 v1.0.0` shows documentation only.
- [x] **R4 The READMEs say only what that run proved.** *Done 2026-09-26:*
      both READMEs quote R3's numbers and nothing earlier; the 6.5 caveat
      opens the tool's README and the top-level one; *Supported platforms*
      says what was run (Rocky 9.8, OpenSSH 9.9) apart from what is expected
      (other minors, RHEL, OpenSSH before 9.2); *Known limitations* carries
      the retrofit, TPM, forwarding, ClamAV and organizational limits; the
      NIST publication's public-domain status sits beside the licence.
- [x] **R5 `SECURITY.md`.** *Written 2026-09-26:* private reporting through
      GitHub's private vulnerability reporting, a false PASS in scope, a 7-day
      acknowledgement target (confirmed by the owner 2026-09-26).
- [x] **R6 CI.** *Done 2026-09-26* (`.github/workflows/ci.yml`): validate,
      the 56 unit tests, catalog-check, the playbook's syntax check and a parse
      of every script, on every push and pull request; actions pinned to SHAs.
      The first run passed, and showed the catalog reproduces with the
      runner's poppler 24.02 as with the laptop's 26.01.
- [x] **R7 Versioned.** *The owner chose 1.0.0 on 2026-09-26.* `CHANGELOG.md`
      dated, "Proven at this release" filled from R3, and `v1.0.0` tagged on
      the documentation commit after `8c332c5`, with the secret scan run on
      it first.
- [x] **R8 History scanned with a real secret scanner.** *Done 2026-09-26:*
      `tools/secret-scan.sh` runs gitleaks 8.30.1 (the binary verified against
      a SHA-256 pinned in the script) over every commit on every branch: **no
      leaks**. Shown to work first: in a throwaway repository it found a
      private key and an AWS key committed and then deleted. It now runs in
      CI on every push, so the history stays clean. *At release:* run it once
      more on the release commit.

- [x] **R9 `CONTRIBUTING.md`.** *Written 2026-09-26:* the acceptance rules
      (a finding is a lead until a host confirms it; fix the check first; prove
      it on a host; script everything; docs in the repo), the rules the code
      keeps, and what never goes in the repository.

**Going public** — the owner's, in the repository settings, once 1.0.1 is
tagged (agreed 2026-09-26, held for 1.0.1 on 2026-10-01): make the repository public; enable private
vulnerability reporting, which GitHub offers only on public repositories and
`SECURITY.md` sends reporters to; protect `main` so a pull request must pass
the `ci` workflow before it merges.

**Not blockers** — ship as documented limitations:
6.2b (needs each deployer's SIEM; 6.2a proved the path to a third-party
receiver in the lab) and 6.3 / 6.4, which are the owner's documents for their
own system, not the tool's.

Redistribution: `NIST.SP.800-171r3.pdf` is a work of the U.S. Government and
not subject to copyright in the United States; the README should say so next
to the Apache-2.0 notice that covers everything else.

---

## How work arrives, and how it is accepted

The project is developed by its owner with two Claude Code sessions: a cloud
session that reviews code and opens pull requests, and a local session on the
owner's KVM workstation that proves them on the lab. Both commit under the
owner's identity. The rules that keep that honest:

- **A finding is a lead until a host confirms it.** Every item below was
  reported by the cloud review and then reproduced on the BYO guests before
  it was written here; the evidence line in each is what the host showed.
- **Fix the check first.** A defect where the check agreed with the broken
  role is fixed by making the check FAIL on the current guests, then fixing
  the role until it passes. A check that cannot fail proves nothing.
- **A PR is merged only after a lab run.** For an assessor change, main's
  assessor and the PR's are run back to back against the same host state
  and compared check by check (6b.1: 0 of 334 differed). For a role change,
  apply → reboot → apply → verify, and `--check` at `changed=0`.
- **Closed items move to `docs/DEFECTS.md`** with their evidence, so the
  record of what was wrong stays citable after it is fixed.

---

## Defects in the role and its checks — closed

6b.2–6b.10 are fixed and proven on both labs, with the GRUB-edit and PCR 7
recovery rehearsals passed; the record is `docs/DEFECTS.md`, Phase 6b. They
were found by the cloud review of 2026-09-25 and by cycling the labs.

---

## Open — audit-record forwarding

6.2a is closed (docs/DEFECTS.md, Phase 6): forwarding is proven to syslog-ng,
a receiver the toolkit did not build, with a peer name no lab host has.

- [ ] **6.2b Point forwarding at the real SIEM.** **Blocked: needs the SIEM.**
      What 6.2a cannot close is a certificate we did not mint. Set
      `nist_log_collector: HOST:PORT` and `nist_log_collector_name` to the
      name the SIEM's certificate carries, and put its CA in `NIST_PKI_DIR` as
      `ca.crt` alongside a certificate the SIEM will accept for each host.
      Confirm `au-05-forward-established` still passes, and that the SIEM
      parses the records rather than merely accepting the connection.

- [ ] **6.2c A cross-host review report on the collector.** *After 1.0.*
      *Decided 2026-09-26, instead of a lab SIEM VM:* a SIEM would satisfy
      nothing the tool does not already cover. The host part of 03.03.05
      (correlation across repositories, statement c) is the collector, proven
      on both labs and, by 6.2a, to a third-party receiver. What remains of
      03.03.05a/b and 03.06.02 is a person reviewing and reporting, which is
      why they are `partial` and read MANUAL with or without a SIEM. A SIEM VM
      would also be another CUI host to harden and prove, and 4-8 GB the lab
      does not have.
      What would help that person: each host's daily `nist-audit-review`
      summarises its own records only. Give the collector the same for the
      whole enclave, from `/var/log/remote/<host>/audispd.log` — per host and
      in total: failed authentications, privileged commands, changes to
      accounts, audit rules and time, and any host that has stopped sending
      (no record within a threshold) — at the review frequency ODP, into
      `/var/log/nist-800-171/`. The records arrive as syslog lines, not as
      `audit.log`, so `aureport` cannot read them as they are; the parsing is
      part of the work.
      *Done when:* on both labs the report names every forwarder, counts
      events generated for the test on the right host, and flags a
      forwarder stopped for the test; a check asserts the timer, not the
      report's contents; 03.03.05 still reports MANUAL. The RUNBOOK says who
      reads it, and the SSP section on 03.03.05 can cite it.

---

## Open — bare-metal hosts

The goal: an operator hardens their own bare-metal hosts. The lab is the
proving ground. Owner decisions, 2026-10-06: new installs first; a spare
machine (UEFI, no TPM, BMC virtual media, DHCP to the internet) for proof;
hardened at first boot once the plain ISO path is proven; without a TPM the
CUI volumes ask for the passphrase at every boot (ODP-REVIEW I5).

- [ ] **B1 Probe the spare machine.** `tools/probes/hardware.sh` (committed):
      firmware mode, Secure Boot, TPM, board and BIOS, disks by id. If it runs
      Linux now: `./nist ssh USER@HOST bash -s < tools/probes/hardware.sh`
      (no root needed). Its disk
      id is the `--disk` of B2.
- [ ] **B2 A bare-metal install ISO.** `install/iso.sh`, the kickstart
      from `install/render-kickstart.sh`, built in the control-plane image.
      Rehearsed in the lab end to end (DEFECTS 7.35); **open:** installed on
      the spare machine through its BMC, then apply and verify.
- [x] **B3 Passphrase unlock without a TPM (I5).** Done and rehearsed
      (DEFECTS 7.35); on the spare machine with B2.
## Open — malicious code detection with Wazuh (03.14.02)

03.14.02 is partial (DEFECTS 7.43): fapolicyd covers files as they are
executed, and statement c.1 also asks for real-time scanning as files are
downloaded or opened; EPEL's ClamAV cannot verify its signatures under FIPS.
Owner decision, 2026-10-12: try Wazuh, standalone on each CUI host - the
manager package, no agent - so no Wazuh crypto crosses the network (its agent
channel uses the OpenSSL it bundles, 3.5.1, not Rocky's validated module,
which crypto_types forbids).

- [x] **W1 The trial.** `roles/nist_wazuh` (opt-in, `nist_wazuh_enabled`, off
      by default; site.yml's third play), `./nist test-wazuh HOST COLLECTOR`,
      `./nist probe wazuh HOST`. On rl9-cui-01, 2026-10-13, Wazuh 4.14.8:
      - the supply chain holds: a repository for wazuh-manager alone, its key
        pinned (`0DCF CA55 ... 2911 1145`), declared in authorized-repos.d and
        authorized-signers.d - every repository and signer check passes; the
        RPM installs under FIPS (RSA/SHA256);
      - the EICAR file written to a home directory is quarantined, root-only,
        2 s later (real-time file monitoring, a SHA-256 list, an active
        response trusted in fapolicyd by size and hash); the alert and the
        quarantine record reach the collector over 03.03.05c's TLS; the
        longest alert the rule can raise (5.4 KB) arrives whole, under
        rsyslog's 8 KB message;
      - no fapolicyd or SELinux denial; about 570 MB resident, 350 of them the
        API's Python workers, which nothing uses;
      - found and fixed on the way: the manager will not start without its
        agent listener (bound to loopback); imfile in inotify mode read
        alerts.json once and never again (polling); a failed apply lost the
        rsyslog restart (force_handlers);
      - wazuh-remoted (127.0.0.1:1514) and the API (127.0.0.1:55000) listen on
        loopback, which `cm-06-no-listening-extras` (03.04.06) counted as
        findings. Owner decision, 2026-10-13: a loopback-aware check. A
        fragment line `PORT loopback` authorizes the port on 127.0.0.1 and
        ::1 only - the same port on any other address is still a finding -
        and the firewall check, the network allowlist and the task that
        closes undeclared ports read plain `PORT` lines alone, so a loopback
        declaration never opens anything (99 unit tests). rl9-cui-01 with
        Wazuh: 36/33/0/28, 0 of 352 failed;
      - **open:** the modules' indexer connector retries, at start, an indexer
        that does not exist (warnings, then quiet). Detection is only as good
        as the hash list: exact SHA-256 matches of known samples, which a
        deployment must feed and keep current (03.14.02b);
      - the reference lab opts in (tools/inventory.py), and 03.14.02 has two
        checks for it, MANUAL where Wazuh is absent. *Proven* 2026-10-13 by
        `./nist make destroy && ./nist make all && ./nist test-wazuh
        rl9-cui-01 rl9-log-01`: both hosts with Wazuh, 0 of 354 failed
        (36/33/0/28 and 35/34/0/28); EICAR quarantined in 2 s, the alert on
        the collector, 5/5; the collector at 2 GB with 692 MB available.

## Open — a shared hypervisor

Owner decision, 2026-11-17: run the lab on the owner's server, which also
carries another lab's guests. Its operator's conditions - everything of ours
named `sc-`, a NAT network and a storage pool of our own, libvirt's
`default` network and pool untouched, nothing changed on the host - are what
a lab namespace gives (`lab.conf`; `lib/lab-env.sh`; docs/LAB.md, *A shared
hypervisor*). Scope, agreed the same day: the reference lab, then the
firmware hang of DEFECTS 7.42 measured there, then the BYO lab. All three
ran there that day, on Rocky 9.9, which the lab is on since (DEFECTS 7.47);
what they found is DEFECTS 7.45-7.53 and the end of 7.42. What is left:

- [x] **S1 The lab in a namespace** (DEFECTS 7.45): both labs built,
      assessed and torn down on the server in the namespace `sc`, and what
      is not the lab's there the same before and after.
      **Open, and deferred by the owner (2026-11-18: the server gives a
      working lab; 2026-11-24: after the laptop's next boot, S4):** the
      laptop's lab rebuilt with no namespace, on 9.9 -
      `./nist make destroy && ./nist make all` there. The unit tests and
      the read-only tools say a host without `lab.conf` is as it was; no
      build has. It is also the first build with 7.53's host-key
      functions; rebuilding the BYO guests after it (`./nist release-run
      byo`) is what clears the comment lines the laptop's
      `~/.ssh/known_hosts` holds for their three addresses, 2 410 of them.
      It is the first there with 7.56 too: the laptop's guests were added
      before the inventory held fingerprints, so until they are rebuilt
      every apply and verify notes their keys as recorded unchecked.
- [x] **S2 The firmware hang (7.42) on a third host.** Measured, and its
      cause found: qemu 10.2.1's main loop is asleep while a TPM command
      waits for it, and a question to qemu wakes it. `vm/build-vm.sh` asks
      one every two seconds while a new guest's firmware boots.
      **Open:** (a) Ubuntu 26.04 has no qemu with upstream's fix, which is
      in 10.2.2: not in its updates, its proposed or its backports, for
      `qemu` or `qemu-hwe` (2026-11-18; DEFECTS 7.42). The owner reported
      the hang to Ubuntu on 2026-11-23:
      https://bugs.launchpad.net/ubuntu/+source/qemu/+bug/2175639. That
      report is where to watch for an upload with the fix. When the
      hosts' qemu carries the fix, `./nist test-cdrom-boot scsi 8` with no
      `--kick` says whether the asking can go. (b) That those upstream
      commits are this hang is a reading of them, not a test: it takes a
      qemu that has them. (c) `vm/byo-guest.sh --tpm` does not ask: its
      guest boots a disk, and the one built on the server came up in 40 s;
      its first boot has not been counted.
- [x] **S3 The BYO lab there.** `./nist byo-lab-init`, then `./nist
      release-run byo` at `6d2e083`: PASS, the three guests as at 1.0.1
      (34/30/5/28 twice, 35/33/1/28), 354 checks (DEFECTS 7.49, 7.50).
- [ ] **S4 The laptop's libvirt, back to the package's** (DEFECTS 7.54,
      7.55). Owner decision, 2026-11-24: put `qemu.conf` back and clear
      what earlier work left in the laptop's libvirt. Done that day, on
      disk: `sudo dpkg -V` of the libvirt packages prints nothing. Not in
      effect yet: libvirtd was not restarted, and the reboot that restarts
      it waits for the owner (2026-11-24: not now). Until then the running
      daemon runs swtpm as `tss`, and the override naming `tss` stays
      (`sudo vm/host-swtpm.sh check`: "ok for now").
      **Open, after the laptop's next boot:** `sudo vm/host-swtpm.sh fix`,
      which then removes the override; `sudo dpkg -V` again; `virsh
      nwfilter-list`, 24 where there were none; and S1's rebuild, which
      makes the lab's guests anew under the packaged configuration. Not
      tried: what a guest's TPM state written as `tss` does under `swtpm`.
- [ ] **S5 The mirror's 9.9 boot ISO downloads as a mix of two builds.**
      Rocky published a second build of the 9.9 boot ISO (20261118.0; the
      first is 20261112.0), and the mirror's `CHECKSUM` now gives the
      second's sum for `Rocky-9.9-x86_64-boot.iso`. On 2026-11-23 that
      name, downloaded to the laptop the way `make iso` does it, came as a
      mix: the first build's bytes at some offsets, not at others, and the
      SHA-256 of neither. `make iso` rejects and removes such a file, so a
      host with no ISO cannot build while the mirror serves this. The
      laptop and the server each hold the first build - the one the
      reference lab was proven with, still in `CHECKSUM` under its dated
      name - so their builds are not affected, and no lab has been built
      from the second. Open: whether the mirror settles (`make iso` on a
      host with no ISO says), and if it does not, fetching the build under
      the dated name `CHECKSUM` lists with the same sum. Not tried: a
      download under a dated name.

## Open — RHEL 9

Owner decision, 2026-11-24: RHEL 9 is next - RHEL 9 only - proven first in
the BYO lab on the owner's server; the owner has a Red Hat developer account.
Until a RHEL host has passed, `site.yml` goes on refusing RHEL and the
documents go on saying Rocky Linux 9 (ODP-REVIEW I3). What names Rocky today,
by I3 and a search of the tree: the signing key and its fingerprint
(03.17.03), `/etc/rocky-release` in the software inventory and the SSP, the
SCAP content file, the time servers, the repository IDs and the EFI path. A
RHEL host also takes its packages through a subscription, which a Rocky host
does not have.

- [ ] **H1 The owner's part.** From the Red Hat account, into the BYO lab
      directory on the server and never into the repository: the RHEL 9 KVM
      guest image, whose download needs the login, with the checksum its
      page shows; and an activation key with its organization ID.
- [ ] **H2 A RHEL 9 guest in the BYO lab.** `vm/byo-guest.sh` builds from an
      image the operator supplies as it does from Rocky's, and registers
      the guest at first boot with the activation key from the lab
      directory - by `subscription-manager` itself, since cloud-init's
      `rh_subscription` spells its keys differently from one version to
      the next, and RHEL 9.5's refuses an organization ID that is not a
      number (Red Hat's RHEL-81169).
- [ ] **H3 What trips.** `./nist apply --check --diff`, `./nist apply` and
      `./nist verify` on that guest, with the guard lifted for it. Each
      Rocky name above becomes a value chosen by the host's distribution
      and read from the host where it can be - the key's fingerprint from
      the key file RHEL ships, not from memory - and each difference in
      the counts from the Rocky guest beside it is explained or fixed.
- [ ] **H4 Supported.** The RHEL guest in `./nist release-run byo`; then
      `site.yml`, the README's target, I3 and the changelog say RHEL 9,
      for what that run proved: a host brought to the tool, not a
      kickstart install.
- [ ] **H5 The kickstart install on RHEL 9.** Its ISO needs the login too,
      and its kickstart the registration. After H4.

## Open — container only

Owner decision, 2026-10-07: the tool runs only in the control-plane container;
host-bound tools are retired. On the host: podman or docker, and for the lab
KVM, libvirt, qemu, swtpm, UEFI firmware and dnsmasq - nothing else. Each step
is proven by fresh runs.

- [x] **C1 Retire the one-off proofs.** The rehearsals and probes of closed
      defects, `vm/siem-container.sh` (only the retired foreign-receiver proof
      used it) and `vm/byo-snapshot.sh` (the release run rebuilds from the
      stock image instead of reverting - fresh installs only). They stay in
      git history; DEFECTS records the last commit that held them.
- [x] **C2 Every workstation entry point enters the container itself**
      (`lib/container.sh`); no `./nist` to type, no native path.
- [x] **C3 Secrets in an ansible-vault file per inventory**, the vault password
      at a hidden prompt (or a password-file script); ansible answers the SSH
      password factor itself. No exported passwords; environment variables
      only for automation (CI, rehearsals with throwaway secrets).
- [x] **C4 Retire the host tooling:** the lab venv, uv, `make tools`,
      `tools.sh`, `env.sh`'s exports, the Python checks of `host-check.sh`
      (left: what libvirt reports - KVM, UEFI with Secure Boot, swtpm, memory).
- [x] **C5 The lab onto the socket:** `lab-network`, `build-vm`, `byo-guest`,
      `lab-teardown`, `lab-residue`, the portability host and run, the release
      run, `harden-cycle`, `lab-ssh`, `lab-console`/`console.py`,
      `install-log` - pools for ISOs, images and seeds, the console by
      `tools/console-record.sh`, no `sudo`. `diagnose-lab-net.sh` alone runs
      privileged (`sudo`, network namespaces and NAT rules).
- [x] **C6 Proof.** Teardown to nothing, the kickstart lab and collector
      (0 of 351 failed each), the BYO release run (PASS, as native), the
      bare-metal rehearsal through the vault (0 of 351), the container,
      network and console tests - all in the container (DEFECTS 7.37).
- [x] **C8 One command on the host.** `./nist COMMAND` (`./nist help`) - no
      python3 or make on the host; existing SSH keys by file under `~/.ssh`
      or from the agent (`--key agent`), FIPS-refused key types turned away
      (DEFECTS 7.38).
- [ ] **C7 A misleading warning on re-apply.** With the CUI and backup
      volumes already made, `03.08.09 | Warn if there is not enough free
      space` still says vg_sys has too little room - the space left after
      making them - though their checks pass. Seen on every re-apply of the
      kickstart lab, 2026-10-07; not new.

## Open — the system owner's authoring

- [ ] **6.3 Author the three SSP sections no host can fill.** Write
      `02-information-types.md`, `03-threats.md` and `07-roles.md` in
      `/etc/nist-800-171/ssp.d/` on each host, or keep them in a private
      repository of your own and set `NIST_SSP_DIR` (RUNBOOK, *Writing the SSP
      and working the POA&M*, says what an assessor looks for in each). They
      are spliced into the plan on every regeneration and never overwritten
      (6.6); the plan's first table says which are still unwritten.

- [ ] **6.4 Work the POA&M.** `/etc/nist-800-171/poam.csv` holds every
      deviation and every partial requirement's residual, merged after each
      assessment. Fill `Scheduled Completion`, `Responsible Party`,
      `Resources Required`, `Milestones` for the open items; close residuals
      with evidence, or mark them `Risk Accepted` (RUNBOOK). Your entries are
      carried forward on every run.

---

## Standing caveat

- [ ] **6.5 A green report is not compliance, and not authorization.** Not a
      task; a thing to re-read before quoting a number to anyone.

      Of 97 requirements, **28 report `NOT_APPLICABLE(host)` and 32 are
      `partial`** — so on roughly 60 of them a clean host proves little or
      nothing. What the checks measure is host-enforceable configuration
      state, read from effective state (`sshd -T`, not `sshd_config`), on one
      host. That is the whole of it.

      *Compliant* means all 97 satisfied with evidence, an SSP and a POA&M;
      this tool produces the evidence for part of one of the three.
      *Authorized* means a person with the authority to do so accepted the
      residual risk. No tool does that.

      A report with 0 failed specifically does not establish that the
      organizational controls exist, that the ODP values match your actual
      policy (`make validate` checks mechanics and can never tell you a
      number is wrong), that the system boundary was assessed — this
      workstation, the lab network, the SIEM and the backups are all outside
      a host assessment — or that an assessor would agree with how the 32
      partials were disposed.

      The 4.4 work is what keeps this honest rather than decorative: seven
      requirements used to print PASS beside prose conceding non-compliance.
      The guard in `tools/validate.py` that forbids a `residual` on a
      `technical` entry is now the thing holding 6.5 true — not this
      paragraph.

---

## Not planned

Recorded so they do not get re-litigated:

- Reviving the superseded trees, now deleted (recoverable from git history).
  `r3/` was retired for cause: its verifier graded on exit status, 14 of its
  checks could not fail and 4 were inverted. `os/` and `stig/` were r2-tagged.
  Both worthwhile pieces were ported before removal.
- Supporting distributions other than the RHEL 9 family. The overlay is
  Rocky 9 specific by design and `site.yml` asserts it. RHEL 9 itself is
  *planned* but not supported yet (ODP-REVIEW I3): the role and the checks
  name Rocky's GPG key, release file, repository IDs and EFI path, and it
  needs a RHEL host to prove.
- Shipping ClamAV, or fapolicyd in permissive mode (4.2, 4.3). Both decided
  2026-09-17; the gaps are recorded rather than hidden.
